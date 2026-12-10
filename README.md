# SQL Server Data Collector

An open-source toolkit for collecting Microsoft SQL Server health and security assessment metadata.

**Status: Pre-alpha — documentation and design only. Not ready for production use.**

Maintained by Application Engineering SRL.

## Purpose

Enable database administrators to inspect and execute a transparent collector locally and retain control over the resulting data package. Collection is separate from commercial assessment, scoring and reporting services.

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
