#Requires -Version 7.6
Set-StrictMode -Version Latest
$script:Repository = Join-Path $PSScriptRoot '../../..'
$script:Datasets = @('alpha_preflight', 'alpha_database_inventory')
$script:Names = @('alpha_preflight.jsonl', 'alpha_database_inventory.jsonl', 'manifest.json', 'checksums.sha256')
$script:Utf8 = [Text.UTF8Encoding]::new($false, $true)
$script:ContractDigests = @{
    'config/alpha-module-registry.json' = 'FEA897F7C8903A157DCE60C115AB75E9F38D0E92CB3213893F382D7F20346EBE'
    'schemas/alpha/alpha_preflight.schema.json' = 'D1AF11C89442A7F53D38F58B589956A4209C3C68C0AF513A6F326A71865A0965'
    'schemas/alpha/alpha_database_inventory.schema.json' = '67F2483421BDF70C17FE808A52C43B5CD280D8A9F1B3B65E5AAFA4D00FAF69F5'
    'schemas/alpha/manifest.schema.json' = 'DD0541010ED07A9F0D2BD40B6D84CB3E2CCDFF3AA9E3AE98CFB05F617F76BF5F'
}

function Read-AlphaContract([string]$RelativePath) {
    $text = $script:Utf8.GetString([IO.File]::ReadAllBytes((Join-Path $script:Repository $RelativePath)))
    $text = $text.Replace("`r`n", "`n")
    $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($script:Utf8.GetBytes($text)))
    if ($digest -cne $script:ContractDigests[$RelativePath]) { throw 'ALPHA_CONTRACT' }
    return $text
}

function Assert-AlphaJsonKey([System.Text.Json.JsonElement]$Element) {
    if ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Object) {
        $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $Element.EnumerateObject()) {
            if (-not $names.Add($property.Name)) { throw 'ALPHA_JSON' }
            Assert-AlphaJsonKey $property.Value
        }
    } elseif ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Array) {
        foreach ($item in $Element.EnumerateArray()) { Assert-AlphaJsonKey $item }
    }
}

function Read-AlphaJsonLine([byte[]]$Bytes, [string]$Schema) {
    $text = $script:Utf8.GetString($Bytes)
    if ($text -cnotmatch '\A[^\r\n]+\n\z' -or $text[0] -eq [char]0xFEFF) { throw 'ALPHA_JSON' }
    $options = [System.Text.Json.JsonDocumentOptions]::new()
    $options.MaxDepth = 10
    $document = [System.Text.Json.JsonDocument]::Parse($text, $options)
    try { Assert-AlphaJsonKey $document.RootElement }
    finally { $document.Dispose() }
    if (-not (Test-Json -Json $text -Schema $Schema -ErrorAction Stop)) { throw 'ALPHA_JSON' }
    return ConvertFrom-Json -InputObject $text -AsHashtable -DateKind String -Depth 10 -ErrorAction Stop
}

function Read-AlphaUtc([string]$Value) {
    [string[]]$format = @("yyyy-MM-dd'T'HH:mm:ss'Z'", "yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'")
    return [DateTimeOffset]::ParseExact($Value, $format, [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::AssumeUniversal)
}

function Test-AlphaMemoryInventory {
    <#
    .SYNOPSIS
    Verifies a synthetic Alpha inventory supplied as four in-memory byte arrays.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][System.Collections.IDictionary]$Inventory)

    # Result reasons are a closed vocabulary. Never surface parser or input text.
    $failure = 'INVENTORY'
    try {
        $snapshot = [Collections.Generic.Dictionary[string,byte[]]]::new([StringComparer]::Ordinal)
        $total = 0L
        if ($Inventory.Count -ne $script:Names.Count) { throw 'ALPHA_INVENTORY' }
        foreach ($key in $Inventory.Keys) {
            if ($key -isnot [string] -or [Array]::IndexOf($script:Names, $key) -lt 0) { throw 'ALPHA_INVENTORY' }
            $bytes = $Inventory[$key]
            if ($bytes -isnot [byte[]]) { throw 'ALPHA_INVENTORY' }
            $failure = 'SIZE'
            $total += $bytes.LongLength
            if ($total -gt 65536 -or ($key -cin $script:Names[0..1] -and $bytes.Length -gt 4096)) {
                throw 'ALPHA_SIZE'
            }
            $snapshot.Add($key, [byte[]]$bytes.Clone())
            $failure = 'INVENTORY'
        }

        $failure = 'DIGEST'
        $lines = foreach ($name in $script:Names[0..2]) {
            $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($snapshot[$name]))
            "$($digest.ToLowerInvariant())  $name"
        }
        $expectedIndex = ($lines -join "`n") + "`n"
        if (-not [string]::Equals($script:Utf8.GetString($snapshot['checksums.sha256']), $expectedIndex,
            [StringComparison]::Ordinal)) {
            throw 'ALPHA_DIGEST'
        }
        $failure = 'CONTRACT'
        $null = Read-AlphaContract 'config/alpha-module-registry.json'
        $manifestSchema = Read-AlphaContract 'schemas/alpha/manifest.schema.json'
        $schemas = foreach ($dataset in $script:Datasets) { Read-AlphaContract "schemas/alpha/$dataset.schema.json" }

        $failure = 'SCHEMA'
        $manifest = Read-AlphaJsonLine $snapshot['manifest.json'] $manifestSchema
        if ($manifest.authorized_target_count -isnot [long]) { throw 'ALPHA_SCHEMA' }

        $failure = 'CONSISTENCY'
        $started = Read-AlphaUtc $manifest.started_at_utc
        $finished = Read-AlphaUtc $manifest.finished_at_utc
        if ($finished -lt $started -or ($finished - $started).TotalMilliseconds -gt 20000) {
            throw 'ALPHA_TIME'
        }
        $last = $started
        for ($i = 0; $i -lt $script:Datasets.Count; $i++) {
            $bytes = $snapshot[$script:Names[$i]]
            $accepted = $manifest.modules[$i].accepted_rows
            if ($accepted -isnot [long] -or (($bytes.Length -eq 0) -ne ($accepted -eq 0))) {
                throw 'ALPHA_CARDINALITY'
            }
            if ($accepted -eq 0) { continue }

            $failure = 'SCHEMA'
            $row = Read-AlphaJsonLine $bytes $schemas[$i]
            if (($i -eq 0 -and ($row.data.engine_major -isnot [long] -or $row.data.engine_edition -isnot [long])) -or
                ($i -eq 1 -and $row.data.compatibility_level -isnot [long])) { throw 'ALPHA_SCHEMA' }
            $failure = 'CONSISTENCY'
            $when = Read-AlphaUtc $row.collected_at_utc
            if ($row.run_id -cne $manifest.run_id -or $when -lt $last -or $when -gt $finished) {
                throw 'ALPHA_BINDING'
            }
            $last = $when
        }
        return [pscustomobject]@{
            Verified = $true
            Status = $manifest.status
            CollectionSucceeded = $manifest.status -ceq 'COMPLETED'
            Reason = $null
        }
    } catch {
        return [pscustomobject]@{ Verified = $false; Status = $null; CollectionSucceeded = $false; Reason = $failure }
    }
}

Export-ModuleMember -Function Test-AlphaMemoryInventory
