# Tasks

## 1. Repository scaffolding and impersonation spike

- [x] 1.1 Add `.gitignore` ignoring `config.json` and the contents of `scripts-repos/` (keeping `scripts-repos/.gitkeep`); verify with `git check-ignore -v config.json scripts-repos/foo` and that `config.json.sample` is not ignored
- [ ] 1.2 Spike: using a scratch script (not committed), call `LogonUser` with `LOGON32_LOGON_NEW_CREDENTIALS` and run `Invoke-Sqlcmd` inside `WindowsIdentity.RunImpersonated` against a test instance as a different Windows account; verify `SELECT SUSER_SNAME()` returns the alternate account, otherwise switch design to the child-process-per-group fallback and update `design.md`

## 2. Configuration model and shared helpers

- [x] 2.1 Create `config.json.sample` with anonymized settings, the three repositories (Ola Hallengren, First Responder Kit, sp_WhoIsActive), two server groups (one with `credentialTarget`, one without; one server with a SQL login placeholder) and the scripts `MaintenanceSolution.sql`, `Install-All-Scripts.sql`, `sp_WhoIsActive.sql` with minimum versions; verify it parses with `Get-Content config.json.sample -Raw | ConvertFrom-Json`
- [x] 2.2 Create `scripts/Common.ps1` with `Get-DeploymentConfig` (default path `..\config.json`, JSON parse, validation of repositories, server groups, servers, scripts, version years, user/password pairing, unknown repository references, path containment; single error listing all problems) and verify with Pester tests in `tests/Common.Tests.ps1` covering each validation scenario in `specs/deployment-configuration`
- [x] 2.3 Add Credential Manager helper `Get-StoredCredential` (P/Invoke `CredRead`, generic credentials, returns `PSCredential`, clear error when target not found) in `scripts/Common.ps1`; verify by creating a target with `cmdkey /generic:Test-Target /user:u /pass:p`, reading it back, and a Pester test for the not-found path
- [x] 2.4 Add result-reporting helpers (result object factory, summary table, exit-code decision that never prints passwords) in `scripts/Common.ps1`; verify with a Pester test that a Failed result yields exit code 1 and an all-Deployed/Skipped set yields 0
- [x] 2.5 Verify `Common.ps1` loads and its tests pass on both Windows PowerShell 5.1 and PowerShell 7 (`Invoke-Pester tests`)

## 3. Repository refresh script

- [x] 3.1 Implement `scripts/Update-Repos.ps1` (optional `-ConfigPath`, optional `-Repository` name filter, Git availability check, clone with optional branch, `rev-parse` check then `pull --ff-only`, refuse non-repository folders, continue on failure, summary and exit code); verify by running it against a temporary config with three local bare/test repos covering clone, pull, non-repo folder and failure cases
- [x] 3.2 Run `scripts/Update-Repos.ps1` with the real sample repositories and verify `scripts-repos/` contains `MaintenanceSolution.sql`, `Install-All-Scripts.sql` and `sp_WhoIsActive.sql`, and a second run reports them as updated
- [x] 3.3 Document repository refresh (purpose, prerequisites, command, filter and exit codes) in `README.md` and verify the documented command runs as written

## 4. Deployment script

- [x] 4.1 Implement `scripts/Deploy-Scripts.ps1` skeleton: mandatory `-ServerGroup` (case-insensitive match, error listing valid groups), optional `-ConfigPath`, `SupportsShouldProcess`, `SqlServer` module check with install hint; verify missing parameter, unknown group and missing module behaviors
- [x] 4.2 Implement version gating and `-WhatIf` preview (skip when server version < script `minVersion`, no connection when everything is skipped, missing script file reported as Failed); verify with a Pester test and a `-WhatIf` run against the sample config showing would-deploy/would-skip lines
- [ ] 4.3 Implement authentication selection and execution via `Invoke-Sqlcmd` (server SQL login, group Windows credential via the technique chosen in 1.2, else current identity; configured database default `master`; `settings.trustServerCertificate` and `queryTimeoutSeconds`); verify against a test instance with each of the three authentication paths
- [ ] 4.4 Implement failure isolation, per-server/per-script output, summary and exit code; verify with one unreachable server, one SQL error and one successful server that all are processed and exit code is 1, and that a clean run exits 0
- [x] 4.5 Document the deployment script (parameters, authentication precedence, version gating semantics, `USE` caveat, `-WhatIf`, exit codes) in `README.md` and verify the documented commands run as written

## 5. Documentation and final integration

- [x] 5.1 Complete `README.md`: scope, repository layout, prerequisites (PowerShell, git, `SqlServer` module install, execution policy), configuration steps (`Copy-Item config.json.sample config.json`, schema reference, `cmdkey` credential creation), security notes, and troubleshooting; verify a new reader can follow it from a clean clone to a successful `-WhatIf` run
- [ ] 5.2 End-to-end check: from a clean clone copy the sample to `config.json`, run `Update-Repos.ps1`, then `Deploy-Scripts.ps1 -ServerGroup <group> -WhatIf`, then a real deployment to a test group; verify `git status` never lists `config.json` or cloned repositories
