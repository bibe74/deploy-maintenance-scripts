# Tasks

## 1. Configuration bounds

- [x] 1.1 Extend `Get-DeploymentConfig` in `scripts\Common.ps1` to validate optional `maxVersion`, reject inverted ranges, preserve mandatory `minVersion`, and normalize `MaxVersion` to an integer or null; verify with focused Pester configuration tests.
- [x] 1.2 Add cases to `tests\Common.Tests.ps1` for absent/null bounds, valid numeric and numeric-string bounds, equality, invalid formats, inverted ranges, missing minimum with a maximum present, and aggregated errors; verify `Invoke-Pester .\tests\Common.Tests.ps1` passes.
- [x] 1.3 Update the README configuration reference and illustrative JSON, and demonstrate null `maxVersion` in one anonymized sample script without inferring real compatibility limits or overwriting existing edits; verify the sample passes `Get-DeploymentConfig` and the reference states required minimum, optional maximum, null/omission semantics, and range validation.

## 2. Deployment range gating

- [x] 2.1 Add the explicit non-null above-maximum check in `scripts\Deploy-Scripts.ps1` before file checks, retaining the existing minimum branch and skip-result pattern; verify version skips report the violated bound in both deployment and preview.
- [x] 2.2 Extend `tests\Deploy-Scripts.Tests.ps1` with preview cases spanning both boundaries, interior and outside versions, equal bounds, absent/null maximum, mixed script eligibility and result order, and a missing file above the maximum; verify `Invoke-Pester .\tests\Deploy-Scripts.Tests.ps1` passes.
- [x] 2.3 Add a non-preview all-above-maximum case using the existing no-connection test pattern and SqlServer-module guard; verify all results are `Skipped`, the exit code is zero, and no connection failure is reported, recording any environment-based skip.
- [x] 2.4 Update deployment comment-based help and README version-gating/result descriptions; verify they describe inclusive configured-year bounds, too-new skips, preview parity, and no connection when all scripts are out of range.

## 3. Integrated verification

- [x] 3.1 Run `Invoke-Pester -Path .\tests\Common.Tests.ps1, .\tests\Deploy-Scripts.Tests.ps1` on available supported PowerShell hosts and record pass/fail/skip counts; verify legacy minimum-only cases still pass and any unavailable host or module is explicitly noted.
- [x] 3.2 Run `openspec validate add-script-max-version --strict` and `git diff --check`; verify the change remains valid and contains no whitespace errors or private configuration data.

## Verification results

- PowerShell 7, Pester 3.4: 47 passed, 0 failed, 0 skipped, 1 inconclusive (the existing module-hiding test cannot hide SqlServer on this host).
- Windows PowerShell 5.1, Pester 3.4: 43 passed, 0 failed, 5 skipped because SqlServer is unavailable on this host. Retried with process-only `-ExecutionPolicy Bypass` after the default policy blocked test loading; no machine policy was changed.
- The new non-preview all-above-maximum test passed on PowerShell 7, including no connection or credential resolution and exit code zero.
- Strict OpenSpec validation and `git diff --check` passed. The sample validation test passed on both hosts; private `config.json` was not edited and pre-existing sample version edits were preserved.
