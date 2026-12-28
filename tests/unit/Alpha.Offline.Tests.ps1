BeforeAll {
    $script:Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    Import-Module (Join-Path $script:Root 'src/powershell/modules/Configuration.psm1') -Force
    Import-Module (Join-Path $script:Root 'src/powershell/modules/OfflineAlpha.psm1') -Force
    $script:FixedRun = [guid]'5e8b1b94-9114-467c-9b18-50fa17fa5e20'
    $script:FixedStart = [DateTimeOffset]'2026-01-02T03:04:05Z'

    function Get-AlphaFixture {
        @{
            connection = @{ status = 'OK'; before_ms = 0; elapsed_ms = 100; database_name = 'Synthetic_Exact'; is_user_database = $true }
            'alpha.preflight' = @{ status = 'OK'; before_ms = 0; elapsed_ms = 200
                rows = @(@{ engine_major = 16; engine_edition = 3 }) }
            'alpha.database_inventory' = @{ status = 'OK'; before_ms = 0; elapsed_ms = 300
                database_name = 'Synthetic_Exact'; is_user_database = $true
                rows = @(@{ compatibility_level = 160; is_read_only = $true }) }
            export = 'OK'
        }
    }

    function Get-AlphaTestConfiguration {
        $config = Get-Content -LiteralPath (Join-Path $script:Root 'config/collector.config.example.linux.json') -Raw |
            ConvertFrom-Json -AsHashtable
        $config.scope.authorized_databases = @('Synthetic_Exact')
        $config.execution.command_timeout_seconds = 5
        $config.connection.connection_timeout_seconds = 5
        $config.output.directory = Join-Path $TestDrive 'alpha-unwritten-output'
        return $config
    }

    function Invoke-AlphaFixture($Fixture, $Configuration = (Get-AlphaTestConfiguration),
        [Threading.CancellationToken]$Token = [Threading.CancellationToken]::None) {
        $path = Join-Path $TestDrive "$([guid]::NewGuid()).json"
        $Configuration | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $path -Encoding utf8
        $params = @{ ConfigurationPath = $path; Fixture = $Fixture; RunId = $script:FixedRun
            StartedAt = $script:FixedStart; CancellationToken = $Token }
        Invoke-OfflineAlphaSimulation @params
    }
}

Describe 'Alpha offline contract' {
    It 'ALPHA-PKG-001 produces a deterministic closed complete package using only the two approved results' {
        $fixture = Get-AlphaFixture
        $r = Invoke-AlphaFixture $fixture
        $r.Status | Should -BeExactly COMPLETED
        $r.Finalized | Should -BeTrue
        $r.Reason | Should -BeNullOrEmpty
        $r.ElapsedMs | Should -Be 600
        ($r.Trace.Stage -join ',') | Should -BeExactly 'connection,alpha.preflight,alpha.database_inventory'
        ($r.Trace.LimitMs -join ',') | Should -BeExactly '5000,5000,5000'
        ($r.Artifacts.Keys -join ',') | Should -BeExactly 'alpha_preflight.jsonl,alpha_database_inventory.jsonl,manifest.json,checksums.sha256'
        $pre = $r.Artifacts['alpha_preflight.jsonl'] | ConvertFrom-Json -AsHashtable
        $db = $r.Artifacts['alpha_database_inventory.jsonl'] | ConvertFrom-Json -AsHashtable
        ($pre.Keys -join ',') | Should -BeExactly 'run_id,dataset_id,schema_version,collected_at_utc,data'
        ($pre.data.Keys -join ',') | Should -BeExactly 'engine_major,engine_edition'
        ($db.data.Keys -join ',') | Should -BeExactly 'compatibility_level,is_read_only'
        $db.data.is_read_only | Should -BeTrue
        $m = $r.Artifacts['manifest.json'] | ConvertFrom-Json -AsHashtable
        $m.package_contract | Should -BeExactly 'oss-collector-alpha/0.1.0'
        $m.profile | Should -BeExactly 'database-inventory-alpha'
        ($m.modules.accepted_rows -join ',') | Should -BeExactly '1,1'
        $m.authorized_target_count | Should -Be 1
        ($r.Artifacts.Values -join '') | Should -Not -Match 'Synthetic_Exact|example.invalid|alpha-unwritten-output'
        $index = $r.Artifacts['checksums.sha256'].TrimEnd([char]10).Split([char]10)
        $index.Count | Should -Be 3
        foreach ($entry in $index) {
            $checksum, $name = $entry -split '  ', 2
            $actual = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($r.Artifacts[$name])))
            $checksum | Should -BeExactly $actual.ToLowerInvariant()
        }
        $repeat = Invoke-AlphaFixture $fixture
        foreach ($name in $r.Artifacts.Keys) { $repeat.Artifacts[$name] | Should -BeExactly $r.Artifacts[$name] }
        Test-Path (Get-AlphaTestConfiguration).output.directory | Should -BeFalse
    }

    It 'ALPHA-PKG-002 refuses a changed staged digest or extra file and bounds UTF-8 bytes' {
        $package = (Invoke-AlphaFixture (Get-AlphaFixture)).Artifacts
        InModuleScope OfflineAlpha -Parameters @{ Package = $package } {
            param($Package)
            { Assert-AlphaMemoryPackage $Package } | Should -Not -Throw
            $extra = [ordered]@{}
            foreach ($key in $Package.Keys) { $extra[$key] = $Package[$key] }
            $extra['extra.json'] = ''
            { Assert-AlphaMemoryPackage $extra } | Should -Throw '*inventory*'
            $changed = [ordered]@{}
            foreach ($key in $Package.Keys) { $changed[$key] = $Package[$key] }
            $changed['alpha_preflight.jsonl'] += ' '
            { Assert-AlphaMemoryPackage $changed } | Should -Throw '*inventory*'
            { Assert-AlphaArtifactLimit @{ 'alpha_preflight.jsonl' = (([string][char]0x00E9) * 2048) } } | Should -Not -Throw
            { Assert-AlphaArtifactLimit @{ 'alpha_preflight.jsonl' = (([string][char]0x00E9) * 2049) } } | Should -Throw '*dataset*'
            { Assert-AlphaArtifactLimit @{ 'manifest.json' = ('x' * 65536) } } | Should -Not -Throw
            { Assert-AlphaArtifactLimit @{ 'manifest.json' = ('x' * 65536); 'checksums.sha256' = 'x' } } |
                Should -Throw '*package*'
        }
    }

    It 'ALPHA-PKG-003 publishes no simulated package on <fault> export' -ForEach @(
        @{fault='UNSAFE'}, @{fault='INTERRUPTED'}, @{fault='ERROR'}
    ) {
        $fixture = Get-AlphaFixture
        $fixture.export = $fault
        $r = Invoke-AlphaFixture $fixture
        $r.Status | Should -BeExactly FAILED
        $r.Reason | Should -BeExactly FINALIZATION_FAILED
        $r.Finalized | Should -BeFalse
        $r.Artifacts | Should -BeNullOrEmpty
        $r.Trace.Count | Should -Be 3
    }

    It 'ALPHA-PKG-006 denies a non-success export status of <kind> without artifacts' -ForEach @(
        @{kind='missing'; value=$null}, @{kind='null'; value=$null},
        @{kind='empty array'; value=@()}, @{kind='single-item array'; value=@('OK')},
        @{kind='multiple-item array'; value=@('OK','OK')}, @{kind='dictionary'; value=@{status='OK'}},
        @{kind='integer'; value=1}, @{kind='Boolean'; value=$true},
        @{kind='empty string'; value=''}, @{kind='lowercase string'; value='ok'},
        @{kind='trailing space'; value='OK '}, @{kind='other string'; value='UNKNOWN'},
        @{kind='embedded Unicode NUL'; value=('O' + [char]0x0000 + 'K')},
        @{kind='embedded Unicode soft hyphen'; value=('O' + [char]0x00AD + 'K')}
    ) {
        $fixture = Get-AlphaFixture
        if ($kind -eq 'missing') { $fixture.Remove('export') }
        else { $fixture['export'] = $value }
        $config = Get-AlphaTestConfiguration
        $result = Invoke-AlphaFixture $fixture $config
        $result.Status | Should -BeExactly FAILED
        $result.Reason | Should -BeExactly FINALIZATION_FAILED
        $result.Finalized | Should -BeFalse
        $result.Artifacts | Should -BeNullOrEmpty
        ($result.Trace.Stage -join ',') | Should -BeExactly 'connection,alpha.preflight,alpha.database_inventory'
        Test-Path -LiteralPath $config.output.directory | Should -BeFalse
    }

    It 'ALPHA-PKG-007 exact scalar OK preserves finalized <status> collection outcomes' -ForEach @(
        @{status='COMPLETED'; stage=$null; failure=$null; rows='1,1'; traceCount=3},
        @{status='PARTIAL'; stage='alpha.database_inventory'; failure='UNAVAILABLE'; rows='1,0'; traceCount=3},
        @{status='FAILED'; stage='connection'; failure='DENIED'; rows='0,0'; traceCount=1}
    ) {
        $fixture = Get-AlphaFixture
        $fixture['export'] = [string]'OK'
        if ($null -ne $stage) { $fixture[$stage].status = $failure }
        $config = Get-AlphaTestConfiguration
        $result = Invoke-AlphaFixture $fixture $config
        $result.Status | Should -BeExactly $status
        if ($null -eq $failure) { $result.Reason | Should -BeNullOrEmpty }
        else { $result.Reason | Should -BeExactly $failure }
        $result.Finalized | Should -BeTrue
        $result.Trace.Count | Should -Be $traceCount
        $result.Artifacts.Count | Should -Be 4
        $manifest = $result.Artifacts['manifest.json'] | ConvertFrom-Json -AsHashtable
        $manifest.status | Should -BeExactly $status
        ($manifest.modules.accepted_rows -join ',') | Should -BeExactly $rows
        Test-Path -LiteralPath $config.output.directory | Should -BeFalse
    }

    It 'ALPHA-PKG-005 packaged schemas reject extra properties and contradictory completion' {
        $r = Invoke-AlphaFixture (Get-AlphaFixture)
        $manifest = $r.Artifacts['manifest.json'] | ConvertFrom-Json -AsHashtable
        $data = $r.Artifacts['alpha_database_inventory.jsonl'] | ConvertFrom-Json -AsHashtable -DateKind String
        $manifest.modules[1].status = 'FAILED'
        $manifest.modules[1].reason = 'DENIED'
        $manifest.modules[1].accepted_rows = 0
        $data.data.database_name = 'Synthetic_Exact'
        $dir = Join-Path $script:Root 'schemas/alpha'
        Test-Json -Json (ConvertTo-Json $manifest -Depth 10) -SchemaFile (Join-Path $dir 'manifest.schema.json') -ErrorAction SilentlyContinue |
            Should -BeFalse
        Test-Json -Json (ConvertTo-Json $data -Depth 10) -SchemaFile (Join-Path $dir 'alpha_database_inventory.schema.json') -ErrorAction SilentlyContinue |
            Should -BeFalse
    }

    It 'ALPHA-PKG-004 keeps the actual execution assertion closed for a simulation-compatible configuration' {
        $path = Join-Path $TestDrive 'gate.json'
        Get-AlphaTestConfiguration | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $path -Encoding utf8
        { Assert-CollectorExecutionAuthorized -Path $path } | Should -Throw '*storage*'
    }
}

Describe 'Alpha authorization and scheduling' {
    It 'ALPHA-SCOPE-001 denies <mode> before scheduling' -ForEach @(
        @{mode='zero'}, @{mode='multiple'}, @{mode='discovery'}, @{mode='instance'}, @{mode='optional'},
        @{mode='override'}, @{mode='connection-limit'}, @{mode='command-limit'}, @{mode='system'}, @{mode='profile'}
    ) {
        $config = Get-AlphaTestConfiguration
        switch ($mode) {
            'zero' { $config.scope.authorized_databases = @() }
            'multiple' { $config.scope.authorized_databases = @('Synthetic_Exact','Synthetic_Other') }
            'discovery' { $config.scope.authorized_databases = @(); $config.scope.all_visible_user_databases = $true }
            'instance' { $config.scope.allow_instance_wide_collection = $true }
            'optional' { $config.collection.include_server_services = $true; $config.scope.allow_instance_wide_collection = $true }
            'override' { $config.connection.trust_server_certificate = $true }
            'connection-limit' { $config.connection.connection_timeout_seconds = 6 }
            'command-limit' { $config.execution.command_timeout_seconds = 6 }
            'system' { $config.scope.authorized_databases = @('MASTER') }
            'profile' { $config.profile = 'database-inventory-alpha' }
        }
        $r = Invoke-AlphaFixture (Get-AlphaFixture) $config
        $r.Status | Should -BeExactly FAILED
        $r.Trace.Count | Should -Be 0
        $r.Finalized | Should -BeFalse
    }

    It 'ALPHA-SCOPE-002 rejects an unverified, denied or differently cased context at <stage> with <reason>' -ForEach @(
        @{stage='connection'; field='database_name'; value='synthetic_exact'; reason='IDENTITY'; status='FAILED'},
        @{stage='alpha.database_inventory'; field='database_name'; value='Synthetic_Other'; reason='IDENTITY'; status='PARTIAL'},
        @{stage='alpha.database_inventory'; field='is_user_database'; value=$false; reason='IDENTITY'; status='PARTIAL'},
        @{stage='alpha.database_inventory'; field='status'; value='UNAVAILABLE'; reason='UNAVAILABLE'; status='PARTIAL'},
        @{stage='connection'; field='status'; value='DENIED'; reason='DENIED'; status='FAILED'}
    ) {
        $fixture = Get-AlphaFixture
        $fixture[$stage][$field] = $value
        $r = Invoke-AlphaFixture $fixture
        $r.Status | Should -BeExactly $status
        $r.Reason | Should -BeExactly $reason
        $r.Finalized | Should -BeTrue
        $r.Artifacts['alpha_database_inventory.jsonl'] | Should -BeNullOrEmpty
        if ($stage -eq 'connection') { $r.Trace.Count | Should -Be 1 }
    }

    It 'ALPHA-BOUND-001 caps <stage> at the configured timeout with no retry' -ForEach @(
        @{stage='connection'; status='FAILED'; count=1},
        @{stage='alpha.preflight'; status='FAILED'; count=2},
        @{stage='alpha.database_inventory'; status='PARTIAL'; count=3}
    ) {
        $fixture = Get-AlphaFixture
        $fixture[$stage].elapsed_ms = 2001
        $config = Get-AlphaTestConfiguration
        $config.connection.connection_timeout_seconds = 2
        $config.execution.command_timeout_seconds = 2
        $r = Invoke-AlphaFixture $fixture $config
        $r.Status | Should -BeExactly $status
        $r.Reason | Should -BeExactly TIMEOUT
        $r.Trace.Count | Should -Be $count
        $r.Trace[-1].LimitMs | Should -Be 2000
        $r.Trace[-1].ElapsedMs | Should -Be 2000
    }

    It 'ALPHA-BOUND-002 stops scheduling at the deadline and caps work to remaining time' {
        $fixture = Get-AlphaFixture
        $fixture['alpha.database_inventory'].before_ms = 19700
        $r = Invoke-AlphaFixture $fixture
        $r.Status | Should -BeExactly PARTIAL
        $r.Reason | Should -BeExactly DEADLINE
        $r.ElapsedMs | Should -Be 20000
        $r.Trace.Count | Should -Be 2
        $fixture['alpha.database_inventory'].before_ms = 19699
        $r = Invoke-AlphaFixture $fixture
        $r.Reason | Should -BeExactly TIMEOUT
        $r.Trace[-1].LimitMs | Should -Be 1
        $r.ElapsedMs | Should -Be 20000
    }

    It 'ALPHA-BOUND-003 honors caller cancellation and cancellation reported during inventory' {
        $source = [Threading.CancellationTokenSource]::new()
        try {
            $source.Cancel()
            $r = Invoke-AlphaFixture (Get-AlphaFixture) -Token $source.Token
            $r.Status | Should -BeExactly FAILED
            $r.Reason | Should -BeExactly CANCELLED
            $r.Trace.Count | Should -Be 0
        } finally { $source.Dispose() }
        $fixture = Get-AlphaFixture
        $fixture['alpha.database_inventory'].status = 'CANCELLED'
        $r = Invoke-AlphaFixture $fixture
        $r.Status | Should -BeExactly PARTIAL
        $r.Reason | Should -BeExactly CANCELLED
        $r.Artifacts['alpha_preflight.jsonl'] | Should -Not -BeNullOrEmpty
        $r.Artifacts['alpha_database_inventory.jsonl'] | Should -BeNullOrEmpty
    }

    It 'ALPHA-REG-001 rejects packaged registry drift in <change> before scheduling' -ForEach @(
        @{change='registry_version'}, @{change='dependencies'}, @{change='dataset_id'}
    ) {
        $registryFile = Join-Path $script:Root 'config/alpha-module-registry.json'
        $registry = Get-Content -LiteralPath $registryFile -Raw | ConvertFrom-Json -AsHashtable
        switch ($change) {
            'registry_version' { $registry.registry_version = '0.2.0' }
            'dependencies' { $registry.modules[1].dependencies = @() }
            'dataset_id' { $registry.modules[1].result.dataset_id = 'unexpected' }
        }
        $script:AlternateRegistry = $registry | ConvertTo-Json -Depth 6
        Mock Get-Content -ModuleName OfflineAlpha { $script:AlternateRegistry } -ParameterFilter { $LiteralPath -like '*alpha-module-registry.json' }
        $r = Invoke-AlphaFixture (Get-AlphaFixture)
        $r.Reason | Should -BeExactly REGISTRY_REJECTED
        $r.Trace.Count | Should -Be 0
        Should -Invoke Get-Content -ModuleName OfflineAlpha -Times 1 -Exactly -ParameterFilter {
            $LiteralPath -like '*alpha-module-registry.json'
        }
    }
}

Describe 'Alpha closed results' {
    It 'ALPHA-DATA-001 rejects <fault> with no unsuccessful data rows' -ForEach @(
        @{fault='zero'; status='PARTIAL'; reason='INVALID_CARDINALITY'},
        @{fault='extra-row'; status='PARTIAL'; reason='INVALID_CARDINALITY'},
        @{fault='extra-field'; status='PARTIAL'; reason='INVALID_PAYLOAD'},
        @{fault='wrong-type'; status='PARTIAL'; reason='INVALID_PAYLOAD'},
        @{fault='bad-compatibility'; status='PARTIAL'; reason='INVALID_PAYLOAD'},
        @{fault='unsupported-engine'; status='FAILED'; reason='UNSUPPORTED'},
        @{fault='null-engine'; status='FAILED'; reason='INVALID_PAYLOAD'}
    ) {
        $fixture = Get-AlphaFixture
        $db = $fixture['alpha.database_inventory']
        $pre = $fixture['alpha.preflight']
        switch ($fault) {
            'zero' { $db.rows = @() }
            'extra-row' { $db.rows += @{ compatibility_level = 150; is_read_only = $false } }
            'extra-field' { $db.rows[0].endpoint = 'synthetic-only.invalid' }
            'wrong-type' { $db.rows[0].is_read_only = 'true' }
            'bad-compatibility' { $db.rows[0].compatibility_level = 170 }
            'unsupported-engine' { $pre.rows[0].engine_major = 17 }
            'null-engine' { $pre.rows[0].engine_major = $null }
        }
        $r = Invoke-AlphaFixture $fixture
        $r.Status | Should -BeExactly $status
        $r.Reason | Should -BeExactly $reason
        $r.Finalized | Should -BeTrue
        $r.Artifacts['alpha_database_inventory.jsonl'] | Should -BeNullOrEmpty
        ($r.Artifacts.Values -join '') | Should -Not -Match 'synthetic-only.invalid'
        if ($status -eq 'FAILED') {
            $r.Artifacts['alpha_preflight.jsonl'] | Should -BeNullOrEmpty
            $r.Trace.Count | Should -Be 2
            $manifest = $r.Artifacts['manifest.json'] | ConvertFrom-Json -AsHashtable
            $manifest.modules[1].status | Should -BeExactly NOT_RUN
        }
    }
}
