BeforeAll { . "$PSScriptRoot/Configuration.Helpers.ps1" }
Describe 'Collection scope' {
    It 'CFG-AUT-001 allows inspection but denies execution without scope' {
        $c = Get-TestConfiguration
        $path = Write-TestConfiguration $c
        $result = Import-CollectorConfiguration $path
        $result.Authorization.ScopeGranted | Should -BeFalse
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw '*scope*'
    }
    It 'CFG-AUT-002 preserves the explicit database list without discovery' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('One','Two')
        $grant = Test-CollectionAuthorization $c
        $grant.AuthorizedDatabases | Should -BeExactly @('One','Two')
        $grant.AllVisibleUserDatabases | Should -BeFalse
        $grant.DatabaseAuthorized | Should -BeTrue
    }
    It 'CFG-AUT-003 authorizes discovery only by opt-in' {
        $c = Get-TestConfiguration
        (Test-CollectionAuthorization $c).AllVisibleUserDatabases | Should -BeFalse
        $c.scope.all_visible_user_databases = $true
        $grant = Test-CollectionAuthorization $c
        $grant.AllVisibleUserDatabases | Should -BeTrue
        $grant.DatabaseAuthorized | Should -BeTrue
    }
    It 'CFG-AUT-004 grants instance scope without implicit database access' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        $grant = Test-CollectionAuthorization $c
        $grant.DatabaseAuthorized | Should -BeFalse
        $grant.InstanceAuthorized | Should -BeTrue
    }
    It 'CFG-AUT-005 grants database scope without instance access' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('One')
        (Test-CollectionAuthorization $c).InstanceAuthorized | Should -BeFalse
    }
    It 'CFG-AUT-006 retains independent combined grants' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        $c.scope.authorized_databases = @('One')
        $grant = (Import-CollectorConfiguration (Write-TestConfiguration $c)).Authorization
        $grant.InstanceAuthorized | Should -BeTrue
        $grant.DatabaseAuthorized | Should -BeTrue
        $grant.ScopeGranted | Should -BeTrue
    }
    It '<Id> denies unauthorized <Flag>' -ForEach @(
        @{ Id='CFG-AUT-007'; Flag='include_instance_identifiers' }
        @{ Id='CFG-AUT-008'; Flag='include_server_services' }
        @{ Id='CFG-AUT-009'; Flag='include_server_configuration' }
        @{ Id='CFG-AUT-010'; Flag='include_system_information' }
    ) {
        $c = Get-TestConfiguration
        $c.collection[$Flag] = $true
        $c.scope.all_visible_user_databases = $true
        Assert-TestRejection $c
        { Test-CollectionAuthorization $c } | Should -Throw
        Test-Json -Json (ConvertTo-TestJson $c) -SchemaFile (Get-TestSchemaPath) -ErrorAction SilentlyContinue | Should -BeFalse
    }
    It 'CFG-AUT-011 accepts optional categories with explicit instance permission' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        foreach ($key in @($c.collection.Keys) -like 'include_*') { $c.collection[$key] = $true }
        Test-CollectorConfiguration (ConvertTo-TestJson $c) | Should -BeTrue
    }
    It 'CFG-AUT-012 rejects broad discovery with any explicit selection' {
        $c = Get-TestConfiguration
        $c.scope.all_visible_user_databases = $true
        $c.scope.authorized_databases = @('One')
        Assert-TestRejection $c
        { Test-CollectionAuthorization $c } | Should -Throw
        Test-Json -Json (ConvertTo-TestJson $c) -SchemaFile (Get-TestSchemaPath) -ErrorAction SilentlyContinue | Should -BeFalse
    }
    It 'CFG-AUT-013 rejects missing or non-Boolean grants without coercion' {
        $c = Get-TestConfiguration
        foreach ($value in @('false',1,$null)) {
            $c.scope.allow_instance_wide_collection = $value
            { Test-CollectionAuthorization $c } | Should -Throw
            Assert-TestRejection $c
        }
        $c.scope.Remove('allow_instance_wide_collection')
        { Test-CollectionAuthorization $c } | Should -Throw
    }
    It 'CFG-AUT-014 revalidates the input and stops before execution preparation' {
        $c = Get-TestConfiguration
        $path = Write-TestConfiguration $c
        $view = Import-CollectorConfiguration $path
        $view.Authorization.ScopeGranted = $true
        Mock Assert-OutputStorage -ModuleName Configuration { throw 'unexpected preparation' }
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw '*scope*'
        Should -Invoke Assert-OutputStorage -ModuleName Configuration -Times 0 -Exactly
    }
}
Describe 'Identifiers' {
    It 'CFG-DB-001 rejects empty names' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('')
        Assert-TestRejection $c
    }
    It 'CFG-DB-002 rejects whitespace-only names' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('  ')
        Assert-TestRejection $c
    }
    It 'CFG-DB-003 accepts 128 characters' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @(('a'*128))
        Test-CollectorConfiguration (ConvertTo-TestJson $c) | Should -BeTrue
    }
    It 'CFG-DB-004 rejects 129 characters' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @(('a'*129))
        Assert-TestRejection $c
    }
    It 'CFG-DB-005 rejects exact duplicates' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('One','One')
        Assert-TestRejection $c
    }
    It 'CFG-DB-006 preserves differences in case' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('One','one')
        (Test-CollectionAuthorization $c).AuthorizedDatabases | Should -BeExactly @('One','one')
    }
    It 'CFG-DB-007 preserves Unicode punctuation and significant spaces' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @(" Café ] ' ; ","資料庫","A", "A ")
        $view = Import-CollectorConfiguration (Write-TestConfiguration $c)
        $view.Authorization.AuthorizedDatabases | Should -BeExactly $c.scope.authorized_databases
    }
    It 'CFG-DB-008 accepts 256 entries and rejects 257' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @(1..256 | ForEach-Object { "synthetic$_" })
        Test-CollectorConfiguration (ConvertTo-TestJson $c) | Should -BeTrue
        $c.scope.authorized_databases += 'overflow'
        Assert-TestRejection $c
    }
}

Describe 'Authorization boundary regressions' {
    It 'CFG-AUT-013 rejects non-string database identifiers before serialization' {
        foreach ($value in @([datetime]'2026-01-01', [guid]::Empty, [char]'a')) {
            $c = Get-TestConfiguration
            $c.scope.authorized_databases = @($value)
            { Test-CollectionAuthorization $c } | Should -Throw '*configuration*'
        }
    }
    It 'CFG-AUT-013 rejects string flags even if an unqualified JSON validator returns true' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = 'false'
        InModuleScope Configuration -Parameters @{ Data=$c } {
            Set-Item Function:local:Test-Json { $true }
            { Test-CollectionAuthorization $Data } | Should -Throw '*schema*'
        }
    }
    It 'CFG-AUT-014 rejects scope revoked on disk before any output inspection' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('One')
        $path = Write-TestConfiguration $c
        (Import-CollectorConfiguration $path).Authorization.ScopeGranted | Should -BeTrue
        $c.scope.authorized_databases = @()
        $null = Write-TestConfiguration $c
        Mock Resolve-CollectorOutputPath -ModuleName Configuration { throw 'early inspection' }
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw '*scope*'
        Should -Invoke Resolve-CollectorOutputPath -ModuleName Configuration -Exactly -Times 0
    }
    It 'CFG-AUT-014 reaches storage only with a real scope grant' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @('One')
        $path = Write-TestConfiguration $c
        Mock Assert-OutputStorage -ModuleName Configuration { throw 'reached storage check' }
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw 'reached storage check'
        Should -Invoke Assert-OutputStorage -ModuleName Configuration -Exactly -Times 1
    }
}
