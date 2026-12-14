# AppEng SQL Server Data Collector OSS — Development Instructions

## Project ownership

- Organization: Application Engineering SRL (AppEng).
- Project Owner and Technical Lead: Mauro Ghiglia.
- Independent QA Tester: Jafar.
- Codex: implementation, technical analysis and automated testing assistant.
- ChatGPT: architecture, development planning, technical guidance and independent review.

Mauro retains final authority over architecture, security, publication and release acceptance.

## Project objectives

Develop a transparent, secure, cross-platform, open-source SQL Server metadata collector distributed under the Apache 2.0 license.

The collector must produce structured, versioned and verifiable evidence packages.

Proprietary assessment, scoring, interpretation and commercial reporting are outside the scope of this repository.

## Development environment

- Work in the public OSS checkout. Keep private reference locations in operator-provided local instructions.
- PowerShell 7.6 LTS is the minimum runtime under DEC-19. Use a vendor-supported stable release. Compatibility CI pins 7.6.11.
- Pester: 5.7.1.
- PSScriptAnalyzer: 1.24.0.
- GitHub Actions: Windows and Ubuntu.
- macOS compatibility is a development objective, pending validation.

## Architecture

- SQL modules collect approved SQL Server metadata.
- PowerShell handles configuration, authorization, connectivity, execution, result processing and evidence export.
- Maintain separation between collection and assessment.
- Prefer small, independently testable modules.
- Use explicit, versioned configuration and output contracts.
- Every run must have a unique identifier.
- Record module-level execution status and timestamps.
- Distinguish empty results from unavailable or failed results.
- Incomplete evidence packages must never be reported as successful.

## Security requirements

- Fail-closed configuration validation.
- Explicit authorization of collection scope.
- Least-privilege database access.
- No automatic privilege escalation.
- No persistent database modifications.
- No automatic external transmission of collected evidence.
- No collection of credentials or application data.
- Exclude query text by default.
- Parameterize SQL values and safely handle identifiers.
- Enforce bounded execution time and collection scope.
- Require encrypted SQL connections.
- Document certificate validation overrides.
- Never expose secrets in source code, logs, tests or reports.
- Use synthetic data and authorized isolated test environments.

## Private source migration

The private reference repository contains an existing collector implementation.

Review and reuse suitable existing components rather than unnecessarily rewriting them.

Before migrating any component:

1. Review its purpose and dependencies.
2. Review security implications.
3. Establish licensing and redistribution eligibility.
4. Identify proprietary or sensitive content.
5. Define the required automated tests.
6. Obtain Mauro's approval for public migration.

Do not automatically copy or publish private source code.

## Development methodology

Use test-driven development wherever practical.

For each implementation task:

1. Review the existing requirements and documentation.
2. Define expected behavior and acceptance criteria.
3. Identify security and compatibility implications.
4. Implement automated tests.
5. Implement or adapt the application code.
6. Execute Pester and PSScriptAnalyzer.
7. Review the resulting changes.
8. Update relevant documentation.
9. Report actual results and outstanding limitations.

Never weaken tests or suppress analysis findings merely to obtain a passing result.

## Automated testing

Use Pester for unit, functional and integration testing.

Use PSScriptAnalyzer for static analysis.

Keep offline unit tests independent of SQL Server availability.

Integration and security tests must use explicitly authorized isolated environments.

Preserve machine-readable test reports.

Distinguish historical test results from newly executed tests.

Do not claim that a test passed without execution evidence.

Do not claim production readiness based solely on passing automated tests.

## Git workflow

- Do not develop directly on main.
- Use dedicated feature or fix branches.
- Keep changes focused and reviewable.
- Use descriptive commit messages.
- Do not force-push.
- Do not push, publish or merge changes without Mauro's authorization.
- Preserve the existing contribution and CI requirements.
- Never include credentials, customer information or unapproved private code in commits.

## Communication

Use English for source code, comments, documentation, commit messages and technical reports.

Report findings clearly, distinguishing:

- Verified facts.
- Proposed decisions.
- Potential defects.
- Confirmed defects.
- Assumptions.
- Blockers.
- Test results.

Stop and request clarification when requirements conflict or an architectural or security decision requires Mauro's approval.

## Current development priority

Milestone: Pre-alpha — Core Foundation.

Implementation sequence:

1. Review private source and licensing.
2. Establish the Configuration Foundation.
3. Implement the module registry.
4. Implement SQL connectivity and parameter handling.
5. Implement the execution framework.
6. Implement evidence export and run manifests.
7. Implement the collector entry point.
8. Validate one complete collection module.
9. Establish integration and security testing.
10. Prepare for independent QA.

The immediate task is to review and establish the configuration contract, configuration module and corresponding automated Pester tests.

## Authority of project documentation

Read the existing repository documentation before implementation.

If these instructions conflict with existing project specifications, report the conflict to Mauro before making changes.

Do not silently introduce new requirements or change existing architectural decisions.

---
