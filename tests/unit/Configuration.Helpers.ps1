$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$modulePath = Join-Path $root 'src/powershell/modules/Configuration.psm1'
Import-Module $modulePath -Force -ErrorAction Stop
$platformName = if ($IsWindows) { 'windows' } else { 'linux' }
$examplePath = Join-Path $root "config/collector.config.example.$platformName.json"
$exampleJson = Get-Content -LiteralPath $examplePath -Raw
function Get-TestSchemaPath { Join-Path $root 'schemas/configuration/collector.config.0.3.0.schema.json' }
function Get-TestConfiguration {
    $data = ConvertFrom-Json $exampleJson -AsHashtable -DateKind String
    $data.output.directory = Join-Path $TestDrive 'evidence'
    return $data
}
function ConvertTo-TestJson($Data) {
    ConvertTo-Json -InputObject $Data -Depth 12 -Compress
}
function Assert-TestRejection($Data, $Reason = '*') {
    $jsonText = ConvertTo-TestJson $Data
    { Test-CollectorConfiguration -Json $jsonText } | Should -Throw -ExpectedMessage $Reason
}
function Write-TestConfiguration($Data) {
    $filePath = Join-Path $TestDrive 'synthetic.json'
    [IO.File]::WriteAllText($filePath, (ConvertTo-TestJson $Data))
    return $filePath
}
