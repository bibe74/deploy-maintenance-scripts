# Proposal

## Why

Minimum-only version gating cannot prevent a script from running on SQL Server releases newer than it supports. An optional upper bound lets operators restrict each script to its supported release range without changing existing configurations.

## What Changes

- Add optional `scripts[].maxVersion` to `config.json`, while keeping `minVersion` mandatory.
- Deploy only when `minVersion <= server.version <= maxVersion`; omitting the upper bound preserves minimum-only behavior.
- Validate the upper bound as a four-digit release year and reject ranges where `maxVersion < minVersion`.
- Report scripts above the maximum as `Skipped` or `WouldSkip`, with an explicit reason, without connecting when no scripts are eligible.
- Document inclusive bounds and provide an anonymized configuration example.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `deployment-configuration`: Extend script definitions with an optional validated maximum SQL Server release year.
- `script-deployment`: Extend version gating and preview reporting to enforce inclusive lower and upper bounds.

## Impact

- Implementation: `scripts\Common.ps1` configuration validation and normalization; `scripts\Deploy-Scripts.ps1` eligibility checks and help.
- Verification: focused Pester tests in `tests\Common.Tests.ps1` and `tests\Deploy-Scripts.Tests.ps1`.
- Documentation: `README.md` configuration reference, version gating, and result descriptions; `config.json.sample` example.
- No new dependencies, server version discovery, authentication changes, or repository-refresh behavior changes.
- The private, git-ignored `config.json` and existing user edits to `config.json.sample` remain untouched during proposal creation. No actual compatibility limits are inferred for third-party scripts.
