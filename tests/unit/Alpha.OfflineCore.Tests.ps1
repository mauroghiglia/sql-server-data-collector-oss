using module ../../src/powershell/modules/AlphaSyntheticAdapter.psm1

BeforeAll {
    $root = Join-Path $PSScriptRoot '../..'
    Import-Module (Join-Path $root 'src/powershell/modules/AlphaMemoryPackage.psm1')
    Import-Module (Join-Path $root 'src/powershell/modules/OfflineAlpha.psm1')
    $script:Names = 'alpha_preflight.jsonl', 'alpha_database_inventory.jsonl', 'manifest.json', 'checksums.sha256'
    $script:Encoding = [Text.UTF8Encoding]::new($false, $true)
    $script:Target = 'Synthetic_Exact'
    $configuration = Get-Content -LiteralPath (Join-Path $root 'config/collector.config.example.windows.json') -Raw |
        ConvertFrom-Json -AsHashtable
    $configuration.scope.authorized_databases = @($script:Target)
    $configuration.connection.connection_timeout_seconds = 5
    $configuration.execution.command_timeout_seconds = 5
    $configuration.output.directory = Join-Path $TestDrive 'never-written'
    $script:ConfigurationPath = Join-Path $TestDrive 'synthetic.json'
    ConvertTo-Json $configuration -Depth 10 | Set-Content -LiteralPath $script:ConfigurationPath -Encoding utf8

    function Get-MemoryFixture([string]$Status) {
        $fixture = @{
            connection = @{ status = 'OK'; before_ms = 0; elapsed_ms = 100
                database_name = $script:Target; is_user_database = $true }
            'alpha.preflight' = @{ status = 'OK'; before_ms = 0; elapsed_ms = 200
                rows = @(@{ engine_major = 16; engine_edition = 3 }) }
            'alpha.database_inventory' = @{ status = 'OK'; before_ms = 0; elapsed_ms = 300
                database_name = $script:Target; is_user_database = $true
                rows = @(@{ compatibility_level = 160; is_read_only = $true }) }
            export = 'OK'
        }
        if ($Status -eq 'PARTIAL') { $fixture['alpha.database_inventory'].status = 'DENIED' }
        if ($Status -eq 'FAILED') { $fixture.connection.status = 'DENIED' }
        $simulation = Invoke-OfflineAlphaSimulation -ConfigurationPath $script:ConfigurationPath -Fixture $fixture `
            -RunId '5e8b1b94-9114-467c-9b18-50fa17fa5e20' -StartedAt '2026-01-02T03:04:05Z'
        $simulation.Finalized | Should -BeTrue
        $result = [ordered]@{}
        foreach ($name in $script:Names) { $result[$name] = $script:Encoding.GetBytes($simulation.Artifacts[$name]) }
        return $result
    }

    function RefreshFixtureIndex($Inventory) {
        $lines = foreach ($name in $script:Names[0..2]) {
            $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Inventory[$name]))
            "$($hash.ToLowerInvariant())  $name"
        }
        $Inventory['checksums.sha256'] = $script:Encoding.GetBytes(($lines -join "`n") + "`n")
    }

    function ReplaceFixtureText($Inventory, $Name, $Text) {
        $Inventory[$Name] = $script:Encoding.GetBytes($Text)
        RefreshFixtureIndex $Inventory
    }

    function Get-SyntheticAdapter {
        $adapter = [AlphaSyntheticAdapter]::new()
        $adapter.Connection = [AlphaSyntheticReply]@{
            Stage = 'Connect'; Outcome = 'OK'; DurationMs = 100
            Database = $script:Target; IsUserDatabase = $true
        }
        $adapter.Preflight = [AlphaSyntheticReply]@{
            Stage = 'Preflight'; Outcome = 'OK'; DurationMs = 200
            Database = $script:Target; IsUserDatabase = $true
            Rows = @([AlphaSyntheticPreflightRow]::new(16, 3))
        }
        $adapter.Inventory = [AlphaSyntheticReply]@{
            Stage = 'Inventory'; Outcome = 'OK'; DurationMs = 300
            Database = $script:Target; IsUserDatabase = $true
            Rows = @([AlphaSyntheticInventoryRow]::new(160, $true))
        }
        return $adapter
    }

    function Invoke-TestSchedule($Adapter, $Case = @{}) {
        $options = @{ Database = $script:Target; ConnectionTimeoutSeconds = 5; CommandTimeoutSeconds = 5; Adapter = $Adapter }
        foreach ($key in $Case.Keys) { $options[$key] = $Case[$key] }
        Invoke-AlphaSyntheticSchedule @options
    }
}

Describe 'Standalone offline Alpha inventory verification' {
    It 'verifies <status> evidence without conflating integrity with collection success' -ForEach @(
        @{ status = 'COMPLETED'; successful = $true },
        @{ status = 'PARTIAL'; successful = $false },
        @{ status = 'FAILED'; successful = $false }
    ) {
        $inventory = Get-MemoryFixture $status
        $before = [string]::Join(',', @(foreach ($name in $script:Names) { [Convert]::ToBase64String($inventory[$name]) }))
        $result = Test-AlphaMemoryInventory $inventory
        $result.Verified | Should -BeTrue
        $result.Status | Should -BeExactly $status
        $result.CollectionSucceeded | Should -Be $successful
        $after = [string]::Join(',', @(foreach ($name in $script:Names) { [Convert]::ToBase64String($inventory[$name]) }))
        $after | Should -BeExactly $before
        Test-Path -LiteralPath (Join-Path $TestDrive 'never-written') | Should -BeFalse
    }

    It 'refuses a <case> inventory with sanitized failure' -ForEach @(
        @{ case = 'missing'; reason = 'INVENTORY' },
        @{ case = 'extra'; reason = 'INVENTORY' },
        @{ case = 'case-changed'; reason = 'INVENTORY' },
        @{ case = 'wrong-type'; reason = 'INVENTORY' },
        @{ case = 'changed-bytes'; reason = 'DIGEST' },
        @{ case = 'reordered-index'; reason = 'DIGEST' },
        @{ case = 'nonexact-index'; reason = 'DIGEST' },
        @{ case = 'oversized-dataset'; reason = 'SIZE' },
        @{ case = 'oversized-package'; reason = 'SIZE' },
        @{ case = 'invalid-utf8'; reason = 'SCHEMA' },
        @{ case = 'bom'; reason = 'SCHEMA' },
        @{ case = 'non-lf'; reason = 'SCHEMA' },
        @{ case = 'duplicate-key'; reason = 'SCHEMA' },
        @{ case = 'case-colliding-key'; reason = 'SCHEMA' },
        @{ case = 'extra-field'; reason = 'SCHEMA' },
        @{ case = 'multiple-rows'; reason = 'SCHEMA' },
        @{ case = 'fractional-integer'; reason = 'SCHEMA' },
        @{ case = 'wrong-module'; reason = 'SCHEMA' },
        @{ case = 'wrong-contract'; reason = 'SCHEMA' },
        @{ case = 'wrong-run'; reason = 'CONSISTENCY' },
        @{ case = 'time-order'; reason = 'CONSISTENCY' },
        @{ case = 'excessive-time'; reason = 'CONSISTENCY' },
        @{ case = 'missing-accepted-row'; reason = 'CONSISTENCY' },
        @{ case = 'contradictory-status'; reason = 'SCHEMA' }
    ) {
        $inventory = Get-MemoryFixture COMPLETED
        $pre = 'alpha_preflight.jsonl'
        $row = $script:Encoding.GetString($inventory[$pre])
        $manifest = $script:Encoding.GetString($inventory['manifest.json'])
        switch ($case) {
            'missing' { $inventory.Remove($pre) }
            'extra' { $inventory['CANARY'] = [byte[]]@(1) }
            'case-changed' { $bytes = $inventory[$pre]; $inventory.Remove($pre); $inventory[$pre.ToUpperInvariant()] = $bytes }
            'wrong-type' { $inventory[$pre] = 'CANARY' }
            'changed-bytes' { $inventory[$pre][0] = 32 }
            'reordered-index' {
                $lines = $script:Encoding.GetString($inventory['checksums.sha256']).Split("`n")
                $inventory['checksums.sha256'] = $script:Encoding.GetBytes(($lines[2,0,1,3] -join "`n"))
            }
            'nonexact-index' {
                $index = $script:Encoding.GetString($inventory['checksums.sha256'])
                $inventory['checksums.sha256'] = $script:Encoding.GetBytes(([string][char]0x200B + $index))
            }
            'oversized-dataset' { $inventory[$pre] = [byte[]]::new(4097) }
            'oversized-package' { $inventory['manifest.json'] = [byte[]]::new(65536) }
            'invalid-utf8' { $inventory[$pre] = [byte[]]@(255, 10); RefreshFixtureIndex $inventory }
            'bom' { ReplaceFixtureText $inventory $pre ([string][char]0xFEFF + $row) }
            'non-lf' { ReplaceFixtureText $inventory $pre ($row.Replace("`n", "`r`n")) }
            'duplicate-key' { ReplaceFixtureText $inventory $pre ($row.Replace('"engine_major":16', '"engine_major":17,"engine_major":16')) }
            'case-colliding-key' { ReplaceFixtureText $inventory $pre ($row.Replace('"engine_major":16', '"Engine_Major":16,"engine_major":16')) }
            'extra-field' { ReplaceFixtureText $inventory $pre ($row.Replace('"engine_major":16', '"CANARY":"SECRET","engine_major":16')) }
            'multiple-rows' { ReplaceFixtureText $inventory $pre ($row + $row) }
            'fractional-integer' { ReplaceFixtureText $inventory $pre ($row.Replace('"engine_major":16', '"engine_major":16.0')) }
            'wrong-module' { ReplaceFixtureText $inventory 'manifest.json' ($manifest.Replace('"alpha.preflight"', '"alpha.database_inventory"')) }
            'wrong-contract' { ReplaceFixtureText $inventory 'manifest.json' ($manifest.Replace('oss-collector-alpha/0.1.0', 'oss-collector-alpha/9.9.9')) }
            'wrong-run' { ReplaceFixtureText $inventory $pre ($row.Replace('5e8b1b94-9114-467c-9b18-50fa17fa5e20', '5e8b1b94-9114-467c-9b18-50fa17fa5e21')) }
            'time-order' { ReplaceFixtureText $inventory $pre ($row.Replace('2026-01-02T03:04:05.3000000Z', '2026-01-02T03:04:04.3000000Z')) }
            'excessive-time' { ReplaceFixtureText $inventory 'manifest.json' ($manifest.Replace('2026-01-02T03:04:05.6000000Z', '2026-01-02T03:04:26.6000000Z')) }
            'missing-accepted-row' { ReplaceFixtureText $inventory $pre '' }
            'contradictory-status' { ReplaceFixtureText $inventory 'manifest.json' ($manifest.Replace('"COMPLETED"', '"PARTIAL"')) }
        }
        $result = Test-AlphaMemoryInventory $inventory
        $result.Verified | Should -BeFalse
        $result.Status | Should -BeNullOrEmpty
        $result.CollectionSucceeded | Should -BeFalse
        $result.Reason | Should -BeExactly $reason
        (ConvertTo-Json $result) | Should -Not -Match 'CANARY|SECRET'
    }
}

Describe 'Typed offline Alpha scheduling' {
    It 'schedules three bounded serial mock operations and projects only allowed fields' {
        $result = Invoke-TestSchedule (Get-SyntheticAdapter)
        ($result.Trace.Stage -join ',') | Should -BeExactly 'Connect,Preflight,Inventory'
        ($result.Trace.LimitMs -join ',') | Should -BeExactly '5000,5000,5000'
        $result.ElapsedMs | Should -Be 600
        $result.Status | Should -BeExactly 'COMPLETED'
        $result.Finalized | Should -BeFalse
        ($result.Preflight.Row.Keys -join ',') | Should -BeExactly 'engine_major,engine_edition'
        ($result.Inventory.Row.Keys -join ',') | Should -BeExactly 'compatibility_level,is_read_only'
        (ConvertTo-Json $result -Depth 8) | Should -Not -Match $script:Target
    }

    It 'fails or retains only the preflight row for <case>' -ForEach @(
        @{ case = 'denied'; status = 'FAILED'; reason = 'DENIED'; count = 1 },
        @{ case = 'scope'; status = 'FAILED'; reason = 'SCOPE_REJECTED'; count = 0 },
        @{ case = 'late-connect'; status = 'FAILED'; reason = 'TIMEOUT'; count = 1 },
        @{ case = 'wrong-preflight-target'; status = 'FAILED'; reason = 'IDENTITY'; count = 2 },
        @{ case = 'wrong-stage'; status = 'FAILED'; reason = 'INVALID_RESPONSE'; count = 1 },
        @{ case = 'unknown-outcome'; status = 'FAILED'; reason = 'INVALID_RESPONSE'; count = 1 },
        @{ case = 'unsupported-engine'; status = 'FAILED'; reason = 'UNSUPPORTED'; count = 2 },
        @{ case = 'identity'; status = 'PARTIAL'; reason = 'IDENTITY'; count = 3 },
        @{ case = 'missing-row'; status = 'PARTIAL'; reason = 'INVALID_CARDINALITY'; count = 3 },
        @{ case = 'bad-type'; status = 'PARTIAL'; reason = 'INVALID_PAYLOAD'; count = 3 },
        @{ case = 'missing-reply'; status = 'PARTIAL'; reason = 'INVALID_RESPONSE'; count = 2 },
        @{ case = 'late-inventory'; status = 'PARTIAL'; reason = 'TIMEOUT'; count = 3 },
        @{ case = 'deadline'; status = 'PARTIAL'; reason = 'DEADLINE'; count = 2 },
        @{ case = 'pre-cancel'; status = 'FAILED'; reason = 'CANCELLED'; count = 0 },
        @{ case = 'during-preflight'; status = 'FAILED'; reason = 'CANCELLED'; count = 2 },
        @{ case = 'during-inventory'; status = 'PARTIAL'; reason = 'CANCELLED'; count = 3 },
        @{ case = 'cancel-during-delay'; status = 'PARTIAL'; reason = 'CANCELLED'; count = 2 }
    ) {
        $adapter = Get-SyntheticAdapter
        $options = @{}
        switch ($case) {
            'denied' { $adapter.Connection.Outcome = 'DENIED' }
            'scope' { $options.Database = 'MASTER' }
            'late-connect' { $adapter.Connection.DurationMs = 5001 }
            'wrong-preflight-target' { $adapter.Preflight.Database = 'synthetic_exact' }
            'wrong-stage' { $adapter.Preflight.Stage = 'Inventory' }
            'unknown-outcome' { $adapter.Connection.Outcome = 'Invalid' }
            'unsupported-engine' { $adapter.Preflight.Rows[0].EngineMajor = 17 }
            'identity' { $adapter.Inventory.Database = 'synthetic_exact' }
            'missing-row' { $adapter.Inventory.Rows = @() }
            'bad-type' { $adapter.Inventory.Rows = @(@{ compatibility_level = 160; is_read_only = $true }) }
            'missing-reply' { $adapter.Inventory = $null }
            'late-inventory' { $adapter.Inventory.DelayMs = 19500 }
            'deadline' { $adapter.Inventory.DelayMs = 19700 }
            'pre-cancel' { $options.CancellationToken = [Threading.CancellationToken]::new($true) }
            'during-preflight' { $options.CancelAtMs = 170 }
            'during-inventory' { $options.CancelAtMs = 450 }
            'cancel-during-delay' { $options.CancelAtMs = 450; $adapter.Inventory.DelayMs = 200 }
        }
        $result = Invoke-TestSchedule $adapter $options
        $result.Status | Should -BeExactly $status
        $result.Finalized | Should -BeFalse
        $result.Trace.Count | Should -Be $count
        $result.ElapsedMs | Should -BeLessOrEqual 20000
        $result.Inventory.Row | Should -BeNullOrEmpty
        if ($status -eq 'FAILED') {
            $result.Preflight.Reason | Should -BeExactly $reason
            $result.Inventory.Status | Should -BeExactly 'NOT_RUN'
        } else {
            $result.Preflight.Row.engine_major | Should -Be 16
            $result.Inventory.Reason | Should -BeExactly $reason
        }
        if ($case -eq 'late-inventory') { $result.Trace[-1].LimitMs | Should -Be 200 }
        if ($case -in @('during-preflight', 'during-inventory', 'cancel-during-delay')) {
            $result.ElapsedMs | Should -Be $options.CancelAtMs
        }
    }
}
