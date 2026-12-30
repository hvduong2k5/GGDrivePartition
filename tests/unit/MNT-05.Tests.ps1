#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (-not $IsWindows) { throw 'MNT-05 Windows NTFS evidence required.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
if (-not (Get-Command Test-CacheFilesystem -CommandType Function -ErrorAction SilentlyContinue)) { throw 'Mount facade missing MNT-05.' }

# Actual Windows sparse-file proof on our disposable fixture only.
# https://learn.microsoft.com/windows/win32/api/winioctl/ni-winioctl-fsctl_set_sparse
# https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-getcompressedfilesizew
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Mnt05.Tests {
    public static class SparseFixture {
        private const uint FSCTL_SET_SPARSE = 0x000900c4;
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool DeviceIoControl(SafeFileHandle file,uint control,IntPtr input,uint inputSize,IntPtr output,uint outputSize,out uint returned,IntPtr overlapped);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="GetCompressedFileSizeW")]
        private static extern uint GetCompressedFileSize(string path,out uint high);
        public static void MarkSparse(SafeFileHandle file) {
            uint returned;
            if (!DeviceIoControl(file,FSCTL_SET_SPARSE,IntPtr.Zero,0,IntPtr.Zero,0,out returned,IntPtr.Zero))
                throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        public static ulong AllocatedBytes(string path) {
            uint high;
            uint low=GetCompressedFileSize(path,out high);
            if (low==0xffffffff) {
                int error=Marshal.GetLastWin32Error();
                if(error!=0) throw new Win32Exception(error);
            }
            return ((ulong)high<<32)|low;
        }
    }
}
'@ -ErrorAction Stop

$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('mnt05-'+[guid]::NewGuid().ToString('N')))).FullName
function Assert-Fs([string]$Path,[System.Collections.IDictionary]$P,[string]$Root,[bool]$Expected,[string]$ExpectedStatus,[string]$ExpectedFs='') {
    $fs='stale';$status='stale'
    $result=Test-CacheFilesystem -Path $Path -Profile $P -WorkspaceRoot $Root -FileSystem ([ref]$fs) -Status ([ref]$status)
    if ($result -isnot [bool] -or $result -ne $Expected -or $status -cne $ExpectedStatus) { throw "MNT-05 unexpected $result/$status." }
    if ($ExpectedFs -and $fs -cne $ExpectedFs) { throw 'Unexpected filesystem name.' }
    if ($ExpectedStatus -eq 'Blocked' -and $null -ne $fs) { throw 'Blocked probe leaked stale filesystem output.' }
}
try {
    $root=[IO.Directory]::CreateDirectory((Join-Path $fixture 'workspace')).FullName
    $cache=[IO.Directory]::CreateDirectory((Join-Path $root 'cache')).FullName
    $configDir=[IO.Directory]::CreateDirectory((Join-Path $fixture 'config')).FullName
    $letter=if($cache.StartsWith('Z:',[StringComparison]::OrdinalIgnoreCase)){'X:'}else{'Z:'}
    $p=@{cacheDir=$cache; config=(Join-Path $configDir 'fixture.conf'); letter=$letter; remote='fixture:lab'; vfsCacheMode='full'}
    Assert-Fs $cache $p $root $true 'Compatible' 'NTFS'
    if ([IO.Directory]::GetFileSystemEntries($cache).Length -ne 0) { throw 'Production capability probe wrote to cache.' }

    # Proof (test-only): create a single small sparse fixture, verify attribute,
    # logical length and actual allocation using official Windows native APIs.
    $sparsePath=Join-Path $cache ('sparse-fixture-'+[Guid]::NewGuid().ToString('N')+'.bin')
    $stream=[IO.File]::Open($sparsePath,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        [Ggdp.Mnt05.Tests.SparseFixture]::MarkSparse($stream.SafeFileHandle)
        $stream.SetLength(8MB)
        $stream.Position=8MB-1
        $stream.WriteByte(7)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
    $info=[IO.FileInfo]::new($sparsePath)
    $allocated=[Ggdp.Mnt05.Tests.SparseFixture]::AllocatedBytes($sparsePath)
    if ($info.Length -ne 8MB -or -not ($info.Attributes -band [IO.FileAttributes]::SparseFile) -or $allocated -ge [uint64]$info.Length) {
        throw 'NTFS sparse-file allocation was not demonstrated.'
    }
    Write-Output ("MNT-05 NTFS SPARSE PROOF: logical="+$info.Length+" allocated="+$allocated)

    # Reject an unapproved path before capability query.
    Assert-Fs (Join-Path $root 'other') $p $root $false 'Blocked'
    # Deterministic incompatible capability fixtures. MNT-04 still runs on
    # the actual local fixture; no real FAT/exFAT filesystem is formatted.
    function Get-Mnt05VolumeCapabilities { param([string]$VolumeRoot,[int]$TimeoutSeconds) [pscustomobject]@{FileSystem='FAT32';SupportsSparse=$true} }
    Assert-Fs $cache $p $root $false 'Unsupported' 'FAT32'
    function Get-Mnt05VolumeCapabilities { param([string]$VolumeRoot,[int]$TimeoutSeconds) [pscustomobject]@{FileSystem='exFAT';SupportsSparse=$false} }
    Assert-Fs $cache $p $root $false 'Unsupported' 'exFAT'
    function Get-Mnt05VolumeCapabilities { param([string]$VolumeRoot,[int]$TimeoutSeconds) [pscustomobject]@{FileSystem='NTFS';SupportsSparse=$false} }
    Assert-Fs $cache $p $root $false 'Unsupported' 'NTFS'
    function Get-Mnt05VolumeCapabilities { param([string]$VolumeRoot,[int]$TimeoutSeconds) throw 'Fixture capability timeout.' }
    Assert-Fs $cache $p $root $false 'Blocked'
    if ([IO.Directory]::GetFileSystemEntries($cache).Length -ne 1) { throw 'Probe changed fixture files.' }
} finally {
    # Only our GUID fixture, never a selected real cache.
    [IO.Directory]::Delete($fixture,$true)
}
Write-Output 'MNT-05 PASS: actual NTFS sparse fixture and incompatible/blocked cases.'
