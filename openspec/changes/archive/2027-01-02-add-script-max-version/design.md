# Design

## Context

See `proposal.md` for motivation. `Get-DeploymentConfig` in `scripts\Common.ps1` validates release years with `Test-ReleaseYear`, aggregates configuration problems, and returns normalized script objects. `scripts\Deploy-Scripts.ps1` checks the minimum before checking file existence or adding a script to the execution list. It runs under strict mode and resolves credentials only when there are eligible scripts.

## Goals / Non-Goals

**Goals:** Extend the existing configuration and eligibility path without introducing a second deployment path; preserve minimum-only behavior and Windows PowerShell 5.1 / PowerShell 7 compatibility.

**Non-Goals:** Query SQL Server for its version, infer community-script compatibility, change authentication or prerequisites, or edit the operator's private configuration.

## Decisions

### Normalize a nullable maximum

Read `maxVersion` with `Get-OptionalProperty`. Treat omission and explicit null as unbounded, matching the existing optional-property convention. Validate every non-null value with `Test-ReleaseYear`, reusing the acceptance rules for `minVersion` (including four-digit numeric strings). Compare numeric bounds only after both have passed validation. Add problems naming the script and offending property to the existing aggregate error.

Every normalized script object will include `MaxVersion`, either an integer or null, so strict-mode access remains safe for legacy configuration.

Alternatives rejected: a sentinel maximum hides whether a bound was supplied; a supported-release allowlist or stricter JSON-number requirement would diverge from existing version validation; rejecting null would diverge from existing optional-property handling.

### Gate before file checks and execution

Keep the current below-minimum branch and its message. Add an above-maximum branch guarded by an explicit non-null check, before the file-existence branch. Mirror existing `Skipped` / `WouldSkip` handling and state that the server version is above the maximum. Equality at either boundary remains eligible.

The existing execution-list logic will ensure no SQL execution, connection, or credential lookup when all scripts are out of range. Preserve module prerequisite checks, summary ordering, exit codes, confirmation behavior, and failure isolation.

Alternatives rejected: filtering scripts before building results loses per-script skip reporting; checking after connecting violates the existing no-connection guarantee; adding a generalized range abstraction is unnecessary for two comparisons.

### Document without inventing compatibility limits

Update the README reference, gating explanation, result descriptions, and deployment help. Show a clearly illustrative bounded script in the README, alongside an unbounded example. Keep committed sample script entries unbounded unless a limit is independently justified; demonstrate the optional property with a null value in one sample entry. Preserve the pre-existing sample edit.

## Risks / Trade-offs

- Incorrect configured server years can select incompatible scripts -> retain the documented configured-version source and make both bounds explicit.
- Null mistaken for zero during comparison -> explicitly check for null; test absent, null, and bounded cases.
- A new bound hides a missing local file on unsupported servers -> intentionally preserve version-check precedence and test that case.
- Runtime code and specification diverge at boundaries -> cover minimum equality, maximum equality, interior versions, both outside cases, and equal bounds.

## Migration Plan

No migration is required for existing configurations. Operators can add `maxVersion` per script once the implementation is deployed. Removing the property restores minimum-only behavior; remove configured bounds before rolling back to a runtime that does not enforce them.
