# Configuration migration assessment

Review date 14 December 2026. Scope is limited to the five approved configuration components. The project owner confirmed ownership and redistribution eligibility under Apache 2.0 before adaptation. This authorization covers no other source, assessment logic or customer material.

## Baseline and disposition

| Reviewed component | Observed behavior | Public adaptation |
|---|---|---|
| Draft 2020-12 schema | Version 0.2.0, closed objects, explicit grants, four category switches and bounded integers | [Version 0.3.0](../schemas/configuration/collector.config.0.3.0.schema.json) adds conditional authorization and a list cap. |
| Example | No effective scope, one platform-specific destination | [Synthetic examples](../config/) for Linux and Windows with no scope. |
| PowerShell module | Imported, validated and normalized settings, then discarded the authorization result | [Configuration module](../src/powershell/modules/Configuration.psm1) retains separate grants and guards execution. |
| Configuration guide | Required encrypted transport, external credentials and local output. Previously combined discovery with named selection. | [Public guide](configuration.md) explains the incompatible change to exclusive selection and deferred controls. |
| Manual smoke record | Eleven historical cases reported passing on one Windows environment | [Pester inventory](../tests/configuration-test-inventory.md) expands those scenarios. Historical results cannot establish public runtime support. |

The original configuration review assumed PowerShell 7.5. [DEC-19](configuration-decisions.md) superseded that baseline. The module now depends on a supported stable release of PowerShell 7.6 LTS or later, built-in JSON commands and .NET. Linux mount inspection reads the process mount table. Windows uses drive type and file attributes. No SQL driver, external validation service or third-party runtime module is needed. Tests use Pester 5.7.1 and PSScriptAnalyzer 1.24.0.

## Security findings and disposition

| Finding | Status and remaining evidence |
|---|---|
| CFG-SEC-01 and CFG-SEC-02 | Empty scope remains inspectable. The importer returns explicit grants. Execution reimports the configuration and rejects an empty scope. |
| CFG-SEC-03 | Endpoint grammar excludes connection strings. A future SQL client must use a builder, enforce encryption and validate the actual endpoint. |
| CFG-SEC-04 through CFG-SEC-06 | Absolute path, mount, drive and ancestor checks added. Locality, aliases, writability and resistance to directory replacement need isolated verification and secure preparation. |
| CFG-SEC-07 | The production schema path is fixed within the package. Package provenance remains a release responsibility. |
| CFG-SEC-08 | Scan decoded property names before conversion. Reject repeated and case-colliding keys. |
| CFG-SEC-09 | Reject blank names, paths and endpoints. Preserve meaningful identifier characters. |
| CFG-SEC-10 | Limit explicit lists to 256. Future discovery must bound actual workloads. |
| CFG-SEC-11 | Reject the package repository and descendants by normalized path. Physical aliases still require verification. |
| CFG-SEC-12 | Block certificate overrides at execution until approval and audit evidence exist. |
| CFG-SEC-13 | Controlled validation errors avoid echoing payloads. Future logs and evidence need independent review. |
| CFG-SEC-14 | Exact duplicate checks preserve case. Defer collation-sensitive resolution to SQL integration. |
| CFG-SEC-15 | Bound the initial read, UTF-8 bytes and JSON container depth. |

## Sequence and review gates

1. Ownership review, design approval and contract definition are complete.
2. Offline tests, the read-only configuration module and provisional storage checks are implemented.
3. Verify the pinned PowerShell 7.6.11 jobs on both required hosted platforms and run the isolated storage cases on authorized fixtures.
4. Review the [decision record](configuration-decisions.md) and contract before the module registry. Keep execution blocked until the execution and evidence components enforce secure preparation, actual permissions, limits, encrypted transport and revalidation at export.

The public module does not collect metadata. Production readiness and macOS support remain unverified.
