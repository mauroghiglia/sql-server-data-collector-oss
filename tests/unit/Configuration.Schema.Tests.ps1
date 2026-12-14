BeforeAll { . "$PSScriptRoot/Configuration.Helpers.ps1" }
Describe 'Strict JSON contract' {
    It 'CFG-SCH-001 rejects malformed or extended JSON' {
        foreach ($raw in @('{', '{"broken":1,}', ('/*comment*/'+$exampleJson), ($exampleJson + '{}'))) {
            { Test-CollectorConfiguration $raw } | Should -Throw '*JSON*'
        }
    }
    It 'CFG-SCH-002 rejects empty input' {
        { Test-CollectorConfiguration '' } | Should -Throw
        { Test-CollectorConfiguration '  ' } | Should -Throw
    }
    It 'CFG-SCH-003 rejects a null root' {
        { Test-CollectorConfiguration 'null' } | Should -Throw
    }
    It 'CFG-SCH-004 rejects array roots even with a single valid element' {
        { Test-CollectorConfiguration "[$exampleJson]" } | Should -Throw
    }
    It 'CFG-SCH-005 rejects other versions' {
        $c = Get-TestConfiguration
        $c.configuration_version = '0.2.0'
        Assert-TestRejection $c '*schema*'
    }
    It 'CFG-SCH-006 rejects unsupported profiles' {
        $c = Get-TestConfiguration
        $c.profile = 'other'
        Assert-TestRejection $c '*schema*'
    }
    It 'CFG-SCH-007 requires every root key' {
        $c = Get-TestConfiguration
        foreach ($key in $c.Keys) {
            $copy = Get-TestConfiguration
            $copy.Remove($key)
            Assert-TestRejection $copy '*schema*'
        }
    }
    It 'CFG-SCH-008 requires every nested property including ones with defaults' {
        $c = Get-TestConfiguration
        foreach ($section in 'connection','scope','execution','collection','output') {
            foreach ($key in $c[$section].Keys) {
                $copy = Get-TestConfiguration
                $copy[$section].Remove($key)
                Assert-TestRejection $copy '*schema*'
            }
        }
    }
    It 'CFG-SCH-009 rejects unknown root properties' {
        $c = Get-TestConfiguration
        $c.extra = 1
        Assert-TestRejection $c '*schema*'
    }
    It 'CFG-SCH-010 rejects unknown properties in <_>' -ForEach 'connection','scope','execution','collection','output' {
        $c = Get-TestConfiguration
        $c[$_].extra = $false
        Assert-TestRejection $c '*schema*'
    }
    It 'CFG-SCH-011 rejects incorrect types without conversion' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = 'single'
        Assert-TestRejection $c
        $c.scope.authorized_databases = @(42)
        Assert-TestRejection $c
    }
    It 'CFG-SCH-012 rejects null settings' {
        $c = Get-TestConfiguration
        $c.connection.authentication = $null
        Assert-TestRejection $c
    }
    It 'CFG-SCH-013 rejects identical duplicate root keys' {
        $raw = $exampleJson -replace '"profile":','"profile":"health_snapshot","profile":'
        { Test-CollectorConfiguration $raw } | Should -Throw '*JSON*'
    }
    It 'CFG-SCH-014 rejects duplicate nested authorization keys' {
        $raw = $exampleJson -replace '"all_visible_user_databases":','"all_visible_user_databases":true,"all_visible_user_databases":'
        { Test-CollectorConfiguration $raw } | Should -Throw '*JSON*'
    }
    It 'CFG-SCH-015 rejects case variants and equivalent escaped keys' {
        foreach ($key in 'Profile','pro\u0066ile') {
            $raw = $exampleJson -replace '"profile":', ('"'+$key+'":"health_snapshot","profile":')
            { Test-CollectorConfiguration $raw } | Should -Throw '*JSON*'
        }
        { Test-CollectorConfiguration ($exampleJson.Replace('"profile"', '"Profile"')) } | Should -Throw '*schema*'
    }
    It 'CFG-SCH-016 bounds UTF-8 bytes and JSON container depth' {
        $c = Get-TestConfiguration
        $raw = ConvertTo-TestJson $c
        $exact = $raw + (' ' * (1MB - [Text.Encoding]::UTF8.GetByteCount($raw)))
        Test-CollectorConfiguration $exact | Should -BeTrue
        { Test-CollectorConfiguration ($exact+' ') } | Should -Throw '*size*'
        $path = Join-Path $TestDrive 'limit.json'
        [IO.File]::WriteAllText($path, $exact+' ')
        { Import-CollectorConfiguration $path } | Should -Throw '*size*'
        { Test-CollectorConfiguration (('['*9)+(']'*9)) } | Should -Throw '*JSON*'
        [IO.File]::WriteAllBytes($path,[byte[]](255,254,123))
        { Import-CollectorConfiguration $path } | Should -Throw
    }
}

Describe 'Strict JSON boundary regressions' {
    It 'CFG-SCH-016 measures multibyte UTF-8 bytes and counts the BOM in the file limit' {
        $c = Get-TestConfiguration
        $c.scope.authorized_databases = @(([string][char]0x4e2d)*10)
        $raw = ConvertTo-TestJson $c
        $exact = $raw + (' ' * (1MB - [Text.Encoding]::UTF8.GetByteCount($raw)))
        ($exact.Length + 1) | Should -BeLessThan 1MB
        { Test-CollectorConfiguration ($exact+' ') } | Should -Throw '*size*'
        $path = Join-Path $TestDrive 'bom.json'
        $encoding = [Text.UTF8Encoding]::new($true)
        [IO.File]::WriteAllText($path,$exact.Substring(0,$exact.Length-3),$encoding)
        (Import-CollectorConfiguration $path).Authorization.DatabaseAuthorized | Should -BeTrue
        [IO.File]::WriteAllText($path,$exact,$encoding)
        { Import-CollectorConfiguration $path } | Should -Throw '*size*'
    }
    It 'CFG-SCH-016 distinguishes the JSON depth bound from schema rejection' {
        $atLimit = '{"extra":' + ('{"x":'*7) + '1' + ('}'*8)
        $tooDeep = '{"extra":' + ('{"x":'*8) + '1' + ('}'*9)
        { Test-CollectorConfiguration $atLimit } | Should -Throw '*schema*'
        { Test-CollectorConfiguration $tooDeep } | Should -Throw '*JSON*'
    }
    It 'CFG-LIM-009 rejects exponent and decimal spelling of whole numbers' {
        foreach ($number in '1e1','10.0') {
            $raw = $exampleJson -replace '"max_rows":\s*10000', ('"max_rows":'+$number)
            { Test-CollectorConfiguration $raw } | Should -Throw '*JSON*'
        }
    }
    It 'CFG-SCH-015 preserves escaped names and exact distinct Unicode sequences' {
        $raw = $exampleJson.Replace('"profile"', '"pro\u0066ile"').Replace('"authorized_databases": []','"authorized_databases": ["\u0065\u0301","\u00e9"]')
        $path = Join-Path $TestDrive 'escaped.json'
        [IO.File]::WriteAllText($path,$raw)
        $names = (Import-CollectorConfiguration $path).Authorization.AuthorizedDatabases
        $names.Count | Should -Be 2
        $names[0].Length | Should -Be 2
        $names[1].Length | Should -Be 1
    }
}
