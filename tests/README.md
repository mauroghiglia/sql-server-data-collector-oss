# Automated testing

Requirements: PowerShell 7.2 or later, Pester 5.7.1 and PSScriptAnalyzer 1.24.0.

From the repository root:

```powershell
./tests/Install-TestDependencies.ps1
./tests/Run-Tests.ps1 -Suite All
```

Dependency installation requires network access to PowerShell Gallery. The current tests require no SQL connection. All runs static analysis and unit tests only; Integration and Security are explicitly rejected until implemented.

Reports are written to tests/reports/ by default: analysis.json and unit.xml (NUnit). Exit code 0 indicates success; nonzero indicates failure. GitHub Actions runs the same offline suite on pushes and pull requests and uploads reports.

Initial tests cover repository governance files and PowerShell parsing, not collector behavior. Never use production databases or customer data for testing.
