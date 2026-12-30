# Helpers shared by the Pester tests. Dot-sourced from each test's BeforeEach.

function New-ValidConfigObject {
    return [ordered]@{
        settings     = [ordered]@{ trustServerCertificate = $false; queryTimeoutSeconds = 600 }
        repositories = @(
            [ordered]@{ name = 'RepoA'; url = 'https://example.invalid/a.git'; folder = 'repo-a'; branch = $null },
            [ordered]@{ name = 'RepoB'; url = 'https://example.invalid/b.git'; folder = 'repo-b' }
        )
        serverGroups = @(
            [ordered]@{
                name             = 'Prod'
                credentialTarget = 'Some-Target'
                servers          = @(
                    [ordered]@{ name = 'SQL01'; version = 2019 },
                    [ordered]@{ name = 'SQL02'; version = 2014; database = 'DBAdmin'; username = 'u'; password = 'p' }
                )
            },
            [ordered]@{ name = 'Dev'; servers = @([ordered]@{ name = 'DEV01'; version = 2016 }) }
        )
        scripts      = @(
            [ordered]@{ repository = 'RepoA'; path = 'a.sql'; minVersion = 2012 },
            [ordered]@{ repository = 'RepoB'; path = 'sub/b.sql'; minVersion = 2016 }
        )
    }
}

function Write-TestConfig {
    param($Config, [string]$Name = 'config.json')
    $path = Join-Path $TestDrive $Name
    $Config | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $path -Encoding UTF8
    return $path
}

function Get-TestConfig {
    param($Config)
    $path = Write-TestConfig $Config
    return Get-DeploymentConfig -Path $path -RepositoriesRoot (Join-Path $TestDrive 'scripts-repos')
}

# Writes/deletes generic credentials directly through advapi32, so tests don't depend on cmdkey.exe.
function Initialize-CredentialWriterType {
    if ('DeployMaintenanceTests.CredentialWriter' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace DeployMaintenanceTests
{
    public static class CredentialWriter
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
        private static extern bool CredWrite(ref CREDENTIAL credential, uint flags);

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CredDelete(string target, uint type, uint flags);

        public static void Write(string target, string userName, string password)
        {
            IntPtr blob = Marshal.StringToCoTaskMemUni(password);
            try
            {
                CREDENTIAL credential = new CREDENTIAL();
                credential.Type = 1;
                credential.TargetName = target;
                credential.UserName = userName;
                credential.CredentialBlob = blob;
                credential.CredentialBlobSize = (uint)(password.Length * 2);
                credential.Persist = 2;
                if (!CredWrite(ref credential, 0)) { throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error()); }
            }
            finally { Marshal.FreeCoTaskMem(blob); }
        }

        public static void Delete(string target) { CredDelete(target, 1, 0); }
    }
}
'@
}
