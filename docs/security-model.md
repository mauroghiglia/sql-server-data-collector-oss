# Security model

## Trust boundaries

The operator controls the SQL endpoint, credentials, execution host and output destination. The collector is intended to run locally without automatic external transmission.

## Threats and controls

- Malicious or modified release: review source, verify release provenance and hashes.
- Excessive privileges: document module-specific minimum grants; never automatically elevate.
- Sensitive metadata exposure: minimize fields, restrict output access, review before sharing.
- Injection: parameterize values and safely quote validated identifiers.
- Resource exhaustion: bound scope, timeouts and query cost; test on representative workloads.
- Partial results: record failures and mark incomplete runs.

Read-only queries can still consume resources and expose sensitive metadata. These controls are design requirements pending implementation and testing.
