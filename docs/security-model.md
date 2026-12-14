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

Read-only queries can still consume resources and expose sensitive metadata. SQL controls and package handling remain design requirements pending implementation and testing.

## Configuration boundary

The [configuration module](configuration.md) reads trusted local input, rejects duplicate and unknown properties, constrains endpoints and resource settings, and returns separate scope decisions. Use a reviewed package including its bundled schema. Keep credentials external. Encryption is mandatory for future SQL connections. Certificate validation overrides require explicit approval and a sanitized audit record. No connection code exists here.

Use only trusted, regular local configuration files. Recognized network paths and remote input volumes are rejected before opening. The caller remains responsible for input file provenance on unclassified filesystems. The execution guard checks scope and certificate policy before inspecting the configured output. Ordinary inspection still reads local filesystem metadata. Raw network and device prefixes are refused. Native normalization checks reject roots, parent traversal and the repository tree. Linux uses the process mount table to recognize remote or unsupported mounts and a limited set of local filesystem candidates. Windows considers drive type. On classified candidate paths, the module checks existing ancestors for links, junctions, reparse points and non-directories. Other platforms remain unclassified.

Mount type and drive type alone cannot prove storage locality. Bind mounts, aliases, redirected storage, unclassified filesystems, changed directory components and physical repository containment need additional verification. Missing or unknown paths may be inspected. Import never creates directories or confirms writability.

The execution guard blocks even apparently local destinations until secure preparation is implemented. Use a trusted PowerShell session. Module-qualified JSON commands reduce accidental command collisions, but a compromised host or modified module remains outside this boundary. Do not publish session error histories, host transcripts or unsanitized test reports. Before collection, verify local backing, containment, permissions and safe creation. Revalidate at evidence export and prevent replacement between inspection and write. The [isolated tests](../tests/security/README.md) have no bearing on production readiness until run on authorized fixtures.
