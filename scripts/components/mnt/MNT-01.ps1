#requires -Version 7.2
# Mount-profile schema v1 (no credentials, free-form arguments, or implicit I/O):
# required remote, config, letter, cacheDir, mode, sizes;
# mode = fixed | network, vfsCacheMode = full only (default full).
# sizes: cacheMaxBytes, bufferBytes, maxBufferMemoryBytes, readAheadBytes,
# minFreeBytes are all nonnegative integer bytes.
# transfers is optional positive integer (default 2); writebackSeconds optional
# nonnegative integer (default 5). The compatibility gate checks their policy.
# Config/cache paths are strings only here; later tasks verify ACLs, local paths,
# reparse points and actual free space. Reading a profile cannot start a mount.
function Read-MountProfile {
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param([Parameter(Position=0)][ValidateNotNullOrEmpty()][string]$Path = (Join-Path $PSScriptRoot '../../../config/mount-profile.json'))

    try { $data = Read-JsonFile -Path $Path }
    catch { throw [IO.InvalidDataException]::new('Could not read the mount profile as valid local JSON.') }
    if ($data -isnot [System.Collections.IDictionary]) {
        throw [IO.InvalidDataException]::new('Mount profile must be a JSON object.')
    }
    $required = @('remote','config','letter','cacheDir','mode','sizes')
    $allowed = $required + @('vfsCacheMode','transfers','writebackSeconds')
    foreach ($name in $required) {
        if (@($data.Keys) -cnotcontains $name) { throw [IO.InvalidDataException]::new("Mount profile is missing field '$name'.") }
    }
    foreach ($name in $data.Keys) {
        if ($allowed -cnotcontains $name) { throw [IO.InvalidDataException]::new('Mount profile contains an unknown field.') }
    }
    foreach ($name in @('remote','config','letter','cacheDir','mode')) {
        if ($data[$name] -isnot [string] -or [string]::IsNullOrWhiteSpace($data[$name]) -or $data[$name] -match '[\p{Cc}\u2028\u2029]') {
            throw [IO.InvalidDataException]::new("Mount profile field '$name' must be a nonempty string without control characters.")
        }
    }
    # Named rclone remote only (no inline backend config or flag-like prefix).
    if ($data.remote -cnotmatch '^[A-Za-z0-9_][A-Za-z0-9_. -]*:.*$') {
        throw [IO.InvalidDataException]::new('Mount profile remote must be a named rclone remote followed by a colon.')
    }
    $letter = $data.letter
    # The mount preflight independently checks format using MNT-02; schema
    # validation rejects malformed JSON fields without acquiring state.
    if ($letter -cnotmatch '\A[A-Za-z]:\z') {
        throw [IO.InvalidDataException]::new('Mount profile letter must be one ASCII letter followed by a colon.')
    }
    $mode = $data.mode.ToLowerInvariant()
    if (@('fixed','network') -cnotcontains $mode) { throw [IO.InvalidDataException]::new('Mount profile mode must be fixed or network.') }

    $sizes = $data.sizes
    if ($sizes -isnot [System.Collections.IDictionary]) { throw [IO.InvalidDataException]::new('Mount profile sizes must be a JSON object.') }
    $sizeNames = @('cacheMaxBytes','bufferBytes','maxBufferMemoryBytes','readAheadBytes','minFreeBytes')
    foreach ($name in $sizeNames) {
        if (@($sizes.Keys) -cnotcontains $name) { throw [IO.InvalidDataException]::new("Mount profile sizes is missing '$name'.") }
        $value = $sizes[$name]
        if (($value -isnot [int] -and $value -isnot [long]) -or $value -lt 0) {
            throw [IO.InvalidDataException]::new("Mount profile size '$name' must be a nonnegative integer in bytes.")
        }
    }
    foreach ($name in $sizes.Keys) {
        if ($sizeNames -cnotcontains $name) { throw [IO.InvalidDataException]::new('Mount profile sizes contains an unknown field.') }
    }
    $cacheMode = 'full'
    if (@($data.Keys) -ccontains 'vfsCacheMode') {
        if ($data.vfsCacheMode -isnot [string] -or $data.vfsCacheMode -cne 'full') {
            throw [IO.InvalidDataException]::new('The Lite Plus mount profile requires vfsCacheMode full.')
        }
    }
    $transfers = if (@($data.Keys) -ccontains 'transfers') { $data.transfers } else { 2 }
    $writeback = if (@($data.Keys) -ccontains 'writebackSeconds') { $data.writebackSeconds } else { 5 }
    if (($transfers -isnot [int] -and $transfers -isnot [long]) -or $transfers -le 0 -or $transfers -gt [int]::MaxValue) {
        throw [IO.InvalidDataException]::new('Mount profile transfers must be a positive integer.')
    }
    if (($writeback -isnot [int] -and $writeback -isnot [long]) -or $writeback -lt 0 -or $writeback -gt [int]::MaxValue) {
        throw [IO.InvalidDataException]::new('Mount profile writebackSeconds must be a nonnegative integer.')
    }
    $normalizedSizes = [ordered]@{}
    foreach ($name in $sizeNames) { $normalizedSizes[$name] = [long]$sizes[$name] }
    return [ordered]@{
        remote = $data.remote
        config = $data.config
        letter = $letter.ToUpperInvariant()
        cacheDir = $data.cacheDir
        mode = $mode
        sizes = $normalizedSizes
        vfsCacheMode = $cacheMode
        transfers = [int]$transfers
        writebackSeconds = [int]$writeback
    }
}
