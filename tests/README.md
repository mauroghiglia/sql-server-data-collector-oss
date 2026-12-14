# Automated testing

Use a supported stable release of PowerShell 7.6 LTS or later with Pester 5.7.1 and PSScriptAnalyzer 1.24.0. From the repository root, install missing test dependencies only when PowerShell Gallery access is permitted.

```powershell
./tests/Install-TestDependencies.ps1
```

With those versions installed, run the offline suite.

```powershell
./tests/Run-Tests.ps1 -Suite All
```

`All` runs `Static` and `Unit`. Neither requires SQL Server. Static analysis reports warnings and errors and fails on either. Pester runs only the unit directory and fails on any non-passing case, missing approved offline ID or incomplete inventory. A nonzero process exit code indicates failure.

Reports default to ignored `tests/reports/analysis.json` and `tests/reports/unit.xml` (NUnit). Use `-ReportDirectory` for separate runs. Treat reports as internal evidence because NUnit can include host information and local paths. Never publish raw local reports or real configurations in issues.

Review the [90 approved IDs](configuration-test-inventory.md). Offline coverage includes repository governance, source presence, syntax, strict input validation, native path checks and simulated storage decisions. Pester expands some IDs into multiple test cases. The six [isolated acceptance cases](security/README.md) stay outside offline discovery. The general runner rejects `Integration` and `Security` to avoid unauthorized execution.

## Continuous integration

The [workflow](../.github/workflows/tests.yml) runs the offline suite on pushes, pull requests and manual dispatch using hosted PowerShell on Windows and Ubuntu 24.04. Each job uploads its own reports. The two additional [compatibility jobs](../.github/workflows/powershell-compatibility.yml) use PowerShell 7.6.11 on the same operating systems. Both matrices run the complete offline suite. The compatibility artifacts include the OS and version. See [pin maintenance](../docs/testing-strategy.md).

## Contribution workflow

Create a topic branch from the latest main, run the offline suite locally, then use an authorized push and pull request. Keep the branch up to date. Keep the existing required Windows and Ubuntu checks and review both pinned compatibility results before merging. Review changes and limitations. Do not push directly to main or bypass failing checks.
