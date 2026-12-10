# Testing strategy

Use synthetic databases and isolated SQL Server instances. Test configuration validation, authentication failures, permission denial, identifier escaping, database scope, empty results, timeouts, partial exports, schema conformance and output integrity.

Verify no persistent database modifications or unexpected outbound connections. Measure query duration and resource impact on representative workloads. Record exact engine and runtime versions and actual outcomes.

A release requires passing documented acceptance tests and review of unresolved security findings. No tests have yet been executed for this public repository.
