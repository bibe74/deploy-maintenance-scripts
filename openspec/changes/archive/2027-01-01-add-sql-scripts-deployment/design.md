# Design

## Context

Greenfield repository: it only has empty `scripts/` and `scripts-repos/` folders and no commits yet. The toolkit targets Windows operators running PowerShell 5.1 or 7 with `git` installed. Requirements are in `specs/`; motivation in `proposal.md`.

Third-party scripts to deploy (relative to each clone): Ola Hallengren `MaintenanceSolution.sql`, First Responder Kit `Install-All-Scripts.sql`, sp_WhoIsActive `sp_WhoIsActive.sql`. All use `GO` separators and some start with `USE master`.

## Goals / Non-Goals

**Goals:**
- Two operator-facing scripts (`Update-Repos.ps1`, `Deploy-Scripts.ps1`) driven entirely by `config.json`.
- Strict up-front config validation so mistakes fail before any network/SQL action.
- Per-item failure isolation with clear summary and meaningful exit codes.

**Non-Goals:**
- Detecting the server version at run time (it is declared in config).
- Parallel deployment, scheduling, rollback, or editing third-party scripts (e.g. Ola's job/backup parameters).
- Linux/macOS support, as Windows Credential Manager and Windows authentication are central.
- Managing the Credential Manager entries themselves (README documents `cmdkey`).

## Decisions

**Layout.** `scripts/Update-Repos.ps1`, `scripts/Deploy-Scripts.ps1`, and a dot-sourced `scripts/Common.ps1` (config loading, validation, credential lookup, result formatting). `config.json` and `config.json.sample` live at the repository root; the default config path is resolved relative to the script (`$PSScriptRoot\..`). `scripts-repos/` contents are git-ignored except a `.gitkeep`.
*Alternative:* a module (`.psm1`). Rejected as heavier than two scripts need.

**Config schema.**
```json
{
  "settings": { "trustServerCertificate": false, "queryTimeoutSeconds": 600 },
  "repositories": [ { "name": "MaintenanceSolution", "url": "https://github.com/olahallengren/sql-server-maintenance-solution.git", "folder": "sql-server-maintenance-solution", "branch": null } ],
  "serverGroups": [ { "name": "Production", "credentialTarget": "SqlDeploy-Prod",
      "servers": [ { "name": "SQLPRD01", "version": 2019, "database": "master" },
                   { "name": "SQLPRD02\\INST1,1433", "version": 2016, "username": "deploy", "password": "..." } ] } ],
  "scripts": [ { "repository": "MaintenanceSolution", "path": "MaintenanceSolution.sql", "minVersion": 2012 } ]
}
```
Version is an integer release year, compared numerically, as the user described ("2016 for any edition or CU"). `settings` is an addition beyond the request, needed because SqlServer module 22+ enforces encryption and many internal servers use untrusted certificates.

**SQL execution: `Invoke-Sqlcmd` (SqlServer module).** Chosen by the user. It handles `GO`, works in 5.1 and 7, and accepts `-Credential` for SQL auth. Alternatives: `sqlcmd.exe` (no module, but harder error capture) and dbatools (heavier dependency).

**Windows credential = Credential Manager target.** The config stores only the target name (no secret). A small `Add-Type` P/Invoke to `advapi32!CredRead` (generic credentials) returns user name and password, avoiding a dependency on the third-party `CredentialManager` module. Operators create it with `cmdkey /generic:<target> /user:DOMAIN\user /pass:...`.

**Windows auth as another account.** `Invoke-Sqlcmd` cannot take alternate Windows credentials, so for these groups the script calls `LogonUser` with `LOGON32_LOGON_NEW_CREDENTIALS` (netonly, like `runas /netonly`) and runs the deployment of that group's servers inside `WindowsIdentity.RunImpersonated`, which presents the alternate identity only for outbound network authentication. Invoke-Sqlcmd runs synchronously on the same thread, so the impersonation applies. The spike confirmed this against a domain server from a non-domain (Entra-joined) machine: `SELECT SUSER_SNAME()` returned the alternate account while the current identity could not authenticate. One caveat found: the impersonated account usually cannot read the PowerShell install folder (Store package under `WindowsApps`) and SqlClient loads framework assemblies lazily, so `Invoke-WithNetOnlyCredential` preloads the runtime assemblies (PowerShell 7 only) before impersonating, and clears SqlClient connection pools afterwards.
*Alternative:* spawn a child `pwsh` per group via `Start-Process -Credential`. More robust against threading but needs temp files/serialization for results; kept as fallback if the impersonation spike in the tasks fails.

**SQL-login precedence.** server username/password > group credential > current identity. "Specific user/password" is interpreted as SQL authentication; passwords live in the git-ignored `config.json`.

**Version gating before connecting.** Skip decisions use only config data, so incompatible scripts never need a connection, and `-WhatIf` (via `SupportsShouldProcess`) can preview without touching any server.

**Git handling.** Shell out to `git`: `git clone [--branch b] <url> <path>` when the folder is missing; otherwise verify `git -C <path> rev-parse --is-inside-work-tree` and run `git -C <path> pull --ff-only`. `$LASTEXITCODE` is checked after every call. Folders that aren't repositories are never modified.

**Results and exit codes.** Each action produces a `[pscustomobject]` (Server, Script, Status, Message); a formatted table is printed at the end and the script exits `1` if any status is `Failed`, else `0`. Passwords are never included in output or messages.

**Validation first.** `Get-DeploymentConfig` in `Common.ps1` loads and validates all entries (required fields, unique names, four-digit versions, repository references, path containment via resolved full paths, user/password pairing) and throws one error listing every problem.

## Risks / Trade-offs

- [Impersonation with `LOGON32_LOGON_NEW_CREDENTIALS` may not be honored by the SqlClient inside `Invoke-Sqlcmd`] → Verify early against a real server (task 1); fall back to child-process-per-group.
- [Scripts with a hard-coded `USE master` (e.g. Ola's) ignore the configured `database`] → Document in README; `database` only applies to scripts without their own `USE`.
- [Plain-text SQL passwords in `config.json`] → Git-ignored, documented, and Credential Manager preferred for Windows accounts.
- [Declared version can drift from the real version] → Accepted trade-off for connection-free gating; documented in README.
- [Re-running First Responder Kit `Install-All-Scripts.sql` is large and slow] → Accepted; operators select scripts in config.
- [Remote scripts are executed on production servers] → Operator controls repositories and URLs in config; README advises pinning `branch` and reviewing upstream changes.
