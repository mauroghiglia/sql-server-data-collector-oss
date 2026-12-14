#Requires -Version 7.6
[CmdletBinding()]
param(
    [ValidateSet('Unit','Static','All','Integration','Security')]
    [string]$Suite = 'All',
    [string]$ReportDirectory = (Join-Path $PSScriptRoot 'reports')
)
$ErrorActionPreference = 'Stop'
Write-Information "PowerShell $($PSVersionTable.PSVersion) on $($PSVersionTable.OS)" -InformationAction Continue
$root = Split-Path $PSScriptRoot -Parent
if ($Suite -in @('Integration','Security')) {
    throw 'Isolated suites require a separate authorized harness. No database connection will be attempted.'
}
New-Item -ItemType Directory -Path $ReportDirectory -Force | Out-Null
$failed = $false
if ($Suite -in @('All','Static')) {
    Import-Module PSScriptAnalyzer -RequiredVersion 1.24.0 -ErrorAction Stop
    $findings = @(Invoke-ScriptAnalyzer -Path $root -Recurse -Severity Warning,Error)
    ConvertTo-Json -InputObject $findings -Depth 6 | Set-Content (Join-Path $ReportDirectory 'analysis.json') -Encoding utf8
    $findings | Format-Table -AutoSize | Out-Host
    if ($findings.Count -gt 0) { $failed = $true }
}
if ($Suite -in @('All','Unit')) {
    Import-Module Pester -RequiredVersion 5.7.1 -ErrorAction Stop
    $config = New-PesterConfiguration
    $config.Run.Path = Join-Path $PSScriptRoot 'unit'
    $config.Run.PassThru = $true
    $config.Output.Verbosity = 'Detailed'
    $config.TestResult.Enabled = $true
    $config.TestResult.OutputFormat = 'NUnitXml'
    $config.TestResult.OutputPath = Join-Path $ReportDirectory 'unit.xml'
    $result = Invoke-Pester -Configuration $config
    if ($result.Result -ne 'Passed' -or $result.PassedCount -eq 0 -or
        $result.PassedCount -ne $result.TotalCount) { $failed = $true }

    # A green subset must not hide a missing test file or skipped requirement.
    $inventory = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'configuration-test-inventory.md') -Raw
    $expected = [regex]::Matches($inventory, '(?m)^\| (CFG-[A-Z]+-\d{3}) \|[^\r\n]+\| Offline \|') |
        ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
    $covered = foreach ($case in $result.Tests) {
        if ($case.Result -eq 'Passed' -and $case.ExpandedName -cmatch '^(CFG-[A-Z]+-\d{3}) ') {
            $Matches[1]
        }
    }
    $missing = @($expected | Where-Object { $_ -cnotin $covered })
    if ($expected.Count -ne 84 -or $missing.Count -gt 0) {
        Write-Warning "Incomplete offline inventory. Expected 84 IDs, found $($expected.Count). Missing passes $($missing -join ', ')."
        $failed = $true
    }
}
foreach ($file in @(
    if ($Suite -in 'All','Static') { 'analysis.json' }
    if ($Suite -in 'All','Unit') { 'unit.xml' }
)) {
    $report = Join-Path $ReportDirectory $file
    if (-not (Test-Path -LiteralPath $report -PathType Leaf) -or (Get-Item -LiteralPath $report).Length -eq 0) {
        throw "Missing or empty test report $file"
    }
}
if ($failed) { exit 1 }
exit 0
