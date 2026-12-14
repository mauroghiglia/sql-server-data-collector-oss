# Architecture

Proposed pipeline: local configuration validation → SQL preflight → database discovery → scoped query execution → local export → manifest and integrity checks.

SQL modules collect metadata; PowerShell orchestrates execution and export. The public collector does not implement proprietary assessment scoring or reporting.

Each run should have a unique identifier, explicit target scope, per-module status, timestamps and schema version. Failures must distinguish unavailable data from empty results. An incomplete package must never be marked successful.

[DEC-19](configuration-decisions.md) sets PowerShell 7.6 LTS as the minimum runtime. Only vendor-supported stable releases are supported. The 7.6.11 CI pin tests this runtime line on Windows and Ubuntu. Native macOS validation remains pending. Runtime policy is independent of configuration contract 0.3.0.

The [configuration foundation](configuration.md) implements the initial read-only inspection step. The scope result is independent of permission to execute. The execution guard remains closed. SQL preflight, discovery, collection, export and integrity checks are pending.
