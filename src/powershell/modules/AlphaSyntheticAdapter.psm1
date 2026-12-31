#Requires -Version 7.6
Set-StrictMode -Version Latest

enum AlphaSyntheticStage {
    Connect
    Preflight
    Inventory
}

enum AlphaSyntheticOutcome {
    Invalid
    OK
    DENIED
    UNAVAILABLE
    TIMEOUT
    CANCELLED
    ERROR
}

class AlphaSyntheticPreflightRow {
    [int]$EngineMajor
    [int]$EngineEdition

    AlphaSyntheticPreflightRow([int]$EngineMajor, [int]$EngineEdition) {
        $this.EngineMajor = $EngineMajor
        $this.EngineEdition = $EngineEdition
    }
}

class AlphaSyntheticInventoryRow {
    [int]$CompatibilityLevel
    [bool]$IsReadOnly

    AlphaSyntheticInventoryRow([int]$CompatibilityLevel, [bool]$IsReadOnly) {
        $this.CompatibilityLevel = $CompatibilityLevel
        $this.IsReadOnly = $IsReadOnly
    }
}

class AlphaSyntheticReply {
    [AlphaSyntheticStage]$Stage
    [AlphaSyntheticOutcome]$Outcome
    [int]$DelayMs
    [int]$DurationMs
    [string]$Database
    [bool]$IsUserDatabase
    [object[]]$Rows = @()
}

class AlphaSyntheticAdapter {
    [AlphaSyntheticReply]$Connection
    [AlphaSyntheticReply]$Preflight
    [AlphaSyntheticReply]$Inventory
}

class AlphaSyntheticClock {
    [int]$ElapsedMs = 0
    [int]$CancelAtMs = -1

    [int] Advance([int]$DurationMs) {
        $elapsed = [Math]::Min($DurationMs, 20000 - $this.ElapsedMs)
        if ($this.CancelAtMs -ge 0) {
            $elapsed = [Math]::Min($elapsed, [Math]::Max(0, $this.CancelAtMs - $this.ElapsedMs))
        }
        $this.ElapsedMs += $elapsed
        return $elapsed
    }

    [bool] IsCancelled([Threading.CancellationToken]$Token) {
        return $Token.IsCancellationRequested -or ($this.CancelAtMs -ge 0 -and $this.ElapsedMs -ge $this.CancelAtMs)
    }
}

function Invoke-AlphaSyntheticStep {
    param(
        [AlphaSyntheticReply]$Reply,
        [AlphaSyntheticStage]$Stage,
        [int]$LimitMs,
        [string]$Database,
        [AlphaSyntheticClock]$Clock,
        [Collections.Generic.List[object]]$Trace,
        [Threading.CancellationToken]$Token
    )

    if ($Clock.IsCancelled($Token)) { return 'CANCELLED' }
    if ($Clock.ElapsedMs -ge 20000) { return 'DEADLINE' }
    if ($null -eq $Reply -or $Reply.Stage -ne $Stage -or
        $Reply.DelayMs -lt 0 -or $Reply.DelayMs -gt 20000 -or
        $Reply.DurationMs -lt 0 -or $Reply.DurationMs -gt 20000) {
        return 'INVALID_RESPONSE'
    }
    [void]$Clock.Advance($Reply.DelayMs)
    if ($Clock.IsCancelled($Token)) { return 'CANCELLED' }
    if ($Clock.ElapsedMs -ge 20000) { return 'DEADLINE' }

    $effectiveLimit = [Math]::Min($LimitMs, 20000 - $Clock.ElapsedMs)
    $elapsed = $Clock.Advance([Math]::Min($effectiveLimit, $Reply.DurationMs))
    $Trace.Add([pscustomobject]@{ Stage = $Stage.ToString(); LimitMs = $effectiveLimit; ElapsedMs = $elapsed })
    if ($Clock.IsCancelled($Token)) { return 'CANCELLED' }
    if ($Reply.DurationMs -gt $effectiveLimit) { return 'TIMEOUT' }
    if ($Reply.Outcome -notin @('OK', 'DENIED', 'UNAVAILABLE', 'TIMEOUT', 'CANCELLED', 'ERROR')) {
        return 'INVALID_RESPONSE'
    }
    if ($Reply.Outcome -ne [AlphaSyntheticOutcome]::OK) { return $Reply.Outcome.ToString() }
    if (-not $Reply.IsUserDatabase -or -not [string]::Equals($Reply.Database, $Database, [StringComparison]::Ordinal)) {
        return 'IDENTITY'
    }
    return 'OK'
}

function Invoke-AlphaSyntheticSchedule {
    <#
    .SYNOPSIS
    Runs one purely synthetic connection and up to two serial typed fixture replies.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Database,
        [Parameter(Mandatory)][AlphaSyntheticAdapter]$Adapter,
        [Parameter(Mandatory)][ValidateRange(1, 5)][int]$ConnectionTimeoutSeconds,
        [Parameter(Mandatory)][ValidateRange(1, 5)][int]$CommandTimeoutSeconds,
        [ValidateRange(-1, 20000)][int]$CancelAtMs = -1,
        [Threading.CancellationToken]$CancellationToken = [Threading.CancellationToken]::None
    )

    $trace = [Collections.Generic.List[object]]::new()
    $clock = [AlphaSyntheticClock]::new()
    $clock.CancelAtMs = $CancelAtMs
    $preflight = $null
    $inventory = $null
    $preflightReason = 'SCOPE_REJECTED'
    $inventoryReason = 'NOT_SCHEDULED'
    $scheduledInventory = $false
    if (-not [string]::IsNullOrWhiteSpace($Database) -and $Database.Length -le 128 -and
        $Database -notin @('master', 'model', 'msdb', 'tempdb')) {
        $common = @{ Database = $Database; Clock = $clock; Trace = $trace; Token = $CancellationToken }
        $preflightReason = Invoke-AlphaSyntheticStep @common -Reply $Adapter.Connection -Stage Connect -LimitMs ($ConnectionTimeoutSeconds * 1000)
        if ($preflightReason -ceq 'OK') {
            if (@($Adapter.Connection.Rows).Count -ne 0) {
                $preflightReason = 'INVALID_CARDINALITY'
            } else {
                $preflightReason = Invoke-AlphaSyntheticStep @common -Reply $Adapter.Preflight -Stage Preflight -LimitMs ($CommandTimeoutSeconds * 1000)
            }
        }
        if ($preflightReason -ceq 'OK') {
            $rows = $Adapter.Preflight.Rows
            if (@($rows).Count -ne 1) {
                $preflightReason = 'INVALID_CARDINALITY'
            } elseif ($rows[0] -isnot [AlphaSyntheticPreflightRow]) {
                $preflightReason = 'INVALID_PAYLOAD'
            } elseif ($rows[0].EngineMajor -ne 16 -or $rows[0].EngineEdition -ne 3) {
                $preflightReason = 'UNSUPPORTED'
            } else {
                $preflight = [ordered]@{ engine_major = $rows[0].EngineMajor; engine_edition = $rows[0].EngineEdition }
            }
        }
        if ($preflightReason -ceq 'OK') {
            $scheduledInventory = $true
            $inventoryReason = Invoke-AlphaSyntheticStep @common -Reply $Adapter.Inventory -Stage Inventory -LimitMs ($CommandTimeoutSeconds * 1000)
            if ($inventoryReason -ceq 'OK') {
                $rows = $Adapter.Inventory.Rows
                if (@($rows).Count -ne 1) {
                    $inventoryReason = 'INVALID_CARDINALITY'
                } elseif ($rows[0] -isnot [AlphaSyntheticInventoryRow] -or
                    $rows[0].CompatibilityLevel -notin @(100, 110, 120, 130, 140, 150, 160)) {
                    $inventoryReason = 'INVALID_PAYLOAD'
                } else {
                    $inventory = [ordered]@{ compatibility_level = $rows[0].CompatibilityLevel; is_read_only = $rows[0].IsReadOnly }
                }
            }
        }
    }

    $status = if ($null -eq $preflight) { 'FAILED' } elseif ($null -eq $inventory) { 'PARTIAL' } else { 'COMPLETED' }
    $inventoryStatus = if (-not $scheduledInventory) { 'NOT_RUN' } elseif ($null -eq $inventory) { 'FAILED' } else { 'SUCCESS' }
    return [pscustomobject]@{
        Status = $status
        Finalized = $false
        Trace = $trace.ToArray()
        ElapsedMs = $clock.ElapsedMs
        Preflight = [pscustomobject]@{
            ModuleId = 'alpha.preflight'
            Status = if ($null -eq $preflight) { 'FAILED' } else { 'SUCCESS' }
            Reason = if ($preflightReason -cne 'OK') { $preflightReason }
            Row = $preflight
        }
        Inventory = [pscustomobject]@{
            ModuleId = 'alpha.database_inventory'
            Status = $inventoryStatus
            Reason = if ($inventoryReason -cne 'OK') { $inventoryReason }
            Row = $inventory
        }
    }
}

Export-ModuleMember -Function Invoke-AlphaSyntheticSchedule
