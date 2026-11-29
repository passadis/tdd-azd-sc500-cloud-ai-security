#Requires -Version 7.4
<#
.SYNOPSIS
  azd preprovision hook: validates prerequisites and prepares everything the Bicep deployment needs.

.DESCRIPTION
  1. Confirms Azure CLI is signed in as a user in the same tenant as the target subscription.
  2. Selects the subscription and a supported region if azd hasn't set them yet.
  3. Checks model quota, Azure SQL availability and VM capacity in that region before a ~35-minute deployment starts.
  4. Records the presenter (the signed-in user), a resource-name suffix and an APIM publisher email.
  5. Generates an SSH key pair for the lab VM under .azure/<env>/ (git-ignored) unless SSH_PUBLIC_KEY is already set.
  6. Creates two single-tenant Entra app registrations for this environment:
       - sign-in app: App Service authentication, no client secret (a federated credential is added after provisioning)
       - gateway API: audience and Gateway.Invoke app role validated by the API Management AI gateway
  Idempotent: re-running reuses what already exists. Changes nothing tenant-wide (no consent, policy or Conditional Access).
#>
. (Join-Path $PSScriptRoot '..' '..' 'scripts' 'common.ps1')

$envValues = Get-AzdEnv
$envName = $envValues['AZURE_ENV_NAME']

Write-Step 'Azure CLI sign-in (used for Microsoft Graph and pre-checks)'
try { $null = Invoke-Az account show } catch { throw "Azure CLI isn't signed in. Run 'az login' with the same account you used for 'azd auth login', then re-run 'azd up'." }
try { $me = Invoke-Az ad signed-in-user show }
catch { throw 'Azure CLI must be signed in as a user (not a service principal): the presenter becomes the only allowed app user and the SQL Entra admin.' }
Write-Pass "Signed in as $($me.userPrincipalName)"

Write-Step 'Subscription'
$subscriptionId = Get-EnvValue $envValues 'AZURE_SUBSCRIPTION_ID'
if (-not $subscriptionId) {
    $subscriptions = @(Invoke-Az account list | Where-Object state -eq 'Enabled' | Sort-Object name)
    if (-not $subscriptions.Count) { throw 'Azure CLI has no enabled subscriptions.' }
    $default = 0
    for ($i = 0; $i -lt $subscriptions.Count; $i++) { if ($subscriptions[$i].isDefault) { $default = $i } }
    $index = Read-Choice 'Select the subscription for the lab' @($subscriptions | ForEach-Object { "$($_.name) ($($_.id))" }) $default
    $subscriptionId = $subscriptions[$index].id
    Set-AzdEnv 'AZURE_SUBSCRIPTION_ID' $subscriptionId
}
$subscription = Use-LabSubscription $subscriptionId
Write-Pass "$($subscription.name) ($subscriptionId), tenant $($subscription.tenantId)"

Write-Step 'Region'
$location = Get-EnvValue $envValues 'AZURE_LOCATION'
$regions = @($script:SupportedRegions.Keys)
if (-not $location) {
    $index = Read-Choice 'Select the region (EU regions use the EU data zone, US regions the US data zone)' @($regions | ForEach-Object { "$_ ($($script:SupportedRegions[$_]) data zone)" }) 0
    $location = $regions[$index]
    Set-AzdEnv 'AZURE_LOCATION' $location
}
if ($regions -notcontains $location) {
    throw "Region '$location' doesn't offer gpt-4.1-mini as DataZoneStandard. Choose one of: $($regions -join ', '). Run: azd env set AZURE_LOCATION <region>"
}
$deploymentType = Get-EnvValue $envValues 'AI_DEPLOYMENT_TYPE' 'DataZoneStandard'
$capacity = [int](Get-EnvValue $envValues 'AI_MODEL_CAPACITY' '10')
$zoneNote = if ($deploymentType -eq 'DataZoneStandard') { "$($script:SupportedRegions[$location]) data zone" } else { 'global processing' }
Write-Pass "$location, gpt-4.1-mini $deploymentType ($zoneNote), capacity $capacity"

Write-Step "Capacity checks in $location"
$failures = [System.Collections.Generic.List[string]]::new()

# A retry after a partly failed 'azd up' already holds this environment's model deployment and VM,
# so only the difference from what exists must still be free.
$existingModelUnits = 0
$existingBVcpus = 0
$labGroup = "rg-$envName"
if ((& az group exists -n $labGroup --subscription $subscriptionId 2>$null) -eq 'true') {
    foreach ($account in @(Invoke-AzSub cognitiveservices account list -g $labGroup | Where-Object { $_.location -eq $location })) {
        $existingModelUnits += (@(Invoke-AzSub cognitiveservices account deployment list -g $labGroup -n $account.name |
                Where-Object { $_.properties.model.name -eq 'gpt-4.1-mini' -and $_.sku.name -eq $deploymentType }) |
            ForEach-Object { [int]$_.sku.capacity } | Measure-Object -Sum).Sum
    }
    $existingBVcpus = 2 * @(Invoke-AzSub vm list -g $labGroup | Where-Object { $_.location -eq $location -and $_.hardwareProfile.vmSize -eq 'Standard_B2s' }).Count
    if ($existingModelUnits -or $existingBVcpus) { Write-Info "$labGroup already holds $existingModelUnits model units and $existingBVcpus B-series vCPUs; they count toward this run." }
}
$modelNeeded = [Math]::Max(0, $capacity - $existingModelUnits)
$vcpuNeeded = [Math]::Max(0, 2 - $existingBVcpus)

$model = Invoke-AzSub cognitiveservices model list -l $location |
    Where-Object { $_.kind -eq 'OpenAI' -and $_.model.name -eq 'gpt-4.1-mini' -and $_.model.version -eq '2025-04-14' }
if ($model -and (@($model.model.skus.name) -contains $deploymentType)) { Write-Pass "gpt-4.1-mini 2025-04-14 is offered as $deploymentType" }
else { $failures.Add("gpt-4.1-mini 2025-04-14 isn't offered as $deploymentType in $location.") }

$usage = Invoke-AzSub cognitiveservices usage list -l $location | Where-Object { $_.name.value -eq "OpenAI.$deploymentType.gpt4.1-mini" }
$freeModel = if ($usage) { $usage.limit - $usage.currentValue } else { 0 }
if ($usage -and $freeModel -ge $modelNeeded) { Write-Pass "Model quota $($usage.currentValue)/$($usage.limit) used; $modelNeeded more needed" }
else {
    $failures.Add("Only $freeModel of the $modelNeeded additional model quota units are free for $deploymentType in $location. Soft-deleted AI resources keep their quota until purged ('azd down --purge'). Choose another region, lower AI_MODEL_CAPACITY, or request quota.")
}

$sql = Invoke-Az rest --method get --url "https://management.azure.com/subscriptions/$subscriptionId/providers/Microsoft.Sql/locations/$location/capabilities?api-version=2023-08-01"
if ($sql.status -eq 'Available') { Write-Pass 'Azure SQL can be provisioned' }
else { $failures.Add("Azure SQL provisioning is restricted for this subscription in $location ($($sql.reason)). Choose another region.") }

$b2s = Invoke-AzSub vm list-skus -l $location --size Standard_B2s --resource-type virtualMachines | Where-Object name -eq 'Standard_B2s'
if ($b2s -and -not $b2s.restrictions) { Write-Pass 'Standard_B2s VM size is available' } else { $failures.Add("Standard_B2s isn't available to this subscription in $location.") }
$bFamily = Invoke-AzSub vm list-usage -l $location | Where-Object { $_.name.value -eq 'standardBSFamily' }
if ($bFamily -and ($bFamily.limit - $bFamily.currentValue) -ge $vcpuNeeded) { Write-Pass "B-series vCPU quota $($bFamily.currentValue)/$($bFamily.limit) used; $vcpuNeeded more needed" }
else { $failures.Add("Fewer than $vcpuNeeded B-series vCPUs are free in $location. Request a quota increase or choose another region.") }

if ($failures.Count) {
    $failures | ForEach-Object { Write-Fail $_ }
    throw "Pre-checks failed for $location. Fix the issues above (or run 'azd env set AZURE_LOCATION <region>') and re-run 'azd up'."
}

Write-Step 'Permissions'
try {
    $roles = @(Invoke-AzSub role assignment list --assignee $me.id --scope "/subscriptions/$subscriptionId" --include-inherited --include-groups |
        ForEach-Object roleDefinitionName | Sort-Object -Unique)
    $canAssign = ($roles -contains 'Owner') -or ($roles -contains 'User Access Administrator') -or ($roles -contains 'Role Based Access Control Administrator')
    if ($canAssign -and (($roles -contains 'Owner') -or ($roles -contains 'Contributor'))) { Write-Pass "Subscription roles: $($roles -join ', ')" }
    else { Write-Warn "The deployment creates role assignments and needs Owner, or Contributor plus User Access Administrator. Found: $($roles -join ', ') (PIM or other scopes may not be listed)." }
} catch { Write-Warn "Couldn't read your role assignments: $($_.Exception.Message)" }

Write-Step 'Lab settings'
if (-not (Get-EnvValue $envValues 'PRESENTER_OBJECT_ID')) {
    Set-AzdEnv 'PRESENTER_OBJECT_ID' $me.id
    Set-AzdEnv 'PRESENTER_UPN' $me.userPrincipalName
}
$presenterUpn = Get-EnvValue $envValues 'PRESENTER_UPN' $me.userPrincipalName
Write-Pass "Presenter: $presenterUpn (only this account can use the app; also SQL Entra admin and Key Vault Secrets Officer)"

$suffix = Get-EnvValue $envValues 'RESOURCE_SUFFIX'
if (-not $suffix) {
    $suffix = -join ((97..122) + (48..57) | Get-Random -Count 5 | ForEach-Object { [char]$_ })
    Set-AzdEnv 'RESOURCE_SUFFIX' $suffix
}
Write-Pass "Resource name suffix: $suffix"

if (-not (Get-EnvValue $envValues 'APIM_PUBLISHER_EMAIL')) {
    $email = if ($me.mail) { $me.mail } else { $me.userPrincipalName }
    if ($email -notmatch '^[^@\s#]+@[^@\s]+\.[^@\s]+$') {
        $email = Read-Host 'Enter a contact email for the API Management publisher (stored in the APIM instance only)'
    }
    Set-AzdEnv 'APIM_PUBLISHER_EMAIL' $email
}
Write-Pass 'API Management publisher email set'

Write-Step 'SSH key for the lab VM'
if (Get-EnvValue $envValues 'SSH_PUBLIC_KEY') {
    if ($envValues['SSH_PUBLIC_KEY'] -notmatch '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-\S+) ') { throw 'SSH_PUBLIC_KEY is not an OpenSSH public key.' }
    Write-Pass 'Using SSH_PUBLIC_KEY from the azd environment'
} else {
    if (-not (Get-Command ssh-keygen -ErrorAction SilentlyContinue)) {
        throw "ssh-keygen wasn't found. Install the OpenSSH client, or supply your own public key: azd env set SSH_PUBLIC_KEY `"<public key>`""
    }
    $keyPath = Join-Path $script:RepoRoot '.azure' $envName 'sc500-vm-key'
    if (-not (Test-Path $keyPath)) {
        & ssh-keygen -q -t ed25519 -f $keyPath -N '' -C "sc500-lab-$envName"
        if ($LASTEXITCODE -ne 0) { throw 'ssh-keygen failed.' }
    }
    Set-AzdEnv 'SSH_PUBLIC_KEY' (Get-Content "$keyPath.pub" -Raw).Trim()
    Set-AzdEnv 'SSH_PRIVATE_KEY_PATH' $keyPath
    Write-Pass "Key pair: $keyPath (private key stays on this machine; .azure/ is git-ignored)"
}

function Initialize-Application([string]$ObjectIdVariable, [string]$DisplayName, [hashtable]$Definition) {
    $objectId = Get-EnvValue $envValues $ObjectIdVariable
    $app = if ($objectId) { Get-GraphObject "applications/$objectId" } else { $null }
    if ($app) { Write-Pass "Reusing $DisplayName ($($app.appId))"; return $app }
    try { $app = Invoke-Graph POST 'applications' ($Definition + @{ displayName = $DisplayName; signInAudience = 'AzureADMyOrg' }) }
    catch {
        throw "Couldn't create app registration '$DisplayName'. Your account must be allowed to register applications (tenant setting, or the Application Developer role). Details: $($_.Exception.Message)"
    }
    Set-AzdEnv $ObjectIdVariable $app.id
    Write-Pass "Created $DisplayName ($($app.appId))"
    try {
        Invoke-Graph POST "applications/$($app.id)/owners/`$ref" @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($me.id)" } | Out-Null
    } catch { if ($_.Exception.Message -notmatch 'already exist') { Write-Warn "Couldn't add you as owner: $($_.Exception.Message)" } }
    return $app
}

function Initialize-ServicePrincipal([string]$AppId) {
    $existing = Invoke-WithRetry { Invoke-Graph GET "servicePrincipals?`$filter=appId eq '$AppId'" } 'Service principal lookup'
    $sp = @($existing.value) | Select-Object -First 1
    if (-not $sp) { $sp = Invoke-WithRetry { Invoke-Graph POST 'servicePrincipals' @{ appId = $AppId } } 'Service principal creation' }
    return $sp
}

Write-Step 'Entra app registrations (single-tenant, this environment only)'
$gateway = Initialize-Application 'GATEWAY_APP_OBJECT_ID' "sc500-gateway-api-$envName-$suffix" @{
    notes = 'SC-500 lab (azd): audience for the internal API Management AI gateway. Deleted by azd down.'
}
$appRoles = @($gateway.appRoles)
if (-not ($appRoles | Where-Object value -eq $script:GatewayRole)) {
    $appRoles += @{
        id                 = [guid]::NewGuid().ToString()
        allowedMemberTypes = @('Application')
        displayName        = $script:GatewayRole
        description        = 'Allows the lab application identity to call the AI gateway.'
        value              = $script:GatewayRole
        isEnabled          = $true
    }
}
Invoke-WithRetry {
    Invoke-Graph PATCH "applications/$($gateway.id)" @{
        identifierUris = @("api://$($gateway.appId)")
        api            = @{ requestedAccessTokenVersion = 2 }
        appRoles       = $appRoles
    } | Out-Null
} 'Gateway API configuration' | Out-Null
$gatewaySp = Initialize-ServicePrincipal $gateway.appId
# Entra refuses to issue gateway tokens to callers without an assignment (defense in depth before APIM).
Invoke-Graph PATCH "servicePrincipals/$($gatewaySp.id)" @{ appRoleAssignmentRequired = $true } | Out-Null
Set-AzdEnv 'GATEWAY_APP_ID' $gateway.appId
Write-Pass "Gateway API: api://$($gateway.appId), v2 tokens, app role $($script:GatewayRole), assignment required"

$signIn = Initialize-Application 'ENTRA_APP_OBJECT_ID' "sc500-signin-$envName-$suffix" @{
    notes                  = 'SC-500 lab (azd): App Service authentication with a managed-identity federated credential. Deleted by azd down.'
    web                    = @{ implicitGrantSettings = @{ enableIdTokenIssuance = $true } }
    # Microsoft Graph User.Read (delegated), the portal default for sign-in apps.
    requiredResourceAccess = @(@{
            resourceAppId  = '00000003-0000-0000-c000-000000000000'
            resourceAccess = @(@{ id = 'e1fe6dd8-ba31-4d61-89e7-88639da4683d'; type = 'Scope' })
        })
}
$null = Initialize-ServicePrincipal $signIn.appId
Set-AzdEnv 'ENTRA_CLIENT_ID' $signIn.appId
Write-Pass "Sign-in app: $($signIn.appId) (redirect URI and federated credential are added after provisioning)"

Write-Host "`nPre-checks complete. Provisioning takes about 35 minutes; API Management accounts for most of it." -ForegroundColor Green
