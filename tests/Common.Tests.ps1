# Pester tests for scripts/Common.ps1. Written to run on Pester 3.4 (Windows PowerShell 5.1) and Pester 5+.

Describe 'Get-DeploymentConfig' {
    BeforeEach {
        . (Join-Path $PSScriptRoot '..\scripts\Common.ps1')
        . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
    }

    It 'loads a valid configuration and applies defaults' {
        $config = Get-TestConfig (New-ValidConfigObject)
        $config.Repositories.Count | Should Be 2
        $config.Scripts[1].MinVersion | Should Be 2016
        $config.Settings.QueryTimeoutSeconds | Should Be 600
        $server = $config.ServerGroups[0].Servers[0]
        $server.Database | Should Be 'master'
        $server.Version | Should Be 2019
        $server.Username | Should Be $null
        $config.ServerGroups[0].Servers[1].Database | Should Be 'DBAdmin'
    }

    It 'resolves repository and script paths under scripts-repos' {
        $config = Get-TestConfig (New-ValidConfigObject)
        $config.Repositories[0].Path | Should Be ([System.IO.Path]::GetFullPath((Join-Path (Join-Path $TestDrive 'scripts-repos') 'repo-a')))
        $config.Scripts[1].FullPath | Should Be ([System.IO.Path]::GetFullPath((Join-Path (Join-Path (Join-Path $TestDrive 'scripts-repos') 'repo-b') 'sub\b.sql')))
    }

    It 'fails when the configuration file is missing and mentions the sample' {
        { Get-DeploymentConfig -Path (Join-Path $TestDrive 'nope.json') } | Should Throw 'config.json.sample'
    }

    It 'fails on malformed JSON' {
        $path = Join-Path $TestDrive 'bad.json'
        Set-Content -LiteralPath $path -Value '{ not json'
        { Get-DeploymentConfig -Path $path } | Should Throw 'not valid JSON'
    }

    It 'fails on an empty file' {
        $path = Join-Path $TestDrive 'empty.json'
        Set-Content -LiteralPath $path -Value ''
        { Get-DeploymentConfig -Path $path } | Should Throw 'not valid JSON'
    }

    It 'rejects a repository without url' {
        $c = New-ValidConfigObject
        $c.repositories[0].Remove('url')
        { Get-TestConfig $c } | Should Throw "Repository 'RepoA' is missing 'url'"
    }

    It 'rejects duplicate repository names' {
        $c = New-ValidConfigObject
        $c.repositories[1].name = 'repoa'
        { Get-TestConfig $c } | Should Throw 'defined more than once'
    }

    It 'rejects a repository folder that escapes scripts-repos' {
        $c = New-ValidConfigObject
        $c.repositories[0].folder = '..\outside'
        { Get-TestConfig $c } | Should Throw 'inside scripts-repos'
    }

    It 'rejects a server with an invalid version' {
        $c = New-ValidConfigObject
        $c.serverGroups[0].servers[0].version = 'sixteen'
        { Get-TestConfig $c } | Should Throw "Server 'SQL01' in group 'Prod'"
    }

    It 'rejects a server without a version' {
        $c = New-ValidConfigObject
        $c.serverGroups[1].servers[0].Remove('version')
        { Get-TestConfig $c } | Should Throw 'four-digit release year'
    }

    It 'rejects a username without a password' {
        $c = New-ValidConfigObject
        $c.serverGroups[0].servers[1].Remove('password')
        { Get-TestConfig $c } | Should Throw "both 'username' and 'password'"
    }

    It 'rejects a password without a username' {
        $c = New-ValidConfigObject
        $c.serverGroups[0].servers[1].Remove('username')
        { Get-TestConfig $c } | Should Throw "both 'username' and 'password'"
    }

    It 'rejects a script that references an unknown repository' {
        $c = New-ValidConfigObject
        $c.scripts[0].repository = 'Ghost'
        { Get-TestConfig $c } | Should Throw "unknown repository 'Ghost'"
    }

    It 'rejects a script path that escapes its repository' {
        $c = New-ValidConfigObject
        $c.scripts[0].path = '..\repo-b\b.sql'
        { Get-TestConfig $c } | Should Throw 'must stay inside repository'
    }

    It 'rejects an absolute script path' {
        $c = New-ValidConfigObject
        $c.scripts[0].path = 'C:\Windows\win.ini'
        { Get-TestConfig $c } | Should Throw 'must stay inside repository'
    }

    It 'rejects a script without a minimum version' {
        $c = New-ValidConfigObject
        $c.scripts[0].Remove('minVersion')
        { Get-TestConfig $c } | Should Throw "'minVersion'"
    }

    It 'reports every problem in a single error' {
        $c = New-ValidConfigObject
        $c.repositories[0].Remove('url')
        $c.scripts[0].Remove('minVersion')
        $message = $null
        try { Get-TestConfig $c } catch { $message = $_.Exception.Message }
        $message | Should Match "missing 'url'"
        $message | Should Match "'minVersion'"
    }

    It 'leaves omitted and null maximum versions unbounded' {
        $c = New-ValidConfigObject
        $c.scripts[1].maxVersion = $null
        $config = Get-TestConfig $c
        $config.Scripts[0].MaxVersion | Should Be $null
        $config.Scripts[1].MaxVersion | Should Be $null
    }

    It 'normalizes numeric and numeric-string maximum versions, including equal bounds' {
        $c = New-ValidConfigObject
        $c.scripts[0].maxVersion = 2022
        $c.scripts[1].maxVersion = '2016'
        $config = Get-TestConfig $c
        $config.Scripts[0].MaxVersion | Should Be 2022
        ($config.Scripts[0].MaxVersion -is [int]) | Should Be $true
        $config.Scripts[1].MaxVersion | Should Be 2016
        ($config.Scripts[1].MaxVersion -is [int]) | Should Be $true
    }

    It 'rejects malformed maximum versions' {
        foreach ($value in @('', 'sixteen', 22, $true, 2019.5)) {
            $c = New-ValidConfigObject
            $c.scripts[0].maxVersion = $value
            { Get-TestConfig $c } | Should Throw "Script 'a.sql' needs a 'maxVersion'"
        }
    }

    It 'rejects a maximum below the minimum' {
        $c = New-ValidConfigObject
        $c.scripts[0].maxVersion = 2008
        { Get-TestConfig $c } | Should Throw "Script 'a.sql' 'maxVersion' must be at or above 'minVersion'"
    }

    It 'still requires a valid minimum when a maximum is supplied' {
        foreach ($value in @($null, 'sixteen')) {
            $c = New-ValidConfigObject
            $c.scripts[0].minVersion = $value
            $c.scripts[0].maxVersion = 2022
            { Get-TestConfig $c } | Should Throw "'minVersion'"
        }
        $c = New-ValidConfigObject
        $c.scripts[0].Remove('minVersion')
        $c.scripts[0].maxVersion = 2022
        { Get-TestConfig $c } | Should Throw "'minVersion'"
    }

    It 'includes maximum version problems in the aggregate configuration error' {
        $c = New-ValidConfigObject
        $c.repositories[0].Remove('url')
        $c.scripts[0].maxVersion = 'invalid'
        $c.scripts[1].maxVersion = 2012
        $message = $null
        try { Get-TestConfig $c } catch { $message = $_.Exception.Message }
        $message | Should Match "missing 'url'"
        $message | Should Match "Script 'a.sql' needs a 'maxVersion'"
        $message | Should Match "Script 'sub/b.sql' 'maxVersion' must be at or above 'minVersion'"
    }

    It 'accepts config.json.sample unchanged' {
        $sample = Join-Path $PSScriptRoot '..\config.json.sample'
        $config = Get-DeploymentConfig -Path $sample
        $config.Repositories.Count | Should Be 3
        $config.ServerGroups.Count | Should BeGreaterThan 1
    }

    It 'keeps only placeholder passwords in config.json.sample' {
        $text = Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\config.json.sample') -Raw
        $text | Should Match 'CHANGE-ME'
    }
}

Describe 'Get-StoredCredential' {
    BeforeEach {
        . (Join-Path $PSScriptRoot '..\scripts\Common.ps1')
    }

    It 'fails with a helpful message when the target does not exist' {
        { Get-StoredCredential -Target 'DeployMaintenance-Test-DoesNotExist' } | Should Throw 'cmdkey /generic:DeployMaintenance-Test-DoesNotExist'
    }

    It 'reads a stored generic credential' {
        . (Join-Path $PSScriptRoot 'TestHelpers.ps1')
        Initialize-CredentialWriterType
        $target = 'DeployMaintenance-Test-RoundTrip'
        [DeployMaintenanceTests.CredentialWriter]::Write($target, 'TESTDOM\tester', 'S3cret-pw')
        try {
            $credential = Get-StoredCredential -Target $target
            $credential.UserName | Should Be 'TESTDOM\tester'
            $credential.GetNetworkCredential().Password | Should Be 'S3cret-pw'
        }
        finally {
            [DeployMaintenanceTests.CredentialWriter]::Delete($target)
        }
    }
}

Describe 'Result helpers' {
    BeforeEach {
        . (Join-Path $PSScriptRoot '..\scripts\Common.ps1')
    }

    It 'exits 1 when any result failed' {
        $results = @(
            (New-DeploymentResult -Server 'A' -Script 's' -Status Deployed),
            (New-DeploymentResult -Server 'B' -Script 's' -Status Failed -Message 'boom')
        )
        Get-ResultExitCode $results | Should Be 1
    }

    It 'exits 0 when everything is deployed or skipped' {
        $results = @(
            (New-DeploymentResult -Server 'A' -Script 's' -Status Deployed),
            (New-DeploymentResult -Server 'B' -Script 's' -Status Skipped),
            (New-DeploymentResult -Server 'C' -Script 's' -Status WouldDeploy)
        )
        Get-ResultExitCode $results | Should Be 0
    }

    It 'exits 0 for an empty result set' {
        Get-ResultExitCode @() | Should Be 0
    }

    It 'masks secrets in messages' {
        $masked = Protect-Secret -Message 'Login failed for password hunter2 on host' -Secret 'hunter2'
        $masked | Should Be 'Login failed for password ******** on host'
    }
}
