#Requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateSet('Unit','Static','All','Integration','Security')]
    [string]$Suite = 'All',
    [string]$ReportDirectory = (Join-Path $PSScriptRoot 'reports')
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if ($Suite -in @('Integration','Security')) {
    throw 'This suite is not implemented. No database connection will be attempted.'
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
    if ($result.Result -ne 'Passed' -or $result.PassedCount -eq 0) { $failed = $true }
}
if ($failed) { exit 1 }
exit 0
