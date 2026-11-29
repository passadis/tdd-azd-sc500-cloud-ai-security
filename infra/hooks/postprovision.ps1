#Requires -Version 7.4
<#
.SYNOPSIS
  azd postprovision hook: connects the Entra app registrations to the identities created by Bicep.

.DESCRIPTION
  - Sign-in app: adds the App Service callback redirect URI and a federated credential for the app's
    user-assigned managed identity, so App Service authentication needs no client secret.
  - Gateway API: assigns the Gateway.Invoke app role to the same managed identity, the only caller the
    API Management policy accepts.
  Idempotent; touches only the two app registrations created for this environment.
#>
. (Join-Path $PSScriptRoot '..' '..' 'scripts' 'common.ps1')

$e = Get-AzdEnv
foreach ($name in 'AZURE_SUBSCRIPTION_ID', 'APP_URL', 'APP_IDENTITY_PRINCIPAL_ID', 'ENTRA_APP_OBJECT_ID', 'GATEWAY_APP_OBJECT_ID', 'GATEWAY_APP_ID') {
    if (-not (Get-EnvValue $e $name)) { throw "$name is missing from the azd environment. Re-run 'azd provision'." }
}
$subscription = Use-LabSubscription $e['AZURE_SUBSCRIPTION_ID']
$tenantId = $subscription.tenantId
$miPrincipalId = $e['APP_IDENTITY_PRINCIPAL_ID']
$callback = "$($e['APP_URL'])/.auth/login/aad/callback"

Write-Step 'Sign-in app registration'
$signIn = Invoke-Graph GET "applications/$($e['ENTRA_APP_OBJECT_ID'])"
$redirects = @($signIn.web.redirectUris)
if ($redirects -notcontains $callback) { $redirects += $callback }
Invoke-Graph PATCH "applications/$($signIn.id)" @{
    web = @{ redirectUris = $redirects; implicitGrantSettings = @{ enableIdTokenIssuance = $true } }
} | Out-Null
Write-Pass "Redirect URI $callback"

$ficName = 'sc500-lab-app-identity'
$issuer = "https://login.microsoftonline.com/$tenantId/v2.0"
$existing = @((Invoke-Graph GET "applications/$($signIn.id)/federatedIdentityCredentials").value) | Where-Object name -eq $ficName | Select-Object -First 1
if ($existing -and $existing.subject -ne $miPrincipalId) {
    Invoke-Graph DELETE "applications/$($signIn.id)/federatedIdentityCredentials/$($existing.id)" | Out-Null
    $existing = $null
    Write-Info 'Replaced a federated credential that pointed at a previous identity'
}
if (-not $existing) {
    Invoke-Graph POST "applications/$($signIn.id)/federatedIdentityCredentials" @{
        name        = $ficName
        issuer      = $issuer
        subject     = $miPrincipalId
        audiences   = @('api://AzureADTokenExchange')
        description = 'App Service authentication uses the lab user-assigned managed identity instead of a client secret.'
    } | Out-Null
}
Write-Pass "Federated credential for managed identity $miPrincipalId"

Write-Step "Gateway API: assign $($script:GatewayRole) to the app identity"
$gateway = Invoke-Graph GET "applications/$($e['GATEWAY_APP_OBJECT_ID'])"
$role = $gateway.appRoles | Where-Object value -eq $script:GatewayRole | Select-Object -First 1
if (-not $role) { throw "App role $($script:GatewayRole) is missing on the gateway API. Re-run 'azd provision'." }
$gatewaySp = @((Invoke-Graph GET "servicePrincipals?`$filter=appId eq '$($e['GATEWAY_APP_ID'])'").value) | Select-Object -First 1
if (-not $gatewaySp) { throw "The gateway API has no service principal. Re-run 'azd provision'." }
# A new managed identity can take a minute or two to appear in Microsoft Graph.
$null = Invoke-WithRetry { Invoke-Graph GET "servicePrincipals/$miPrincipalId" } 'Managed identity in Microsoft Graph' 18 10
$assigned = @((Invoke-Graph GET "servicePrincipals/$($gatewaySp.id)/appRoleAssignedTo").value |
    Where-Object { $_.principalId -eq $miPrincipalId -and $_.appRoleId -eq $role.id })
if (-not $assigned) {
    Invoke-Graph POST "servicePrincipals/$($gatewaySp.id)/appRoleAssignedTo" @{
        principalId = $miPrincipalId; resourceId = $gatewaySp.id; appRoleId = $role.id
    } | Out-Null
}
Write-Pass "$($script:GatewayRole) assigned to $miPrincipalId"
Write-Info 'Entra changes can take a few minutes to take effect for sign-in and gateway tokens.'
