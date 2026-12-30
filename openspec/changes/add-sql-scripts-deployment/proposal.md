# Proposal

## Why

DBAs who keep community SQL Server tooling (Ola Hallengren's Maintenance Solution, Brent Ozar's First Responder Kit, Adam Machanic's sp_WhoIsActive) installed across many servers have to download the latest scripts and run them by hand on each instance, taking care not to run scripts on versions that don't support them. This is slow and error-prone. A small, config-driven PowerShell toolkit makes keeping a fleet up to date repeatable.

## What Changes

- Add a JSON configuration model (`config.json`) describing Git repositories, server groups (with an optional Windows credential), servers (with their SQL Server version and optional SQL login) and the scripts to deploy (with a minimum supported version).
- Add `config.json.sample` with anonymized data; `config.json` is copied from it locally and is git-ignored so secrets are never committed.
- Add a PowerShell script that refreshes every configured Git repository under `scripts-repos/<folder>`: clone when the folder is absent, pull when it exists.
- Add a PowerShell script with a mandatory `-ServerGroup` parameter that deploys every configured script to every server of that group, skipping a script on any server whose version is below the script's minimum version, and reporting a per-server/per-script outcome.
- Add `README.md` covering scope, prerequisites, configuration and how to run each script.
- Add `.gitignore` entries for `config.json` and the cloned repositories in `scripts-repos/`.

## Capabilities

### New Capabilities
- `deployment-configuration`: Structure, validation and sample of the `config.json` file (repositories, server groups, servers, scripts) and how credentials are resolved from it.
- `repository-refresh`: Cloning missing and pulling existing configured Git repositories into `scripts-repos/`.
- `script-deployment`: Deploying configured scripts to all servers of a server group, with minimum-version gating and result reporting.

### Modified Capabilities

None (no specs exist yet).

## Impact

- New files: `scripts/Update-Repos.ps1`, `scripts/Deploy-Scripts.ps1`, `scripts/Common.ps1` (shared config loading/validation and credential helpers), `config.json.sample`, `README.md`, `.gitignore`.
- External dependencies on the operator's machine: PowerShell 5.1+ (Windows), `git` on `PATH`, the `SqlServer` PowerShell module (`Invoke-Sqlcmd`), network access to GitHub and to the target SQL Server instances.
- Security: `config.json` may contain SQL login passwords in clear text, so it is git-ignored; Windows group credentials are referenced by Windows Credential Manager target name and never stored in the file.
