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

## Continuous integration

The `Collector tests` workflow runs the offline suite on `windows-latest` and `ubuntu-24.04`. Each job publishes its own `powershell-test-reports-<os>` artifact. Both jobs must pass before merging a pull request into `main`.

## Contribution workflow

Create a topic branch from the latest `main`, run the offline suite locally, push the branch, and open a pull request. Keep the branch up to date with `main` and wait for both required GitHub Actions checks. Do not push directly to `main` or bypass failing checks. Review the changes before merging.
