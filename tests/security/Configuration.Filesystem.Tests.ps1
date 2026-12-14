#Requires -Version 7.6
# Run only with explicitly authorized, operator-provisioned isolated fixtures.
param([hashtable]$Fixture)
Describe 'Isolated filesystem acceptance' -Skip:(-not $Fixture) {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot '../../src/powershell/modules/Configuration.psm1') -Force
        function Assert-StorageState($Path, $Expected) {
            $Path | Should -Not -BeNullOrEmpty
            InModuleScope Configuration -Parameters @{ Path=$Path; Expected=$Expected } {
                Get-OutputStorageState $Path | Should -Be $Expected
            }
        }
    }
    It 'CFG-FS-001 rejects a symlink destination' {
        Assert-StorageState $Fixture.Link 'Link'
        { Resolve-CollectorOutputPath $Fixture.Link } | Should -Throw '*storage*'
    }
    It 'CFG-FS-002 rejects a symlink ancestor' {
        Assert-StorageState $Fixture.LinkChild 'Link'
        { Resolve-CollectorOutputPath $Fixture.LinkChild } | Should -Throw '*storage*'
    }
    It 'CFG-FS-003 rejects a junction or unsupported reparse point' -Skip:(-not $IsWindows) {
        Assert-StorageState $Fixture.Junction 'Link'
        { Resolve-CollectorOutputPath $Fixture.Junction } | Should -Throw '*storage*'
    }
    It 'CFG-FS-004 rejects mapped network storage' -Skip:(-not $IsWindows) {
        Assert-StorageState $Fixture.Mapped 'Remote'
        { Resolve-CollectorOutputPath $Fixture.Mapped } | Should -Throw '*storage*'
    }
    It 'CFG-FS-005 distinguishes known local remote and unknown mounts' {
        Assert-StorageState $Fixture.Local 'Local'
        Assert-StorageState $Fixture.Remote 'Remote'
        Assert-StorageState $Fixture.Unknown 'Unknown'
        { Resolve-CollectorOutputPath $Fixture.Remote } | Should -Throw '*storage*'
        $view = Import-CollectorConfiguration $Fixture.UnknownConfig
        $view.Authorization.ScopeGranted | Should -BeTrue
        $view.Configuration.output.directory | Should -BeExactly $Fixture.Unknown
        { Assert-CollectorExecutionAuthorized $Fixture.UnknownConfig } | Should -Throw '*verified local output storage*'
    }
    It 'CFG-FS-006 refuses a destination changed after inspection' {
        $view = Import-CollectorConfiguration $Fixture.ChangeConfig
        $view.Authorization.ScopeGranted | Should -BeTrue
        $directory = $view.Configuration.output.directory
        Assert-StorageState $directory 'Local'
        # The isolated harness owns the change and restoration of its disposable fixture.
        try {
            & $Fixture.ReplaceWithLink
            Assert-StorageState $directory 'Link'
            { Assert-CollectorExecutionAuthorized $Fixture.ChangeConfig } | Should -Throw '*permitted local directory*'
        } finally { & $Fixture.RestoreDirectory }
    }
}
