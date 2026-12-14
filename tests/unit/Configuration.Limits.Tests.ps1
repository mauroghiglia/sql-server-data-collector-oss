BeforeAll { . "$PSScriptRoot/Configuration.Helpers.ps1" }
Describe 'Resource limits' -ForEach @(
    @{ Section='connection'; Key='connection_timeout_seconds'; Max=60; Good='CFG-LIM-001'; Bad='CFG-LIM-002' }
    @{ Section='execution'; Key='command_timeout_seconds'; Max=600; Good='CFG-LIM-003'; Bad='CFG-LIM-004' }
    @{ Section='collection'; Key='history_days'; Max=365; Good='CFG-LIM-005'; Bad='CFG-LIM-006' }
    @{ Section='collection'; Key='max_rows'; Max=100000; Good='CFG-LIM-007'; Bad='CFG-LIM-008' }
) {
    It '<Good> accepts both <Key> bounds' {
        $c = Get-TestConfiguration
        foreach ($value in 1,$Max) {
            $c[$Section][$Key] = $value
            Test-CollectorConfiguration (ConvertTo-TestJson $c) | Should -BeTrue
        }
    }
    It '<Bad> rejects zero negative and excessive <Key>' {
        $c = Get-TestConfiguration
        foreach ($value in 0,-1,($Max+1)) {
            $c[$Section][$Key] = $value
            Assert-TestRejection $c
        }
    }
    It 'CFG-LIM-009 rejects fractional <Key>' {
        $c = Get-TestConfiguration
        $c[$Section][$Key] = 1.5
        Assert-TestRejection $c
    }
    It 'CFG-LIM-010 rejects non-numeric or missing <Key>' {
        $c = Get-TestConfiguration
        foreach ($value in @('1',$true,$null)) {
            $c[$Section][$Key] = $value
            Assert-TestRejection $c
        }
        $c[$Section].Remove($Key)
        Assert-TestRejection $c
    }
}
