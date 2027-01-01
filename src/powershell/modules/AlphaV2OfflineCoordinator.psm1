#Requires -Version 7.6
Set-StrictMode -Version Latest
$script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$script:Utf8 = [Text.UTF8Encoding]::new($false,$true)
$script:Names = @('alpha_preflight.jsonl','alpha_database_inventory.jsonl','manifest.json','checksums.sha256')
$script:Ids = @('alpha.preflight','alpha.database_inventory')
$script:FixturePins = @{
    'config/alpha-field-map.0.2.0.json' = '355794003e5dcd5de29a2b83b53cea0c31f3b3dca6f8dc2902a1e446c1e57d53'
    'src/sql/alpha-0.2.0/preflight.sql' = '08037cb0e6938d0ffa5f10a2847b47bdcbb0dc4d6c1b6f086dfc33cc1ac8fa93'
    'src/sql/alpha-0.2.0/inventory.sql' = 'cfafa45ee415c09bfda873b7716d6d57fcb37c66849642bda4af4e48076d4d79'
}
# Deliberately fictitious tuple; never an operational allowlist.
$script:MockBuild = '17.0.9999.1'
Import-Module (Join-Path $PSScriptRoot 'Configuration.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'AlphaVersionedPackage.psm1') -ErrorAction Stop

function Test-AlphaV2KeySet($Value,[string[]]$Keys) {
    if ($Value -isnot [System.Collections.IDictionary] -or $Value.Count -ne $Keys.Count) { return $false }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($k in $Value.Keys) {
        if ($k -isnot [string] -or [Array]::IndexOf($Keys,$k) -lt 0 -or -not $seen.Add($k)) { return $false }
    }
    return $true
}
function Test-AlphaV2String($Value,[string]$Expected) {
    return ($Value -is [string] -and [string]::Equals($Value,$Expected,[StringComparison]::Ordinal))
}
function Get-AlphaV2FieldMap {
    $text = $null
    foreach ($p in $script:FixturePins.Keys) {
        $raw = $script:Utf8.GetString([IO.File]::ReadAllBytes((Join-Path $script:Root $p))).Replace("`r`n","`n")
        $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($script:Utf8.GetBytes($raw))).ToLowerInvariant()
        if (-not (Test-AlphaV2String $digest $script:FixturePins[$p])) { throw 'CONTRACT' }
        if ($p -ceq 'config/alpha-field-map.0.2.0.json') { $text = $raw }
    }
    Microsoft.PowerShell.Utility\ConvertFrom-Json -InputObject $text -AsHashtable -Depth 8 -ErrorAction Stop
}
function Test-AlphaV2Scope($Config) {
    $scope = $Config.scope; $col = $Config.collection; $conn = $Config.connection
    if ($scope.authorized_databases.Count -ne 1 -or $scope.all_visible_user_databases -or $scope.allow_instance_wide_collection -or
        $col.include_instance_identifiers -or $col.include_server_services -or $col.include_server_configuration -or $col.include_system_information -or
        $conn.trust_server_certificate -or -not (Test-AlphaV2String $conn.authentication 'windows') -or
        $conn.connection_timeout_seconds -notin (1..5) -or $Config.execution.command_timeout_seconds -notin (1..5) -or
        $scope.authorized_databases[0] -in @('master','model','msdb','tempdb','mssqlsystemresource')) { return $false }
    $pattern = '\A(?:tcp:)?(?<host>(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?),(?<port>[1-9][0-9]{0,4})\z'
    if ($conn.server -cnotmatch $pattern -or [int]$Matches.port -gt 65535) { return $false }
    $ip = $null
    if ([Net.IPAddress]::TryParse($Matches.host,[ref]$ip)) { return $false }
    return $true
}
function Get-AlphaV2Stamp([DateTimeOffset]$Anchor,[int]$Offset) {
    $Anchor.AddMilliseconds($Offset).UtcDateTime.ToString('o',[Globalization.CultureInfo]::InvariantCulture)
}
function Test-AlphaV2Cancelled($Clock,[int]$CancelAtMs,[Threading.CancellationToken]$Token) {
    $Token.IsCancellationRequested -or ($CancelAtMs -ge 0 -and $Clock.Ms -ge $CancelAtMs)
}
function Add-AlphaV2Time($Clock,[int]$Ms,[int]$CancelAtMs) {
    $end = [Math]::Min(20000,$Clock.Ms + $Ms)
    if ($CancelAtMs -ge 0) { $end = [Math]::Min($end,[Math]::Max($Clock.Ms,$CancelAtMs)) }
    $Clock.Ms = $end
}
function Invoke-AlphaV2MockStep($Reply,[string]$Stage,[string]$Database,[int]$Limit,$Clock,$Trace,[int]$CancelAtMs,[Threading.CancellationToken]$Token) {
    if (Test-AlphaV2Cancelled $Clock $CancelAtMs $Token) { return 'CANCELLED' }
    if ($Clock.Ms -ge 20000) { return 'DEADLINE' }
    if (-not (Test-AlphaV2KeySet $Reply @('Stage','Outcome','DelayMs','DurationMs','Session','CatalogBefore','CatalogAfter','Columns','Types','Rows','ExtraResult')) -or
        -not (Test-AlphaV2String $Reply.Stage $Stage) -or $Reply.DelayMs -isnot [int] -or $Reply.DurationMs -isnot [int] -or
        $Reply.DelayMs -lt 0 -or $Reply.DelayMs -gt 20000 -or $Reply.DurationMs -lt 0 -or $Reply.DurationMs -gt 20000) { return 'INVALID_RESPONSE' }
    if ($Stage -cne 'Connect' -and (-not (Test-AlphaV2String $Reply.Session 'SYNTHETIC_SESSION') -or
        -not (Test-AlphaV2String $Reply.CatalogBefore $Database))) { return 'BINDING' }
    Add-AlphaV2Time $Clock $Reply.DelayMs $CancelAtMs
    if (Test-AlphaV2Cancelled $Clock $CancelAtMs $Token) { return 'CANCELLED' }
    if ($Clock.Ms -ge 20000) { return 'DEADLINE' }
    $cap = [Math]::Min($Limit,20000-$Clock.Ms); $before = $Clock.Ms
    Add-AlphaV2Time $Clock ([Math]::Min($cap,$Reply.DurationMs)) $CancelAtMs
    $Trace.Add([pscustomobject]@{Stage=$Stage; LimitMs=$cap; ElapsedMs=($Clock.Ms-$before)})
    if (Test-AlphaV2Cancelled $Clock $CancelAtMs $Token) { return 'CANCELLED' }
    if ($Reply.DurationMs -gt $cap) { return 'TIMEOUT' }
    # Only a complete, timely read reply can supply returned binding evidence.
    if ($Stage -cne 'Connect' -and -not (Test-AlphaV2Session $Reply $Database)) { return 'BINDING' }
    if ($Reply.Outcome -isnot [string] -or [Array]::IndexOf(@('OK','DENIED','UNAVAILABLE','TIMEOUT','ERROR','TLS_DENIED','AUTH_DENIED'),$Reply.Outcome) -lt 0) { return 'INVALID_RESPONSE' }
    return $Reply.Outcome
}
function Test-AlphaV2Session($Reply,[string]$Database) {
    (Test-AlphaV2String $Reply.Session 'SYNTHETIC_SESSION') -and (Test-AlphaV2String $Reply.CatalogBefore $Database) -and (Test-AlphaV2String $Reply.CatalogAfter $Database)
}
function Get-AlphaV2Projection($Reply,$Map,[string]$Database,[int]$PriorId,[switch]$Inventory) {
    $bad = [pscustomobject]@{Reason='INVALID_PAYLOAD'; Id=0; Data=$null}
    if ($Reply.Columns -isnot [array] -or $Reply.Types -isnot [array] -or $Reply.Columns.Count -ne $Map.Count -or $Reply.Types.Count -ne $Map.Count -or
        $Reply.ExtraResult -isnot [bool] -or $Reply.Rows -isnot [array]) { return $bad }
    for ($i=0; $i -lt $Map.Count; $i++) {
        if (-not (Test-AlphaV2String $Reply.Columns[$i] $Map[$i][0]) -or -not (Test-AlphaV2String $Reply.Types[$i] $Map[$i][1])) { return $bad }
    }
    if ($Reply.ExtraResult -or $Reply.Rows.Count -gt 1) { $bad.Reason='INVALID_CARDINALITY'; return $bad }
    if ($Reply.Rows.Count -eq 0) { $bad.Reason='UNAVAILABLE'; return $bad }
    $row = $Reply.Rows[0]
    if ($row -isnot [array] -or $row.Count -ne $Map.Count) { return $bad }
    # The first five fields are validated independently before any diagnostic can claim continuity.
    if ($row[0] -isnot [int] -or $row[1] -isnot [string] -or ($null -ne $row[2] -and $row[2] -isnot [int]) -or
        $row[3] -isnot [bool] -or $row[4] -isnot [byte]) { $bad.Reason='BINDING'; return $bad }
    if ($row[0] -le 4 -or $row[0] -eq 32767 -or -not (Test-AlphaV2String $row[1] $Database) -or $null -ne $row[2] -or $row[3] -or $row[4] -ne 0 -or
        ($Inventory -and $row[0] -ne $PriorId)) { $bad.Reason='BINDING'; return $bad }
    $bad.Id = $row[0]
    if ($Inventory) {
        if ($row[5] -isnot [byte] -or $row[6] -isnot [bool]) { return $bad }
        if ($row[5] -notin @(100,110,120,130,140,150,160,170)) { $bad.Reason='UNSUPPORTED'; return $bad }
        $data = [ordered]@{compatibility_level=[int]$row[5];is_read_only=$row[6]}
    } else {
        if ($row[5] -isnot [string] -or $row[6] -isnot [int] -or $row[7] -isnot [long] -or $row[8] -isnot [string]) { return $bad }
        if (-not (Test-AlphaV2String $row[5] '17') -or $row[6] -ne 3 -or $row[7] -ne -2117995310L -or -not (Test-AlphaV2String $row[8] $script:MockBuild)) { $bad.Reason='UNSUPPORTED'; return $bad }
        $data=[ordered]@{engine_major=17;engine_edition=3}
    }
    [pscustomobject]@{Reason='OK';Id=$row[0];Data=$data}
}
function ConvertTo-AlphaV2Phase([string]$Id,[string]$Reason,$Start,$End) {
    [ordered]@{module_id=$Id;status=$(if ($Reason -ceq 'OK') {'SUCCESS'} elseif ($Reason -ceq 'NOT_SCHEDULED') {'NOT_RUN'} else {'FAILED'});
        reason=$(if ($Reason -ceq 'OK') {$null} else {$Reason});accepted_rows=[int]($Reason -ceq 'OK');started_at_utc=$Start;finished_at_utc=$End}
}
function ConvertTo-AlphaV2Buffer($Object) {
    ,$script:Utf8.GetBytes((Microsoft.PowerShell.Utility\ConvertTo-Json -InputObject $Object -Depth 10 -Compress -ErrorAction Stop) + "`n")
}
function Invoke-AlphaV2OfflineSimulation {
    <# .SYNOPSIS
    Provider-free mock-only coordinator. No live entry point, filesystem writer, callback or provider load.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ConfigurationPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Fixture,
        [guid]$RunId=[guid]::NewGuid(),[DateTimeOffset]$StartedAt=[DateTimeOffset]::UtcNow,
        [ValidateRange(-1,20000)][int]$CancelAtMs=-1,
        [Threading.CancellationToken]$CancellationToken=[Threading.CancellationToken]::None)
    $result=[pscustomobject]@{Status='FAILED';Reason='CONFIGURATION_REJECTED';Finalized=$false;MockPublicationConfirmed=$false;SyntheticCollectionSucceeded=$false;
        Artifacts=$null;Trace=@();ElapsedMs=0;MockReceipt=$null}
    $clock=@{Ms=0};$trace=[Collections.Generic.List[object]]::new()
    try {
        $config=(Import-CollectorConfiguration -Path $ConfigurationPath -ErrorAction Stop).Configuration
        $result.Reason='SCOPE_REJECTED'
        if (-not (Test-AlphaV2Scope $config)) { return $result }
        $result.Reason='CONTRACT'
        $map=Get-AlphaV2FieldMap
        $result.Reason='INVALID_RESPONSE'
        if (-not (Test-AlphaV2KeySet $Fixture @('Lease','Connect','Preflight','Inventory','CleanupConfirmed','Publication')) -or $Fixture.CleanupConfirmed -isnot [bool]) { return $result }
        $result.Reason='STORAGE_DENIED'
        if (-not (Test-AlphaV2String $Fixture.Lease 'MOCK_LEASE_APPROVED')) { return $result }
        $db=$config.scope.authorized_databases[0]
        $common=@{Clock=$clock;Trace=$trace;CancelAtMs=$CancelAtMs;Token=$CancellationToken;Database=$db}
        $r=Invoke-AlphaV2MockStep @common -Reply $Fixture.Connect -Stage 'Connect' -Limit ($config.connection.connection_timeout_seconds*1000)
        if ($r -cne 'OK') { $result.Reason=$r; return $result }
        $result.Reason='BINDING'
        if (-not (Test-AlphaV2Session $Fixture.Connect $db)) { return $result }
        $result.Reason='INVALID_RESPONSE'
        if ($Fixture.Connect.Columns -isnot [array] -or $Fixture.Connect.Types -isnot [array] -or $Fixture.Connect.Rows -isnot [array] -or
            $Fixture.Connect.Columns.Count -ne 0 -or $Fixture.Connect.Types.Count -ne 0 -or $Fixture.Connect.Rows.Count -ne 0 -or
            $Fixture.Connect.ExtraResult -isnot [bool] -or $Fixture.Connect.ExtraResult) { return $result }
        $start=Get-AlphaV2Stamp $StartedAt 0
        $r=Invoke-AlphaV2MockStep @common -Reply $Fixture.Preflight -Stage 'Preflight' -Limit ($config.execution.command_timeout_seconds*1000)
        $pre=$null;$inv=$null;$bindingId=0
        if ($r -ceq 'OK') {
            $p=Get-AlphaV2Projection $Fixture.Preflight $map.preflight $db 0
            $r=$p.Reason;$pre=$p.Data;$bindingId=$p.Id
        }
        if ($r -in @('CANCELLED','BINDING','TLS_DENIED','AUTH_DENIED','INVALID_RESPONSE') -or
            ($r -in @('INVALID_PAYLOAD','INVALID_CARDINALITY','UNAVAILABLE','DENIED','ERROR') -and $bindingId -eq 0)) { $result.Reason=$r;return $result }
        $mid=Get-AlphaV2Stamp $StartedAt $clock.Ms
        $m1=ConvertTo-AlphaV2Phase $script:Ids[0] $r $start $mid
        $r2='NOT_SCHEDULED'
        if ($r -ceq 'OK') {
            $r2=Invoke-AlphaV2MockStep @common -Reply $Fixture.Inventory -Stage 'Inventory' -Limit ($config.execution.command_timeout_seconds*1000)
            if ($r2 -ceq 'OK') {
                $p=Get-AlphaV2Projection $Fixture.Inventory $map.inventory $db $bindingId -Inventory
                $r2=$p.Reason;$inv=$p.Data
                if ($p.Id -eq 0 -and $r2 -in @('INVALID_PAYLOAD','INVALID_CARDINALITY')) { $result.Reason='BINDING';return $result }
            }
            if ($r2 -in @('CANCELLED','BINDING','TLS_DENIED','AUTH_DENIED','INVALID_RESPONSE')) { $result.Reason=$r2;return $result }
        }
        $finish=Get-AlphaV2Stamp $StartedAt $clock.Ms
        $m2=if ($r2 -ceq 'NOT_SCHEDULED') { ConvertTo-AlphaV2Phase $script:Ids[1] $r2 $null $null } elseif ($r2 -ceq 'DEADLINE') { ConvertTo-AlphaV2Phase $script:Ids[1] $r2 $finish $finish } else { ConvertTo-AlphaV2Phase $script:Ids[1] $r2 $mid $finish }
        if (-not $Fixture.CleanupConfirmed) { $result.Reason='UNCONFIRMED_SHUTDOWN';return $result }
        if (Test-AlphaV2Cancelled $clock $CancelAtMs $CancellationToken) { $result.Reason='CANCELLED';return $result }
        $status=if ($r -cne 'OK') {'FAILED'} elseif ($r2 -cne 'OK') {'PARTIAL'} else {'COMPLETED'}
        $id=$RunId.ToString('D')
        $artifacts=[ordered]@{'alpha_preflight.jsonl'=[byte[]]::new(0);'alpha_database_inventory.jsonl'=[byte[]]::new(0);'manifest.json'=[byte[]]::new(0)}
        if ($null -ne $pre) { $artifacts[$script:Names[0]]=ConvertTo-AlphaV2Buffer ([ordered]@{run_id=$id;dataset_id='alpha_preflight';schema_version='0.2.0';collected_at_utc=$mid;data=$pre}) }
        if ($null -ne $inv) { $artifacts[$script:Names[1]]=ConvertTo-AlphaV2Buffer ([ordered]@{run_id=$id;dataset_id='alpha_database_inventory';schema_version='0.2.0';collected_at_utc=$finish;data=$inv}) }
        $artifacts['manifest.json']=ConvertTo-AlphaV2Buffer ([ordered]@{package_contract='oss-collector-alpha/0.2.0';profile='database-inventory-alpha';registry_version='0.2.0';run_id=$id;
            started_at_utc=$start;finished_at_utc=$finish;authorized_target_count=1;status=$status;modules=@($m1,$m2);files=$script:Names})
        $lines=foreach($name in $script:Names[0..2]) { "$([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($artifacts[$name])).ToLowerInvariant())  $name" }
        $artifacts['checksums.sha256']=$script:Utf8.GetBytes(($lines -join "`n")+"`n")
        $result.Reason='PACKAGE_REJECTED'
        $verified=Test-AlphaVersionedMemoryInventory $artifacts
        if (-not $verified.Verified -or -not (Test-AlphaV2String $verified.Status $status)) { return $result }
        $result.Reason='MOCK_PUBLICATION_REFUSED'
        if (Test-AlphaV2Cancelled $clock $CancelAtMs $CancellationToken) { $result.Reason='CANCELLED';return $result }
        if (-not (Test-AlphaV2String $Fixture.Publication 'MOCK_CONFIRMED')) {
            if (Test-AlphaV2String $Fixture.Publication 'UNCONFIRMED') { $result.Reason='UNCONFIRMED_PUBLICATION' }
            return $result
        }
        # Internal mock receipt bound to this verified byte inventory. It is not a storage receipt.
        $result.MockReceipt=[pscustomobject]@{Kind='SYNTHETIC_ONLY';RunId=$id;IndexSha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($artifacts['checksums.sha256'])).ToLowerInvariant()}
        $result.Status=$status;$result.Reason=if ($status -ceq 'FAILED') {$r} elseif ($status -ceq 'PARTIAL') {$r2} else {$null};$result.MockPublicationConfirmed=$true
        $result.SyntheticCollectionSucceeded=($status -ceq 'COMPLETED');$result.Artifacts=$artifacts
        return $result
    } catch { $result.Reason='INTERNAL_REFUSAL';return $result }
    finally { $result.Trace=$trace.ToArray();$result.ElapsedMs=$clock.Ms }
}
Export-ModuleMember -Function Invoke-AlphaV2OfflineSimulation
