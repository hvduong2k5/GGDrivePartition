# Read-only, fail-closed preflight. It cannot atomically reserve a letter;
# recheck immediately before launching rclone and never remove a mapping.
function Invoke-Mnt03MappingQuery {
    [CmdletBinding()]
    param([string]$Program, [string[]]$Arguments, [int]$TimeoutSeconds)
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = [IO.Path]::Combine([Environment]::SystemDirectory, $Program)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    foreach ($arg in $Arguments) { $psi.ArgumentList.Add($arg) }
    $process = [Diagnostics.Process]::Start($psi)
    if ($null -eq $process) { throw 'Mapping query could not start.' }
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            try { $process.Kill($true) } catch {}
            throw 'Mapping query timed out.'
        }
        # Bound redirected stream wait; do not expose UNC shares or error text.
        if (-not [Threading.Tasks.Task]::WaitAll(
            [Threading.Tasks.Task[]]@($stdout, $stderr), $TimeoutSeconds * 1000)) {
            throw 'Mapping query output timed out.'
        }
        if ($process.ExitCode -ne 0) { throw 'Mapping query failed.' }
        return $stdout.GetAwaiter().GetResult()
    } finally {
        $process.Dispose()
    }
}
function Convert-Mnt03MappingLetters {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Text, [ValidateSet('subst','net')][string]$Kind)
    # Match only the drive assignment token, not UNC paths; independent of locale.
    $pattern = if ($Kind -eq 'subst') { '(?m)^[ \t]*([A-Za-z]):\\:\s*=>' }
               else { '(?m)(?:^|[ \t])([A-Za-z]):(?=[ \t]|\r?$)' }
    foreach ($match in [regex]::Matches($Text, $pattern)) {
        $match.Groups[1].Value.ToUpperInvariant() + ':'
    }
}
function Get-Mnt03DriveInventory {
    [CmdletBinding()]
    param([int]$TimeoutSeconds)
    # All commands enumerate only. Do not access any drive contents.
    foreach ($drive in @(Get-PSDrive -PSProvider FileSystem -ErrorAction Stop)) {
        if ($drive.Name -cmatch '^[A-Za-z]$') { $drive.Name.ToUpperInvariant() + ':' }
    }
    foreach ($disk in @(Get-CimInstance -ClassName Win32_LogicalDisk -Property DeviceID -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)) {
        if ($disk.DeviceID -cmatch '^[A-Za-z]:$') { $disk.DeviceID.ToUpperInvariant() }
    }
    foreach ($root in [Environment]::GetLogicalDrives()) {
        if ($root -cmatch '^[A-Za-z]:\\$') { $root.Substring(0,2).ToUpperInvariant() }
    }
    $substitutions = Invoke-Mnt03MappingQuery -Program 'subst.exe' -Arguments @() -TimeoutSeconds $TimeoutSeconds
    Convert-Mnt03MappingLetters -Text $substitutions -Kind subst
    $networkMappings = Invoke-Mnt03MappingQuery -Program 'net.exe' -Arguments @('use') -TimeoutSeconds $TimeoutSeconds
    Convert-Mnt03MappingLetters -Text $networkMappings -Kind net
}
function Test-DriveLetterAvailable {
    <#
    .SYNOPSIS
    Returns true only when every read-only inventory probe succeeds and the
    drive letter is unused. It does not reserve or mount anything.
    .PARAMETER Status
    Optional reference receiving Available, Occupied, Invalid, or Blocked.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Position=0)][AllowNull()][object]$Letter,
        [ValidateRange(1,15)][int]$TimeoutSeconds = 10,
        [ref]$Status
    )
    if ($null -ne $Status) { $Status.Value = 'Blocked' }
    $canonical = $null
    if (-not (Test-DriveLetterFormat -Letter $Letter -NormalizedLetter ([ref]$canonical))) {
        if ($null -ne $Status) { $Status.Value = 'Invalid' }
        return $false
    }
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { return $false }
    try {
        $occupied = @(Get-Mnt03DriveInventory -TimeoutSeconds $TimeoutSeconds)
    } catch {
        # Failed or partial inventory is never interpreted as free.
        return $false
    }
    if ($occupied -contains $canonical) {
        if ($null -ne $Status) { $Status.Value = 'Occupied' }
        return $false
    }
    if ($null -ne $Status) { $Status.Value = 'Available' }
    return $true
}
