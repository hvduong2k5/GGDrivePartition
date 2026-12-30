function Test-AvailableDiskSpace {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [ValidateRange(0,9223372036854775807)][long]$RequiredBytes = 10GB)
    $r = [ordered]@{Id='ENV-05'; Status='BLOCKED'; Command='Resolve local workspace; DriveInfo.AvailableFreeSpace'; Expected="Free bytes >= $RequiredBytes"; Actual=$null; Reason=$null}
    try {
        if ([string]::IsNullOrWhiteSpace($Path)) { throw 'Empty path.' }
        # Resolve the nearest existing parent for a workspace that does not exist yet.
        $provider = $null; $psDrive = $null
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path,[ref]$provider,[ref]$psDrive)
        if ($provider.Name -ne 'FileSystem') { throw 'Not a filesystem path.' }
        # Do not probe a UNC remote or a mapped network volume.
        if ($full.StartsWith('\\') -or $full.StartsWith('//')) { throw 'Local path required.' }
        if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT -and
            [IO.DriveInfo]::new([IO.Path]::GetPathRoot($full)).DriveType -eq [IO.DriveType]::Network) { throw 'Network drive excluded.' }
        if ([IO.File]::Exists($full)) { throw 'Workspace path is a file.' }
        while (-not [IO.Directory]::Exists($full)) {
            $parent = [IO.Path]::GetDirectoryName($full)
            if (!$parent -or $parent -eq $full) { throw 'No accessible parent directory.' }
            $full = $parent
        }
        # Do not report free space for a different volume reached by a junction/symlink.
        for ($entry = [IO.DirectoryInfo]::new($full); $null -ne $entry; $entry = $entry.Parent) {
            if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Reparse-pointed workspace is not supported.' }
        }
        # Choose the longest matching mount point instead of blindly reporting drive C:.

        $cmp = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
        $sep = [IO.Path]::DirectorySeparatorChar
        $dir = $full.TrimEnd($sep) + $sep
        $vol = [IO.DriveInfo]::GetDrives() | Where-Object { $dir.StartsWith($_.Name.TrimEnd($sep) + $sep, $cmp) } | Sort-Object { $_.Name.Length } -Descending | Select-Object -First 1
        if (!$vol -or $vol.DriveType -eq [IO.DriveType]::Network -or !$vol.IsReady) { throw 'Cannot locate a ready local volume.' }
        $bytes = [long]$vol.AvailableFreeSpace
        $r.Actual = [ordered]@{AvailableBytes=$bytes; FreeGiB=[math]::Round($bytes / 1GB, 2); RequiredBytes=$RequiredBytes}
        if ($bytes -ge $RequiredBytes) { $r.Status='PASS' }
        else { $r.Reason='Insufficient space for the lab; no files were allocated.'; Write-Warning $r.Reason }
    } catch { $r.Reason=$_.Exception.GetType().Name }
    [pscustomobject]$r
}

