# Deploy SQL Server maintenance scripts

PowerShell scripts that keep well-known community SQL Server scripts installed across a fleet of servers:

- [Ola Hallengren's SQL Server Maintenance Solution](https://github.com/olahallengren/sql-server-maintenance-solution)
- [Brent Ozar's First Responder Kit](https://github.com/BrentOzarULTD/SQL-Server-First-Responder-Kit)
- [Adam Machanic's sp_WhoIsActive](https://github.com/amachanic/sp_whoisactive)

Everything is driven by a single `config.json` file that lists the Git repositories, the groups of servers (with the
SQL Server version of each), and the script files to deploy with the minimum and optional maximum SQL Server
versions each one supports.

Two scripts do the work:

| Script | Purpose |
| --- | --- |
| `scripts\Update-Repos.ps1` | Clones every configured repository into `scripts-repos\<folder>`, or pulls it if it is already there. |
| `scripts\Deploy-Scripts.ps1 -ServerGroup <name>` | Runs every configured script on every server of the group, skipping scripts outside the server's supported version range. |

## Repository layout

```text
config.json.sample    Anonymized example configuration (committed)
config.json           Your real configuration (copied from the sample; git-ignored, never committed)
scripts\              Update-Repos.ps1, Deploy-Scripts.ps1 and the shared helpers (Common.ps1)
scripts-repos\        Cloned third-party repositories, one folder each (git-ignored)
tests\                Pester tests
```

## Prerequisites

- Windows with Windows PowerShell 5.1 or PowerShell 7.
- [Git](https://git-scm.com/) available on `PATH` (needed by `Update-Repos.ps1`).
- The `SqlServer` PowerShell module (needed by `Deploy-Scripts.ps1`, not by `-WhatIf` previews):

  ```powershell
  Install-Module SqlServer -Scope CurrentUser
  ```

- Network access to GitHub and to the SQL Server instances, and permission to create objects in the target database
  (for the Maintenance Solution, which also creates Agent jobs, typically `sysadmin`).
- If script execution is disabled on your machine, either run
  `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once, or start each script with
  `powershell -ExecutionPolicy Bypass -File .\scripts\<script>.ps1 ...`.

## Configure

1. Copy the sample and edit it. `config.json` is listed in `.gitignore`, so it is never committed:

   ```powershell
   Copy-Item config.json.sample config.json
   ```

2. Edit `config.json` (see the reference below). Invalid configuration is reported up front, with every problem listed,
   before any repository or server is touched.

3. If a server group uses a Windows account (see [Credentials](#credentials)), store that account in Windows
   Credential Manager.

### `config.json` reference

```json
{
  "settings": { "trustServerCertificate": false, "queryTimeoutSeconds": 600 },
  "repositories": [
    {
      "name": "MaintenanceSolution",
      "url": "https://github.com/olahallengren/sql-server-maintenance-solution.git",
      "folder": "sql-server-maintenance-solution",
      "branch": null
    }
  ],
  "serverGroups": [
    {
      "name": "Production",
      "credentialTarget": "SqlDeploy-Production",
      "servers": [
        { "name": "SQLPRD01", "version": 2019 },
        { "name": "SQLPRD02\\INST1", "version": 2016, "database": "DBAdmin" },
        { "name": "SQLDEV02", "version": 2017, "username": "deploy_login", "password": "CHANGE-ME" }
      ]
    }
  ],
  "scripts": [
    { "repository": "MaintenanceSolution", "path": "MaintenanceSolution.sql", "minVersion": 2008 }
  ]
}
```

| Section / property | Required | Meaning |
| --- | --- | --- |
| `settings.trustServerCertificate` | no (default `false`) | Set to `true` if your servers use certificates the client does not trust (the `SqlServer` module encrypts connections by default). |
| `settings.queryTimeoutSeconds` | no (default `600`) | Per-script timeout; `0` means no timeout. |
| `repositories[].name` | yes | Unique name, referenced by `scripts[].repository` and by `-Repository`. |
| `repositories[].url` | yes | Git clone URL. |
| `repositories[].folder` | yes | Folder name under `scripts-repos\` the repository lives in. |
| `repositories[].branch` | no | Branch to check out when cloning. Pin it if you do not want to run whatever is on the default branch. |
| `serverGroups[].name` | yes | Unique group name, passed as `-ServerGroup`. |
| `serverGroups[].credentialTarget` | no | Windows Credential Manager target holding the Windows account for the group. |
| `servers[].name` | yes | Server name: `host`, `host\instance`, or `host,port`. |
| `servers[].version` | yes | SQL Server release year, e.g. `2016` for any 2016 edition or cumulative update. |
| `servers[].database` | no (default `master`) | Database the scripts run in. |
| `servers[].username`, `servers[].password` | no | SQL login for this server. Both or neither. |
| `scripts[].repository` | yes | Name of a configured repository. |
| `scripts[].path` | yes | File path relative to that repository's folder. It must stay inside the folder. |
| `scripts[].minVersion` | yes | Oldest SQL Server release year the script supports. |
| `scripts[].maxVersion` | no | Newest SQL Server release year the script supports, inclusive. Omitted or `null` means no upper bound. Must be a four-digit release year at or above `minVersion`. |

Scripts are deployed in the order listed.

## Refresh the repositories

```powershell
.\scripts\Update-Repos.ps1
```

For every configured repository, the script clones it into `scripts-repos\<folder>` when the folder does not exist,
and otherwise runs `git pull --ff-only`. It never overwrites a folder that is not a Git repository and never creates
merge commits; a repository that cannot be fast-forwarded is reported as failed and left unchanged.

Options:

```powershell
# Refresh only some repositories (names as in config.json)
.\scripts\Update-Repos.ps1 -Repository FirstResponderKit, sp_WhoIsActive

# Use a configuration file other than config.json in the repository root
.\scripts\Update-Repos.ps1 -ConfigPath D:\somewhere\other-config.json
```

A failure on one repository does not stop the others. The script prints a summary and exits with `0` when all
repositories succeeded, or `1` if any failed.

## Deploy to a server group

`-ServerGroup` is mandatory (the name is matched case-insensitively):

```powershell
# Preview: shows what would be deployed or skipped, without connecting to any server
.\scripts\Deploy-Scripts.ps1 -ServerGroup Production -WhatIf

# Deploy
.\scripts\Deploy-Scripts.ps1 -ServerGroup Production
```

Run `Update-Repos.ps1` first so the script files exist locally.

### Version gating

Versions come from `config.json`, not from the servers. A script is **skipped** on a server whose `version` is lower
than the script's mandatory `minVersion` or higher than its optional `maxVersion`. Both bounds are inclusive:
`minVersion <= version <= maxVersion`. Omitting `maxVersion` or setting it to `null` preserves minimum-only behavior.
Invalid bounds are rejected during configuration validation. No connection is made to a server whose scripts
are all skipped. Keep the `version` values accurate: the script does not verify them.

For example, this illustrative script entry supports releases 2016 through 2022 only (choose bounds appropriate
to your actual script; this is not a compatibility claim for the community scripts):

```json
{ "repository": "MaintenanceSolution", "path": "custom-maintenance.sql", "minVersion": 2016, "maxVersion": 2022 }
```

With these bounds, versions 2016, 2019, and 2022 are eligible; 2014 and 2025 are skipped. Setting both bounds to
the same year restricts deployment to that release. Preview mode (`-WhatIf`) applies the same checks and reports
out-of-range scripts as `WouldSkip`, with the violated bound in the reason.

### Authentication

For each server, the first match wins:

1. The server's own `username` / `password`: SQL Server authentication.
2. The group's `credentialTarget`: Windows authentication as the account stored under that Credential Manager target.
3. Otherwise, your current Windows identity.

### Behavior and results

- Scripts run with `Invoke-Sqlcmd` in the configured order; `GO` batch separators are honored and scripting
  variables are not expanded.
- A script that fails (or a server that cannot be reached) does not stop the run; later scripts and servers still run.
- Each script ends as `Deployed`, `Skipped` (version too old or too new, or declined at a `-Confirm` prompt) or `Failed`
  (`WouldDeploy` / `WouldSkip` in `-WhatIf` mode). A summary table is printed at the end.
- The exit code is `1` if anything failed, otherwise `0`.
- Passwords are never printed.

> **Note on `database`:** a script that has its own `USE <database>` statement (the Maintenance Solution starts with
> `USE [master]`) ignores the configured `database`. To install it elsewhere, edit the `USE` line in the script or use
> a configuration where this is acceptable.

## Credentials

A group's Windows account is **not** stored in `config.json`: the file only names a Windows Credential Manager target.
Create the target once, as the Windows user that will run the scripts:

```powershell
cmdkey /generic:SqlDeploy-Production /user:CONTOSO\svc-sqldeploy /pass:<password>
```

At run time the account is applied for outbound network authentication (like `runas /netonly`), so SQL Server sees
connections from that account. List or remove it with `cmdkey /list:SqlDeploy-Production` and
`cmdkey /delete:SqlDeploy-Production`.

SQL logins configured per server are stored in clear text in `config.json`. That file is git-ignored and should be
protected with file permissions; prefer a Windows account in Credential Manager where you can.

## Security notes

- These scripts execute SQL taken from third-party repositories on your servers. Pin `branch` (or review upstream
  changes) and use `-WhatIf` before deploying.
- Never commit `config.json`. Only `config.json.sample`, which holds anonymized placeholders, belongs in Git.

## Troubleshooting

| Symptom | Likely cause and fix |
| --- | --- |
| `Configuration file not found` | Run `Copy-Item config.json.sample config.json`. |
| `Git is required but was not found on PATH` | Install Git for Windows and reopen the terminal. |
| `The SqlServer PowerShell module is required` | `Install-Module SqlServer -Scope CurrentUser`. |
| `Cannot connect: ... certificate chain was issued by an authority that is not trusted` | Set `settings.trustServerCertificate` to `true`, or install a trusted certificate on the server. |
| `Windows Credential Manager target '...' was not found` | Create it with `cmdkey` as the user running the script. |
| `script file not found ... Run scripts\Update-Repos.ps1 first` | Refresh the repositories, and check `scripts[].path`. |
| `running scripts is disabled on this system` | See the execution policy note under [Prerequisites](#prerequisites). |

## Tests

The tests use [Pester](https://pester.dev) and need no SQL Server; tests that run a non-preview deployment need the
`SqlServer` module and are skipped without it:

```powershell
Invoke-Pester .\tests
```
