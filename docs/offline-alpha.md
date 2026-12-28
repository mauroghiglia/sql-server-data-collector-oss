# Offline Alpha simulation

The candidate supports a synthetic end-to-end replay for one explicitly
authorized database. The configuration input is still 0.3.0 with
`profile: health_snapshot`. The output is a separate
`oss-collector-alpha/0.1.0` package under `database-inventory-alpha` and
registry 0.1.0. It is unsuitable for intake by the full Health Snapshot
collector contract.

The offline simulation entry point is `Invoke-OfflineAlphaSimulation` in
`src/powershell/modules/OfflineAlpha.psm1`. Its transport is a caller-provided
data fixture. It has no provider callback, connector, SQL execution path or
filesystem exporter. The configured output path is inspected by the
existing read-only foundation, and no artifacts are written to it. The
existing real execution guard remains closed.

## Mocked flow

1. Inspect the 0.3.0 configuration using the foundation. The simulation
   requires one literal user database name, with discovery, instance scope,
   optional flags and certificate override disabled. Connection and command
   timeouts must each be at most five seconds. The broader 0.3.0 schema is
   unchanged. History and query-statistics settings have no corresponding
   module in this profile.
2. Run one synthetic connection attempt and then at most two serial mock
   operations. The exact ordinal target name and mock user-database
   classification are checked for connection and inventory. The target and
   endpoint never appear in the evidence. Preflight accepts only engine
   major 16 and edition 3. Inventory accepts only the approved compatibility
   levels and Boolean read-only field.
3. Use the fixture's elapsed time to enforce the configured timeouts and
   the 20-second scheduling deadline. An operation is capped at the smaller
   of its configured timeout and the remaining budget. A cancellation token
   can stop scheduling. This simulated model makes no claim about real clock
   precision or driver interruption.
4. Stage two JSONL datasets, the manifest and the SHA-256 index in memory.
   Each dataset accepts at most one row and holds at most 4 KiB of UTF-8.
   The finalized inventory is capped at 64 KiB including the checksum index.
   The index covers both datasets and the manifest. The manifest declares
   all four artifact names. Schemas close the evidence and manifest shapes.

The fixture keys are `connection`, `alpha.preflight`,
`alpha.database_inventory`, and `export`. Each mock operation has
`before_ms`, `elapsed_ms` and `status`. Connection and inventory also have
`database_name` and `is_user_database` on success. A result operation
supplies a `rows` array. The export outcome `OK` permits in-memory
finalization. Other export outcomes return an incomplete FAILED result
without artifacts. See the [synthetic test cases](../tests/unit/Alpha.Offline.Tests.ps1)
for fixture shapes and expected outcomes.

A finalized FAILED package records a failure before accepted preflight and
contains empty datasets. A finalized PARTIAL package retains only the
accepted preflight row. An invalid scope, unsupported target, denial,
timeout or hidden metadata does not produce a fabricated database row or
conclusion about whether a database exists. The operation trace and
top-level completion flag are separate from the finalized package.

## Offline validation and approval gates

From the repository root, run `tests/Run-Tests.ps1 -Suite All` using the
installed Pester and PSScriptAnalyzer versions. Use the reviewed offline
guard for a socket-denied run. The existing runner checks all 84 foundation
acceptance IDs. It includes the Alpha mock tests and writes machine-readable
reports to the selected report directory.

Independent QA must review the fixed registry, schemas, exact target
checks, simulated limits, evidence fields, checksums and failure states.
Secure local storage and the six isolated filesystem controls need separate
approval and execution. Real provider selection and licensing, encrypted
transport and authentication, least privilege and platform or SQL version
qualification need their own staged decisions. The Engine 16/Edition 3
fixture is a functional assumption. It qualifies no actual target or
platform.
