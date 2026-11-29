#Requires -Version 7.4
<#
.SYNOPSIS
  Automated verification for the SC-500 lab. Runs as the azd postdeploy hook and on demand:
    pwsh ./scripts/verify.ps1

.DESCRIPTION
  Read-only except for requests that intentionally generate audit events: a denied Key Vault read by
  the VM identity and gateway calls that must be rejected. Presenter sign-in and a real model answer
  must still be checked in the browser.
#>
. (Join-Path $PSScriptRoot 'common.ps1')

$e = Get-AzdEnv
$null = Use-LabSubscription $e['AZURE_SUBSCRIPTION_ID']
$rg = $e['AZURE_RESOURCE_GROUP']
$appUrl = $e['APP_URL']
$failures = 0
function Check([bool]$Condition, [string]$Pass, [string]$Fail) { if ($Condition) { Write-Pass $Pass } else { Write-Fail $Fail; $script:failures++ } }

Write-Step "App Service $appUrl"
$health = $null
for ($i = 0; $i -lt 18 -and -not ($health -and $health.StatusCode -eq 200); $i++) {
    if ($i) { Start-Sleep -Seconds 10 }
    $health = Invoke-WebRequest "$appUrl/healthz" -SkipHttpErrorCheck -MaximumRedirection 0 -ErrorAction SilentlyContinue
}
Check ($health -and $health.StatusCode -eq 200) '/healthz is anonymous and returns 200' "/healthz returned $($health.StatusCode)"
foreach ($path in '/', '/api/cases') {
    $r = Invoke-WebRequest "$appUrl$path" -SkipHttpErrorCheck -MaximumRedirection 0 -ErrorAction SilentlyContinue
    $location = "$($r.Headers.Location)"
    Check (($r.StatusCode -in 301, 302, 401) -and ($r.StatusCode -eq 401 -or $location -match 'login|\.auth/login')) "$path requires sign-in ($($r.StatusCode))" "$path is reachable without sign-in ($($r.StatusCode))"
}
$site = Invoke-AzSub webapp show -g $rg -n $e['APP_NAME']
Check ($site.httpsOnly) 'HTTPS only' 'HTTPS only disabled'
$basic = Invoke-AzSub resource show --ids "$($site.id)/basicPublishingCredentialsPolicies/scm"
Check (-not $basic.properties.allow) 'SCM basic publishing credentials disabled' 'SCM basic auth enabled'

Write-Step "Network path from $($e['VM_NAME']) (run-command; takes about a minute)"
$vault = "$($e['VAULT_NAME']).vault.azure.net"
$gateway = "$($e['APIM_NAME']).azure-api.net"
$deployment = $e['AI_MODEL_DEPLOYMENT']
$gatewayScope = [uri]::EscapeDataString("api://$($e['GATEWAY_APP_ID'])")
$script = @"
for h in $vault $gateway; do echo "DNS `$h `$(getent hosts `$h | awk '{print `$1}' | head -1)"; done
echo "EGRESS `$(curl -s --max-time 10 https://api.ipify.org)"
KV=`$(curl -s -H Metadata:true 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://vault.azure.net' | python3 -c 'import sys,json;print(json.load(sys.stdin).get("access_token",""))')
echo "VAULT `$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 -H "Authorization: Bearer `$KV" 'https://$vault/secrets/demo-canary?api-version=7.4')"
echo "GATEWAY_NO_TOKEN `$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 -X POST -H 'Content-Type: application/json' -d '{}' 'https://$gateway/openai/deployments/$deployment/chat/completions?api-version=2024-10-21')"
RESP=`$(curl -s -H Metadata:true 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=$gatewayScope')
GT=`$(echo "`$RESP" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("access_token",""))')
if [ -z "`$GT" ]; then echo "GATEWAY_WRONG_CALLER token-refused"; else
echo "GATEWAY_WRONG_CALLER `$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 -X POST -H "Authorization: Bearer `$GT" -H 'Content-Type: application/json' -d '{}' 'https://$gateway/openai/deployments/$deployment/chat/completions?api-version=2024-10-21')"; fi
"@
$message = Invoke-VmScript $rg $e['VM_NAME'] $script
$values = @{}
foreach ($line in ($message -split "`n")) { if ($line -match '^(DNS \S+|EGRESS|VAULT|GATEWAY_\w+) (.*)$') { $values[$Matches[1]] = $Matches[2].Trim() } }
foreach ($h in $vault, $gateway) { Check ("$($values["DNS $h"])" -like '10.222.*') "$h resolves privately to $($values["DNS $h"])" "$h resolved to '$($values["DNS $h"])'" }
$natIp = (Invoke-AzSub network public-ip show -g $rg -n $e['NAT_PUBLIC_IP_NAME']).ipAddress
Check ($values['EGRESS'] -eq $natIp) "VM egress uses NAT public IP $natIp" "VM egress IP '$($values['EGRESS'])' is not NAT IP $natIp"
Check ($values['VAULT'] -eq '403') 'VM identity is denied the canary secret (403); audit event generated' "Vault returned '$($values['VAULT'])' to the VM identity (expected 403)"
Check ($values['GATEWAY_NO_TOKEN'] -eq '401') 'Gateway rejects a request without a token (401)' "Gateway without token returned '$($values['GATEWAY_NO_TOKEN'])'"
Check ($values['GATEWAY_WRONG_CALLER'] -in 'token-refused', '401', '403') "Gateway refuses the VM identity as caller ($($values['GATEWAY_WRONG_CALLER']))" "Wrong caller got '$($values['GATEWAY_WRONG_CALLER'])'"

Write-Step 'Telemetry in Log Analytics (ingestion can lag 5-15 minutes)'
$ws = (Invoke-AzSub monitor log-analytics workspace show -g $rg -n $e['WORKSPACE_NAME']).id
$counts = @()
try {
    $counts = Invoke-LogQuery $ws @'
union isfuzzy=true
  (AzureDiagnostics | where ResourceProvider == "MICROSOFT.KEYVAULT" | summarize n = count() | extend source = "Key Vault audit"),
  (AppServiceHTTPLogs | summarize n = count() | extend source = "App Service HTTP"),
  (ApiManagementGatewayLogs | summarize n = count() | extend source = "APIM gateway"),
  (AppRequests | summarize n = count() | extend source = "App Insights requests")
'@ 'PT6H'
} catch { Write-Info 'None of the expected log tables exist yet.' }
foreach ($c in $counts) { if ([int]$c.n -gt 0) { Write-Pass "$($c.source): $($c.n) records" } else { Write-Info "$($c.source): none yet" } }

Write-Host "`nManual checks: presenter sign-in succeeds, a second test account is refused, and an AI answer is returned." -ForegroundColor Yellow
if ($failures) { Write-Fail "$failures check(s) failed."; exit 1 }
Write-Pass 'Automated verification passed.'
exit 0
