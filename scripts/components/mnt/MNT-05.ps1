#requires -Version 7.2
# https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-getvolumeinformationw
# https://rclone.org/commands/rclone_mount/
# Read-only filesystem capability probe. MNT-04 must revalidate explicit local
# cache parent/profile before the volume query. No test file on a real cache.
function Get-Mnt05VolumeCapabilities {
    param([string]$VolumeRoot,[ValidateRange(1,15)][int]$TimeoutSeconds=5)
    if (-not ('Ggdp.Mnt05.VolumeProbe' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;
namespace Ggdp.Mnt05 {
    public sealed class VolumeCapability {
        public string FileSystem { get; set; }
        public bool SupportsSparse { get; set; }
    }
    public static class VolumeProbe {
        private const uint FILE_SUPPORTS_SPARSE_FILES = 0x00000040;
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="GetVolumeInformationW")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetVolumeInformation(string root, StringBuilder volumeName,
            uint volumeNameSize, out uint serial, out uint maxComponentLength,
            out uint flags, StringBuilder fileSystem, uint fileSystemSize);
        private static VolumeCapability Read(string root) {
            uint serial, max, flags;
            var fs = new StringBuilder(261);
            if (!GetVolumeInformation(root, null, 0, out serial, out max, out flags, fs, (uint)fs.Capacity))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            return new VolumeCapability { FileSystem=fs.ToString(), SupportsSparse=(flags & FILE_SUPPORTS_SPARSE_FILES)!=0 };
        }
        public static VolumeCapability ReadBounded(string root, int timeoutMilliseconds) {
            var task = Task.Run(() => Read(root));
            if (!task.Wait(timeoutMilliseconds)) throw new TimeoutException("Volume capability query timed out.");
            return task.GetAwaiter().GetResult();
        }
    }
}
'@ -ErrorAction Stop
    }
    # Time-bound caller wait for this metadata-only query; an OS-stalled
    # background read cannot be forcibly cancelled. No path mutations.
    return [Ggdp.Mnt05.VolumeProbe]::ReadBounded($VolumeRoot,$TimeoutSeconds*1000)
}
function Test-CacheFilesystem {
    <#
    .SYNOPSIS
    Verifies that the selected cache is an existing local fixed-volume directory
    and its filesystem advertises sparse-file capability for full VFS mode.
    .PARAMETER FileSystem
    Optional reference receiving observed filesystem name (also on unsupported).
    No sparse file is created by this production preflight.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Position=0)][AllowNull()][object]$Path,
        [System.Collections.IDictionary]$Profile,
        [string]$WorkspaceRoot,
        [ValidateRange(1,15)][int]$TimeoutSeconds=5,
        [ref]$FileSystem,
        [ref]$Status
    )
    if ($null -ne $FileSystem) { $FileSystem.Value=$null }
    if ($null -ne $Status) { $Status.Value='Blocked' }
    if (-not $IsWindows -or $null -eq $Profile -or @($Profile.Keys) -cnotcontains 'vfsCacheMode' -or
        $Profile.vfsCacheMode -cne 'full') { return $false }
    try {
        $canonical=$null
        if (-not (Test-CacheDirectory -Path $Path -Profile $Profile -WorkspaceRoot $WorkspaceRoot -TimeoutSeconds $TimeoutSeconds -CanonicalPath ([ref]$canonical))) { return $false }
        $volumeRoot=[IO.Path]::GetPathRoot($canonical)
        $capabilities=Get-Mnt05VolumeCapabilities -VolumeRoot $volumeRoot -TimeoutSeconds $TimeoutSeconds
        if ($null -eq $capabilities -or $capabilities.FileSystem -isnot [string] -or
            [string]::IsNullOrWhiteSpace($capabilities.FileSystem) -or $capabilities.SupportsSparse -isnot [bool]) { return $false }
        $fs=$capabilities.FileSystem
        if ($null -ne $FileSystem) { $FileSystem.Value=$fs }
        # FAT/exFAT aren't acceptable for full-mode sparse cache, even if a
        # contradictory capability reply is received. Other compatible local
        # filesystems require the OS flag, not just a name.
        if ($fs -match '\A(?:FAT[0-9]*|exFAT)\z' -or -not $capabilities.SupportsSparse) {
            if ($null -ne $Status) { $Status.Value='Unsupported' }
            return $false
        }
        if ($null -ne $Status) { $Status.Value='Compatible' }
        return $true
    } catch {
        if ($null -ne $FileSystem) { $FileSystem.Value=$null }
        return $false
    }
}
