# Alpha 0.2.0 offline contract

The two new modules have no live entry point, transport, DNS operation, provider dependency, native storage or physical publication. The existing generic configuration API and real execution denial remain unchanged. The mock coordinator consumes configuration 0.3.0 and in-memory typed fixtures; it requires one explicitly authorized user database, disabled broad scope and optional flags, Windows integrated authentication, FQDN/static port, certificate override false and 1–5 second timeouts. Strict TLS is a later real-connection requirement, not established by mocks. The synthetic tuple 17/3/-2117995310/17.0.9999.1 is fictitious and authorizes no live target.

The only SQL texts are fixed current-catalog SELECTs. The checked field map is positional. No raw target identity, provider diagnostic, exact SKU/build or session value is emitted. A simulated lease is required before dispatch; no mock reply can be used in the existing real CLI. The serial logical clock has a 20,000 ms total collection cap, 1–5 s operation cap and cancellation wins at ties. A valid reply at the exact limit may be accepted; subsequent dispatch at the limit is refused. A deadline before inventory dispatch is a zero-duration refused scheduling phase. Scope, TLS/auth, conflicting binding, cancellation, uncertain cleanup and publication refusal give no artifacts. A malformed inventory reply without proven returned binding is conservatively refused. Exact known diagnostic packages contain only accepted rows. Simulation returns an index-bound synthetic receipt but always Finalized=false; it never claims real publication. Byte verification does not establish evidence origin, physical storage or authorization.

The 0.2.0 reader uses pinned bundled schemas, exact inventory, caps (4,096 bytes per dataset and 65,536 bytes total), strict UTF-8/JSON, canonical index ordering, run UUID and phase bounds. The legacy version is delegated to the unchanged verifier after bounded version discovery. No old paths are modified. Reference digests are independent expected bytes, not PowerShell execution results.

## Offline validation

Use the repository's [offline test procedure](../tests/README.md) with PowerShell 7.6 LTS or later, Pester 5.7.1, and PSScriptAnalyzer 1.24.0. The existing compatibility workflow pins PowerShell 7.6.11. The offline suite includes the 84 baseline IDs and the focused 0.2.0 cases. The focused cases compare 12 artifact digests for each contract and check that the execution guard refuses without creating output.

The statement designs read instance version properties and two inventory fields for the connected catalog. Each filters the catalog view by DB_ID() and accepts at most one row. The proposed permission baseline for later qualification is an authorized login and CONNECT to that catalog, with current-catalog metadata visibility. These statements have no measured live cost or verified live grant matrix. Denied, unavailable, unsupported and invalid replies cannot become successful collections.


Scope is development/evaluation only; no customer/production qualification, no provider or storage gate passage is implied.
