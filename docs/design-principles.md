# Design principles

Prefer explicit scope, least privilege, deterministic outputs, auditable source, minimal data collection and fail-closed configuration. Avoid hidden network activity, persistent database writes, automatic privilege escalation and unbounded scans.

Every new query requires a documented purpose, data classification, permissions, version compatibility and expected resource cost. Unsupported features must be reported rather than silently ignored.
