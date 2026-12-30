#requires -Version 7.2
# Trusted, accepted ENV-05 disk-space helper. No raw user path scripts loaded.
. (Join-Path $PSScriptRoot '../env/ENV-05.ps1')
# https://rclone.org/commands/rclone_mount/ (VFS cache max-size is not a hard
# free-space reservation; pending/open files may exceed a configured soft cap).
function Test-CacheFreeSpace {
    <#
    .SYNOPSIS
    Checks actual available bytes for a profile-selected existing approved cache.
    Never allocates a test file or deletes cache data to satisfy storage policy.
    .PARAMETER Minimum
    Optional additional minimum free bytes. Effective hard threshold is the
    larger of Minimum and profile.sizes.minFreeBytes. A cacheMaxBytes soft cap
    is reported separately, never substituted for the minimum free space.
    .PARAMETER Details
    Optional reference receiving status, available bytes, threshold and soft cap.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Position=0)][AllowNull()][object]$Path,
        [Parameter(Position=1)][ValidateRange(0,9223372036854775807)][long]$Minimum=0,
        [System.Collections.IDictionary]$Profile,
        [string]$WorkspaceRoot,
        [ValidateRange(1,15)][int]$TimeoutSeconds=5,
        [ref]$Details
    )
    $record=[pscustomobject][ordered]@{status='Blocked'; availableBytes=$null; minimumFreeBytes=$null; softCacheMaxBytes=$null}
    if ($null -ne $Details) { $Details.Value=$record }
    if (-not $IsWindows -or $null -eq $Profile -or @($Profile.Keys) -cnotcontains 'sizes' -or
        $Profile.sizes -isnot [System.Collections.IDictionary]) { return $false }
    $size=$Profile.sizes
    foreach ($key in @('minFreeBytes','cacheMaxBytes')) {
        if (@($size.Keys) -cnotcontains $key -or
            ($size[$key] -isnot [int] -and $size[$key] -isnot [long]) -or $size[$key] -lt 0) { return $false }
    }
    $record.minimumFreeBytes=[Math]::Max([long]$Minimum,[long]$size.minFreeBytes)
    $record.softCacheMaxBytes=[long]$size.cacheMaxBytes
    try {
        $canonical=$null
        if (-not (Test-CacheDirectory -Path $Path -Profile $Profile -WorkspaceRoot $WorkspaceRoot -TimeoutSeconds $TimeoutSeconds -CanonicalPath ([ref]$canonical))) {
            return $false
        }
        # ENV-05 returns the actual bytes available to the current caller,
        # respecting the volume associated with the verified path.
        $measurement=Test-AvailableDiskSpace -Path $canonical -RequiredBytes $record.minimumFreeBytes -WarningAction SilentlyContinue
        if ($null -eq $measurement -or $null -eq $measurement.Actual -or
            ($measurement.Actual.AvailableBytes -isnot [long] -and $measurement.Actual.AvailableBytes -isnot [int]) -or
            $measurement.Actual.AvailableBytes -lt 0 -or
            $measurement.Actual.RequiredBytes -ne $record.minimumFreeBytes) { return $false }
        $record.availableBytes=[long]$measurement.Actual.AvailableBytes
        if ($record.availableBytes -lt $record.minimumFreeBytes) {
            $record.status='Insufficient'
            Write-Warning 'Insufficient free space for the configured cache minimum; mount must not start.'
            return $false
        }
        if ($measurement.Status -cne 'PASS') { return $false }
        $record.status='Sufficient'
        return $true
    } catch { return $false }
}
