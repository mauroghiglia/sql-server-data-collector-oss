# SQL Server Data Collector

An open-source toolkit for collecting Microsoft SQL Server health and security assessment metadata.

**Status: Pre-alpha — offline configuration validation is implemented. Not ready for production use.**

Maintained by Application Engineering SRL.

## Purpose

Enable database administrators to inspect and execute a transparent collector locally and retain control over the resulting data package. Collection is separate from commercial assessment, scoring and reporting services.

## Configuration Foundation

PowerShell 7.6 LTS is the minimum runtime. Use a vendor-supported stable release to [inspect a synthetic configuration](docs/configuration.md). The [0.3.0 schema](schemas/configuration/collector.config.0.3.0.schema.json) and PowerShell module validate input and report configured scope. Both examples deny collection. No SQL connection, collection or export is implemented. Execution is blocked pending secure storage preparation.

See the [offline tests](tests/README.md), [approved decisions](docs/configuration-decisions.md) and [migration assessment](docs/configuration-migration-assessment.md).

## Design commitments

- Human-readable SQL and PowerShell source.
- Explicit collection scope and documented permissions.
- No persistent database changes or automatic external data transfer.
- Local output with documented schemas and failure indicators.
- No collection of application table contents or credentials by default.

These are requirements, not verified implementation guarantees. Supported versions, permissions and performance characteristics will be established through testing.

## Documentation

- [Architecture](docs/architecture.md)
- [Security model](docs/security-model.md)
- [Data collection policy](docs/data-collection-policy.md)
- [Testing strategy](docs/testing-strategy.md)
- [Roadmap](docs/roadmap.md)

## Participation

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md). Never post customer data, credentials or unredacted collector output in public issues.

## License

Apache License 2.0. See [LICENSE](LICENSE).
