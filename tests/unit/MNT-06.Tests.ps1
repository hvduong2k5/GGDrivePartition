#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (-not $IsWindows) { throw 'MNT-06 Windows local free-space evidence required.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
if (-not (Get-Command Test-CacheFreeSpace -CommandType Function -ErrorAction SilentlyContinue) -or
    -not (Get-Command Test-AvailableDiskSpace -CommandType Function -ErrorAction SilentlyContinue)) { throw 'MNT-06 mount facade/dependency missing.' }

$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('mnt06-'+[guid]::NewGuid().ToString('N')))).FullName
function Measure-Case([string]$Path,[System.Collections.IDictionary]$P,[string]$Root,[long]$Additional,[bool]$Expected,[string]$ExpectedStatus) {
    $details=$null
    $result=Test-CacheFreeSpace -Path $Path -Minimum $Additional -Profile $P -WorkspaceRoot $Root -Details ([ref]$details) -WarningAction SilentlyContinue
    if ($result -isnot [bool] -or $result -ne $Expected -or $details.status -cne $ExpectedStatus) {
        throw "Unexpected cache space gate: expected $Expected/$ExpectedStatus; got $result/$($details.status)."
    }
    return $details
}
try {
    $root=[IO.Directory]::CreateDirectory((Join-Path $fixture 'workspace')).FullName
    $cache=[IO.Directory]::CreateDirectory((Join-Path $root 'cache')).FullName
    $configDir=[IO.Directory]::CreateDirectory((Join-Path $fixture 'config')).FullName
    $letter=if($cache.StartsWith('Z:',[StringComparison]::OrdinalIgnoreCase)){'X:'}else{'Z:'}
    # A huge soft cap is intentionally *not* a hard free-space demand.
    $p=@{cacheDir=$cache; config=(Join-Path $configDir 'fixture.conf'); letter=$letter; remote='fixture:lab'; sizes=@{minFreeBytes=[long]1;cacheMaxBytes=[long]::MaxValue}}
    $sufficient=Measure-Case $cache $p $root 0 $true 'Sufficient'
    if ($sufficient.availableBytes -lt 1 -or $sufficient.minimumFreeBytes -ne 1 -or
        $sufficient.softCacheMaxBytes -ne [long]::MaxValue -or $sufficient.availableBytes -ge $sufficient.softCacheMaxBytes) {
        throw 'Actual free bytes or soft cap separation not demonstrated.'
    }
    # Actual measurement again with an impossible threshold; no allocation.
    $insufficient=Measure-Case $cache $p $root ([long]::MaxValue) $false 'Insufficient'
    if ($null -eq $insufficient.availableBytes -or $insufficient.availableBytes -ge $insufficient.minimumFreeBytes -or
        $insufficient.minimumFreeBytes -ne [long]::MaxValue) { throw 'Actual insufficient-space threshold not demonstrated.' }
    Write-Output ("MNT-06 LOCAL SPACE PROOF: available="+$sufficient.availableBytes+" min="+$sufficient.minimumFreeBytes+" deniedMinimum="+$insufficient.minimumFreeBytes)

    # The caller cannot lower the profile's minimum.
    $p.sizes.minFreeBytes=[long]::MaxValue
    $profileDenied=Measure-Case $cache $p $root 0 $false 'Insufficient'
    if ($profileDenied.minimumFreeBytes -ne [long]::MaxValue) { throw 'Profile minimum was improperly overridden.' }
    # Unapproved path must never get a disk-space observation.
    $blocked=Measure-Case (Join-Path $root 'other') $p $root 0 $false 'Blocked'
    if ($null -ne $blocked.availableBytes) { throw 'Blocked path was measured.' }
    $p.sizes.minFreeBytes=-1
    $malformed=Measure-Case $cache $p $root 0 $false 'Blocked'
    if ($null -ne $malformed.availableBytes) { throw 'Invalid profile was measured.' }
    if ([IO.Directory]::GetFileSystemEntries($cache).Length -ne 0) { throw 'Free-space gate wrote files.' }
} finally {
    [IO.Directory]::Delete($fixture,$true)
}
Write-Output 'MNT-06 PASS: actual local free-space threshold and independent soft cap; no cache writes.'
