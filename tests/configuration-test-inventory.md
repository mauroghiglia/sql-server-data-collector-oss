# Configuration acceptance inventory

All 90 approved IDs have Pester definitions. The first 84 run offline. The final six require independently provisioned, authorized fixtures. A definition or a mocked decision does not establish operating system security. Parameterized cases share their requirement ID and have distinct NUnit descriptions.

Implementation status is separate from results. Use the NUnit report from the actual run to confirm outcomes. See the [testing guide](README.md) and [fixture requirements](security/README.md).

## [Module import](unit/Configuration.Import.Tests.ps1)

| ID | Acceptance criteria | Implementation |
|---|---|---|
| CFG-IMP-001 | Import on a supported stable PowerShell runtime, minimum 7.6 LTS. Check the module, runner, dependency installer and isolated suite declarations against synthetic older and supported versions without running retired binaries. | Offline |
| CFG-IMP-002 | Export the five documented functions only. No caller-supplied schema parameter. | Offline |
| CFG-IMP-003 | Return typed configuration and separate grants. Preserve date-like database names as strings. | Offline |
| CFG-IMP-004 | Validates both examples and imports the native example with no grants. | Offline |
| CFG-IMP-005 | Rejects a missing input file. | Offline |
| CFG-IMP-006 | Rejects unreadable input without echoing its path. | Offline |
| CFG-IMP-007 | Fails closed when packaged schema is unavailable. | Offline |
| CFG-IMP-008 | Reject malformed and permissive replacement schemas. | Offline |
| CFG-IMP-009 | Loads the packaged schema independently of the working directory. | Offline |
| CFG-IMP-010 | Leaves the input untouched and creates no evidence or network requests. | Offline |

## [JSON and schema](unit/Configuration.Schema.Tests.ps1)

| ID | Acceptance criteria | Implementation |
|---|---|---|
| CFG-SCH-001 | Rejects malformed or extended JSON. | Offline |
| CFG-SCH-002 | Rejects empty input. | Offline |
| CFG-SCH-003 | Rejects a null root. | Offline |
| CFG-SCH-004 | Rejects array roots even with a single valid element. | Offline |
| CFG-SCH-005 | Rejects other versions. | Offline |
| CFG-SCH-006 | Rejects unsupported profiles. | Offline |
| CFG-SCH-007 | Requires every root key. | Offline |
| CFG-SCH-008 | Requires every nested property including ones with defaults. | Offline |
| CFG-SCH-009 | Rejects unknown root properties. | Offline |
| CFG-SCH-010 | Reject additional properties independently in connection, scope, execution, output and collection. | Offline |
| CFG-SCH-011 | Rejects incorrect types without conversion. | Offline |
| CFG-SCH-012 | Rejects null settings. | Offline |
| CFG-SCH-013 | Rejects identical duplicate root keys. | Offline |
| CFG-SCH-014 | Rejects duplicate nested authorization keys. | Offline |
| CFG-SCH-015 | Rejects case variants and equivalent escaped keys. | Offline |
| CFG-SCH-016 | Accept 1 MiB, reject larger inputs and more than eight container levels. Reject invalid UTF-8. | Offline |

## [Collection authorization](unit/Configuration.Authorization.Tests.ps1)

| ID | Acceptance criteria | Implementation |
|---|---|---|
| CFG-AUT-001 | Allows inspection but denies execution without scope. | Offline |
| CFG-AUT-002 | Preserves the explicit database list without discovery. | Offline |
| CFG-AUT-003 | Authorizes discovery only by opt-in. | Offline |
| CFG-AUT-004 | Grants instance scope without implicit database access. | Offline |
| CFG-AUT-005 | Grants database scope without instance access. | Offline |
| CFG-AUT-006 | Retains independent combined grants. | Offline |
| CFG-AUT-007 | Denies unauthorized include_instance_identifiers. | Offline |
| CFG-AUT-008 | Denies unauthorized include_server_services. | Offline |
| CFG-AUT-009 | Denies unauthorized include_server_configuration. | Offline |
| CFG-AUT-010 | Denies unauthorized include_system_information. | Offline |
| CFG-AUT-011 | Accepts optional categories with explicit instance permission. | Offline |
| CFG-AUT-012 | Reject discovery combined with explicit names at both schema and authorization boundaries. | Offline |
| CFG-AUT-013 | Reject missing or non-Boolean grants, command collisions and non-string database identifiers before they can change scope. | Offline |
| CFG-AUT-014 | Recheck the file and reject revoked scope before inspecting output. A valid grant must reach the storage gate. | Offline |

## [Database identifiers](unit/Configuration.Authorization.Tests.ps1)

| ID | Acceptance criteria | Implementation |
|---|---|---|
| CFG-DB-001 | Rejects empty names. | Offline |
| CFG-DB-002 | Rejects whitespace-only names. | Offline |
| CFG-DB-003 | Accepts 128 characters. | Offline |
| CFG-DB-004 | Rejects 129 characters. | Offline |
| CFG-DB-005 | Rejects exact duplicates. | Offline |
| CFG-DB-006 | Accept names differing only in case without merging, reordering or rewriting them. | Offline |
| CFG-DB-007 | Preserves Unicode punctuation and significant spaces. | Offline |
| CFG-DB-008 | Accepts 256 entries and rejects 257. | Offline |

## [Connection policy](unit/Configuration.Connection.Tests.ps1)

| ID | Acceptance criteria | Implementation |
|---|---|---|
| CFG-CON-001 | Accept both windows and sql authentication with external credentials only. | Offline |
| CFG-CON-002 | Rejects unsupported authentication. | Offline |
| CFG-CON-003 | Rejects empty and whitespace-only endpoints. | Offline |
| CFG-CON-004 | Enforces 1 to 255 endpoint characters. | Offline |
| CFG-CON-005 | Accept DNS, instance, port, TCP, IPv4 and bracketed IPv6 forms without resolution. | Offline |
| CFG-CON-006 | Reject connection settings, ambiguous endpoints and noncanonical numeric hosts. | Offline |
| CFG-CON-007 | Rejects control characters. | Offline |
| CFG-CON-008 | Rejects credential properties in all objects. | Offline |
| CFG-CON-009 | Rejects inline identity tokens and connection strings. | Offline |
| CFG-CON-010 | Rejects an encryption switch. | Offline |
| CFG-CON-011 | Retains explicit override and blocks execution pending audit support. | Offline |
| CFG-CON-012 | Keep the synthetic marker out of diagnostics on malformed input and schema failures. | Offline |

## [Limits](unit/Configuration.Limits.Tests.ps1)

| ID | Acceptance criteria | Implementation |
|---|---|---|
| CFG-LIM-001 | Accept connection timeout at 1 and 60. | Offline |
| CFG-LIM-002 | Reject connection timeout at zero, negative values and 61. | Offline |
| CFG-LIM-003 | Accept command timeout at 1 and 600. | Offline |
| CFG-LIM-004 | Reject command timeout at zero, negative values and 601. | Offline |
| CFG-LIM-005 | Accept history days at 1 and 365. | Offline |
| CFG-LIM-006 | Reject history days at zero, negative values and 366. | Offline |
| CFG-LIM-007 | Accept maximum rows at 1 and 100000. | Offline |
| CFG-LIM-008 | Reject maximum rows at zero, negative values and 100001. | Offline |
| CFG-LIM-009 | Reject fractional values in each of the four limit fields. | Offline |
| CFG-LIM-010 | Reject numeric strings, Boolean, null and omitted values for all four limits. | Offline |

## [Output paths](unit/Configuration.OutputPath.Tests.ps1)

| ID | Acceptance criteria | Implementation |
|---|---|---|
| CFG-PTH-001 | Accepts an absolute native directory. | Offline |
| CFG-PTH-002 | Rejects relative and provider paths. | Offline |
| CFG-PTH-003 | Rejects empty and whitespace-only paths. | Offline |
| CFG-PTH-004 | Rejects the native root. | Offline |
| CFG-PTH-005 | Rejects paths normalizing to the native root. | Offline |
| CFG-PTH-006 | Rejects UNC names before storage inspection. | Offline |
| CFG-PTH-007 | Rejects slash-prefixed network syntax before normalization. | Offline |
| CFG-PTH-008 | Rejects drive-relative names. | Offline |
| CFG-PTH-009 | Reject device and extended syntax, including reserved DOS aliases and alternate data streams. | Offline |
| CFG-PTH-010 | Normalizes safe segments and separators. | Offline |
| CFG-PTH-011 | Rejects the repository and descendants without prefix collisions. | Offline |
| CFG-PTH-012 | Rejects existing files as directories. | Offline |
| CFG-PTH-013 | Do not create a missing directory. Require the specific storage verification failure for missing, unknown or newly unsafe destinations. | Offline |
| CFG-PTH-014 | Is idempotent and preserves spaces within a component. | Offline |

## [Isolated filesystem acceptance](security/Configuration.Filesystem.Tests.ps1)

| ID | Acceptance criteria | Implementation |
|---|---|---|
| CFG-FS-001 | Rejects a symlink destination. | Isolated, unverified |
| CFG-FS-002 | Rejects a symlink ancestor. | Isolated, unverified |
| CFG-FS-003 | Rejects a junction or unsupported reparse point. | Isolated, unverified |
| CFG-FS-004 | Rejects mapped network storage. | Isolated, unverified |
| CFG-FS-005 | Distinguish local, remote and unknown mounts. Reject remote destinations and block unverified execution. | Isolated, unverified |
| CFG-FS-006 | Detect a real destination replacement after import and refuse execution on revalidation. | Isolated, unverified |
