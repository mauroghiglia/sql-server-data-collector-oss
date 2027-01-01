BeforeAll {
    $root = Join-Path $PSScriptRoot '../..'
    $script:root = $root
    Import-Module (Join-Path $root 'src/powershell/modules/AlphaV2OfflineCoordinator.psm1') -ErrorAction Stop
    Import-Module (Join-Path $root 'src/powershell/modules/AlphaVersionedPackage.psm1') -ErrorAction Stop
    Import-Module (Join-Path $root 'src/powershell/modules/Configuration.psm1') -ErrorAction Stop
    Import-Module (Join-Path $root 'src/powershell/modules/OfflineAlpha.psm1') -ErrorAction Stop
    $script:target = 'Synthetic_Exact'
    $script:output = Join-Path $TestDrive 'never-written'
    $script:config = Get-Content -LiteralPath (Join-Path $root 'config/collector.config.example.windows.json') -Raw | ConvertFrom-Json -AsHashtable
    $script:config.connection.server = 'sql.example.invalid,1433'
    $script:config.connection.connection_timeout_seconds = 5
    $script:config.scope.authorized_databases = @($script:target)
    $script:config.execution.command_timeout_seconds = 5
    $script:config.output.directory = $script:output
    $script:configPath = Join-Path $TestDrive 'synthetic-v2.json'
    $script:encoding = [Text.UTF8Encoding]::new($false,$true)
    function Get-MockStep($Stage,$Columns,$Types,$Rows,[int]$Duration) {
        @{Stage=$Stage;Outcome='OK';DelayMs=0;DurationMs=$Duration;Session='SYNTHETIC_SESSION';
          CatalogBefore=$script:target;CatalogAfter=$script:target;Columns=$Columns;Types=$Types;Rows=$Rows;ExtraResult=$false}
    }
    function Get-MockFixture {
        $base = @('binding_id','binding_name','snapshot_source_id','is_distributor','database_state')
        $types = @('Int32','String','NullableInt32','Boolean','Byte')
        $row = @([int]5,$script:target,$null,$false,[byte]0)
        $pre = $row + @('17',[int]3,[long]-2117995310,'17.0.9999.1')
        $inv = $row + @([byte]170,$true)
        @{
            Lease='MOCK_LEASE_APPROVED'; CleanupConfirmed=$true; Publication='MOCK_CONFIRMED'
            Connect=(Get-MockStep 'Connect' @() @() @() 100)
            Preflight=(Get-MockStep 'Preflight' ($base+@('engine_major_text','engine_edition','edition_id','build_text')) ($types+@('String','Int32','Int64','String')) (,$pre) 200)
            Inventory=(Get-MockStep 'Inventory' ($base+@('compatibility_level','is_read_only')) ($types+@('Byte','Boolean')) (,$inv) 300)
        }
    }
    function Invoke-MockRun($Fixture,[int]$Cancel=-1,$Config=$script:config,[DateTimeOffset]$Anchor='2026-01-02T03:04:05Z') {
        $Config | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $script:configPath -Encoding utf8
        Invoke-AlphaV2OfflineSimulation -ConfigurationPath $script:configPath -Fixture $Fixture -RunId '5e8b1b94-9114-467c-9b18-50fa17fa5e20' -StartedAt $Anchor -CancelAtMs $Cancel
    }
    function Get-MockIndex($Artifacts) {
        $lines=foreach($name in @('alpha_preflight.jsonl','alpha_database_inventory.jsonl','manifest.json')) {
            "$([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Artifacts[$name])).ToLowerInvariant())  $name"
        }
        return ,$script:encoding.GetBytes(($lines -join "`n")+"`n")
    }
}
Describe 'Gate A 0.2.0 provider-free contract' {
    It 'verifies <status> synthetic package without a live publication claim' -ForEach @(
        @{status='COMPLETED'},@{status='PARTIAL'},@{status='FAILED'}
    ) {
        $f=Get-MockFixture
        if ($status -ceq 'PARTIAL') { $f.Inventory.Outcome='UNAVAILABLE' }
        if ($status -ceq 'FAILED') { $f.Preflight.Rows[0][8]='17.0.9999.2' }
        $r=Invoke-MockRun $f
        $r.Status | Should -BeExactly $status
        $r.Finalized | Should -BeFalse
        $r.MockPublicationConfirmed | Should -BeTrue
        $r.MockReceipt.Kind | Should -BeExactly 'SYNTHETIC_ONLY'
        $check=Test-AlphaVersionedMemoryInventory $r.Artifacts
        $check.Verified | Should -BeTrue
        $check.CollectionSucceeded | Should -Be ($status -ceq 'COMPLETED')
        Test-Path -LiteralPath $script:output | Should -BeFalse
        $expected=ConvertFrom-Json -InputObject (Get-Content -Raw -LiteralPath (Join-Path $script:root 'tests/fixtures/alpha-v2-reference-digests.json')) -AsHashtable
        foreach ($name in $r.Artifacts.Keys) {
            [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($r.Artifacts[$name])).ToLowerInvariant() | Should -BeExactly $expected['0.2.0'][$status][$name]
        }
        $text=$script:encoding.GetString($r.Artifacts['manifest.json'])
        $text | Should -Not -Match 'Synthetic_Exact|sql.example|17.0.9999'
    }
    It 'rejects <case> with no claimed publication' -ForEach @(
        @{case='lease';reason='STORAGE_DENIED';count=0},@{case='auth';reason='AUTH_DENIED';count=1},
        @{case='tls';reason='TLS_DENIED';count=1},@{case='wrong-target';reason='BINDING';count=2},
        @{case='wrong-id';reason='BINDING';count=3},@{case='snapshot';reason='BINDING';count=2},
        @{case='unconfirmed';reason='UNCONFIRMED_PUBLICATION';count=3},@{case='collision';reason='MOCK_PUBLICATION_REFUSED';count=3},
        @{case='cleanup';reason='UNCONFIRMED_SHUTDOWN';count=3},@{case='unicode-receipt';reason='MOCK_PUBLICATION_REFUSED';count=3},
        @{case='cancel';reason='CANCELLED';count=2}
    ) {
        $f=Get-MockFixture;$cancel=-1
        switch ($case) {
            lease {$f.Lease='DENIED'}
            auth {$f.Connect.Outcome='AUTH_DENIED'}
            tls {$f.Connect.Outcome='TLS_DENIED'}
            'wrong-target' {$f.Preflight.Rows[0][1]='synthetic_exact'}
            'wrong-id' {$f.Inventory.Rows[0][0]=[int]6}
            snapshot {$f.Preflight.Rows[0][2]=[int]5}
            unconfirmed {$f.Publication='UNCONFIRMED'}
            collision {$f.Publication='COLLISION'}
            cleanup {$f.CleanupConfirmed=$false}
            'unicode-receipt' {$f.Publication="MOCK_CONFIRMED$([char]0x200B)"}
            cancel {$cancel=150}
        }
        $r=Invoke-MockRun $f $cancel
        $r.Reason | Should -BeExactly $reason
        $r.Trace.Count | Should -Be $count
        $r.Artifacts | Should -BeNullOrEmpty
        $r.MockPublicationConfirmed | Should -BeFalse
        $r.Finalized | Should -BeFalse
    }
    It 'rejects malformed or ineligible reply <case> without a successful collection' -ForEach @(
        @{case='type'},@{case='extra'},@{case='edition'},@{case='late'},@{case='wrong-stage'},@{case='wrong-column'}
    ) {
        $f=Get-MockFixture
        switch ($case) {
            type {$f.Inventory.Rows[0][6]='true'}
            extra {$f.Inventory.ExtraResult=$true}
            edition {$f.Preflight.Rows[0][6]=[int]2;$f.Preflight.Rows[0][7]=[long]-1785266663}
            late {$f.Inventory.DurationMs=5001}
            'wrong-stage' {$f.Inventory.Stage='Preflight'}
            'wrong-column' {$f.Inventory.Columns[5]='extra'}
        }
        $r=Invoke-MockRun $f
        $r.SyntheticCollectionSucceeded | Should -BeFalse
        $r.Finalized | Should -BeFalse
        $r.Status | Should -Not -BeExactly 'COMPLETED'
    }
    It 'refuses a <case> package even with consistent refreshed digests' -ForEach @(
        @{case='unknown-version'},@{case='mixed-version'},@{case='different-run'},@{case='phase-time'},@{case='extra-row'},@{case='status'},@{case='oversized'}
    ) {
        $r=Invoke-MockRun (Get-MockFixture)
        $a=$r.Artifacts
        $name='manifest.json'
        $text=$script:encoding.GetString($a[$name])
        switch ($case) {
            'unknown-version' {$text=$text.Replace('oss-collector-alpha/0.2.0','oss-collector-alpha/9.9.9')}
            'mixed-version' {$name='alpha_preflight.jsonl';$text=$script:encoding.GetString($a[$name]).Replace('"schema_version":"0.2.0"','"schema_version":"0.1.0"')}
            'different-run' {$name='alpha_preflight.jsonl';$text=$script:encoding.GetString($a[$name]).Replace('5e8b1b94-9114-467c-9b18-50fa17fa5e20','5e8b1b94-9114-467c-9b18-50fa17fa5e21')}
            'phase-time' {$text=$text.Replace('2026-01-02T03:04:05.3000000Z','2026-01-02T03:04:04.3000000Z')}
            'extra-row' {$name='alpha_preflight.jsonl';$text=$script:encoding.GetString($a[$name]);$text+=$text}
            status {$text=$text.Replace('"COMPLETED"','"PARTIAL"')}
            oversized {$name='alpha_preflight.jsonl';$text=' '*4097}
        }
        $a[$name]=$script:encoding.GetBytes($text)
        $a['checksums.sha256']=Get-MockIndex $a
        (Test-AlphaVersionedMemoryInventory $a).Verified | Should -BeFalse
    }
    It 'refuses scope <case> before mock dispatch' -ForEach @(
        @{case='ip'},@{case='no-port'},@{case='short-name'},@{case='tls-override'},@{case='multiple'},@{case='instance'},@{case='system'},@{case='timeout'}
    ) {
        $c=$script:config | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
        switch ($case) {
            ip {$c.connection.server='127.0.0.1,1433'}
            'no-port' {$c.connection.server='sql.example.invalid'}
            'short-name' {$c.connection.server='sql,1433'}
            'tls-override' {$c.connection.trust_server_certificate=$true}
            multiple {$c.scope.authorized_databases=@('Synthetic_Exact','Other')}
            instance {$c.scope.allow_instance_wide_collection=$true}
            system {$c.scope.authorized_databases=@('master')}
            timeout {$c.execution.command_timeout_seconds=6}
        }
        $r=Invoke-MockRun (Get-MockFixture) -1 $c
        $r.Artifacts | Should -BeNullOrEmpty
        $r.Trace.Count | Should -Be 0
    }
    It 'honors <case> deadline and cancellation ties' -ForEach @(
        @{case='exact';status='COMPLETED';elapsed=20000;count=3},
        @{case='late';status='PARTIAL';elapsed=20000;count=3},
        @{case='deadline';status='PARTIAL';elapsed=20000;count=2},
        @{case='cancel-tie';status='FAILED';elapsed=20000;count=3}
    ) {
        $f=Get-MockFixture; $cancel=-1
        $f.Inventory.DelayMs=19400
        switch ($case) {
            late {$f.Inventory.DurationMs=301}
            deadline {$f.Inventory.DelayMs=19700}
            'cancel-tie' {$cancel=20000}
        }
        $r=Invoke-MockRun $f $cancel
        $r.Status | Should -BeExactly $status
        $r.ElapsedMs | Should -Be $elapsed
        $r.Trace.Count | Should -Be $count
        if ($case -ceq 'cancel-tie') {$r.Artifacts | Should -BeNullOrEmpty}
        else {(Test-AlphaVersionedMemoryInventory $r.Artifacts).Verified | Should -BeTrue}
    }
    It 'accepts compatibility level 160 without changing engine 17' {
        $f=Get-MockFixture;$f.Inventory.Rows[0][5]=[byte]160
        $r=Invoke-MockRun $f
        $r.Status | Should -BeExactly 'COMPLETED'
        $script:encoding.GetString($r.Artifacts['alpha_database_inventory.jsonl']) | Should -Match '"compatibility_level":160'
        $script:encoding.GetString($r.Artifacts['alpha_preflight.jsonl']) | Should -Match '"engine_major":17'
    }
    It 'preserves and accepts legacy <status> package bytes' -ForEach @(
        @{status='COMPLETED'},@{status='PARTIAL'},@{status='FAILED'}
    ) {
        $null=Invoke-MockRun (Get-MockFixture)
        $f=@{
          connection=@{status='OK';before_ms=0;elapsed_ms=100;database_name=$script:target;is_user_database=$true}
          'alpha.preflight'=@{status='OK';before_ms=0;elapsed_ms=200;rows=@(@{engine_major=16;engine_edition=3})}
          'alpha.database_inventory'=@{status='OK';before_ms=0;elapsed_ms=300;database_name=$script:target;is_user_database=$true;rows=@(@{compatibility_level=160;is_read_only=$true})}
          export='OK'
        }
        if ($status -ceq 'PARTIAL') {$f['alpha.database_inventory'].status='DENIED'}
        if ($status -ceq 'FAILED') {$f.connection.status='DENIED'}
        $old=Invoke-OfflineAlphaSimulation -ConfigurationPath $script:configPath -Fixture $f -RunId '5e8b1b94-9114-467c-9b18-50fa17fa5e20' -StartedAt '2026-01-02T03:04:05Z'
        $old.Status | Should -BeExactly $status
        $old.Finalized | Should -BeTrue
        $bytes=[ordered]@{}
        foreach ($name in $old.Artifacts.Keys) {$bytes[$name]=$script:encoding.GetBytes($old.Artifacts[$name])}
        $expected=ConvertFrom-Json -InputObject (Get-Content -Raw -LiteralPath (Join-Path $script:root 'tests/fixtures/alpha-v2-reference-digests.json')) -AsHashtable
        foreach ($name in $bytes.Keys) {
            [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes[$name])).ToLowerInvariant() | Should -BeExactly $expected['0.1.0'][$status][$name]
        }
        (Test-AlphaVersionedMemoryInventory $bytes).Verified | Should -BeTrue
    }
    It 'keeps the existing real execution assertion denied without output' {
        $null=Invoke-MockRun (Get-MockFixture)
        { Assert-CollectorExecutionAuthorized -Path $script:configPath } | Should -Throw
        Test-Path -LiteralPath $script:output | Should -BeFalse
    }
}

Describe 'Gate A deadline integrity regressions' {
    It 'refuses a COMPLETE inventory whose dispatch starts at the exact deadline' {
        $a=(Invoke-MockRun (Get-MockFixture)).Artifacts
        foreach ($name in @('manifest.json','alpha_preflight.jsonl','alpha_database_inventory.jsonl')) {
            $text=$script:encoding.GetString($a[$name])
            $text=$text.Replace('2026-01-02T03:04:05.3000000Z','2026-01-02T03:04:25.0000000Z')
            $text=$text.Replace('2026-01-02T03:04:05.6000000Z','2026-01-02T03:04:25.0000000Z')
            $a[$name]=$script:encoding.GetBytes($text)
        }
        $a['checksums.sha256']=Get-MockIndex $a
        $result=Test-AlphaVersionedMemoryInventory $a
        $result.Verified | Should -BeFalse
        $result.Reason | Should -BeExactly 'CONSISTENCY'
    }

    It 'refuses contradictory catalog binding before a delay consumes the deadline' {
        $fixture=Get-MockFixture
        $fixture.Inventory.CatalogBefore='Synthetic_Other'
        $fixture.Inventory.DelayMs=19700
        $r=Invoke-MockRun $fixture
        $r.Reason | Should -BeExactly 'BINDING'
        $r.MockPublicationConfirmed | Should -BeFalse
        $r.Artifacts | Should -BeNullOrEmpty
        ($r.Trace.Stage -join ',') | Should -BeExactly 'Connect,Preflight'
    }
}

Describe 'Gate A malformed read reply classification' {
    It 'refuses a <shape> <phase> envelope before dispatch' -ForEach @(
        @{ shape = 'null'; phase = 'Preflight'; elapsed = 100; trace = 'Connect' },
        @{ shape = 'incomplete'; phase = 'Preflight'; elapsed = 100; trace = 'Connect' },
        @{ shape = 'null'; phase = 'Inventory'; elapsed = 300; trace = 'Connect,Preflight' },
        @{ shape = 'incomplete'; phase = 'Inventory'; elapsed = 300; trace = 'Connect,Preflight' }
    ) {
        $fixture = Get-MockFixture
        if ($shape -ceq 'null') {
            $fixture[$phase] = $null
        } else {
            $fixture[$phase].Remove('CatalogAfter')
        }

        $result = Invoke-MockRun $fixture

        $result.Status | Should -BeExactly 'FAILED'
        $result.ElapsedMs | Should -Be $elapsed
        ($result.Trace.Stage -join ',') | Should -BeExactly $trace
        $result.Artifacts | Should -BeNullOrEmpty
        $result.MockReceipt | Should -BeNullOrEmpty
        $result.Finalized | Should -BeFalse
        $result.MockPublicationConfirmed | Should -BeFalse
        $result.SyntheticCollectionSucceeded | Should -BeFalse
        Test-Path -LiteralPath $script:output | Should -BeFalse
        $result.Reason | Should -BeExactly 'INVALID_RESPONSE'
    }
}

Describe 'Gate A read reply precedence matrix' {
    It '<phase> <case> preserves precedence, timing and publication boundaries' -ForEach @(
        @{phase='Preflight'; case='incomplete-getters'; reason='INVALID_RESPONSE'; status='FAILED'; elapsed=100; trace='Connect'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Preflight'; case='unknown-consistent'; reason='INVALID_RESPONSE'; status='FAILED'; elapsed=300; trace='Connect,Preflight'; receipt=$false; reads=1; sessionReads=0},
        @{phase='Preflight'; case='delayed-unknown-catalog'; reason='BINDING'; status='FAILED'; elapsed=841; trace='Connect,Preflight'; receipt=$false; reads=1; sessionReads=0},
        @{phase='Preflight'; case='delayed-ok-catalog'; reason='BINDING'; status='FAILED'; elapsed=841; trace='Connect,Preflight'; receipt=$false; reads=1; sessionReads=0},
        @{phase='Preflight'; case='delayed-unknown-session'; reason='BINDING'; status='FAILED'; elapsed=841; trace='Connect,Preflight'; receipt=$false; reads=0; sessionReads=2},
        @{phase='Preflight'; case='delayed-ok-session'; reason='BINDING'; status='FAILED'; elapsed=841; trace='Connect,Preflight'; receipt=$false; reads=0; sessionReads=2},
        @{phase='Preflight'; case='before-catalog-ok'; reason='BINDING'; status='FAILED'; elapsed=100; trace='Connect'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Preflight'; case='before-catalog-unknown'; reason='BINDING'; status='FAILED'; elapsed=100; trace='Connect'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Preflight'; case='before-session'; reason='BINDING'; status='FAILED'; elapsed=100; trace='Connect'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Preflight'; case='valid'; reason=$null; status='COMPLETED'; elapsed=600; trace='Connect,Preflight,Inventory'; receipt=$true; reads=1; sessionReads=0},
        @{phase='Preflight'; case='reported-timeout'; reason='TIMEOUT'; status='FAILED'; elapsed=300; trace='Connect,Preflight'; receipt=$true; reads=1; sessionReads=0},
        @{phase='Preflight'; case='exact'; reason='DEADLINE'; status='PARTIAL'; elapsed=20000; trace='Connect,Preflight'; receipt=$true; reads=1; sessionReads=0},
        @{phase='Preflight'; case='late'; reason='TIMEOUT'; status='FAILED'; elapsed=20000; trace='Connect,Preflight'; receipt=$true; reads=0; sessionReads=0},
        @{phase='Preflight'; case='expiry'; reason='DEADLINE'; status='FAILED'; elapsed=20000; trace='Connect'; receipt=$true; reads=0; sessionReads=0},
        @{phase='Preflight'; case='cancel-tie'; reason='CANCELLED'; status='FAILED'; elapsed=20000; trace='Connect,Preflight'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Preflight'; case='unexpected-overflow'; reason='INTERNAL_REFUSAL'; status='FAILED'; elapsed=300; trace='Connect,Preflight'; receipt=$false; reads=1; sessionReads=0},
        @{phase='Inventory'; case='incomplete-getters'; reason='INVALID_RESPONSE'; status='FAILED'; elapsed=300; trace='Connect,Preflight'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Inventory'; case='unknown-consistent'; reason='INVALID_RESPONSE'; status='FAILED'; elapsed=600; trace='Connect,Preflight,Inventory'; receipt=$false; reads=1; sessionReads=0},
        @{phase='Inventory'; case='delayed-unknown-catalog'; reason='BINDING'; status='FAILED'; elapsed=1141; trace='Connect,Preflight,Inventory'; receipt=$false; reads=1; sessionReads=0},
        @{phase='Inventory'; case='delayed-ok-catalog'; reason='BINDING'; status='FAILED'; elapsed=1141; trace='Connect,Preflight,Inventory'; receipt=$false; reads=1; sessionReads=0},
        @{phase='Inventory'; case='delayed-unknown-session'; reason='BINDING'; status='FAILED'; elapsed=1141; trace='Connect,Preflight,Inventory'; receipt=$false; reads=0; sessionReads=2},
        @{phase='Inventory'; case='delayed-ok-session'; reason='BINDING'; status='FAILED'; elapsed=1141; trace='Connect,Preflight,Inventory'; receipt=$false; reads=0; sessionReads=2},
        @{phase='Inventory'; case='before-catalog-ok'; reason='BINDING'; status='FAILED'; elapsed=300; trace='Connect,Preflight'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Inventory'; case='before-catalog-unknown'; reason='BINDING'; status='FAILED'; elapsed=300; trace='Connect,Preflight'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Inventory'; case='before-session'; reason='BINDING'; status='FAILED'; elapsed=300; trace='Connect,Preflight'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Inventory'; case='valid'; reason=$null; status='COMPLETED'; elapsed=600; trace='Connect,Preflight,Inventory'; receipt=$true; reads=1; sessionReads=0},
        @{phase='Inventory'; case='reported-timeout'; reason='TIMEOUT'; status='PARTIAL'; elapsed=600; trace='Connect,Preflight,Inventory'; receipt=$true; reads=1; sessionReads=0},
        @{phase='Inventory'; case='exact'; reason=$null; status='COMPLETED'; elapsed=20000; trace='Connect,Preflight,Inventory'; receipt=$true; reads=1; sessionReads=0},
        @{phase='Inventory'; case='late'; reason='TIMEOUT'; status='PARTIAL'; elapsed=20000; trace='Connect,Preflight,Inventory'; receipt=$true; reads=0; sessionReads=0},
        @{phase='Inventory'; case='expiry'; reason='DEADLINE'; status='PARTIAL'; elapsed=20000; trace='Connect,Preflight'; receipt=$true; reads=0; sessionReads=0},
        @{phase='Inventory'; case='cancel-tie'; reason='CANCELLED'; status='FAILED'; elapsed=20000; trace='Connect,Preflight,Inventory'; receipt=$false; reads=0; sessionReads=0},
        @{phase='Inventory'; case='unexpected-overflow'; reason='INTERNAL_REFUSAL'; status='FAILED'; elapsed=600; trace='Connect,Preflight,Inventory'; receipt=$false; reads=1; sessionReads=0}
    ) {
        $fixture = Get-MockFixture
        $reply = $fixture[$phase]
        $probe = @{ Catalog = 0; Session = 0 }
        $returnedCatalog = $script:target
        $cancel = -1
        $anchor = [DateTimeOffset]'2026-01-02T03:04:05Z'
        $phaseStart = if ($phase -ceq 'Preflight') { 100 } else { 300 }
        $lastDispatch = 20000 - $phaseStart

        switch -Wildcard ($case) {
            'incomplete-getters' {
                $reply.Remove('CatalogAfter')
                $sessionGetter = { $probe.Session++; 'SYNTHETIC_SESSION' }.GetNewClosure()
                Add-Member -InputObject $reply -MemberType ScriptProperty -Name Session -Value $sessionGetter -Force
            }
            'unknown-consistent' { $reply.Outcome = 'SYNTHETIC_UNKNOWN_OUTCOME' }
            'delayed-*' {
                $reply.DelayMs = 541
                if ($case -like '*-unknown-*') { $reply.Outcome = 'SYNTHETIC_UNKNOWN_OUTCOME' }
                if ($case -like '*-catalog') { $returnedCatalog = 'Synthetic_Other' }
                else {
                    $sessionGetter = {
                        $probe.Session++
                        if ($probe.Session -eq 1) { 'SYNTHETIC_SESSION' } else { 'SYNTHETIC_OTHER_SESSION' }
                    }.GetNewClosure()
                    Add-Member -InputObject $reply -MemberType ScriptProperty -Name Session -Value $sessionGetter -Force
                }
            }
            'before-*' {
                $reply.DelayMs = $lastDispatch
                if ($case -ceq 'before-session') { $reply.Session = 'SYNTHETIC_OTHER_SESSION' }
                else { $reply.CatalogBefore = 'Synthetic_Other' }
                if ($case -ceq 'before-catalog-unknown') { $reply.Outcome = 'SYNTHETIC_UNKNOWN_OUTCOME' }
            }
            'reported-timeout' { $reply.Outcome = 'TIMEOUT' }
            'exact' { $reply.DelayMs = $lastDispatch - $reply.DurationMs }
            'late' {
                $reply.DelayMs = $lastDispatch - $reply.DurationMs
                $reply.DurationMs++
                $reply.Outcome = 'SYNTHETIC_UNKNOWN_OUTCOME'
                $returnedCatalog = 'Synthetic_Other'
            }
            'expiry' {
                $reply.DelayMs = $lastDispatch
                $reply.Outcome = 'SYNTHETIC_UNKNOWN_OUTCOME'
                $returnedCatalog = 'Synthetic_Other'
            }
            'cancel-tie' {
                $reply.DelayMs = $lastDispatch - $reply.DurationMs
                $reply.Outcome = 'SYNTHETIC_UNKNOWN_OUTCOME'
                $returnedCatalog = 'Synthetic_Other'
                $cancel = 20000
            }
            'unexpected-overflow' { $anchor = [DateTimeOffset]::MaxValue.AddMilliseconds(1 - $elapsed) }
        }
        $catalogGetter = { $probe.Catalog++; $returnedCatalog }.GetNewClosure()
        Add-Member -InputObject $reply -MemberType ScriptProperty -Name CatalogAfter -Value $catalogGetter -Force

        $result = Invoke-MockRun $fixture -Cancel $cancel -Anchor $anchor

        $result.Status | Should -BeExactly $status
        if ($null -eq $reason) { $result.Reason | Should -BeNullOrEmpty }
        else { $result.Reason | Should -BeExactly $reason }
        $result.ElapsedMs | Should -Be $elapsed
        ($result.Trace.Stage -join ',') | Should -BeExactly $trace
        $result.Finalized | Should -BeFalse
        $result.MockPublicationConfirmed | Should -Be $receipt
        $result.SyntheticCollectionSucceeded | Should -Be ($status -ceq 'COMPLETED')
        $probe.Catalog | Should -Be $reads
        $probe.Session | Should -Be $sessionReads
        if ($receipt) {
            $result.MockReceipt.Kind | Should -BeExactly 'SYNTHETIC_ONLY'
            (Test-AlphaVersionedMemoryInventory $result.Artifacts).Verified | Should -BeTrue
        } else {
            $result.Artifacts | Should -BeNullOrEmpty
            $result.MockReceipt | Should -BeNullOrEmpty
        }
        Test-Path -LiteralPath $script:output | Should -BeFalse
    }
}
