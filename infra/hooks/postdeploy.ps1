#Requires -Version 7.4
<#
.SYNOPSIS
  azd postdeploy hook: runs the automated verification and prints how to reach the lab.
  Verification failures are reported but don't fail 'azd up' (the hook is continueOnError).
#>
. (Join-Path $PSScriptRoot '..' '..' 'scripts' 'common.ps1')

$verified = $true
try { & (Join-Path $script:RepoRoot 'scripts' 'verify.ps1') }
catch { $verified = $false; Write-Warn "Verification didn't complete: $($_.Exception.Message)" }
if ($LASTEXITCODE) { $verified = $false }

$e = Get-AzdEnv
Write-Host @"

================ SC-500 lab ready ================
App (sign in as the presenter): $($e['APP_URL'])
Presenter account:              $($e['PRESENTER_UPN'])
Resource group:                 $($e['AZURE_RESOURCE_GROUP'])
Lab VM:                         $($e['VM_NAME']) via Bastion, user '$($e['VM_ADMIN_USERNAME'])',
                                private key $(Get-EnvValue $e 'SSH_PRIVATE_KEY_PATH' '(the key you supplied)')

Next steps:
  1. Sign in to the app. On first sign-in, Entra may ask you to consent to 'Sign you in and read your profile'.
  2. Ask the assistant a question about case SC-1001 to confirm the AI gateway path.
  3. After about 15 minutes, deploy the Sentinel analytic rules:  pwsh ./scripts/deploy-sentinel-rules.ps1
  4. Re-run the checks any time:                                   pwsh ./scripts/verify.ps1
  5. When finished:                                                 azd down --purge --force
==================================================
"@ -ForegroundColor Green
if (-not $verified) { Write-Warn 'Some automated checks failed or are still settling. Re-run scripts/verify.ps1 in a few minutes.' }
exit 0
