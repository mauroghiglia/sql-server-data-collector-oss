# Versioned contracts

[Collector configuration 0.3.0](configuration/collector.config.0.3.0.schema.json) uses JSON Schema Draft 2020-12. Its closed objects, required fields and conditional scope rules define structural validity. The [PowerShell module](../src/powershell/modules/Configuration.psm1) also checks raw JSON, endpoints, identifiers and native output paths.

The importer loads the packaged schema relative to the module. Keep references local, review changes with the example configurations and tests, and version compatibility changes explicitly. No evidence schema has been released.

The module checks a pinned SHA-256 digest before schema evaluation. For a reviewed schema change, hash the decoded text encoded as UTF-8 without a BOM after normalizing line endings to LF, including the final newline. Update the digest in the same review. This detects a mismatched schema. Package authenticity still depends on independent release verification.
