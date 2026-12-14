BeforeAll { . "$PSScriptRoot/Configuration.Helpers.ps1" }
Describe 'Endpoint and credential policy' {
    It 'CFG-CON-001 accepts <_> authentication without embedded credentials' -ForEach 'windows','sql' {
        $c = Get-TestConfiguration
        $c.connection.authentication = $_
        Test-CollectorConfiguration (ConvertTo-TestJson $c) | Should -BeTrue
    }
    It 'CFG-CON-002 rejects unsupported authentication' {
        $c = Get-TestConfiguration
        $c.connection.authentication = 'other'
        Assert-TestRejection $c
    }
    It 'CFG-CON-003 rejects empty and whitespace-only endpoints' {
        $c = Get-TestConfiguration
        foreach ($value in '', '   ') {
            $c.connection.server = $value
            Assert-TestRejection $c
        }
    }
    It 'CFG-CON-004 enforces 1 to 255 endpoint characters' {
        $c = Get-TestConfiguration
        foreach ($endpoint in 'a', ((('a'*63 + '.')*3) + ('b'*61) + ',1')) {
            $c.connection.server = $endpoint
            Test-CollectorConfiguration (ConvertTo-TestJson $c) | Should -BeTrue
        }
        $c.connection.server.Length | Should -Be 255
        $c.connection.server += '1'
        Assert-TestRejection $c
    }
    It 'CFG-CON-005 accepts supported endpoint forms without resolving them' {
        $c = Get-TestConfiguration
        foreach ($endpoint in 'localhost','host.example.invalid\INSTANCE_1','192.0.2.1,1433','[2001:db8::1],65535','tcp:host.example.invalid,1') {
            $c.connection.server = $endpoint
            Test-CollectorConfiguration (ConvertTo-TestJson $c) | Should -BeTrue
        }
    }
    It 'CFG-CON-006 rejects connection settings and ambiguous endpoints' {
        $c = Get-TestConfiguration
        foreach ($endpoint in 'host;Encrypt=False','Server=host','host,0','host,65536','host,001','192.0.2.256','a..b','user@host','host\name,14','[invalid]',' host','host/other') {
            $c.connection.server = $endpoint
            Assert-TestRejection $c
        }
    }
    It 'CFG-CON-007 rejects control characters' {
        $c = Get-TestConfiguration
        foreach ($code in 0,10,13,9) {
            $c.connection.server = 'host'+[char]$code
            Assert-TestRejection $c
        }
    }
    It 'CFG-CON-006 rejects noncanonical numeric hosts' {
        $c = Get-TestConfiguration
        foreach ($endpoint in '0x7f000001','127.1','0177.0.0.1','0x7f.0.0.1') {
            $c.connection.server = $endpoint
            Assert-TestRejection $c '*endpoint*'
        }
    }
    It 'CFG-CON-008 rejects credential properties in all objects' {
        $c = Get-TestConfiguration
        foreach ($section in @($c,$c.scope,$c.connection,$c.output,$c.collection,$c.execution)) {
            foreach ($key in 'password','credential') {
                $section[$key] = 'synthetic'
                Assert-TestRejection $c
                $section.Remove($key)
            }
        }
    }
    It 'CFG-CON-009 rejects inline identity tokens and connection strings' {
        $c = Get-TestConfiguration
        foreach ($key in 'username','access_token','connection_string') {
            $c.connection[$key] = 'synthetic'
            Assert-TestRejection $c
            $c.connection.Remove($key)
        }
    }
    It 'CFG-CON-010 rejects an encryption switch' {
        $c = Get-TestConfiguration
        $c.connection.encrypt = $false
        Assert-TestRejection $c
    }
    It 'CFG-CON-011 retains explicit override and blocks execution pending audit support' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        $c.connection.trust_server_certificate = $true
        $path = Write-TestConfiguration $c
        (Import-CollectorConfiguration $path).Configuration.connection.trust_server_certificate | Should -BeTrue
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw '*certificate*'
    }
    It 'CFG-CON-012 keeps rejected input out of returned diagnostics' {
        $c = Get-TestConfiguration
        $marker = [guid]::NewGuid().ToString()
        $c.connection.password = $marker
        foreach ($raw in @((ConvertTo-TestJson $c), ('{'+$marker))) {
            $messages = & { try { Test-CollectorConfiguration $raw -Verbose -Debug } catch { $_.Exception.Message } } *>&1
            $messages | Should -Not -BeNullOrEmpty
            ($messages | Out-String) | Should -Not -Match $marker
        }
    }
}

Describe 'Certificate and diagnostic regressions' {
    It 'CFG-CON-011 denies an unaudited override before output inspection' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        $c.connection.trust_server_certificate = $true
        $path = Write-TestConfiguration $c
        Mock Resolve-CollectorOutputPath -ModuleName Configuration { throw 'early inspection' }
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw '*certificate override*'
        Should -Invoke Resolve-CollectorOutputPath -ModuleName Configuration -Exactly -Times 0
    }
    It 'CFG-CON-012 requires a terminating error and sanitizes all emitted streams' {
        $marker = [guid]::NewGuid().ToString()
        $c = Get-TestConfiguration
        $c.connection.server = 'server;other=' + $marker
        $raw = ConvertTo-TestJson $c
        $events = & {
            try {
                Test-CollectorConfiguration $raw -Verbose -Debug
            } catch {
                $_.Exception.Message
            }
        } *>&1
        $events | Should -Contain 'Configuration schema validation failed.'
        ($events | Out-String) | Should -Not -Match $marker
    }
}
