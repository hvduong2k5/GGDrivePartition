#requires -Version 7.2
# Static validation of the normalized Read-MountProfile result. No remote/config I/O.
# rclone mount full mode uses buffer-size in RAM and vfs-read-ahead on disk.
# max-buffer-memory 0 disables the pool limit; a finite cap must accommodate
# at least one request (rclone #10803). Conservatively include the default
# Drive upload chunk (8 MiB). Any effective nondefault backend chunk size
# must be checked separately by the caller; this is not a full RAM bound.
# Sources:
# https://rclone.org/commands/rclone_mount/
# https://rclone.org/docs/#max-buffer-memory-sizesuffix
# https://rclone.org/drive/#drive-chunk-size
# https://github.com/rclone/rclone/issues/10803
function Test-BufferCompatibility {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory, Position=0)][AllowNull()][object]$Profile)

    if ($Profile -isnot [System.Collections.IDictionary]) {
        Write-Verbose 'Expected normalized mount profile dictionary.'
        return $false
    }
    $sizes = $Profile['sizes']
    if ($sizes -isnot [System.Collections.IDictionary] -or $Profile['vfsCacheMode'] -cne 'full') {
        Write-Verbose 'Full cache mode and normalized sizes are required.'
        return $false
    }
    foreach ($name in @('bufferBytes','maxBufferMemoryBytes','readAheadBytes')) {
        $value = $sizes[$name]
        if (($value -isnot [int] -and $value -isnot [long]) -or $value -lt 0) {
            Write-Verbose "Invalid nonnegative integer byte count: $name."
            return $false
        }
    }
    $transfers = $Profile['transfers']
    if (($transfers -isnot [int] -and $transfers -isnot [long]) -or $transfers -lt 1 -or $transfers -gt [int]::MaxValue) {
        Write-Verbose 'Invalid transfer count; expected positive Int32.'
        return $false
    }
    $buffer = [long]$sizes['bufferBytes']
    $cap = [long]$sizes['maxBufferMemoryBytes']
    $readAhead = [long]$sizes['readAheadBytes']
    if ($buffer -gt ([long]::MaxValue - $readAhead)) {
        Write-Verbose 'Combined RAM buffer and disk read-ahead exceed signed 64-bit range.'
        return $false
    }

    $minimum = [Math]::Max($buffer, [long]8MB)
    if ($cap -ne 0 -and $cap -lt $minimum) {
        Write-Verbose 'Finite max-buffer-memory is below one required buffer (including default Drive upload chunk).'
        return $false
    }
    # Do not add readAhead to RAM cap, or multiply by transfer count. readAhead
    # is on disk in full mode and rclone can serialize buffer allocations.
    if ($cap -eq 0) { Write-Verbose 'Buffer memory limit is disabled by this profile.' }
    return $true
}
