# Repository Refresh Specification

## Purpose

Keeps local copies of every configured Git repository up to date under `scripts-repos/`, cloning those not yet present and pulling those already cloned.

## Requirements

### Requirement: Clone missing repositories
The refresh script SHALL clone each configured repository from its URL into `scripts-repos/<folder>` when that folder does not exist, checking out the configured branch when one is specified.

#### Scenario: First run
- **WHEN** `scripts-repos/<folder>` does not exist
- **THEN** the repository is cloned into that folder and reported as cloned

#### Scenario: Branch specified
- **WHEN** a repository entry specifies a branch and its folder does not exist
- **THEN** the clone checks out that branch

### Requirement: Pull existing repositories
The refresh script SHALL update each repository whose folder already exists by pulling the latest changes from its remote, without creating merge commits or altering local uncommitted work.

#### Scenario: Repository already cloned
- **WHEN** `scripts-repos/<folder>` exists and is a Git repository
- **THEN** the latest changes are pulled and the repository is reported as updated

#### Scenario: Pull cannot fast-forward
- **WHEN** the pull cannot be completed as a fast-forward
- **THEN** the repository is reported as failed with the Git error and its contents are left unchanged

### Requirement: Folder that is not a repository
The refresh script SHALL NOT overwrite or delete an existing folder that is not a Git repository.

#### Scenario: Folder exists but has no Git metadata
- **WHEN** `scripts-repos/<folder>` exists and is not a Git repository
- **THEN** the repository is reported as failed with an explanatory message and the folder is left untouched

### Requirement: Failure isolation and reporting
The refresh script SHALL process every configured repository even when some fail, print a per-repository result and a final summary, and exit with a non-zero code if any repository failed.

#### Scenario: One repository fails
- **WHEN** one of three repositories cannot be refreshed
- **THEN** the other two are still refreshed, the summary lists the failure, and the exit code is non-zero

#### Scenario: All succeed
- **WHEN** every repository is cloned or pulled successfully
- **THEN** the exit code is zero

### Requirement: Optional repository filter
The refresh script SHALL accept an optional list of repository names and, when given, refresh only those repositories.

#### Scenario: Filter by name
- **WHEN** the operator passes one repository name
- **THEN** only that repository is refreshed

#### Scenario: Unknown repository name
- **WHEN** a supplied name is not in the configuration
- **THEN** the script stops with an error listing the configured names

### Requirement: Git prerequisite
The refresh script SHALL verify that Git is available before doing any work.

#### Scenario: Git missing
- **WHEN** `git` is not found on the operator's `PATH`
- **THEN** the script stops with an error stating that Git is required
