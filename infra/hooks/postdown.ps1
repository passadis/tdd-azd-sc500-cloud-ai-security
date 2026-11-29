#Requires -Version 7.4
<#
.SYNOPSIS
  azd postdown hook: deletes the two Entra app registrations created for this environment and
  clears their IDs and the resource-name suffix, so the next 'azd up' starts clean.

.NOTES
  Only the applications whose object IDs are stored in this azd environment are touched.
  They are deleted and then removed from the Entra recycle bin.
#>
. (Join-Path $PSScriptRoot '..' '..' 'scripts' 'common.ps1')

$e = Get-AzdEnv
Write-Step 'Removing the lab app registrations'
foreach ($variable in 'ENTRA_APP_OBJECT_ID', 'GATEWAY_APP_OBJECT_ID') {
    $objectId = Get-EnvValue $e $variable
    if (-not $objectId) { Write-Info "$variable not set; nothing to delete"; continue }
    $app = Get-GraphObject "applications/$objectId"
    if ($app) {
        Invoke-Graph DELETE "applications/$objectId" | Out-Null
        Write-Pass "Deleted $($app.displayName) ($($app.appId))"
    } else { Write-Info "$variable ($objectId) was already deleted" }
    try {
        $null = Invoke-WithRetry { Invoke-Graph DELETE "directory/deletedItems/$objectId" } 'Permanent deletion' 6 10
        Write-Pass "Permanently removed $objectId from deleted items"
    } catch { Write-Warn "Couldn't permanently delete $objectId; Entra removes it automatically after 30 days." }
}

foreach ($variable in 'ENTRA_CLIENT_ID', 'ENTRA_APP_OBJECT_ID', 'GATEWAY_APP_ID', 'GATEWAY_APP_OBJECT_ID', 'RESOURCE_SUFFIX') {
    Set-AzdEnv $variable ''
}
Write-Pass 'Cleared app IDs and the resource suffix; the next azd up uses fresh names'
Write-Info "If you enabled Key Vault purge protection, the vault stays soft-deleted for 7 days and can't be purged. The new suffix avoids a name conflict."
