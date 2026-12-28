#Requires -Version 7.6
Set-StrictMode -Version Latest
$script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$script:Datasets = @('alpha_preflight', 'alpha_database_inventory')
$script:ModuleIds = @('alpha.preflight', 'alpha.database_inventory')
$script:Profile = 'database-inventory-alpha'
$script:Version = '0.1.0'
$script:PackageContract = 'oss-collector-alpha/0.1.0'
$script:ArtifactNames = @('alpha_preflight.jsonl', 'alpha_database_inventory.jsonl', 'manifest.json', 'checksums.sha256')
$script:Utf8 = [Text.UTF8Encoding]::new($false, $true)
Import-Module (Join-Path $PSScriptRoot 'Configuration.psm1') -ErrorAction Stop

function Test-AlphaKeySet($Value, [string[]]$Keys) {
    if ($Value -isnot [System.Collections.IDictionary] -or $Value.Count -ne $Keys.Count) { return $false }
    foreach ($key in $Value.Keys) {
        if ($key -cnotin $Keys) { return $false }
    }
    return $true
}

function Get-AlphaRegistry {
    $path = Join-Path $script:Root 'config/alpha-module-registry.json'
    $registry = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    if (-not (Test-AlphaKeySet $registry @('profile','registry_version','package_contract','modules')) -or
        $registry.profile -cne $script:Profile -or $registry.registry_version -cne $script:Version -or
        $registry.package_contract -cne $script:PackageContract -or $registry.modules -isnot [array] -or
        $registry.modules.Count -ne 2) { throw 'Invalid Alpha registry.' }
    for ($i = 0; $i -lt 2; $i++) {
        $module = $registry.modules[$i]
        $dependency = if ($i -eq 1) { $script:ModuleIds[0] } else { '' }
        if (-not (Test-AlphaKeySet $module @('module_id','order','dependencies','result')) -or
            $module.module_id -cne $script:ModuleIds[$i] -or $module.order -isnot [long] -or $module.order -ne $i -or
            $module.dependencies -isnot [array] -or $module.dependencies.Count -ne $i -or
            ($module.dependencies -join ',') -cne $dependency -or
            -not (Test-AlphaKeySet $module.result @('ordinal','dataset_id')) -or
            $module.result.ordinal -isnot [long] -or $module.result.ordinal -ne 0 -or
            $module.result.dataset_id -cne $script:Datasets[$i]) { throw 'Invalid Alpha registry entry.' }
    }
    return $registry
}

function Test-AlphaSyntheticScope([System.Collections.IDictionary]$Configuration) {
    $scope = $Configuration.scope
    $collection = $Configuration.collection
    return ($scope.authorized_databases.Count -eq 1 -and
        $scope.authorized_databases[0] -notin @('master','model','msdb','tempdb') -and -not $scope.all_visible_user_databases -and
        -not $scope.allow_instance_wide_collection -and -not $collection.include_instance_identifiers -and
        -not $collection.include_server_services -and -not $collection.include_server_configuration -and
        -not $collection.include_system_information -and -not $Configuration.connection.trust_server_certificate -and
        $Configuration.connection.connection_timeout_seconds -le 5 -and $Configuration.execution.command_timeout_seconds -le 5)
}

function Test-AlphaInteger($Value) {
    return ($Value -is [int] -or $Value -is [long])
}

function Invoke-AlphaMockOperation(
    [string]$Stage, [int]$LimitMs, [System.Collections.IDictionary]$Fixture,
    [hashtable]$Clock, [Threading.CancellationToken]$CancellationToken
) {
    if ($CancellationToken.IsCancellationRequested) { return 'CANCELLED' }
    $step = $Fixture[$Stage]
    if ($step -isnot [System.Collections.IDictionary] -or
        -not (Test-AlphaInteger $step['before_ms']) -or $step['before_ms'] -lt 0 -or $step['before_ms'] -gt 20000 -or
        -not (Test-AlphaInteger $step['elapsed_ms']) -or $step['elapsed_ms'] -lt 0 -or $step['elapsed_ms'] -gt 20000) {
        return 'INVALID_RESPONSE'
    }
    $Clock.ElapsedMs += $step.before_ms
    if ($Clock.ElapsedMs -ge 20000) { return 'DEADLINE' }
    $effectiveLimit = [Math]::Min($LimitMs, 20000 - $Clock.ElapsedMs)
    $elapsed = [Math]::Min($step.elapsed_ms, $effectiveLimit)
    $Clock.Trace.Add([pscustomobject]@{ Stage = $Stage; LimitMs = $effectiveLimit; ElapsedMs = $elapsed })
    $Clock.ElapsedMs += $elapsed
    if ($CancellationToken.IsCancellationRequested) { return 'CANCELLED' }
    if ($step.elapsed_ms -gt $effectiveLimit) { return 'TIMEOUT' }
    if ($step['status'] -cnotin @('OK','DENIED','UNAVAILABLE','TIMEOUT','CANCELLED','ERROR')) {
        return 'INVALID_RESPONSE'
    }
    return $step.status
}

function Test-AlphaTarget($Step, [string]$Database) {
    return ($Step['is_user_database'] -is [bool] -and $Step.is_user_database -and
        $Step['database_name'] -is [string] -and [string]::Equals($Step.database_name, $Database, [StringComparison]::Ordinal))
}

function Test-AlphaPayload([int]$Order, $Data) {
    if ($Order -eq 0) {
        if (-not (Test-AlphaKeySet $Data @('engine_major','engine_edition')) -or
            -not (Test-AlphaInteger $Data.engine_major) -or -not (Test-AlphaInteger $Data.engine_edition)) {
            return 'INVALID_PAYLOAD'
        }
        if ($Data.engine_major -ne 16 -or $Data.engine_edition -ne 3) { return 'UNSUPPORTED' }
    } elseif (-not (Test-AlphaKeySet $Data @('compatibility_level','is_read_only')) -or
        -not (Test-AlphaInteger $Data.compatibility_level) -or
        $Data.compatibility_level -notin @(100,110,120,130,140,150,160) -or $Data.is_read_only -isnot [bool]) {
        return 'INVALID_PAYLOAD'
    }
    return 'OK'
}

function ConvertTo-AlphaArtifact($Value, [string]$SchemaName) {
    $json = ConvertTo-Json -InputObject $Value -Depth 10 -Compress
    $schema = Get-Content -LiteralPath (Join-Path $script:Root "schemas/alpha/$SchemaName.schema.json") -Raw
    if (-not (Test-Json -Json $json -Schema $schema -ErrorAction Stop)) { throw 'Invalid Alpha artifact.' }
    return $json + "`n"
}

function Assert-AlphaArtifactLimit([System.Collections.IDictionary]$Artifacts) {
    $total = 0
    foreach ($filename in $Artifacts.Keys) {
        $size = $script:Utf8.GetByteCount($Artifacts[$filename])
        if ($filename -cin $script:ArtifactNames[0..1] -and $size -gt 4096) { throw 'Alpha dataset size exceeded.' }
        $total += $size
    }
    if ($total -gt 65536) { throw 'Alpha package size exceeded.' }
}

function Get-AlphaArtifactDigest([string]$Text) {
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($script:Utf8.GetBytes($Text))).ToLowerInvariant()
}

function Get-AlphaChecksumIndex([System.Collections.IDictionary]$Artifacts) {
    $entries = foreach ($filename in $script:ArtifactNames[0..2]) {
        "$(Get-AlphaArtifactDigest $Artifacts[$filename])  $filename"
    }
    return ($entries -join [char]10) + [char]10
}

function Assert-AlphaMemoryPackage([System.Collections.IDictionary]$Artifacts) {
    if (-not (Test-AlphaKeySet $Artifacts $script:ArtifactNames) -or
        $Artifacts['checksums.sha256'] -cne (Get-AlphaChecksumIndex $Artifacts)) {
        throw 'Invalid finalized Alpha inventory.'
    }
    Assert-AlphaArtifactLimit $Artifacts
}

function ConvertTo-AlphaMemoryPackage([System.Collections.IDictionary]$Artifacts) {
    Assert-AlphaArtifactLimit $Artifacts
    $snapshot = [ordered]@{}
    foreach ($filename in $script:ArtifactNames[0..2]) { $snapshot[$filename] = $Artifacts[$filename] }
    $snapshot['checksums.sha256'] = Get-AlphaChecksumIndex $snapshot
    Assert-AlphaMemoryPackage $snapshot
    return $snapshot
}

function Invoke-OfflineAlphaSimulation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ConfigurationPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Fixture,
        [guid]$RunId = [guid]::NewGuid(),
        [DateTimeOffset]$StartedAt = [DateTimeOffset]::UtcNow,
        [Threading.CancellationToken]$CancellationToken = [Threading.CancellationToken]::None
    )
    $ErrorActionPreference = 'Stop'
    $clock = @{ ElapsedMs = 0; Trace = [Collections.Generic.List[object]]::new() }
    $result = [pscustomobject]@{ Status = 'FAILED'; Reason = 'CONFIGURATION_REJECTED'; Finalized = $false
        Artifacts = $null; ElapsedMs = 0; Trace = @() }
    try { $configuration = (Import-CollectorConfiguration -Path $ConfigurationPath).Configuration }
    catch { return $result }
    $result.Reason = 'SCOPE_OR_LIMIT_REJECTED'
    if (-not (Test-AlphaSyntheticScope $configuration)) { return $result }
    $result.Reason = 'REGISTRY_REJECTED'
    try { $registry = Get-AlphaRegistry }
    catch { return $result }

    $database = $configuration.scope.authorized_databases[0]
    $artifacts = [ordered]@{ 'alpha_preflight.jsonl' = ''; 'alpha_database_inventory.jsonl' = ''; 'manifest.json' = '' }
    $connectionLimit = $configuration.connection.connection_timeout_seconds * 1000
    $commandLimit = $configuration.execution.command_timeout_seconds * 1000
    $reason = Invoke-AlphaMockOperation 'connection' $connectionLimit $Fixture $clock $CancellationToken
    if ($reason -ceq 'OK' -and -not (Test-AlphaTarget $Fixture['connection'] $database)) { $reason = 'IDENTITY' }

    $modules = @(foreach ($module in $registry.modules) {
        if ($module.order -eq 1 -and $reason -cne 'OK') {
            [ordered]@{ module_id = $module.module_id; status = 'NOT_RUN'; reason = 'NOT_SCHEDULED'; accepted_rows = 0 }
            continue
        }
        if ($reason -ceq 'OK') {
            $reason = Invoke-AlphaMockOperation $module.module_id $commandLimit $Fixture $clock $CancellationToken
        }
        $step = $Fixture[$module.module_id]
        if ($reason -ceq 'OK' -and $module.order -eq 1 -and -not (Test-AlphaTarget $step $database)) {
            $reason = 'IDENTITY'
        }
        if ($reason -ceq 'OK') {
            if ($step['rows'] -isnot [array] -or $step.rows.Count -ne 1) { $reason = 'INVALID_CARDINALITY' }
            else { $reason = Test-AlphaPayload $module.order $step.rows[0] }
        }
        if ($reason -cne 'OK') {
            [ordered]@{ module_id = $module.module_id; status = 'FAILED'; reason = $reason; accepted_rows = 0 }
            continue
        }
        $dataset = $module.result.dataset_id
        $timestamp = $StartedAt.AddMilliseconds($clock.ElapsedMs).UtcDateTime.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
        $data = if ($module.order -eq 0) {
            [ordered]@{ engine_major = $step.rows[0].engine_major; engine_edition = $step.rows[0].engine_edition }
        } else {
            [ordered]@{ compatibility_level = $step.rows[0].compatibility_level; is_read_only = $step.rows[0].is_read_only }
        }
        $envelope = [ordered]@{ run_id = $RunId.ToString('D'); dataset_id = $dataset;
            schema_version = $script:Version; collected_at_utc = $timestamp; data = $data }
        try { $artifacts["$dataset.jsonl"] = ConvertTo-AlphaArtifact $envelope $dataset }
        catch {
            $reason = 'INVALID_PAYLOAD'
            [ordered]@{ module_id = $module.module_id; status = 'FAILED'; reason = $reason; accepted_rows = 0 }
            continue
        }
        [ordered]@{ module_id = $module.module_id; status = 'SUCCESS'; reason = $null; accepted_rows = 1 }
    })
    $result.ElapsedMs = $clock.ElapsedMs
    $result.Trace = $clock.Trace.ToArray()
    $result.Reason = 'FINALIZATION_FAILED'
    $exportStatus = $Fixture['export']
    if ($exportStatus -isnot [string] -or -not [string]::Equals($exportStatus, 'OK', [StringComparison]::Ordinal)) {
        return $result
    }
    $status = if ($modules[0].status -eq 'FAILED') { 'FAILED' }
        elseif ($modules[1].status -eq 'FAILED') { 'PARTIAL' } else { 'COMPLETED' }
    $manifest = [ordered]@{ package_contract = $registry.package_contract; profile = $registry.profile;
        registry_version = $registry.registry_version; run_id = $RunId.ToString('D');
        started_at_utc = $StartedAt.UtcDateTime.ToString('o', [Globalization.CultureInfo]::InvariantCulture);
        finished_at_utc = $StartedAt.AddMilliseconds($clock.ElapsedMs).UtcDateTime.ToString('o', [Globalization.CultureInfo]::InvariantCulture);
        authorized_target_count = 1; status = $status; modules = $modules; files = $script:ArtifactNames }
    try {
        $artifacts['manifest.json'] = ConvertTo-AlphaArtifact $manifest 'manifest'
        $result.Artifacts = ConvertTo-AlphaMemoryPackage $artifacts
        $result.Status = $status
        $result.Reason = if ($status -eq 'COMPLETED') { $null }
            elseif ($status -eq 'PARTIAL') { $modules[1].reason } else { $modules[0].reason }
        $result.Finalized = $true
    } catch { $result.Artifacts = $null }
    return $result
}

Export-ModuleMember -Function Invoke-OfflineAlphaSimulation
