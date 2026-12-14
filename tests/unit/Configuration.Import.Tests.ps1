BeforeAll { . "$PSScriptRoot/Configuration.Helpers.ps1" }
Describe 'Configuration import' {
    It 'CFG-IMP-001 imports on a supported runtime' {
        $PSVersionTable.PSVersion | Should -BeGreaterOrEqual ([version]'7.6')
        (Get-Module Configuration).Path | Should -Be $modulePath
    }
    It 'CFG-IMP-002 exposes only the approved configuration API' {
        $expected = 'Assert-CollectorExecutionAuthorized','Import-CollectorConfiguration','Resolve-CollectorOutputPath','Test-CollectionAuthorization','Test-CollectorConfiguration'
        (Get-Command -Module Configuration).Name | Sort-Object | Should -Be $expected
        foreach ($name in $expected) {
            (Get-Command $name).Parameters.Keys | Should -Not -Contain 'SchemaPath'
        }
    }
    It 'CFG-IMP-003 imports typed data and preserves timestamp-like identifiers' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('2026-01-02T03:04:05Z')
        $result = Import-CollectorConfiguration (Write-TestConfiguration $c)
        $result.Configuration.scope.authorized_databases[0] | Should -BeOfType string
        $result.Configuration.scope.authorized_databases[0] | Should -BeExactly $c.scope.authorized_databases[0]
        $result.Authorization.DatabaseAuthorized | Should -BeTrue
    }
    It 'CFG-IMP-004 validates both examples and imports the native example with no grants' {
        foreach ($os in 'linux','windows') {
            $raw = Get-Content (Join-Path $root "config/collector.config.example.$os.json") -Raw
            Test-Json -Json $raw -SchemaFile (Get-TestSchemaPath) | Should -BeTrue
            $sample = ConvertFrom-Json $raw -AsHashtable
            (Test-CollectionAuthorization $sample).ScopeGranted | Should -BeFalse
            $sample.connection.trust_server_certificate | Should -BeFalse
        }
        (Import-CollectorConfiguration $examplePath).Authorization.ScopeGranted | Should -BeFalse
    }
    It 'CFG-IMP-005 rejects a missing input file' {
        { Import-CollectorConfiguration (Join-Path $TestDrive 'absent') } | Should -Throw '*input*'
    }
    It 'CFG-IMP-006 rejects unreadable input without echoing its path' {
        $dir = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'synthetic-marker')
        $err = { Import-CollectorConfiguration $dir.FullName } | Should -Throw '*input*' -PassThru
        $err.Exception.Message | Should -Not -Match 'synthetic-marker'
    }
    It 'CFG-IMP-007 fails closed when packaged schema is unavailable' {
        Mock Get-PackagedSchema -ModuleName Configuration { throw 'unavailable' }
        { Import-CollectorConfiguration $examplePath } | Should -Throw '*schema*'
    }
    It 'CFG-IMP-008 fails closed on a malformed packaged schema' {
        Mock Get-PackagedSchema -ModuleName Configuration { '{' }
        { Import-CollectorConfiguration $examplePath } | Should -Throw '*schema*'
    }
    It 'CFG-IMP-008 refuses a permissive replacement schema' {
        Mock Get-PackagedSchema -ModuleName Configuration { '{}' }
        { Import-CollectorConfiguration $examplePath } | Should -Throw '*schema*'
    }
    It 'CFG-IMP-009 loads the packaged schema independently of the working directory' {
        Push-Location $TestDrive
        try {
            Set-Content -Path 'collector.config.0.3.0.schema.json' -Value '{}'
            (Import-CollectorConfiguration $examplePath).Configuration.configuration_version | Should -BeExactly '0.3.0'
            $c = Get-TestConfiguration
            $c.other = $true
            Assert-TestRejection $c '*schema*'
        } finally { Pop-Location }
    }
    It 'CFG-IMP-010 leaves the input untouched and creates no evidence or network requests' {
        $c = Get-TestConfiguration
        $path = Write-TestConfiguration $c
        $before = (Get-FileHash $path).Hash
        Mock Invoke-WebRequest -ModuleName Configuration { throw 'unexpected network' }
        $null = Import-CollectorConfiguration $path
        (Get-FileHash $path).Hash | Should -Be $before
        $c.output.directory | Should -Not -Exist
        Should -Invoke Invoke-WebRequest -ModuleName Configuration -Times 0 -Exactly
        Get-Content $modulePath -Raw | Should -Not -Match 'Invoke-Sqlcmd|SqlConnection|Invoke-RestMethod'
    }
}

Describe 'Import diagnostic boundaries' {
    It 'CFG-IMP-010 leaves no missing-destination error in session history on success' {
        $c = Get-TestConfiguration
        $marker = [guid]::NewGuid().ToString()
        $c.output.directory = Join-Path $TestDrive $marker
        $path = Write-TestConfiguration $c
        $null = Import-CollectorConfiguration $path
        @($global:Error | Where-Object { $_.Exception.Message.Contains($marker) }).Count | Should -Be 0
    }
    It 'CFG-IMP-005 avoids recording the missing input path in session history' {
        $marker = [guid]::NewGuid().ToString()
        $path = Join-Path $TestDrive $marker
        { Import-CollectorConfiguration $path } | Should -Throw '*input*'
        @($global:Error | Where-Object { $_.Exception.Message.Contains($marker) }).Count | Should -Be 0
    }
    It 'CFG-IMP-010 refuses a network input before resolving it' {
        { Import-CollectorConfiguration '//example.invalid/share/settings.json' } | Should -Throw '*input*'
    }
}

Describe 'DEC-19 runtime requirement' {
    It 'CFG-IMP-001 enforces the 7.6 floor in <_> without launching older runtimes' -ForEach @(
        'src/powershell/modules/Configuration.psm1'
        'tests/Run-Tests.ps1'
        'tests/Install-TestDependencies.ps1'
        'tests/security/Configuration.Filesystem.Tests.ps1'
    ) {
        $path = Join-Path $root $_
        $errorsFound = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$errorsFound)
        $errorsFound.Count | Should -Be 0
        $required = $ast.ScriptRequirements.RequiredPSVersion
        $required | Should -BeOfType ([version])
        [version]'7.5.13' | Should -BeLessThan $required
        [version]'7.6.0' | Should -BeGreaterOrEqual $required
        [version]'7.6.11' | Should -BeGreaterOrEqual $required
        [version]'7.7.1' | Should -BeGreaterOrEqual $required
    }
}
