# Script Deployment Specification

## Purpose

Deploys the configured SQL scripts to every server of a chosen server group, authenticating with the appropriate credential and skipping scripts that the server's SQL Server version does not support.

## Requirements

### Requirement: Mandatory server group selection
The deployment script SHALL require a `ServerGroup` parameter naming a configured server group and SHALL deploy only to servers of that group.

#### Scenario: Group not specified
- **WHEN** the script is run without `ServerGroup`
- **THEN** PowerShell prompts for or rejects the missing mandatory parameter and nothing is deployed

#### Scenario: Unknown group
- **WHEN** `ServerGroup` does not match a configured group name
- **THEN** the script stops with an error listing the configured group names and nothing is deployed

#### Scenario: Group name matching
- **WHEN** `ServerGroup` differs from the configured name only by letter case
- **THEN** the group is matched

### Requirement: Deploy every configured script to every server
For each server in the selected group, the deployment script SHALL execute each configured script file whose version bounds include the server's configured version, in configured order, against the server's configured database (default `master`), honoring `GO` batch separators.

#### Scenario: All scripts supported
- **WHEN** a server's version is at or above every script's minimum version and at or below every configured maximum version
- **THEN** every script is executed on that server in configured order

#### Scenario: Script file missing
- **WHEN** a configured script file does not exist in the local repository folder
- **THEN** that script is reported as failed for every server with a message suggesting to run the repository refresh, and other scripts continue

### Requirement: Minimum version gating
The deployment script SHALL skip a script when the server's configured version is below `minVersion` or above a non-null `maxVersion`, with both bounds inclusive. Omission or null of `maxVersion` SHALL preserve minimum-only gating. The check SHALL NOT require a server connection. Out-of-range scripts SHALL be reported as `Skipped` with a reason identifying the server version and violated bound, or `WouldSkip` in preview mode.

#### Scenario: Server below minimum
- **WHEN** a server is version 2012 and a script's minimum version is 2016
- **THEN** the script is skipped on that server and reported as skipped with the reason

#### Scenario: Server equals minimum
- **WHEN** a server's version equals a script's minimum version and does not exceed its configured maximum, if any
- **THEN** the script is deployed

#### Scenario: Every script skipped
- **WHEN** the server's configured version is outside every script's supported range
- **THEN** no connection is made to that server and it is reported with all scripts skipped
- **AND** the skips alone do not cause a non-zero exit code

#### Scenario: Server equals maximum
- **WHEN** a script supports 2016 through 2022 and the server's version is 2022
- **THEN** the script is deployed

#### Scenario: Server within range
- **WHEN** a script supports 2016 through 2022 and the server's version is 2019
- **THEN** the script is deployed

#### Scenario: Server above maximum
- **WHEN** a script supports 2016 through 2019 and the server's version is 2022
- **THEN** the script is not executed and is reported as `Skipped` with a reason stating that server version 2022 is above maximum 2019

#### Scenario: Maximum absent or null
- **WHEN** a script has `minVersion` 2016 and an absent or null `maxVersion`, and the server's version is 2025
- **THEN** the script remains eligible for deployment

#### Scenario: Single-release range
- **WHEN** a script has both bounds set to 2019 and the selected group contains servers at versions 2016, 2019, and 2022
- **THEN** the script is deployed only on the 2019 server and skipped with the respective lower- or upper-bound reason on the others

#### Scenario: Mixed eligibility
- **WHEN** a server supports some scripts but is above the maximum of others
- **THEN** only eligible scripts are executed, and all results remain in configured script order

#### Scenario: Out-of-range file is absent
- **WHEN** a server is above a script's maximum version and that script's local file is missing
- **THEN** the script is reported as skipped for the version mismatch rather than failed for the missing file

### Requirement: Authentication selection
The deployment script SHALL connect to each server using, in order of precedence: the server's own SQL login, the group's Windows credential (Windows authentication as that account), or the operator's current Windows identity.

#### Scenario: Server SQL login
- **WHEN** a server defines a user name and password
- **THEN** the connection uses SQL authentication with those values

#### Scenario: Group Windows credential
- **WHEN** a server has no SQL login and its group defines a credential target
- **THEN** the connection uses Windows authentication as the account stored in that credential

#### Scenario: Current identity
- **WHEN** neither server nor group defines a credential
- **THEN** the connection uses the operator's current Windows identity

### Requirement: Failure isolation and reporting
The deployment script SHALL continue with the remaining scripts and servers after a failure, print a per-server and per-script result (deployed, skipped or failed) and a final summary, and exit with a non-zero code if any script failed.

#### Scenario: Server unreachable
- **WHEN** one server cannot be connected to
- **THEN** it is reported as failed and the remaining servers are still processed

#### Scenario: Script error on one server
- **WHEN** a script raises a SQL error on one server
- **THEN** the error message is reported, the next script and server are still processed, and the exit code is non-zero

#### Scenario: Full success or skip
- **WHEN** every script is either deployed or skipped
- **THEN** the exit code is zero

### Requirement: Safe preview
The deployment script SHALL support a preview mode that reports what would be deployed or skipped for each server using the same inclusive version bounds as deployment, without connecting to any server or executing any script.

#### Scenario: Preview run
- **WHEN** the operator runs the script with `-WhatIf`
- **THEN** each server and script is listed as would-deploy or would-skip and no SQL is executed

#### Scenario: Preview above maximum
- **WHEN** the operator uses `-WhatIf` and a server's version exceeds a script's maximum
- **THEN** the script is reported as `WouldSkip` with the server version and maximum in the reason, and no connection is made

### Requirement: Prerequisites check
The deployment script SHALL verify before any deployment that the SQL execution module is available and fail with an installation hint otherwise.

#### Scenario: SqlServer module missing
- **WHEN** the `SqlServer` PowerShell module is not installed
- **THEN** the script stops with an error stating how to install it
