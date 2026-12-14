BeforeAll { . "$PSScriptRoot/Configuration.Helpers.ps1" }
Describe 'Native path checks' {
    It 'CFG-PTH-001 accepts an absolute native directory' {
        (Resolve-CollectorOutputPath $TestDrive) | Should -BeExactly ([IO.Path]::GetFullPath($TestDrive))
    }
    It 'CFG-PTH-002 rejects relative and provider paths' {
        foreach ($path in '.','./local','FileSystem::local','~/evidence') {
            { Resolve-CollectorOutputPath $path } | Should -Throw
        }
    }
    It 'CFG-PTH-003 rejects empty and whitespace-only paths' {
        { Resolve-CollectorOutputPath '' } | Should -Throw
        { Resolve-CollectorOutputPath '  ' } | Should -Throw
    }
    It 'CFG-PTH-004 rejects the native root' {
        { Resolve-CollectorOutputPath ([IO.Path]::GetPathRoot($TestDrive)) } | Should -Throw '*root*'
    }
    It 'CFG-PTH-005 rejects paths normalizing to the native root' {
        $path = [IO.Path]::Combine([IO.Path]::GetPathRoot($TestDrive),'child','..')
        { Resolve-CollectorOutputPath $path } | Should -Throw
    }
    It 'CFG-PTH-006 rejects UNC names before storage inspection' {
        Mock Get-OutputStorageState -ModuleName Configuration { throw 'unsafe probe' }
        { Resolve-CollectorOutputPath '\\example.invalid\share\output' } | Should -Throw '*network*'
        Should -Invoke Get-OutputStorageState -ModuleName Configuration -Exactly -Times 0
    }
    It 'CFG-PTH-007 rejects slash-prefixed network syntax before normalization' {
        { Resolve-CollectorOutputPath '//example.invalid/share' } | Should -Throw '*network*'
    }
    It 'CFG-PTH-008 rejects drive-relative names' {
        { Resolve-CollectorOutputPath 'C:evidence' } | Should -Throw
    }
    It 'CFG-PTH-009 rejects device and extended syntax' {
        foreach ($path in '\\.\device','\\?\C:\evidence','\\?\UNC\example.invalid\share') {
            { Resolve-CollectorOutputPath $path } | Should -Throw
        }
    }
    It 'CFG-PTH-010 normalizes safe segments and separators' {
        Resolve-CollectorOutputPath "$TestDrive//./local" | Should -BeExactly (Join-Path $TestDrive 'local')
    }
    It 'CFG-PTH-011 rejects the repository and descendants without prefix collisions' {
        { Resolve-CollectorOutputPath $root } | Should -Throw '*repository*'
        { Resolve-CollectorOutputPath (Join-Path $root './tests') } | Should -Throw '*repository*'
        Resolve-CollectorOutputPath "$root-sibling" | Should -BeExactly "$root-sibling"
    }
    It 'CFG-PTH-012 rejects existing files as directories' {
        $item = New-Item -ItemType File -Path (Join-Path $TestDrive 'plain')
        { Resolve-CollectorOutputPath $item.FullName } | Should -Throw '*directory*'
    }
    It 'CFG-PTH-013 allows inspection of missing paths but refuses unprepared execution' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        $path = Write-TestConfiguration $c
        $null = Import-CollectorConfiguration $path
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw '*verified local output storage*'
        $c.output.directory | Should -Not -Exist
    }
    It 'CFG-PTH-014 is idempotent and preserves spaces within a component' {
        $resolved = Resolve-CollectorOutputPath "$TestDrive/./space here"
        Resolve-CollectorOutputPath $resolved | Should -BeExactly $resolved
    }
}
Describe 'Storage policy with simulated platform evidence' {
    It 'denies <State> storage before execution' -ForEach @(
        @{ State='Link' },@{ State='Remote' },@{ State='Unknown' },@{ State='Missing' },@{ State='File' },@{ State='Local' }
    ) {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        $path = Write-TestConfiguration $c
        Mock Get-OutputStorageState -ModuleName Configuration { $State }
        $expected = switch ($State) {
            'Local' { '*securely opened*' }
            'Unknown' { '*verified local*' }
            'Missing' { '*verified local*' }
            default { '*permitted local directory*' }
        }
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw $expected
        Should -Invoke Get-OutputStorageState -ModuleName Configuration
    }
    It 'rejects newly unsafe state during a separate preparation check' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        $path = Write-TestConfiguration $c
        Mock Get-OutputStorageState -ModuleName Configuration { 'Local' }
        $null = Import-CollectorConfiguration $path
        Mock Get-OutputStorageState -ModuleName Configuration { 'Link' }
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw '*permitted local directory*'
    }
    It 'classifies mount boundaries without touching destinations' {
        InModuleScope Configuration {
            $lines = @(
                '1 0 8:1 / / rw - ext4 /dev/example rw'
                '2 1 0:1 / /remote rw - nfs synthetic rw'
                '3 1 0:2 / /local\040space rw - xfs synthetic rw'
                '4 1 0:3 / /mystery rw - other synthetic rw'
                '5 1 8:2 /sub /alias rw - ext4 synthetic rw'
            )
            Get-LinuxMountState '/remote/child' $lines | Should -Be 'Remote'
            Get-LinuxMountState '/remote-sibling' $lines | Should -Be 'Local'
            Get-LinuxMountState '/local space' $lines | Should -Be 'Root'
            Get-LinuxMountState '/local space/subdir' $lines | Should -Be 'Local'
            Get-LinuxMountState '/mystery/child' $lines | Should -Be 'Unknown'
            Get-LinuxMountState '/alias/child' $lines | Should -Be 'Unknown'
            Get-LinuxMountState '/child' @('invalid') | Should -Be 'Unknown'
        }
    }
}

Describe 'Portable storage checks' {
    It 'CFG-PTH-009 denies Windows DOS device aliases before filesystem access' {
        InModuleScope Configuration {
            $paths = @('C:\CONIN$', 'C:\CONOUT$', 'C:\folder\NUL .txt', 'C:\com1.log',
                ('C:\LPT' + [char]0xb2 + '.log'), ('C:\COM' + [char]0xb9),
                'C:\a\b:stream', 'C:\trailing.\child', 'C:\trailing \child')
            foreach ($value in $paths) {
                { Assert-WindowsDirectorySyntax $value } | Should -Throw '*Invalid Windows output directory*'
            }
            foreach ($value in 'C:\local\COM10','D:/./valid','C:\Data Files\result') {
                { Assert-WindowsDirectorySyntax $value } | Should -Not -Throw
            }
        }
    }
    It 'CFG-PTH-005 rejects parent traversal even if the result is below a valid root' {
        Mock Get-OutputStorageState -ModuleName Configuration { throw 'early inspection' }
        { Resolve-CollectorOutputPath "$TestDrive/one/../two" } | Should -Throw '*absolute output*'
        Should -Invoke Get-OutputStorageState -ModuleName Configuration -Exactly -Times 0
    }
    It 'CFG-PTH-013 refuses unclassified storage without probing its components' {
        InModuleScope Configuration {
            Mock Get-VolumeState { 'Unknown' }
            Mock Get-ComponentState { throw 'unsafe inspection' }
            { Assert-OutputStorage 'synthetic' } | Should -Throw '*verified local output storage*'
            Should -Invoke Get-ComponentState -Times 0 -Exactly
        }
    }
    It 'CFG-PTH-006 refuses remote storage without probing its components' {
        InModuleScope Configuration {
            Mock Get-VolumeState { 'Remote' }
            Mock Get-ComponentState { throw 'unsafe inspection' }
            Get-OutputStorageState 'synthetic' | Should -BeExactly 'Remote'
            Should -Invoke Get-ComponentState -Times 0 -Exactly
        }
    }
    It 'CFG-PTH-013 distinguishes a change during reinspection from the final unconditional block' {
        $c = Get-TestConfiguration
        $c.scope.allow_instance_wide_collection = $true
        $path = Write-TestConfiguration $c
        $states = [Collections.Generic.Queue[string]]::new()
        $states.Enqueue('Local')
        $states.Enqueue('Link')
        Mock Get-OutputStorageState -ModuleName Configuration { $states.Dequeue() }
        { Assert-CollectorExecutionAuthorized $path } | Should -Throw '*verified local output storage*'
        Should -Invoke Get-OutputStorageState -ModuleName Configuration -Times 2 -Exactly
    }
}
