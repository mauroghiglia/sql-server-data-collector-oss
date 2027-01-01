#Requires -Version 7.6
Set-StrictMode -Version Latest
$script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$script:Utf8 = [Text.UTF8Encoding]::new($false, $true)
$script:Names = @('alpha_preflight.jsonl','alpha_database_inventory.jsonl','manifest.json','checksums.sha256')
$script:Pins = @{
    'config/alpha-module-registry.0.2.0.json' = 'ac60097be1978bc09aad15caaad97bad135d67f642af80b73b303fb1d2efbb25'
    'schemas/alpha/0.2.0/alpha_database_inventory.schema.json' = '1e0fd54ad9bbbe4965c8b0a431fa999de729ebcc26f4a614569c6ae317812741'
    'schemas/alpha/0.2.0/alpha_preflight.schema.json' = '7d9d2d1a45f1714cbeb1f1edd023a0dd55ed8006723d6922067bec84c2499cb9'
    'schemas/alpha/0.2.0/manifest.schema.json' = '3c7c7a0bd74facffc417a03698a169570fd9919097b790b9a5d2e4d895a8f293'
}
Import-Module (Join-Path $PSScriptRoot 'AlphaMemoryPackage.psm1') -ErrorAction Stop

function Read-AlphaV2PinnedText([string]$RelativePath) {
    $text = $script:Utf8.GetString([IO.File]::ReadAllBytes((Join-Path $script:Root $RelativePath))).Replace("`r`n","`n")
    $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($script:Utf8.GetBytes($text))).ToLowerInvariant()
    if (-not [string]::Equals($digest,$script:Pins[$RelativePath],[StringComparison]::Ordinal)) { throw 'CONTRACT' }
    $text
}
function Assert-AlphaV2JsonElement([System.Text.Json.JsonElement]$Element) {
    switch ($Element.ValueKind) {
        Object {
            $keys = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($member in $Element.EnumerateObject()) {
                if (-not $keys.Add($member.Name)) { throw 'JSON' }
                Assert-AlphaV2JsonElement $member.Value
            }
        }
        Array { foreach ($item in $Element.EnumerateArray()) { Assert-AlphaV2JsonElement $item } }
        Number {
            $value = 0L
            if (-not $Element.TryGetInt64([ref]$value)) { throw 'JSON' }
        }
    }
}
function Read-AlphaV2JsonLine([byte[]]$Bytes,[string]$Schema) {
    $text = $script:Utf8.GetString($Bytes)
    if ($text -cnotmatch '\A[^\r\n]+\n\z' -or $text[0] -eq [char]0xFEFF) { throw 'JSON' }
    $options = [System.Text.Json.JsonDocumentOptions]::new()
    $options.MaxDepth = 10
    $document = [System.Text.Json.JsonDocument]::Parse($text,$options)
    try { Assert-AlphaV2JsonElement $document.RootElement } finally { $document.Dispose() }
    if ($Schema -and -not (Microsoft.PowerShell.Utility\Test-Json -Json $text -Schema $Schema -ErrorAction Stop)) { throw 'SCHEMA' }
    Microsoft.PowerShell.Utility\ConvertFrom-Json -InputObject $text -AsHashtable -DateKind String -Depth 10 -ErrorAction Stop
}
function ConvertTo-AlphaV2Time([string]$Value) {
    if ($Value -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{7}Z\z') { throw 'TIME' }
    [DateTimeOffset]::ParseExact($Value,"yyyy-MM-dd'T'HH:mm:ss.fffffff'Z'",[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal)
}
function Test-AlphaVersionedMemoryInventory {
    <# .SYNOPSIS
    Verifies bounded in-memory Alpha evidence. Does not verify provenance or physical storage.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.IDictionary]$Inventory)
    $reason = 'INVENTORY'
    try {
        $copy = [Collections.Generic.Dictionary[string,byte[]]]::new([StringComparer]::Ordinal)
        $total = 0L
        if ($Inventory.Count -ne 4) { throw 'INVENTORY' }
        foreach ($name in $Inventory.Keys) {
            if ($name -isnot [string] -or [Array]::IndexOf($script:Names,$name) -lt 0 -or $Inventory[$name] -isnot [byte[]]) { throw 'INVENTORY' }
            $reason = 'SIZE'
            $bytes = $Inventory[$name]
            $total += $bytes.LongLength
            if ($total -gt 65536 -or ([Array]::IndexOf($script:Names,$name) -lt 2 -and $bytes.Length -gt 4096)) { throw 'SIZE' }
            $copy.Add($name,[byte[]]$bytes.Clone())
            $reason = 'INVENTORY'
        }
        $reason = 'DIGEST'
        $index = foreach ($name in $script:Names[0..2]) {
            $hex = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($copy[$name])).ToLowerInvariant()
            "$hex  $name"
        }
        if (-not [string]::Equals($script:Utf8.GetString($copy['checksums.sha256']), (($index -join "`n") + "`n"),[StringComparison]::Ordinal)) { throw 'DIGEST' }
        $reason = 'SCHEMA'
        $manifest = Read-AlphaV2JsonLine $copy['manifest.json'] ''
        if ([string]::Equals($manifest.package_contract,'oss-collector-alpha/0.1.0',[StringComparison]::Ordinal)) {
            return Test-AlphaMemoryInventory -Inventory $copy
        }
        if (-not [string]::Equals($manifest.package_contract,'oss-collector-alpha/0.2.0',[StringComparison]::Ordinal)) { throw 'VERSION' }
        $reason = 'CONTRACT'
        $null = Read-AlphaV2PinnedText 'config/alpha-module-registry.0.2.0.json'
        $schema = Read-AlphaV2PinnedText 'schemas/alpha/0.2.0/manifest.schema.json'
        $schemas = @(Read-AlphaV2PinnedText 'schemas/alpha/0.2.0/alpha_preflight.schema.json'; Read-AlphaV2PinnedText 'schemas/alpha/0.2.0/alpha_database_inventory.schema.json')
        $reason = 'SCHEMA'
        $manifest = Read-AlphaV2JsonLine $copy['manifest.json'] $schema
        $reason = 'CONSISTENCY'
        if ($manifest.run_id -cnotmatch '\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z') { throw 'RUN' }
        $start = ConvertTo-AlphaV2Time $manifest.started_at_utc
        $finish = ConvertTo-AlphaV2Time $manifest.finished_at_utc
        $budget = [TimeSpan]::FromSeconds(20)
        if ($finish -lt $start -or ($finish-$start) -gt $budget) { throw 'TIME' }
        $previous = $start
        for ($i=0; $i -lt 2; $i++) {
            $m = $manifest.modules[$i]
            $bytes = $copy[$script:Names[$i]]
            if (($bytes.Length -eq 0) -ne ($m.accepted_rows -eq 0)) { throw 'ROWS' }
            if ($m.status -ceq 'NOT_RUN') { continue }
            $ms = ConvertTo-AlphaV2Time $m.started_at_utc; $mf = ConvertTo-AlphaV2Time $m.finished_at_utc
            if ($ms -lt $previous -or $mf -lt $ms -or $mf -gt $finish -or ($i -eq 0 -and $ms -ne $start)) { throw 'TIME' }
            if ($m.reason -ceq 'DEADLINE') {
                if (($mf-$start) -ne $budget -or ($i -eq 1 -and $ms -ne $mf)) { throw 'TIME' }
            } elseif (($ms-$start) -ge $budget) { throw 'TIME' }
            $previous = $mf
            if ($m.accepted_rows -eq 0) { continue }
            $reason = 'SCHEMA'
            $row = Read-AlphaV2JsonLine $bytes $schemas[$i]
            $reason = 'CONSISTENCY'
            if (-not [string]::Equals($row.run_id,$manifest.run_id,[StringComparison]::Ordinal) -or
                (ConvertTo-AlphaV2Time $row.collected_at_utc) -ne $mf) { throw 'BINDING' }
        }
        if ($previous -ne $finish) { throw 'TIME' }
        [pscustomobject]@{ Verified=$true; Status=$manifest.status; CollectionSucceeded=($manifest.status -ceq 'COMPLETED'); Reason=$null }
    } catch { [pscustomobject]@{ Verified=$false; Status=$null; CollectionSucceeded=$false; Reason=$reason } }
}
Export-ModuleMember -Function Test-AlphaVersionedMemoryInventory
