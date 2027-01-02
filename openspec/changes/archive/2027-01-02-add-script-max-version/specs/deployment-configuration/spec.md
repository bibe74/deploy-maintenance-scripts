# Deployment Configuration Delta

## MODIFIED Requirements

### Requirement: Script definitions
The configuration SHALL contain scripts referencing a configured repository by name, a file path relative to its folder, and a mandatory `minVersion` release year. An optional `maxVersion` SHALL be a four-digit release year at or above `minVersion`; omission or null SHALL mean no upper bound. Scripts SHALL be deployed in the order listed. Invalid version bounds SHALL fail validation before any repository or server is touched.

#### Scenario: Script references unknown repository
- **WHEN** a script entry references a repository name that is not configured
- **THEN** validation fails and identifies the script entry

#### Scenario: Script path escapes the repository
- **WHEN** a script path resolves outside its repository folder
- **THEN** validation fails and identifies the script entry

#### Scenario: Minimum remains mandatory
- **WHEN** a script omits `minVersion`, supplies null, or supplies a value that is not a four-digit release year
- **THEN** validation fails and identifies the script entry and `minVersion`, even if a valid `maxVersion` is present

#### Scenario: No maximum configured
- **WHEN** a valid script omits `maxVersion` or supplies null
- **THEN** validation succeeds and the script has no upper version bound

#### Scenario: Valid bounded range
- **WHEN** a script has `minVersion` 2016 and `maxVersion` 2022
- **THEN** validation succeeds with those inclusive bounds

#### Scenario: Single-release range
- **WHEN** a script has `minVersion` 2019 and `maxVersion` 2019
- **THEN** validation succeeds with support restricted to release year 2019

#### Scenario: Invalid maximum format
- **WHEN** a script supplies a non-null `maxVersion` that is not a four-digit release year, such as an empty string, `sixteen`, `22`, a boolean, or a fractional number
- **THEN** validation fails and identifies the script entry and `maxVersion`

#### Scenario: Maximum below minimum
- **WHEN** a script has `minVersion` 2019 and `maxVersion` 2016
- **THEN** validation fails and identifies the script entry and the inverted range

#### Scenario: Multiple configuration problems
- **WHEN** an invalid maximum bound occurs alongside other configuration problems
- **THEN** validation reports the bound problem together with the other problems in a single error before any repository or server is touched
