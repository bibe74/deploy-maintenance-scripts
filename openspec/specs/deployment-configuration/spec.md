# Deployment Configuration Specification

## Purpose

Defines the `config.json` file that drives all scripts: the Git repositories to mirror, the server groups and servers to deploy to, and the scripts to deploy, together with the sample file and credential handling rules.

## Requirements

### Requirement: Configuration file location and loading
The scripts SHALL read their configuration from `config.json` located in the repository root, unless an alternative path is explicitly supplied by the operator.

#### Scenario: Default configuration file
- **WHEN** a script is run without specifying a configuration path
- **THEN** it reads `config.json` from the repository root

#### Scenario: Missing configuration file
- **WHEN** the configuration file does not exist
- **THEN** the script stops with an error that names the expected path and mentions `config.json.sample`

#### Scenario: Malformed configuration file
- **WHEN** the configuration file is not valid JSON
- **THEN** the script stops with an error before any repository or server is touched

### Requirement: Repository definitions
The configuration SHALL contain a list of Git repositories, each with a unique name, a clone URL and a folder name; the repository SHALL live in `scripts-repos/<folder>`. An optional branch MAY be specified.

#### Scenario: Valid repository entry
- **WHEN** the configuration lists a repository with a name, URL and folder
- **THEN** the repository is resolved to `scripts-repos/<folder>`

#### Scenario: Incomplete repository entry
- **WHEN** a repository entry lacks its name, URL or folder, or its name duplicates another repository
- **THEN** validation fails and identifies the offending entry

### Requirement: Server group and server definitions
The configuration SHALL contain a list of server groups, each with a unique name, an optional Windows Credential Manager target name, and a list of servers. Each server SHALL have a name (host or `host\instance`, optionally with port) and a SQL Server version expressed as a release year (for example `2016`), and MAY have a target database (default `master`) and a SQL login user name and password.

#### Scenario: Server inherits the group credential
- **WHEN** a server has no user name or password and its group has a credential target
- **THEN** the server is associated with the group's Windows credential

#### Scenario: Server overrides the group credential
- **WHEN** a server has a user name and password
- **THEN** that SQL login is used for the server instead of any group credential

#### Scenario: No credential anywhere
- **WHEN** neither the server nor its group defines a credential
- **THEN** the server is associated with the current Windows identity of the operator

#### Scenario: Invalid server version
- **WHEN** a server's version is missing or is not a four-digit release year
- **THEN** validation fails and identifies the server and group

#### Scenario: Partial SQL login
- **WHEN** a server defines a user name without a password, or a password without a user name
- **THEN** validation fails and identifies the server and group

### Requirement: Script definitions
The configuration SHALL contain a list of scripts, each referencing a configured repository by name, a file path relative to that repository's folder, and a minimum SQL Server version expressed as a release year. Scripts SHALL be deployed in the order listed.

#### Scenario: Script references unknown repository
- **WHEN** a script entry references a repository name that is not configured
- **THEN** validation fails and identifies the script entry

#### Scenario: Script path escapes the repository
- **WHEN** a script path resolves outside its repository folder
- **THEN** validation fails and identifies the script entry

### Requirement: Credential secrecy
A group's Windows credential SHALL be referenced only by its Windows Credential Manager target name and its secret SHALL NOT be stored in the configuration. `config.json` SHALL be excluded from version control, and no script or log output SHALL print passwords.

#### Scenario: Credential target resolved
- **WHEN** a group references a Credential Manager target that exists for the operator
- **THEN** the script obtains the user name and password from it at run time

#### Scenario: Credential target not found
- **WHEN** a group references a Credential Manager target that does not exist
- **THEN** servers of that group are reported as failed with a message naming the target, without attempting a connection

#### Scenario: Config is git-ignored
- **WHEN** the operator copies `config.json.sample` to `config.json`
- **THEN** `git status` does not list `config.json` as an untracked file

### Requirement: Anonymized sample configuration
The repository SHALL include `config.json.sample`, a complete and valid example containing the three default repositories (Ola Hallengren's Maintenance Solution, Brent Ozar's First Responder Kit, Adam Machanic's sp_WhoIsActive), at least two server groups, and their scripts, with only anonymized server names, credential targets and passwords.

#### Scenario: Sample passes validation
- **WHEN** `config.json.sample` is copied to `config.json` without edits
- **THEN** it passes configuration validation

#### Scenario: Sample contains no real data
- **WHEN** the sample is inspected
- **THEN** it contains only placeholder server names, user names and passwords
