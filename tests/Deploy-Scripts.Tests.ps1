# Integration tests for scripts/Deploy-Scripts.ps1. No SQL Server is required: they cover validation, version
# gating, preview mode and failure reporting. Tests that run a real (non-preview) deployment need the SqlServer module and
# are skipped when it is not installed for the host running the tests. Script files are created under the real scripts-repos folder in a
# 'pester-deploy' folder that is removed afterwards.

$hasSqlModule = [bool](Get-Module -ListAvailable -Name SqlServer)

Describe 'Deploy-Scripts.ps1' {
    BeforeEach {
        $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).ProviderPath
        $script:scriptPath = Join-Path $repoRoot 'scripts\Deploy-Scripts.ps1'
        $script:fixtureDir = Join-Path $repoRoot 'scripts-repos\pester-deploy'
        $script:hostExe = (Get-Process -Id $PID).Path
        $script:work = Join-Path $TestDrive 'work'
        New-Item -ItemType Directory -Path $work -Force | Out-Null
        New-Item -ItemType Directory -Path $fixtureDir -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $fixtureDir 'old.sql') -Value 'select 1'
        Set-Content -LiteralPath (Join-Path $fixtureDir 'new.sql') -Value 'select 2'

        function script:Write-Config {
            param([object[]]$Groups, [object[]]$Scripts)
            if (-not $Scripts) {
                $Scripts = @(
                    [ordered]@{ repository = 'Fixture'; path = 'old.sql'; minVersion = 2008 },
                    [ordered]@{ repository = 'Fixture'; path = 'new.sql'; minVersion = 2016 }
                )
            }
            $config = [ordered]@{
                repositories = @([ordered]@{ name = 'Fixture'; url = 'https://example.invalid/x.git'; folder = 'pester-deploy' })
                serverGroups = $Groups
                scripts      = $Scripts
            }
            $path = Join-Path $work 'config.json'
            $config | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $path -Encoding UTF8
            return $path
        }

        function script:Invoke-Deploy {
            param([string[]]$Arguments)
            $output = & $hostExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $scriptPath @Arguments 2>&1 | Out-String
            return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
        }
    }

    AfterEach {
        if (Test-Path -LiteralPath $fixtureDir) { Remove-Item -LiteralPath $fixtureDir -Recurse -Force }
    }

    It 'requires the ServerGroup parameter' {
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'S'; version = 2019 }) })
        $run = Invoke-Deploy @('-ConfigPath', $config)
        $run.ExitCode | Should Not Be 0
        $run.Output | Should Match 'ServerGroup'
    }

    It 'rejects an unknown group and lists the configured ones' {
        $config = Write-Config @([ordered]@{ name = 'Alpha'; servers = @([ordered]@{ name = 'S'; version = 2019 }) })
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'Nope')
        $run.ExitCode | Should Not Be 0
        $run.Output | Should Match "Unknown server group 'Nope'"
        $run.Output | Should Match 'Alpha'
    }

    It 'matches the group name case-insensitively' {
        $config = Write-Config @([ordered]@{ name = 'Alpha'; servers = @([ordered]@{ name = 'S'; version = 2019 }) })
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'ALPHA', '-WhatIf')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match "group 'Alpha'"
    }

    It 'previews would-deploy and would-skip by minimum version with -WhatIf' {
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @(
                    [ordered]@{ name = 'OLD01'; version = 2012 },
                    [ordered]@{ name = 'NEW01'; version = 2016 }) })
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G', '-WhatIf')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match '\[OLD01\] old\.sql: WouldDeploy'
        $run.Output | Should Match '\[OLD01\] new\.sql: WouldSkip'
        $run.Output | Should Match '\[NEW01\] old\.sql: WouldDeploy'
        $run.Output | Should Match '\[NEW01\] new\.sql: WouldDeploy'
    }

    It 'deploys when the server version equals the minimum and skips below it' {
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'EQ01'; version = 2016 }, [ordered]@{ name = 'LOW01'; version = 2014 }) })
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G', '-WhatIf')
        $run.Output | Should Match '\[EQ01\] new\.sql: WouldDeploy'
        $run.Output | Should Match '\[LOW01\] new\.sql: WouldSkip server version 2014 is below the minimum 2016'
    }

    It 'never connects when every script is skipped and exits 0' -Skip:(-not $hasSqlModule) {
        $scripts = @([ordered]@{ repository = 'Fixture'; path = 'new.sql'; minVersion = 2019 })
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'tcp:127.0.0.1,1'; version = 2012 }) }) $scripts
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match 'Skipped'
        $run.Output | Should Not Match 'Cannot connect'
    }

    It 'previews inclusive bounds and reports both out-of-range reasons' {
        $scripts = @([ordered]@{ repository = 'Fixture'; path = 'new.sql'; minVersion = 2016; maxVersion = 2022 })
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @(
                    [ordered]@{ name = 'LOW'; version = 2014 },
                    [ordered]@{ name = 'MIN'; version = 2016 },
                    [ordered]@{ name = 'MID'; version = 2019 },
                    [ordered]@{ name = 'MAX'; version = 2022 },
                    [ordered]@{ name = 'HIGH'; version = 2025 }) }) $scripts
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G', '-WhatIf')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match '\[LOW\] new\.sql: WouldSkip server version 2014 is below the minimum 2016'
        foreach ($name in @('MIN', 'MID', 'MAX')) {
            $run.Output | Should Match "\[$name\] new\.sql: WouldDeploy"
        }
        $run.Output | Should Match '\[HIGH\] new\.sql: WouldSkip server version 2025 is above the maximum 2022'
    }

    It 'restricts equal bounds to a single release' {
        $scripts = @([ordered]@{ repository = 'Fixture'; path = 'new.sql'; minVersion = 2019; maxVersion = 2019 })
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @(
                    [ordered]@{ name = 'LOW'; version = 2016 },
                    [ordered]@{ name = 'EQ'; version = 2019 },
                    [ordered]@{ name = 'HIGH'; version = 2022 }) }) $scripts
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G', '-WhatIf')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match '\[LOW\] new\.sql: WouldSkip'
        $run.Output | Should Match '\[EQ\] new\.sql: WouldDeploy'
        $run.Output | Should Match '\[HIGH\] new\.sql: WouldSkip'
    }

    It 'keeps absent and null maximums eligible on newer releases' {
        $scripts = @(
            [ordered]@{ repository = 'Fixture'; path = 'old.sql'; minVersion = 2016 },
            [ordered]@{ repository = 'Fixture'; path = 'new.sql'; minVersion = 2016; maxVersion = $null })
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'S'; version = 2025 }) }) $scripts
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G', '-WhatIf')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match '\[S\] old\.sql: WouldDeploy'
        $run.Output | Should Match '\[S\] new\.sql: WouldDeploy'
    }

    It 'keeps mixed eligibility results in configured script order' {
        $scripts = @(
            [ordered]@{ repository = 'Fixture'; path = 'old.sql'; minVersion = 2016 },
            [ordered]@{ repository = 'Fixture'; path = 'new.sql'; minVersion = 2016; maxVersion = 2019 })
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'S'; version = 2022 }) }) $scripts
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G', '-WhatIf')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match '(?s)\[S\] old\.sql: WouldDeploy.*\[S\] new\.sql: WouldSkip'
    }

    It 'skips above the maximum before checking for a missing script file' {
        Remove-Item -LiteralPath (Join-Path $fixtureDir 'new.sql')
        $scripts = @([ordered]@{ repository = 'Fixture'; path = 'new.sql'; minVersion = 2016; maxVersion = 2019 })
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'S'; version = 2022 }) }) $scripts
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G', '-WhatIf')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match '\[S\] new\.sql: WouldSkip server version 2022 is above the maximum 2019'
        $run.Output | Should Not Match 'script file not found'
    }

    It 'never connects or resolves credentials when every script is above its maximum' -Skip:(-not $hasSqlModule) {
        $scripts = @(
            [ordered]@{ repository = 'Fixture'; path = 'old.sql'; minVersion = 2008; maxVersion = 2016 },
            [ordered]@{ repository = 'Fixture'; path = 'new.sql'; minVersion = 2016; maxVersion = 2019 })
        $config = Write-Config @([ordered]@{ name = 'G'; credentialTarget = 'Pester-NoSuchTarget'; servers = @(
                    [ordered]@{ name = 'tcp:127.0.0.1,1'; version = 2022 }) }) $scripts
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G')
        $run.ExitCode | Should Be 0
        $run.Output | Should Match 'old\.sql: Skipped server version 2022 is above the maximum 2016'
        $run.Output | Should Match 'new\.sql: Skipped server version 2022 is above the maximum 2019'
        $run.Output | Should Not Match 'Cannot connect|Pester-NoSuchTarget|Failed'
    }

    It 'reports a missing script file as failed and exits 1' {
        Remove-Item -LiteralPath (Join-Path $fixtureDir 'new.sql')
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'S'; version = 2019 }) })
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G', '-WhatIf')
        $run.ExitCode | Should Be 1
        $run.Output | Should Match 'script file not found'
        $run.Output | Should Match 'Update-Repos'
    }

    It 'continues with the next server after an unreachable one and exits 1' -Skip:(-not $hasSqlModule) {
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @(
                    [ordered]@{ name = 'tcp:127.0.0.1,1'; version = 2019 },
                    [ordered]@{ name = 'OLDSERVER'; version = 2008 }) })
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G')
        $run.ExitCode | Should Be 1
        $run.Output | Should Match 'Cannot connect'
        $run.Output | Should Match '\[OLDSERVER\] new\.sql: Skipped'
    }

    It 'fails servers of a group whose credential target does not exist, without connecting' -Skip:(-not $hasSqlModule) {
        $config = Write-Config @([ordered]@{ name = 'G'; credentialTarget = 'Pester-NoSuchTarget'; servers = @([ordered]@{ name = 'tcp:127.0.0.1,1'; version = 2019 }) })
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G')
        $run.ExitCode | Should Be 1
        $run.Output | Should Match "Pester-NoSuchTarget"
        $run.Output | Should Not Match 'Cannot connect'
    }

    It 'does not print SQL login passwords' -Skip:(-not $hasSqlModule) {
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'tcp:127.0.0.1,1'; version = 2019; username = 'sa_test'; password = 'Sup3rSecretValue' }) })
        $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G')
        $run.ExitCode | Should Be 1
        $run.Output | Should Not Match 'Sup3rSecretValue'
    }

    It 'stops with an install hint when the SqlServer module is missing' {
        $config = Write-Config @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'S'; version = 2019 }) })
        $empty = Join-Path $work 'no-modules'
        New-Item -ItemType Directory -Path $empty -Force | Out-Null
        $saved = $env:PSModulePath
        try {
            $env:PSModulePath = $empty
            $run = Invoke-Deploy @('-ConfigPath', $config, '-ServerGroup', 'G')
        }
        finally { $env:PSModulePath = $saved }
        if ($run.Output -match 'Deploying to group') {
            # PowerShell 7 always searches its built-in module paths, so the module cannot be hidden from it this way.
            if (Get-Command Set-ItResult -ErrorAction SilentlyContinue) { Set-ItResult -Inconclusive -Because 'host still finds SqlServer' }
            else { Set-TestInconclusive 'host still finds SqlServer' }
            return
        }
        $run.ExitCode | Should Not Be 0
        $run.Output | Should Match 'Install-Module SqlServer'
    }
}
