<#
.SYNOPSIS
Deploys every configured script to all servers of a server group.

.DESCRIPTION
For each server in the group, runs each script from config.json (in configured order) against the server's
database (default master). A script is skipped on servers whose configured version is below the script's
minimum version or above its optional maximum version. Both bounds are inclusive; no connection is made
to a server when all scripts are skipped.

Authentication, in order of precedence: the server's own SQL login (username/password), the group's Windows
credential (Windows Credential Manager target, used for Windows authentication), the current Windows identity.

A failure never stops the run: remaining scripts and servers are still processed. The exit code is 1 when any
script failed, otherwise 0.

.PARAMETER ServerGroup
Name of the server group (as in config.json) to deploy to.

.PARAMETER ConfigPath
Path to the configuration file. Defaults to config.json in the repository root.

.EXAMPLE
.\scripts\Deploy-Scripts.ps1 -ServerGroup Production -WhatIf

.EXAMPLE
.\scripts\Deploy-Scripts.ps1 -ServerGroup Production
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [string]$ServerGroup,

    [string]$ConfigPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Common.ps1')

function Invoke-ServerScripts {
    # Connects to one server and runs the given scripts. Never throws: returns one result per script.
    param($Server, [object[]]$Scripts, $Settings, [pscredential]$SqlCredential)

    $connection = @{
        ServerInstance = $Server.Name
        Database       = $Server.Database
        QueryTimeout   = $Settings.QueryTimeoutSeconds
        ErrorAction    = 'Stop'
    }
    if ($SqlCredential) { $connection.Credential = $SqlCredential }
    if ($Settings.TrustServerCertificate -and (Get-Command Invoke-Sqlcmd).Parameters.ContainsKey('TrustServerCertificate')) {
        $connection.TrustServerCertificate = $true
    }
    $secrets = @($Server.Password)

    try {
        Invoke-Sqlcmd @connection -Query 'SELECT 1 AS Connected' | Out-Null
    }
    catch {
        $message = Protect-Secret -Message "Cannot connect: $($_.Exception.Message)" -Secret $secrets
        return @($Scripts | ForEach-Object { New-DeploymentResult -Server $Server.Name -Script $_.RelativePath -Status Failed -Message $message })
    }

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($script in $Scripts) {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            Invoke-Sqlcmd @connection -InputFile $script.FullPath -AbortOnError -DisableVariables | Out-Null
            $results.Add((New-DeploymentResult -Server $Server.Name -Script $script.RelativePath -Status Deployed -Message ('{0:N1}s' -f $watch.Elapsed.TotalSeconds)))
        }
        catch {
            $message = Protect-Secret -Message $_.Exception.Message -Secret $secrets
            $results.Add((New-DeploymentResult -Server $Server.Name -Script $script.RelativePath -Status Failed -Message $message))
        }
    }
    return $results.ToArray()
}

function Write-ResultLine {
    param($Result)
    $color = switch ($Result.Status) { 'Failed' { 'Red' } 'Deployed' { 'Green' } 'WouldDeploy' { 'Cyan' } default { 'Yellow' } }
    Write-Host "  [$($Result.Server)] $($Result.Script): $($Result.Status) $($Result.Message)".TrimEnd() -ForegroundColor $color
}

$configParameters = @{}
if ($ConfigPath) { $configParameters.Path = $ConfigPath }
$config = Get-DeploymentConfig @configParameters

$group = $config.ServerGroups | Where-Object { $_.Name -ieq $ServerGroup } | Select-Object -First 1
if (-not $group) {
    throw "Unknown server group '$ServerGroup'. Configured groups: $(($config.ServerGroups.Name) -join ', ')."
}

if (-not $WhatIfPreference) {
    if (-not (Get-Module -ListAvailable -Name SqlServer)) {
        throw 'The SqlServer PowerShell module is required. Install it with: Install-Module SqlServer -Scope CurrentUser'
    }
    Import-Module SqlServer -ErrorAction Stop
}

Write-Host "Deploying to group '$($group.Name)' ($(@($group.Servers).Count) server(s), $(@($config.Scripts).Count) script(s))"

$groupCredential = $null
$groupCredentialError = $null
$allResults = New-Object System.Collections.Generic.List[object]

# Reports list scripts in configured order, whichever of them were skipped.
$scriptOrder = @{}
for ($i = 0; $i -lt @($config.Scripts).Count; $i++) {
    if (-not $scriptOrder.ContainsKey($config.Scripts[$i].RelativePath)) { $scriptOrder[$config.Scripts[$i].RelativePath] = $i }
}

foreach ($server in $group.Servers) {
    Write-Host "[$($server.Name)] version $($server.Version), database $($server.Database)"
    $serverResults = New-Object System.Collections.Generic.List[object]
    $toDeploy = New-Object System.Collections.Generic.List[object]

    foreach ($script in $config.Scripts) {
        if ($server.Version -lt $script.MinVersion) {
            $status = if ($WhatIfPreference) { 'WouldSkip' } else { 'Skipped' }
            $serverResults.Add((New-DeploymentResult -Server $server.Name -Script $script.RelativePath -Status $status -Message "server version $($server.Version) is below the minimum $($script.MinVersion)"))
        }
        elseif ($null -ne $script.MaxVersion -and $server.Version -gt $script.MaxVersion) {
            $status = if ($WhatIfPreference) { 'WouldSkip' } else { 'Skipped' }
            $serverResults.Add((New-DeploymentResult -Server $server.Name -Script $script.RelativePath -Status $status -Message "server version $($server.Version) is above the maximum $($script.MaxVersion)"))
        }
        elseif (-not (Test-Path -LiteralPath $script.FullPath -PathType Leaf)) {
            $serverResults.Add((New-DeploymentResult -Server $server.Name -Script $script.RelativePath -Status Failed -Message "script file not found: $($script.FullPath). Run scripts\Update-Repos.ps1 first."))
        }
        else {
            $toDeploy.Add($script)
        }
    }

    if ($toDeploy.Count -gt 0) {
        if ($WhatIfPreference) {
            foreach ($script in $toDeploy) {
                $serverResults.Add((New-DeploymentResult -Server $server.Name -Script $script.RelativePath -Status WouldDeploy -Message 'would deploy'))
            }
        }
        elseif ($PSCmdlet.ShouldProcess("$($server.Name) ($($server.Database))", "Deploy $($toDeploy.Count) script(s)")) {
            if ($server.Username) {
                $sqlCredential = New-Object pscredential($server.Username, (ConvertTo-SecureString $server.Password -AsPlainText -Force))
                $serverResults.AddRange([object[]](Invoke-ServerScripts $server $toDeploy $config.Settings $sqlCredential))
            }
            elseif ($group.CredentialTarget) {
                if (-not $groupCredential -and -not $groupCredentialError) {
                    try { $groupCredential = Get-StoredCredential -Target $group.CredentialTarget }
                    catch { $groupCredentialError = $_.Exception.Message }
                }
                if ($groupCredentialError) {
                    foreach ($script in $toDeploy) {
                        $serverResults.Add((New-DeploymentResult -Server $server.Name -Script $script.RelativePath -Status Failed -Message $groupCredentialError))
                    }
                }
                else {
                    # Windows authentication as the group's account, presented via a "new credentials" logon.
                    try {
                        $serverResults.AddRange([object[]](Invoke-WithNetOnlyCredential -Credential $groupCredential -ScriptBlock {
                                    Invoke-ServerScripts $server $toDeploy $config.Settings $null
                                }))
                    }
                    catch {
                        foreach ($script in $toDeploy) {
                            $serverResults.Add((New-DeploymentResult -Server $server.Name -Script $script.RelativePath -Status Failed -Message "Could not log on as the group credential: $($_.Exception.Message)"))
                        }
                    }
                }
            }
            else {
                $serverResults.AddRange([object[]](Invoke-ServerScripts $server $toDeploy $config.Settings $null))
            }
        }
        else {
            foreach ($script in $toDeploy) {
                $serverResults.Add((New-DeploymentResult -Server $server.Name -Script $script.RelativePath -Status Skipped -Message 'declined at confirmation'))
            }
        }
    }

    foreach ($result in @($serverResults | Sort-Object { $scriptOrder[$_.Script] })) {
        Write-ResultLine $result
        $allResults.Add($result)
    }
}

Write-ResultSummary $allResults.ToArray()
exit (Get-ResultExitCode $allResults.ToArray())
