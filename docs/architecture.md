# Architecture

Proposed pipeline: local configuration validation → SQL preflight → database discovery → scoped query execution → local export → manifest and integrity checks.

SQL modules collect metadata; PowerShell orchestrates execution and export. The public collector does not implement proprietary assessment scoring or reporting.

Each run should have a unique identifier, explicit target scope, per-module status, timestamps and schema version. Failures must distinguish unavailable data from empty results. An incomplete package must never be marked successful.

No implementation has yet been validated in this repository.
