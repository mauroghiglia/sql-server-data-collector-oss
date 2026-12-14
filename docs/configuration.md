# Configuration 0.3.0

The pre-alpha module validates a local health snapshot configuration without opening a SQL connection, creating directories or writing evidence. Use a reviewed, regular UTF-8 file on trusted local storage. The module reads the file you select. Do not select a shared path, device or untrusted link.

## Inspect a synthetic example

From the repository root in a supported stable release of PowerShell 7.6 LTS or later, select the example for the host.

```powershell
Import-Module ./src/powershell/modules/Configuration.psm1
$platformName = if ($IsWindows) { 'windows' } else { 'linux' }
$path = "./config/collector.config.example.$platformName.json"
$view = Import-CollectorConfiguration -Path $path
$view.Authorization
```

Both examples return false for instance, database and combined scope. No collector invocation exists. Keep real configurations and output outside source control. Avoid printing the configuration because identifiers and paths may be confidential.

| Command | Contract |
|---|---|
| `Import-CollectorConfiguration -Path` | Read a file once. Return `Configuration` with a normalized directory and a separate `Authorization` result. |
| `Test-CollectorConfiguration -Json` | Run full validation on text. Return true or throw a controlled error. |
| `Test-CollectionAuthorization -Configuration` | Validate a configuration dictionary and report its configured scope only. Use the importer for raw files to detect duplicate keys. |
| `Resolve-CollectorOutputPath -Path` | Normalize a native path and reject detectable hazards. The returned string conveys no permission to write. |
| `Assert-CollectorExecutionAuthorized -Path` | Reimport the file and enforce scope, certificate and storage gates. Currently always refuses execution because secure storage preparation is pending. |

## Contract and limits

Use the [packaged JSON Schema](../schemas/configuration/collector.config.0.3.0.schema.json). Every declared property is required. Defaults describe suggested values only. Use exact spelling, JSON Booleans and plain integer literals. Comments, trailing commas, nulls, unknown keys, duplicate keys including escaped equivalents, case collisions, fractional and exponent notation are rejected. Timestamp-like strings remain strings.

| Field | Accepted value |
|---|---|
| `configuration_version` and `profile` | `0.3.0` and `health_snapshot` |
| `connection.connection_timeout_seconds` | 1–60 seconds |
| `execution.command_timeout_seconds` | 1–600 seconds |
| `collection.history_days` | 1–365 days |
| `collection.max_rows` | 1–100,000 rows |
| `scope.authorized_databases` | Up to 256 distinct names, each 1–128 characters |
| `output.directory` | Native absolute path outside the repository |

The approved 1 MiB cap (1,048,576 bytes, including any UTF-8 BOM) accommodates a full list with escaped Unicode while bounding the file read. Eight container levels allow room beyond the three used today and limit parser recursion. A 256-name maximum bounds per-file validation and explicit scope. It grants no implicit discovery. Row limits, history windows and timeouts are configuration checks. Query enforcement, truncation reporting and run-wide budgets belong to future components.

## Scope

- `scope.allow_instance_wide_collection` gates `include_instance_identifiers`, `include_server_services`, `include_server_configuration` and `include_system_information` in `collection`. All are disabled in the examples.
- `scope.all_visible_user_databases` requires an empty explicit list when true. Otherwise only named databases are authorized. Do not combine modes. There is no implicit union in 0.3.0.
- Preserve identifiers exactly, including case, punctuation and significant spaces. Reject blank names, embedded NUL and ordinal duplicates. SQL collation and visibility checks remain pending.
- `ScopeGranted` means at least one configured scope. Inspect `InstanceAuthorized`, `DatabaseAuthorized`, `AllVisibleUserDatabases` and `AuthorizedDatabases` separately. Actual server permissions and module eligibility must still be checked.

## Connection policy

The endpoint grammar has provisional approval pending SQL client integration. It covers common TCP targets while keeping credentials, extra connection options and ambiguous address forms out of the endpoint. Validation performs no name resolution.

- Use 1–255 characters in `connection.server`. An optional lowercase `tcp:` precedes an ASCII DNS name, canonical dotted IPv4 address or bracketed IPv6 address. DNS labels allow alphanumeric characters and internal hyphens, up to 63 characters per label and 253 overall.
- Optionally append one named instance or one comma and a decimal port from 1 to 65535 without leading zeros. An instance follows a backslash and contains 1–16 ASCII letters, digits or underscores, starting with a letter or underscore.
- Examples include `sql.example.invalid`, `sql.example.invalid\INSTANCE_1`, `192.0.2.1,1433` and `[2001:db8::1],1433`. Escape backslashes in JSON. Connection strings, URL syntax, whitespace and control characters are invalid.
- `connection.authentication` accepts `windows` or `sql`. Supply credentials outside configuration. No credentials, identity tokens or encryption switches are accepted as settings.
- Encryption is mandatory for future connections. Set `trust_server_certificate` to false for validation. True expresses a validation override request and never disables encryption. Execution with an override requires explicit operator approval and a sanitized audit record, both pending.

## Output safety

Use a dedicated local directory outside the package. Relative and parent traversal paths, network and device prefixes, roots, the repository tree, detected links, reparse points, files and known remote destinations are rejected. Safe dot segments and redundant internal separators are normalized. Missing or unclassified destinations can be inspected without creation and cannot authorize execution. See the [security model](security-model.md) for platform limitations.

See [approved decisions](configuration-decisions.md), [migration assessment](configuration-migration-assessment.md) and [test inventory](../tests/configuration-test-inventory.md).
