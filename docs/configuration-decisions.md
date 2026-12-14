# Configuration decisions

Mauro Ghiglia approved DEC-01 through DEC-18 for the pre-alpha Core Foundation on 14 December 2026. These decisions govern contract 0.3.0. Approval of a design does not establish runtime compatibility or release readiness.

| ID | Approved decision | Implementation status |
|---|---|---|
| DEC-01 | Adapt the five reviewed configuration components under Apache 2.0 after ownership confirmation. | Authorized. Public module, contract, synthetic examples, documentation and tests adapted. |
| DEC-02 | Introduce configuration version 0.3.0. | Only this version passes schema validation. |
| DEC-03 | Originally required PowerShell 7.5 or later. | Historical decision, superseded by DEC-19. |
| DEC-04 | Allow zero-scope inspection and deny execution. | Separate scope result and execution guard. |
| DEC-05 | Reject explicit selection combined with broad discovery. | Enforced by conditional schema rules. |
| DEC-06 | Preserve database identifiers and reject exact duplicates. | Ordinal comparison. SQL collation checks deferred. |
| DEC-07 | Retain numeric ranges. | Validated on input. Query enforcement pending. |
| DEC-08 | Bound input size, nesting and explicit database count. | Initial values and rationale in the [contract guide](configuration.md). |
| DEC-09 | Require absolute local output outside the repository. | Native syntax and repository checks implemented. Physical containment verification pending. |
| DEC-10 | Reject links, junctions and unsupported reparse points, including ancestors. | Checks existing components on classified paths. Isolated verification pending. |
| DEC-11 | Permit only verified local storage. | Reject recognized remote destinations. Execution fails closed when verification is incomplete. |
| DEC-12 | Keep import read-only. | No directory creation. Future preparation owns creation and access checks. |
| DEC-13 | Use a trusted packaged schema. | Module-relative location, no caller override or remote references. |
| DEC-14 | Allow Windows and SQL authentication with external credentials. | Mode names validated. No authentication implemented. |
| DEC-15 | Default to certificate validation. Require explicit override and sanitized evidence. | Explicit Boolean required. Override blocks execution pending approval and audit support. |
| DEC-16 | Retain provisional collection categories. | Four instance flags require independent instance permission. Registry pending. |
| DEC-17 | Use separate public schema, example, module, guide and test locations. | Implemented. Negative fixtures are generated in memory. |
| DEC-18 | Retain all 90 acceptance IDs. | [84 offline and six isolated](../tests/configuration-test-inventory.md). |

## Runtime amendment

| ID | Approved decision | Implementation status |
|---|---|---|
| DEC-19 | Mauro approved PowerShell 7.6 LTS as the minimum on 14 December 2026, superseding DEC-03. End-of-support releases are unsupported. | Module and test guards require 7.6. The existing hosted checks remain in place. The compatibility matrix pins 7.6.11 on Windows and Ubuntu. macOS validation is pending. |

The runtime decision preserves the 0.3.0 configuration contract. Use a supported stable version at or above the minimum and review the [CI pin maintenance procedure](testing-strategy.md) before changing the patch.

Mauro approved the 1 MiB input cap, eight container levels, 256 explicit databases, a pinned SHA-256 schema digest and rejection of parent traversal. The endpoint grammar has provisional approval pending SQL client integration. Changes affecting compatibility or authorization require owner review. The [migration assessment](configuration-migration-assessment.md) records remaining work.
