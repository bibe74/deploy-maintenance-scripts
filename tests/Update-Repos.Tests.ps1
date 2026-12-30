# Integration tests for scripts/Update-Repos.ps1 using throw-away local Git repositories.
# Clones land in the real scripts-repos folder under unique 'pester-*' names and are removed afterwards.

Describe 'Update-Repos.ps1' {
    BeforeEach {
        $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).ProviderPath
        $script:scriptPath = Join-Path $repoRoot 'scripts\Update-Repos.ps1'
        $script:reposDir = Join-Path $repoRoot 'scripts-repos'
        $script:hostExe = (Get-Process -Id $PID).Path
        $script:work = Join-Path $TestDrive 'work'
        New-Item -ItemType Directory -Path $work -Force | Out-Null
        $script:folders = @('pester-clone', 'pester-pull', 'pester-notrepo', 'pester-bad')

        function script:New-Upstream {
            param([string]$Name)
            $path = Join-Path $work $Name
            git init -q -b main $path 2>&1 | Out-Null
            Set-Content -LiteralPath (Join-Path $path 'a.sql') -Value 'select 1'
            git -C $path add a.sql 2>&1 | Out-Null
            git -C $path -c user.name=t -c user.email=t@example.invalid commit -q -m first 2>&1 | Out-Null
            return $path
        }

        function script:Write-Config {
            param([object[]]$Repositories)
            $config = [ordered]@{
                repositories = $Repositories
                serverGroups = @([ordered]@{ name = 'G'; servers = @([ordered]@{ name = 'S'; version = 2019 }) })
                scripts      = @([ordered]@{ repository = $Repositories[0].name; path = 'a.sql'; minVersion = 2012 })
            }
            $path = Join-Path $work 'config.json'
            $config | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $path -Encoding UTF8
            return $path
        }

        function script:Remove-Clones {
            foreach ($folder in $folders) {
                $path = Join-Path $reposDir $folder
                if (Test-Path -LiteralPath $path) {
                    Get-ChildItem -LiteralPath $path -Recurse -Force | ForEach-Object { $_.Attributes = 'Normal' }
                    Remove-Item -LiteralPath $path -Recurse -Force
                }
            }
        }

        function script:Invoke-UpdateRepos {
            param([string[]]$Arguments)
            $output = & $hostExe -NoProfile -ExecutionPolicy Bypass -File $scriptPath @Arguments 2>&1 | Out-String
            return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
        }

        Remove-Clones
    }

    AfterEach {
        Remove-Clones
    }

    It 'clones a missing repository, then pulls it on the next run' {
        $up = New-Upstream 'up-clone'
        $config = Write-Config @([ordered]@{ name = 'Clone'; url = $up; folder = 'pester-clone' })

        $first = Invoke-UpdateRepos @('-ConfigPath', $config)
        $first.ExitCode | Should Be 0
        $first.Output | Should Match 'Cloned'
        Test-Path (Join-Path $reposDir 'pester-clone\a.sql') | Should Be $true

        Set-Content -LiteralPath (Join-Path $up 'b.sql') -Value 'select 2'
        git -C $up add b.sql 2>&1 | Out-Null
        git -C $up -c user.name=t -c user.email=t@example.invalid commit -q -m second 2>&1 | Out-Null

        $second = Invoke-UpdateRepos @('-ConfigPath', $config)
        $second.ExitCode | Should Be 0
        $second.Output | Should Match 'Updated'
        Test-Path (Join-Path $reposDir 'pester-clone\b.sql') | Should Be $true
    }

    It 'leaves a non-repository folder untouched and still refreshes the others' {
        $up = New-Upstream 'up-ok'
        New-Item -ItemType Directory -Path (Join-Path $reposDir 'pester-notrepo') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $reposDir 'pester-notrepo\keep.txt') -Value 'mine'
        $config = Write-Config @(
            [ordered]@{ name = 'NotRepo'; url = $up; folder = 'pester-notrepo' },
            [ordered]@{ name = 'Good'; url = $up; folder = 'pester-clone' }
        )

        $run = Invoke-UpdateRepos @('-ConfigPath', $config)
        $run.ExitCode | Should Be 1
        $run.Output | Should Match 'not a Git repository'
        Test-Path (Join-Path $reposDir 'pester-notrepo\keep.txt') | Should Be $true
        Test-Path (Join-Path $reposDir 'pester-clone\a.sql') | Should Be $true
    }

    It 'reports a failing clone and exits non-zero' {
        $config = Write-Config @([ordered]@{ name = 'Bad'; url = (Join-Path $work 'does-not-exist'); folder = 'pester-bad' })
        $run = Invoke-UpdateRepos @('-ConfigPath', $config)
        $run.ExitCode | Should Be 1
        $run.Output | Should Match 'Failed'
    }

    It 'refreshes only the repositories named with -Repository' {
        $up = New-Upstream 'up-filter'
        $config = Write-Config @(
            [ordered]@{ name = 'One'; url = $up; folder = 'pester-clone' },
            [ordered]@{ name = 'Two'; url = $up; folder = 'pester-pull' }
        )
        $run = Invoke-UpdateRepos @('-ConfigPath', $config, '-Repository', 'two')
        $run.ExitCode | Should Be 0
        Test-Path (Join-Path $reposDir 'pester-pull\a.sql') | Should Be $true
        Test-Path (Join-Path $reposDir 'pester-clone') | Should Be $false
    }

    It 'rejects an unknown repository name and lists the configured ones' {
        $up = New-Upstream 'up-unknown'
        $config = Write-Config @([ordered]@{ name = 'One'; url = $up; folder = 'pester-clone' })
        $run = Invoke-UpdateRepos @('-ConfigPath', $config, '-Repository', 'Ghost')
        $run.ExitCode | Should Not Be 0
        $run.Output | Should Match 'Unknown repository'
        $run.Output | Should Match 'One'
    }
}
