#requires -Version 7.2
# Construct a typed argv vector, never a shell command. Callers must pass each
# element as a separate native-process argument (ProcessStartInfo.ArgumentList).
# No mount, remote lookup, config read, cache write/deletion or RC listener here.
# https://rclone.org/commands/rclone_mount/
# https://rclone.org/docs/#size-options
function Convert-Mnt11SizeSuffix {
    param([long]$Bytes)
    # Rclone SizeSuffix's numeric parser uses floating-point arithmetic. Keep
    # input within exact integer range and choose a binary suffix when exact.
    if ($Bytes -lt 0 -or $Bytes -gt 9007199254740991L) {
        throw [ArgumentException]::new('Invalid exact byte count for mount arguments.')
    }
    $culture=[Globalization.CultureInfo]::InvariantCulture
    if ($Bytes -ge 1GB -and ($Bytes % 1GB) -eq 0) { return (([decimal]$Bytes / 1GB).ToString('0',$culture)+'G') }
    if ($Bytes -ge 1MB -and ($Bytes % 1MB) -eq 0) { return (([decimal]$Bytes / 1MB).ToString('0',$culture)+'M') }
    if ($Bytes -ge 1KB -and ($Bytes % 1KB) -eq 0) { return (([decimal]$Bytes / 1KB).ToString('0',$culture)+'K') }
    return ($Bytes.ToString($culture)+'B')
}

function New-MountArguments {
    <#
    .SYNOPSIS
    Generate a flat argv vector from Read-MountProfile and an independently
    approved local cache parent. Does not launch rclone.
    .PARAMETER WorkspaceRoot
    The caller-approved local cache parent used by Test-CacheDirectory.
    Never infer this authority from an untrusted profile.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory,Position=0)][AllowNull()][object]$Profile,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [ValidateRange(1,15)][int]$TimeoutSeconds=5
    )
    if (-not $IsWindows) { throw [PlatformNotSupportedException]::new('Windows mount arguments require Windows cache preflight.') }
    if ($Profile -isnot [System.Collections.IDictionary]) {
        throw [ArgumentException]::new('Use a normalized Read-MountProfile dictionary.')
    }
    $fields=@('remote','config','letter','cacheDir','mode','sizes','vfsCacheMode','transfers','writebackSeconds')
    foreach ($key in $fields) {
        if (@($Profile.Keys) -cnotcontains $key) { throw [ArgumentException]::new("Missing profile field '$key'.") }
    }
    foreach ($key in $Profile.Keys) {
        if ($fields -cnotcontains $key) { throw [ArgumentException]::new('Unexpected profile field; free-form arguments are not supported.') }
    }
    foreach ($key in @('remote','config','letter','cacheDir','mode','vfsCacheMode')) {
        if ($Profile[$key] -isnot [string] -or [string]::IsNullOrWhiteSpace($Profile[$key]) -or
            $Profile[$key] -match '[\p{Cc}\u2028\u2029]') {
            throw [ArgumentException]::new("Invalid string field '$key'.")
        }
    }
    # Deliberately prohibit inline backend configs, drive-letter lookalikes,
    # shell metacharacters, remote traversal and ambiguous flag-like values.
    # Spaces and Unicode in ordinary folder/path names remain single arguments.
    $remote=$Profile.remote
    if ($remote -cnotmatch '\A[A-Za-z0-9_][A-Za-z0-9_. -]*:[^\\]*\z' -or
        $remote -match '[;"''\x60$&|<>\p{Cc}\u2028\u2029]') {
        throw [ArgumentException]::new('Invalid named remote syntax.')
    }
    $colon=$remote.IndexOf(':')
    $name=$remote.Substring(0,$colon)
    $folder=$remote.Substring($colon+1)
    if ($name.Length -lt 2 -or $name.EndsWith(' ') -or $folder.StartsWith('/') -or
        $folder -match '[:?*]|(?:^|/)\.{1,2}(?:/|$)|//|/$') {
        throw [ArgumentException]::new('Ambiguous remote or non-relative remote folder.')
    }
    $letter=$null
    if (-not (Test-DriveLetterFormat -Letter $Profile.letter -NormalizedLetter ([ref]$letter))) {
        throw [ArgumentException]::new('Invalid drive letter.')
    }
    if ($Profile.mode -cnotin @('fixed','network') -or $Profile.vfsCacheMode -cne 'full') {
        throw [ArgumentException]::new('Expected fixed or network mode and full VFS cache.')
    }
    $sizes=$Profile.sizes
    $sizeFields=@('cacheMaxBytes','bufferBytes','maxBufferMemoryBytes','readAheadBytes','minFreeBytes')
    if ($sizes -isnot [System.Collections.IDictionary]) { throw [ArgumentException]::new('Invalid normalized byte sizes.') }
    foreach ($key in $sizeFields) {
        $value=$sizes[$key]
        if (@($sizes.Keys) -cnotcontains $key -or ($value -isnot [int] -and $value -isnot [long]) -or
            $value -lt 0 -or $value -gt 9007199254740991L) { throw [ArgumentException]::new("Invalid byte count '$key'.") }
    }
    foreach ($key in $sizes.Keys) {
        if ($sizeFields -cnotcontains $key) { throw [ArgumentException]::new('Unexpected size field.') }
    }
    if (-not (Test-BufferCompatibility $Profile)) { throw [ArgumentException]::new('Incompatible buffer and transfer settings.') }
    $writeback=$Profile.writebackSeconds
    if (($writeback -isnot [int] -and $writeback -isnot [long]) -or $writeback -lt 0 -or $writeback -gt [int]::MaxValue) {
        throw [ArgumentException]::new('Invalid writeback seconds.')
    }
    foreach ($path in @($Profile.config,$Profile.cacheDir,$WorkspaceRoot)) {
        if (-not (Test-Mnt04PathSyntax $path) -or $path -match '[;"''\x60$&|<>\p{Cc}\u2028\u2029]') {
            throw [ArgumentException]::new('Expected safe absolute local Windows paths.')
        }
    }
    if ($Profile.config.EndsWith('\') -or $Profile.config.EndsWith('/')) {
        throw [ArgumentException]::new('Expected config file path, not a directory.')
    }
    $config=[IO.Path]::GetFullPath($Profile.config)
    if ([IO.Path]::GetPathRoot($config) -ceq $config -or [IO.Path]::GetFileName($config) -eq '') {
        throw [ArgumentException]::new('Expected explicit config file path.')
    }
    # Normalize the independent drive-letter check without mutating the caller.
    $guardProfile=@{letter=$letter;remote=$remote;cacheDir=$Profile.cacheDir;config=$config}
    $cache=$null; $cacheStatus=$null
    if (-not (Test-CacheDirectory -Path $Profile.cacheDir -Profile $guardProfile -WorkspaceRoot $WorkspaceRoot -TimeoutSeconds $TimeoutSeconds -CanonicalPath ([ref]$cache) -Status ([ref]$cacheStatus)) -or
        [string]::IsNullOrWhiteSpace($cache)) {
        throw [IO.IOException]::new('Local cache preflight denied the requested mount arguments.')
    }
    # Explicit options override ambient rclone defaults. RC is disabled until
    # an authenticated loopback RC workflow has been implemented and validated.
    $network=if ($Profile.mode -ceq 'network') {'--network-mode=true'} else {'--network-mode=false'}
    $culture=[Globalization.CultureInfo]::InvariantCulture
    [string[]]$argv=@(
        'mount',$remote,$letter,
        '--config',$config,
        '--cache-dir',$cache,
        '--vfs-cache-mode','full',
        '--vfs-cache-max-size',(Convert-Mnt11SizeSuffix $sizes.cacheMaxBytes),
        '--vfs-cache-min-free-space',(Convert-Mnt11SizeSuffix $sizes.minFreeBytes),
        '--buffer-size',(Convert-Mnt11SizeSuffix $sizes.bufferBytes),
        '--max-buffer-memory',(Convert-Mnt11SizeSuffix $sizes.maxBufferMemoryBytes),
        '--vfs-read-ahead',(Convert-Mnt11SizeSuffix $sizes.readAheadBytes),
        '--transfers',([int]$Profile.transfers).ToString($culture),
        '--vfs-write-back',(([int]$writeback).ToString($culture)+'s'),
        $network,'--rc=false'
    )
    return ,$argv
}
