Describe 'Repository foundation' {
    It 'Contains required governance files' {
        $root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
        foreach ($name in @('README.md','LICENSE','SECURITY.md','CONTRIBUTING.md')) {
            Join-Path $root $name | Should -Exist
        }
    }
    It 'Contains required security documentation' {
        $root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
        foreach ($name in @('security-model.md','permissions.md','data-collection-policy.md')) {
            Join-Path (Join-Path $root 'docs') $name | Should -Exist
        }
    }
    It 'Declares pre-alpha status' {
        $root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
        Get-Content (Join-Path $root 'README.md') -Raw | Should -Match 'Pre-alpha'
    }
}
Describe 'PowerShell syntax' {
    It 'Parses every PowerShell source and test file without errors' {
        $root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
        $scripts = @(Get-ChildItem -Path $root -Recurse -File -Include '*.ps1','*.psm1','*.psd1')
        Join-Path $root 'src/powershell/modules/Configuration.psm1' | Should -Exist
        (Get-ChildItem (Join-Path $root 'src/powershell') -Recurse -File -Include '*.ps1','*.psm1').Count | Should -BeGreaterThan 0
        foreach ($script in $scripts) {
            $tokens = $null
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile($script.FullName,[ref]$tokens,[ref]$parseErrors)
            $parseErrors.Count | Should -Be 0 -Because $script.FullName
        }
    }
}
