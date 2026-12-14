# Isolated filesystem acceptance

[Configuration.Filesystem.Tests.ps1](Configuration.Filesystem.Tests.ps1) defines CFG-FS-001 through CFG-FS-006. The ordinary runner excludes these tests. Without fixtures the suite is skipped. Never treat discovery, skips, mocks or generic execution refusal as successful operating system verification.

Run only with explicit authorization and disposable, isolated storage. An operator-controlled Pester container must pass a trusted `Fixture` hashtable to the test file. Do not load executable fixture data from configuration. The harness must supply the following synthetic resources.

| Keys | Requirement |
|---|---|
| Link, LinkChild | Existing symlink destination and a directory below a symlink ancestor. |
| Junction, Mapped | Windows junction or reparse point and a mapped remote drive. |
| Local, Remote, Unknown | Existing non-root paths on independently verified local, remote and unsupported filesystems. |
| UnknownConfig | A scoped configuration targeting Unknown with no certificate override. |
| ChangeConfig | A scoped configuration targeting a disposable local directory with no certificate override. |
| ReplaceWithLink, RestoreDirectory | Trusted harness script blocks that replace only the disposable directory with a link and restore it during cleanup. |

Provision and verify fixtures independently. These tests do not mount storage, grant privileges or connect to a database. Record exact platforms, fixture types and results in restricted reports. The replacement test covers reinspection after import. A future exporter must also demonstrate safe handling of changes during open and write.
