#Requires -Version 7.4
<#
.SYNOPSIS
  Deploys the two Microsoft Sentinel analytic rules once Key Vault audit events exist in the workspace:
    pwsh ./scripts/deploy-sentinel-rules.ps1

.DESCRIPTION
  Sentinel validates rule queries against existing tables, so the rules can't be part of the main
  deployment. The postdeploy verification creates the first audit event (a denied vault read);
  ingestion usually takes 5-15 minutes. The rules are removed with the resource group by 'azd down'.
#>
. (Join-Path $PSScriptRoot 'common.ps1')

$e = Get-AzdEnv
$null = Use-LabSubscription $e['AZURE_SUBSCRIPTION_ID']
$rg = $e['AZURE_RESOURCE_GROUP']
$workspace = Invoke-AzSub monitor log-analytics workspace show -g $rg -n $e['WORKSPACE_NAME']

Write-Step 'Checking for Key Vault audit events'
$rows = @()
try { $rows = Invoke-LogQuery $workspace.id 'AzureDiagnostics | where ResourceProvider == "MICROSOFT.KEYVAULT" | take 1' 'P7D' } catch { }
if (-not @($rows).Count) {
    throw 'No Key Vault audit events have been ingested yet. Run scripts/verify.ps1 (it generates one), wait 10-15 minutes and retry.'
}
Write-Pass 'Key Vault audit events found'

Write-Step 'Deploying Sentinel analytic rules'
$null = Invoke-AzSub deployment group create -g $rg --name sc500-sentinel-rules --template-file (Join-Path $script:RepoRoot 'infra' 'sentinel-rules.bicep') --parameters "workspaceName=$($e['WORKSPACE_NAME'])"
Write-Pass 'Rules deployed: denied Key Vault access (Medium) and canary secret read (High).'
