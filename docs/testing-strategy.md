# Testing strategy

## Implemented offline coverage

Run the [offline suite](../tests/README.md) before review. Pester verifies required governance files, source presence, syntax, examples, validation, authorization, diagnostics and filesystem decisions. PSScriptAnalyzer warnings and errors fail the run. The [inventory](../tests/configuration-test-inventory.md) separates offline behavior from isolated acceptance. Keep versioned test evidence and report actual results for each runtime.

## Compatibility CI and pin maintenance

[DEC-19](configuration-decisions.md) sets the minimum to PowerShell 7.6 LTS. Use only vendor-supported stable releases. Microsoft lists [14 November 2028 as the end of support for the 7.6 line](https://learn.microsoft.com/en-us/powershell/scripting/install/powershell-support-lifecycle). End-of-support releases are excluded.

The [caller](../.github/workflows/tests.yml) retains the existing checks `powershell (windows-latest)` and `powershell (ubuntu-24.04)`. It checks the hosted version and calls the [compatibility workflow](../.github/workflows/powershell-compatibility.yml) for the same two operating systems with the approved [7.6.11 release](https://github.com/PowerShell/PowerShell/releases/tag/v7.6.11). This tests the minimum supported release line alongside the hosted runtime. A workflow definition alone provides no platform test result.

The compatibility jobs require stable 7.6 patch syntax, download official x64 archives to temporary runner storage, verify SHA-256 before extraction and check the exact executable version. The verified executable installs Pester 5.7.1 and PSScriptAnalyzer 1.24.0 and runs the full offline suite. All four jobs propagate failures and attempt to upload NUnit and analyzer reports even on failure. Pinned artifact names include both the OS and version to avoid collisions with hosted artifacts.

1. Before updating a pin, check the Microsoft lifecycle and [official release notes](https://github.com/PowerShell/PowerShell/releases). Confirm owner approval of the replacement. A runtime line change also requires reviewing the minimum and the compatibility workflow guard.
2. Compare published SHA-256 values for both x64 archives against GitHub release metadata and independently hashed downloads. Review the caller’s three literal inputs together. Never derive the expected digest from the archive during the job.
3. Validate both workflows with actionlint. Check the embedded PowerShell syntax, failure handling and exact runtime. Preserve the existing hosted matrix and job names. Do not pass credentials or inherit secrets.
4. After an authorized pull request runs, review all four logs and artifacts. Confirm the runtime, all 84 offline IDs, unit results, static analysis and report completeness. Keep branch protection changes separate.

## Acceptance still required

Run [filesystem acceptance](../tests/security/README.md) only on authorized isolated fixtures. Test native links, mounted storage, path replacement and physical repository containment. Simulated decisions do not establish filesystem security.

Future integration tests require isolated synthetic SQL Server instances. Cover authentication failure, permission denial, identifier escaping, database scope, empty results, timeouts, row limits, partial exports, schema conformance and output integrity. Verify no persistent database modifications or unexpected outbound connections. Measure query duration and resource impact on representative workloads. Record exact engine and runtime versions.

Releases require passing documented acceptance tests and independent review of unresolved security findings.
