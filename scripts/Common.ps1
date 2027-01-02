# Shared helpers for Update-Repos.ps1 and Deploy-Scripts.ps1. Dot-source this file; it defines functions only.

$script:DeployRepositoryRoot = Split-Path -Parent $PSScriptRoot
$script:RuntimeAssembliesImported = $false

function Get-OptionalProperty {
    param($InputObject, [string]$Name)
    if ($null -eq $InputObject) { return $null }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($property) { return $property.Value }
    return $null
}

function Test-NonEmptyString {
    param($Value)
    return ($Value -is [string]) -and -not [string]::IsNullOrWhiteSpace($Value)
}

function Test-ReleaseYear {
    param($Value)
    return $null -ne $Value -and "$Value" -match '^\d{4}$'
}

function Test-PathInside {
    param([string]$Path, [string]$Parent)
    $separator = [System.IO.Path]::DirectorySeparatorChar
    $prefix = $Parent.TrimEnd($separator) + $separator
    return $Path.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-DeploymentConfig {
    <#
    .SYNOPSIS
    Loads and validates config.json, returning a normalized configuration object.
    .DESCRIPTION
    Throws a single error listing every problem found, so mistakes surface before any
    repository or server is touched.
    #>
    [CmdletBinding()]
    param(
        [string]$Path = (Join-Path $script:DeployRepositoryRoot 'config.json'),
        [string]$RepositoriesRoot = (Join-Path $script:DeployRepositoryRoot 'scripts-repos')
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Configuration file not found: $Path. Copy config.json.sample to config.json and edit it."
    }

    try {
        $raw = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
        $config = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
    }
    catch {
        throw "Configuration file '$Path' is not valid JSON: $($_.Exception.Message)"
    }
    if ($null -eq $config) {
        throw "Configuration file '$Path' is not valid JSON: the file is empty."
    }

    $problems = New-Object System.Collections.Generic.List[string]
    $reposRootFull = [System.IO.Path]::GetFullPath($RepositoriesRoot)

    # Settings
    $trustServerCertificate = $false
    $queryTimeoutSeconds = 600
    $settings = Get-OptionalProperty $config 'settings'
    if ($null -ne $settings) {
        $trust = Get-OptionalProperty $settings 'trustServerCertificate'
        if ($null -ne $trust) {
            if ($trust -is [bool]) { $trustServerCertificate = $trust }
            else { $problems.Add("settings.trustServerCertificate must be true or false.") }
        }
        $timeout = Get-OptionalProperty $settings 'queryTimeoutSeconds'
        if ($null -ne $timeout) {
            if ("$timeout" -match '^\d+$' -and [int]$timeout -ge 0) { $queryTimeoutSeconds = [int]$timeout }
            else { $problems.Add("settings.queryTimeoutSeconds must be a non-negative integer.") }
        }
    }

    # Repositories
    $repositories = New-Object System.Collections.Generic.List[object]
    $rawRepositories = @(Get-OptionalProperty $config 'repositories')
    if ($rawRepositories.Count -eq 0 -or $null -eq $rawRepositories[0]) {
        $problems.Add("'repositories' must list at least one repository.")
        $rawRepositories = @()
    }
    $index = 0
    foreach ($item in $rawRepositories) {
        $index++
        $name = Get-OptionalProperty $item 'name'
        $url = Get-OptionalProperty $item 'url'
        $folder = Get-OptionalProperty $item 'folder'
        $branch = Get-OptionalProperty $item 'branch'
        $label = if (Test-NonEmptyString $name) { "Repository '$name'" } else { "Repository #$index" }
        $valid = $true

        if (-not (Test-NonEmptyString $name)) { $problems.Add("$label is missing 'name'."); $valid = $false }
        if (-not (Test-NonEmptyString $url)) { $problems.Add("$label is missing 'url'."); $valid = $false }
        if (-not (Test-NonEmptyString $folder)) { $problems.Add("$label is missing 'folder'."); $valid = $false }
        if ($null -ne $branch -and -not (Test-NonEmptyString $branch)) { $problems.Add("$label has an invalid 'branch'."); $valid = $false }
        if (-not $valid) { continue }

        if ($repositories | Where-Object { $_.Name -ieq $name }) {
            $problems.Add("$label is defined more than once.")
            continue
        }
        $repositoryPath = [System.IO.Path]::GetFullPath((Join-Path $reposRootFull $folder))
        if (-not (Test-PathInside $repositoryPath $reposRootFull)) {
            $problems.Add("$label folder '$folder' must be a folder inside scripts-repos.")
            continue
        }
        if ($repositories | Where-Object { $_.Path -ieq $repositoryPath }) {
            $problems.Add("$label uses a folder that another repository already uses.")
            continue
        }
        $repositories.Add([pscustomobject]@{
                Name   = $name
                Url    = $url
                Folder = $folder
                Branch = $branch
                Path   = $repositoryPath
            })
    }

    # Server groups and servers
    $groups = New-Object System.Collections.Generic.List[object]
    $rawGroups = @(Get-OptionalProperty $config 'serverGroups')
    if ($rawGroups.Count -eq 0 -or $null -eq $rawGroups[0]) {
        $problems.Add("'serverGroups' must list at least one server group.")
        $rawGroups = @()
    }
    $index = 0
    foreach ($group in $rawGroups) {
        $index++
        $groupName = Get-OptionalProperty $group 'name'
        $credentialTarget = Get-OptionalProperty $group 'credentialTarget'
        $groupLabel = if (Test-NonEmptyString $groupName) { "Server group '$groupName'" } else { "Server group #$index" }

        if (-not (Test-NonEmptyString $groupName)) {
            $problems.Add("$groupLabel is missing 'name'.")
        }
        elseif ($groups | Where-Object { $_.Name -ieq $groupName }) {
            $problems.Add("$groupLabel is defined more than once.")
        }
        if ($null -ne $credentialTarget -and -not (Test-NonEmptyString $credentialTarget)) {
            $problems.Add("$groupLabel has an invalid 'credentialTarget'.")
            $credentialTarget = $null
        }

        $servers = New-Object System.Collections.Generic.List[object]
        $rawServers = @(Get-OptionalProperty $group 'servers')
        if ($rawServers.Count -eq 0 -or $null -eq $rawServers[0]) {
            $problems.Add("$groupLabel must list at least one server.")
            $rawServers = @()
        }
        $serverIndex = 0
        foreach ($server in $rawServers) {
            $serverIndex++
            $serverName = Get-OptionalProperty $server 'name'
            $version = Get-OptionalProperty $server 'version'
            $database = Get-OptionalProperty $server 'database'
            $username = Get-OptionalProperty $server 'username'
            $password = Get-OptionalProperty $server 'password'
            $serverLabel = if (Test-NonEmptyString $serverName) { "Server '$serverName' in group '$groupName'" } else { "Server #$serverIndex in group '$groupName'" }

            if (-not (Test-NonEmptyString $serverName)) {
                $problems.Add("$serverLabel is missing 'name'.")
            }
            elseif ($servers | Where-Object { $_.Name -ieq $serverName }) {
                $problems.Add("$serverLabel is defined more than once.")
            }
            if (-not (Test-ReleaseYear $version)) {
                $problems.Add("$serverLabel needs a 'version' that is a four-digit release year such as 2016.")
            }
            if ($null -ne $database -and -not (Test-NonEmptyString $database)) {
                $problems.Add("$serverLabel has an invalid 'database'.")
                $database = $null
            }
            $hasUser = -not [string]::IsNullOrEmpty($username)
            $hasPassword = -not [string]::IsNullOrEmpty($password)
            if ($hasUser -xor $hasPassword) {
                $problems.Add("$serverLabel must define both 'username' and 'password', or neither.")
            }

            $servers.Add([pscustomobject]@{
                    Name     = $serverName
                    Version  = if (Test-ReleaseYear $version) { [int]"$version" } else { $null }
                    Database = if ($database) { $database } else { 'master' }
                    Username = if ($hasUser) { $username } else { $null }
                    Password = if ($hasPassword) { $password } else { $null }
                })
        }

        $groups.Add([pscustomobject]@{
                Name             = $groupName
                CredentialTarget = $credentialTarget
                Servers          = $servers.ToArray()
            })
    }

    # Scripts
    $scripts = New-Object System.Collections.Generic.List[object]
    $rawScripts = @(Get-OptionalProperty $config 'scripts')
    if ($rawScripts.Count -eq 0 -or $null -eq $rawScripts[0]) {
        $problems.Add("'scripts' must list at least one script.")
        $rawScripts = @()
    }
    $index = 0
    foreach ($item in $rawScripts) {
        $index++
        $repositoryName = Get-OptionalProperty $item 'repository'
        $relativePath = Get-OptionalProperty $item 'path'
        $minVersion = Get-OptionalProperty $item 'minVersion'
        $maxVersion = Get-OptionalProperty $item 'maxVersion'
        $label = if (Test-NonEmptyString $relativePath) { "Script '$relativePath'" } else { "Script #$index" }
        $valid = $true

        if (-not (Test-NonEmptyString $repositoryName)) { $problems.Add("$label is missing 'repository'."); $valid = $false }
        if (-not (Test-NonEmptyString $relativePath)) { $problems.Add("$label is missing 'path'."); $valid = $false }
        if (-not (Test-ReleaseYear $minVersion)) {
            $problems.Add("$label needs a 'minVersion' that is a four-digit release year such as 2016.")
            $valid = $false
        }
        if ($null -ne $maxVersion) {
            if (-not (Test-ReleaseYear $maxVersion)) {
                $problems.Add("$label needs a 'maxVersion' that is a four-digit release year such as 2016.")
                $valid = $false
            }
            elseif ((Test-ReleaseYear $minVersion) -and [int]"$maxVersion" -lt [int]"$minVersion") {
                $problems.Add("$label 'maxVersion' must be at or above 'minVersion'.")
                $valid = $false
            }
        }
        if (-not $valid) { continue }

        $repository = $repositories | Where-Object { $_.Name -ieq $repositoryName } | Select-Object -First 1
        if (-not $repository) {
            $problems.Add("$label references unknown repository '$repositoryName'.")
            continue
        }
        $fullPath = $null
        if (-not [System.IO.Path]::IsPathRooted($relativePath)) {
            try { $fullPath = [System.IO.Path]::GetFullPath((Join-Path $repository.Path $relativePath)) }
            catch { $fullPath = $null }
        }
        if (-not $fullPath -or -not (Test-PathInside $fullPath $repository.Path)) {
            $problems.Add("$label path must stay inside repository '$repositoryName'.")
            continue
        }
        $scripts.Add([pscustomobject]@{
                Repository   = $repository.Name
                RelativePath = $relativePath
                MinVersion   = [int]"$minVersion"
                MaxVersion   = if ($null -ne $maxVersion) { [int]"$maxVersion" } else { $null }
                FullPath     = $fullPath
            })
    }

    if ($problems.Count -gt 0) {
        $list = ($problems | ForEach-Object { "  - $_" }) -join [Environment]::NewLine
        throw "Configuration file '$Path' is invalid:$([Environment]::NewLine)$list"
    }

    return [pscustomobject]@{
        ConfigPath   = (Resolve-Path -LiteralPath $Path).ProviderPath
        Settings     = [pscustomobject]@{
            TrustServerCertificate = $trustServerCertificate
            QueryTimeoutSeconds    = $queryTimeoutSeconds
        }
        Repositories = $repositories.ToArray()
        ServerGroups = $groups.ToArray()
        Scripts      = $scripts.ToArray()
    }
}

function Initialize-CredentialManagerType {
    if ('DeployMaintenance.CredentialManager' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace DeployMaintenance
{
    public static class CredentialManager
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct CREDENTIAL
        {
            public uint Flags;
            public uint Type;
            public string TargetName;
            public string Comment;
            public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
            public uint CredentialBlobSize;
            public IntPtr CredentialBlob;
            public uint Persist;
            public uint AttributeCount;
            public IntPtr Attributes;
            public string TargetAlias;
            public string UserName;
        }

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CredRead(string target, uint type, uint flags, out IntPtr credential);

        [DllImport("advapi32.dll")]
        private static extern void CredFree(IntPtr buffer);

        // Returns false when the target does not exist; otherwise user name and password of the generic credential.
        public static bool TryRead(string target, out string userName, out string password)
        {
            userName = null;
            password = null;
            IntPtr pointer;
            if (!CredRead(target, 1, 0, out pointer)) { return false; }
            try
            {
                CREDENTIAL credential = (CREDENTIAL)Marshal.PtrToStructure(pointer, typeof(CREDENTIAL));
                userName = credential.UserName;
                password = credential.CredentialBlobSize > 0
                    ? Marshal.PtrToStringUni(credential.CredentialBlob, (int)credential.CredentialBlobSize / 2)
                    : string.Empty;
                return true;
            }
            finally { CredFree(pointer); }
        }
    }
}
'@
}

function Get-StoredCredential {
    <#
    .SYNOPSIS
    Reads a generic credential from Windows Credential Manager and returns it as a PSCredential.
    #>
    [CmdletBinding()]
    [OutputType([pscredential])]
    param(
        [Parameter(Mandatory)][string]$Target
    )

    Initialize-CredentialManagerType
    $userName = $null
    $password = $null
    if (-not [DeployMaintenance.CredentialManager]::TryRead($Target, [ref]$userName, [ref]$password)) {
        throw "Windows Credential Manager target '$Target' was not found. Create it with: cmdkey /generic:$Target /user:DOMAIN\user /pass:<password>"
    }
    $secure = New-Object System.Security.SecureString
    foreach ($character in $password.ToCharArray()) { $secure.AppendChar($character) }
    $secure.MakeReadOnly()
    return New-Object System.Management.Automation.PSCredential($userName, $secure)
}

function New-DeploymentResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Server,
        [string]$Script = '',
        [Parameter(Mandatory)][ValidateSet('Deployed', 'Skipped', 'Failed', 'WouldDeploy', 'WouldSkip')][string]$Status,
        [string]$Message = ''
    )
    return [pscustomobject]@{
        Server  = $Server
        Script  = $Script
        Status  = $Status
        Message = $Message
    }
}

function Protect-Secret {
    <#
    .SYNOPSIS
    Masks the given secret values in a message before it is logged or reported.
    #>
    param([string]$Message, [string[]]$Secret)
    foreach ($value in $Secret) {
        if (-not [string]::IsNullOrEmpty($value)) {
            $Message = $Message.Replace($value, '********')
        }
    }
    return $Message
}

function Get-ResultExitCode {
    param([object[]]$Result)
    if (@($Result | Where-Object { $_.Status -eq 'Failed' }).Count -gt 0) { return 1 }
    return 0
}

function Write-ResultSummary {
    param([object[]]$Result)
    $Result = @($Result)
    Write-Host ''
    Write-Host 'Summary'
    Write-Host '-------'
    $Result | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host
    $counts = $Result | Group-Object Status | ForEach-Object { "$($_.Name): $($_.Count)" }
    Write-Host ($counts -join '   ')
}

function Initialize-NetOnlyLogonType {
    if ('DeployMaintenance.NetOnlyLogon' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace DeployMaintenance
{
    public static class NetOnlyLogon
    {
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool LogonUser(string user, string domain, string password, int logonType, int provider, out IntPtr token);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);

        // LOGON32_LOGON_NEW_CREDENTIALS (9) / LOGON32_PROVIDER_WINNT50 (3): the account is used only for
        // outbound network authentication, like "runas /netonly"; it is not validated locally.
        public static IntPtr Logon(string user, string domain, string password)
        {
            IntPtr token;
            if (!LogonUser(user, domain, password, 9, 3, out token))
            {
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            }
            return token;
        }

        public static void Close(IntPtr token) { CloseHandle(token); }
    }
}
'@
}

function Import-RuntimeAssemblies {
    # The impersonated account usually cannot read the PowerShell install folder (e.g. the Microsoft Store
    # package under WindowsApps), and SqlClient loads framework assemblies lazily, so a connection made
    # while impersonating fails with "Could not load file or assembly ... Access is denied". Loading them
    # beforehand, as the real user, avoids that. Windows PowerShell 5.1 loads from the GAC and needs nothing.
    if ($PSVersionTable.PSEdition -ne 'Core' -or $script:RuntimeAssembliesImported) { return }
    foreach ($file in Get-ChildItem -LiteralPath $PSHOME -Filter 'System*.dll') {
        try { [void][System.Reflection.Assembly]::LoadFrom($file.FullName) } catch { Write-Verbose "Skipped $($file.Name): $($_.Exception.Message)" }
    }
    $script:RuntimeAssembliesImported = $true
}

function Invoke-WithNetOnlyCredential {
    <#
    .SYNOPSIS
    Runs a script block with the given Windows account presented for outbound network authentication.
    .DESCRIPTION
    Uses a "new credentials" logon (like runas /netonly) and impersonates it on the current thread for the
    duration of the script block, so integrated-authentication connections are made as that account.
    The script block's output is returned; errors propagate to the caller.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscredential]$Credential,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock
    )

    Initialize-NetOnlyLogonType
    Import-RuntimeAssemblies
    $network = $Credential.GetNetworkCredential()
    $user = $network.UserName
    $domain = $network.Domain
    if (-not $domain -and $user -like '*\*') {
        $domain, $user = $user -split '\', 2
    }
    if (-not $domain) { $domain = $null }

    $token = [DeployMaintenance.NetOnlyLogon]::Logon($user, $domain, $network.Password)
    $handle = $null
    try {
        $handle = New-Object Microsoft.Win32.SafeHandles.SafeAccessTokenHandle($token)
        $output = New-Object System.Collections.ArrayList
        $state = @{ Failure = $null }
        $action = [Action]{
            try { foreach ($item in (& $ScriptBlock)) { [void]$output.Add($item) } }
            catch { $state.Failure = $_ }
        }
        [System.Security.Principal.WindowsIdentity]::RunImpersonated($handle, $action)
        if ($state.Failure) { throw $state.Failure }
        return $output.ToArray()
    }
    finally {
        if ($handle) { $handle.Dispose() } else { [DeployMaintenance.NetOnlyLogon]::Close($token) }
        # Connection pools are keyed by the local identity, which a net-only logon does not change: drop the
        # pooled connections so none authenticated as this account is reused outside this call.
        foreach ($typeName in 'Microsoft.Data.SqlClient.SqlConnection', 'System.Data.SqlClient.SqlConnection') {
            $type = $typeName -as [type]
            if ($type) { $type::ClearAllPools() }
        }
    }
}
