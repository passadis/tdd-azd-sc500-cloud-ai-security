#Requires -Version 7.4
# Shared helpers for the azd hooks (infra/hooks) and the operator scripts (scripts/).
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:GatewayRole = 'Gateway.Invoke'
$script:SubscriptionId = $null

# Regions offering gpt-4.1-mini 2025-04-14 as DataZoneStandard; keep in sync with @allowed in infra/main.bicep.
$script:SupportedRegions = [ordered]@{
    swedencentral      = 'EU'; francecentral = 'EU'; germanywestcentral = 'EU'; italynorth = 'EU'
    polandcentral      = 'EU'; spaincentral = 'EU'; westeurope = 'EU'
    eastus             = 'US'; eastus2 = 'US'; westus = 'US'; westus3 = 'US'
    northcentralus     = 'US'; southcentralus = 'US'; centralus = 'US'
}

function Write-Step([string]$Message) { Write-Host "`n== $Message" -ForegroundColor Cyan }
function Write-Pass([string]$Message) { Write-Host "  [PASS] $Message" -ForegroundColor Green }
function Write-Info([string]$Message) { Write-Host "  [INFO] $Message" }
function Write-Warn([string]$Message) { Write-Host "  [WARN] $Message" -ForegroundColor Yellow }
function Write-Fail([string]$Message) { Write-Host "  [FAIL] $Message" -ForegroundColor Red }

function Invoke-Az {
    # stderr is captured so retried calls stay quiet and failures carry the CLI message.
    $output = & az @args --only-show-errors -o json 2>&1
    $errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
    $stdout = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
    if ($LASTEXITCODE -ne 0) {
        throw "az $($args[0]) $($args[1]) failed: $((($errors | ForEach-Object { $_.ToString() }) -join ' ').Trim())"
    }
    if ($stdout.Count) { return ($stdout | Out-String | ConvertFrom-Json) }
}

function Invoke-AzSub {
    if (-not $script:SubscriptionId) { throw 'Call Use-LabSubscription first.' }
    Invoke-Az @args --subscription $script:SubscriptionId
}

function Get-AzdEnv {
    $json = & azd env get-values --output json 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $json) { throw "Couldn't read the azd environment. Run this from the template folder after 'azd init' or 'azd env select'." }
    $values = @{}
    foreach ($p in ($json | Out-String | ConvertFrom-Json).PSObject.Properties) { $values[$p.Name] = "$($p.Value)" }
    return $values
}

function Get-EnvValue([hashtable]$Env, [string]$Name, [string]$Default = '') {
    if ($Env.ContainsKey($Name) -and $Env[$Name]) { return $Env[$Name] }
    return $Default
}

function Set-AzdEnv([string]$Name, [string]$Value) {
    & azd env set $Name $Value 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "azd env set $Name failed." }
}

function Use-LabSubscription([string]$SubscriptionId) {
    # Never changes the Azure CLI default subscription; every resource call passes --subscription instead.
    $current = Invoke-Az account show
    $target = Invoke-Az account show --subscription $SubscriptionId
    if ($target.tenantId -ne $current.tenantId) {
        throw "Azure CLI is signed in to tenant $($current.tenantId), but subscription $SubscriptionId is in tenant $($target.tenantId). Run: az login --tenant $($target.tenantId)"
    }
    $script:SubscriptionId = $SubscriptionId
    return $target
}

function Invoke-WithRetry([scriptblock]$Action, [string]$What, [int]$Attempts = 12, [int]$DelaySeconds = 10) {
    # Entra and ARM are eventually consistent: new objects can take a minute to become visible.
    for ($i = 1; ; $i++) {
        try { return & $Action }
        catch {
            if ($i -ge $Attempts) { throw "$What failed after $Attempts attempts: $($_.Exception.Message)" }
            Write-Info "$What not ready yet (attempt $i of $Attempts); retrying in $DelaySeconds seconds."
            Start-Sleep -Seconds $DelaySeconds
        }
    }
}

function New-JsonBodyFile($Object) {
    $file = New-TemporaryFile
    $Object | ConvertTo-Json -Depth 10 -Compress | Set-Content -Path $file -Encoding utf8NoBOM
    return $file.FullName
}

function Invoke-Graph([string]$Method, [string]$Uri, $Body) {
    $arguments = @('rest', '--method', $Method, '--url', "https://graph.microsoft.com/v1.0/$Uri")
    $bodyFile = $null
    if ($null -ne $Body) {
        $bodyFile = New-JsonBodyFile $Body
        $arguments += @('--body', "@$bodyFile", '--headers', 'Content-Type=application/json')
    }
    try { return Invoke-Az @arguments } finally { if ($bodyFile) { Remove-Item $bodyFile -ErrorAction SilentlyContinue } }
}

function Get-GraphObject([string]$Uri) {
    try { return Invoke-Graph GET $Uri } catch { if ($_.Exception.Message -match 'NotFound|does not exist|Request_ResourceNotFound') { return $null }; throw }
}

function Invoke-LogQuery([string]$WorkspaceResourceId, [string]$Query, [string]$Timespan = 'PT24H') {
    # ARM query endpoint avoids the log-analytics CLI extension and command-line quoting of KQL.
    $file = New-JsonBodyFile @{ query = $Query; timespan = $Timespan }
    try {
        $result = Invoke-Az rest --method post --url "https://management.azure.com$WorkspaceResourceId/api/query?api-version=2020-08-01" --body "@$file"
    } finally { Remove-Item $file -ErrorAction SilentlyContinue }
    $table = $result.tables[0]
    $names = @($table.columns.ColumnName)
    $records = @(foreach ($row in $table.rows) {
            $record = [ordered]@{}
            for ($i = 0; $i -lt $names.Count; $i++) { $record[$names[$i]] = $row[$i] }
            [pscustomobject]$record
        })
    return , $records
}

function Invoke-VmScript([string]$ResourceGroup, [string]$VmName, [string]$Script) {
    $file = New-TemporaryFile
    try {
        # Run-command needs LF line endings for bash.
        [IO.File]::WriteAllText($file.FullName, ($Script -replace "`r`n", "`n"))
        $result = Invoke-AzSub vm run-command invoke -g $ResourceGroup -n $VmName --command-id RunShellScript --scripts "@$($file.FullName)"
        return $result.value[0].message
    } finally { Remove-Item $file -ErrorAction SilentlyContinue }
}

function Read-Choice([string]$Prompt, [string[]]$Options, [int]$DefaultIndex = 0) {
    for ($i = 0; $i -lt $Options.Count; $i++) { Write-Host ("  {0,2}) {1}" -f ($i + 1), $Options[$i]) }
    $answer = Read-Host "$Prompt [default $($DefaultIndex + 1)]"
    if (-not $answer) { return $DefaultIndex }
    $n = 0
    if (-not [int]::TryParse($answer, [ref]$n) -or $n -lt 1 -or $n -gt $Options.Count) { throw "Invalid selection '$answer'." }
    return $n - 1
}
