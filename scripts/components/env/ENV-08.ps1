# WinFsp inventory is deliberately read-only. It never starts a service, executes
# MEMFS, installs a driver, or claims that an existing installation can mount.
function Get-Env08FreeDriveLetter {
    param([string[]]$Occupied = @())
    $used = @($Occupied | ForEach-Object { $_.TrimEnd('\',':').ToUpperInvariant() })
    # Don't use A/B/C or reserved Z: for the sample. Return a candidate, not a reservation.
    foreach ($letter in @('Y','X','W','V','U','T','S','R','Q','P','O','N','M','L','K','J','I','H','G','F','E','D')) {
        if ($letter -notin $used) { return "$($letter):" }
    }
    return $null
}
function Get-Env08OccupiedDriveLetter {
    $names = @([IO.DriveInfo]::GetDrives() | ForEach-Object Name)
    $names += @(Get-PSDrive -PSProvider FileSystem -ErrorAction Stop | ForEach-Object Name)
    return $names
}
function Get-Env08Readiness {
    param([bool]$DriverPresent, [bool]$LauncherPresent, [bool]$MemfsPresent, [AllowNull()][string]$DriveLetter)
    if (!$DriverPresent) { return 'WinFsp driver not detected.' }
    if (!$LauncherPresent) { return 'WinFsp launcher service not detected.' }
    if (!$MemfsPresent) { return 'Developer MEMFS sample not detected.' }
    if (!$DriveLetter) { return 'No unused drive-letter candidate.' }
    return $null
}
function Test-WinFspInstalled {
    [CmdletBinding()]
    param([ValidateRange(1,30)][int]$TimeoutSeconds = 10)
    $r = [ordered]@{
        Id='ENV-08'; Status='BLOCKED'; Command='Inspect HKLM WinFsp install metadata, CIM services/drivers, MEMFS sample, drive letters'
        Expected='Authorized Windows lab confirms installed WinFsp and MEMFS mount'
        Actual=$null; Reason=$null; ReadyForLab=$false; MemfsPath=$null
    }
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        $r.Reason='Windows lab required.'
        return [pscustomobject]$r
    }
    try {
        $roots = @()
        foreach ($view in @([Microsoft.Win32.RegistryView]::Registry32,[Microsoft.Win32.RegistryView]::Registry64)) {
            $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,$view)
            try {
                $key = $base.OpenSubKey('SOFTWARE\WinFsp',$false)
                if ($null -ne $key) {
                    try {
                        foreach ($valueName in @('InstallDir','SxsDir')) {
                            $v = $key.GetValue($valueName)
                            if ($v -is [string] -and $v) { $roots += $v }
                        }
                    }
                    finally { $key.Dispose() }
                }
            } finally { $base.Dispose() }
        }
        # Upstream default developer location. Never search PATH, user profile or arbitrary directories.
        $programRoots = @([Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86),
                          [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)) | Where-Object { $_ }
        $roots += @($programRoots | ForEach-Object { Join-Path $_ 'WinFsp' })
        $driver = @(Get-CimInstance -ClassName Win32_SystemDriver -Filter "Name LIKE 'WinFsp%'" -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop |
            Where-Object { $_.Name -match '^WinFsp(?:\+[^.]+)?$' } | Sort-Object Name)
        $launcher = @(Get-CimInstance -ClassName Win32_Service -Filter "Name = 'WinFsp.Launcher'" -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
        $arch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
        $sample = switch ($arch) { 'X64' {'memfs-x64.exe'} 'X86' {'memfs-x86.exe'} 'Arm64' {'memfs-a64.exe'} default {$null} }
        $memfs = $null
        if ($sample) {
            foreach ($root in @($roots | Sort-Object -Unique)) {
                if (![IO.Path]::IsPathFullyQualified($root) -or $root.StartsWith('\\')) { continue }
                $dir = [IO.Path]::GetFullPath($root)
                $allowed = @($programRoots | Where-Object {
                    $dir.StartsWith(([IO.Path]::GetFullPath($_).TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase)
                }).Count -gt 0
                if (!$allowed) { continue }
                foreach ($candidate in @((Join-Path (Join-Path $dir 'bin') $sample),(Join-Path $dir $sample))) {
                if (![IO.File]::Exists($candidate)) { continue }
                # Never approve a reparse-pointed executable or ancestor. Installer paths with
                # legitimate junctions may need a separately reviewed canonical location.
                $f = [IO.FileInfo]::new($candidate)
                $safe = ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0
                for ($entry=$f.Directory; $null -ne $entry; $entry=$entry.Parent) {
                    if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { $safe=$false }
                }
                if ($safe) { $memfs = $f.FullName; break }
                }
                if ($memfs) { break }
            }
        }
        $driveLetter = Get-Env08FreeDriveLetter -Occupied @(Get-Env08OccupiedDriveLetter)
        $r.Actual = [ordered]@{
            Architecture=$arch; Driver=@($driver | ForEach-Object { [ordered]@{Name=$_.Name;State=$_.State} })
            Launcher=@($launcher | ForEach-Object { [ordered]@{Name=$_.Name;State=$_.State} })
            MemfsPresent=[bool]$memfs; CandidateDrive=$driveLetter; RuntimeMountTested=$false
        }
        $r.MemfsPath = $memfs
        $reason = Get-Env08Readiness -DriverPresent ($driver.Count -gt 0) -LauncherPresent ($launcher.Count -gt 0) -MemfsPresent ([bool]$memfs) -DriveLetter $driveLetter
        $r.ReadyForLab = !$reason
        $r.Reason = if ($reason) { $reason } else { 'Read-only inventory ready; actual MEMFS mount not authorized or tested.' }
    } catch { $r.Reason = 'Read-only inventory failed: '+$_.Exception.GetType().Name }
    [pscustomobject]$r
}
