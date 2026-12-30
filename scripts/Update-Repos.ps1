<#
.SYNOPSIS
Clones or updates every Git repository listed in config.json under scripts-repos/<folder>.

.DESCRIPTION
For each configured repository: clones it when scripts-repos/<folder> does not exist, otherwise runs
"git pull --ff-only". A failure on one repository does not stop the others. The exit code is 1 when any
repository failed, otherwise 0.

.PARAMETER ConfigPath
Path to the configuration file. Defaults to config.json in the repository root.

.PARAMETER Repository
Optional repository names (as in config.json) to refresh. Defaults to all configured repositories.

.EXAMPLE
.\scripts\Update-Repos.ps1

.EXAMPLE
.\scripts\Update-Repos.ps1 -Repository FirstResponderKit, sp_WhoIsActive
#>
[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string[]]$Repository
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')

function Invoke-Git {
    # Runs git, returns its output lines and throws with that output when git exits non-zero.
    param([Parameter(Mandatory)][string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $output = @(& git @Arguments 2>&1 | ForEach-Object { "$_" }) }
    finally { $ErrorActionPreference = $previous }
    if ($LASTEXITCODE -ne 0) {
        throw ("git $($Arguments -join ' ') failed (exit code $LASTEXITCODE): " + ($output -join ' ')).Trim()
    }
    return $output
}

function Update-OneRepository {
    param($Repo)

    if (-not (Test-Path -LiteralPath $Repo.Path)) {
        $arguments = @('clone')
        if ($Repo.Branch) { $arguments += @('--branch', $Repo.Branch) }
        $arguments += @($Repo.Url, $Repo.Path)
        Invoke-Git $arguments | Out-Null
        return @{ Status = 'Cloned'; Message = "Cloned $($Repo.Url)" }
    }

    $isRepository = (Test-Path -LiteralPath (Join-Path $Repo.Path '.git')) -and
    (@(Invoke-Git @('-C', $Repo.Path, 'rev-parse', '--is-inside-work-tree'))[0] -eq 'true')
    if (-not $isRepository) {
        throw "Folder '$($Repo.Path)' already exists but is not a Git repository; it was left untouched."
    }

    $output = Invoke-Git @('-C', $Repo.Path, 'pull', '--ff-only')
    return @{ Status = 'Updated'; Message = ($output | Where-Object { $_ } | Select-Object -Last 1) }
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'Git is required but was not found on PATH. Install Git for Windows (https://git-scm.com) and retry.'
}

$configParameters = @{}
if ($ConfigPath) { $configParameters.Path = $ConfigPath }
$config = Get-DeploymentConfig @configParameters

$repositories = @($config.Repositories)
if ($Repository) {
    $unknown = @($Repository | Where-Object { $name = $_; -not ($config.Repositories | Where-Object { $_.Name -ieq $name }) })
    if ($unknown.Count -gt 0) {
        throw "Unknown repository name(s): $($unknown -join ', '). Configured repositories: $(($config.Repositories.Name) -join ', ')."
    }
    $repositories = @($config.Repositories | Where-Object { $name = $_.Name; $Repository | Where-Object { $_ -ieq $name } })
}

$results = foreach ($repo in $repositories) {
    Write-Host "[$($repo.Name)] refreshing into $($repo.Path)"
    try {
        $outcome = Update-OneRepository $repo
        Write-Host "[$($repo.Name)] $($outcome.Status): $($outcome.Message)"
        [pscustomobject]@{ Repository = $repo.Name; Status = $outcome.Status; Message = $outcome.Message }
    }
    catch {
        Write-Host "[$($repo.Name)] Failed: $($_.Exception.Message)" -ForegroundColor Red
        [pscustomobject]@{ Repository = $repo.Name; Status = 'Failed'; Message = $_.Exception.Message }
    }
}

Write-ResultSummary $results
exit (Get-ResultExitCode $results)
