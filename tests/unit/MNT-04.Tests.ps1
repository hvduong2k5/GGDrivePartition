#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (-not $IsWindows) { throw 'MNT-04 requires a Windows lab.' }
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-13.ps1')
. (Join-Path $repo 'scripts/components/mnt/MNT-02.ps1')
. (Join-Path $repo 'scripts/components/mnt/MNT-03.ps1')
. (Join-Path $repo 'scripts/components/mnt/MNT-04.ps1')
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('mnt04-' + [Guid]::NewGuid().ToString('N')))).FullName
$junction = $null
function Assert-Cache([string]$Path,[System.Collections.IDictionary]$P,[string]$Root,[bool]$Expected,[string]$ExpectedStatus='') {
    $canonical='stale'; $status='stale'
    $result = Test-CacheDirectory -Path $Path -Profile $P -WorkspaceRoot $Root -CanonicalPath ([ref]$canonical) -Status ([ref]$status)
    if ($result -isnot [bool] -or $result -ne $Expected -or ($ExpectedStatus -and $status -cne $ExpectedStatus)) {
        throw "Cache preflight mismatch: expected $Expected/$ExpectedStatus; got $result/$status."
    }
    if ($Expected -and $canonical -cne $Path) { throw 'Missing canonical cache path.' }
    if (-not $Expected -and $null -ne $canonical) { throw 'Rejected input must not return a cache path.' }
}
try {
    $root = [IO.Directory]::CreateDirectory((Join-Path $fixture 'workspace')).FullName
    $cache = [IO.Directory]::CreateDirectory((Join-Path $root 'cache')).FullName
    $configDir = [IO.Directory]::CreateDirectory((Join-Path $fixture 'config')).FullName
    $config = Join-Path $configDir 'fixture.conf'
    $letter = if ($cache.StartsWith('Z:', [StringComparison]::OrdinalIgnoreCase)) {'X:'} else {'Z:'}
    $p = @{cacheDir=$cache; config=$config; letter=$letter; remote='fixture:lab'}
    # Actual local fixed volume + DACL in the Windows-hosted fixture.
    Assert-Cache $cache $p $root $true 'Available'
    # Preflight must not create a config or write any probing file to the cache.
    if ([IO.File]::Exists($config) -or [IO.Directory]::GetFileSystemEntries($cache).Length -ne 0) { throw 'Preflight modified data.' }
    $other = Join-Path $root 'different'
    Assert-Cache $other $p $root $false 'Invalid'
    Assert-Cache '\\server\share\cache' $p $root $false 'Invalid'
    $mount = $p.Clone(); $mount.letter=$cache.Substring(0,2)
    Assert-Cache $cache $mount $root $false 'Overlap'
    $overlap = $p.Clone(); $overlap.config=Join-Path $cache 'fixture.conf'
    Assert-Cache $cache $overlap $root $false 'Overlap'
    $escape = $p.Clone(); $escape.cacheDir=(Join-Path $fixture 'outside')
    Assert-Cache $escape.cacheDir $escape $root $false 'Invalid'
    $junction = Join-Path $root 'junction-cache'
    $null = New-Item -ItemType Junction -Path $junction -Target $configDir -ErrorAction Stop
    $linked=$p.Clone(); $linked.cacheDir=$junction
    Assert-Cache $junction $linked $root $false 'UnsafePath'
    # Deterministic failure fixtures for a mapped volume or missing permission.
    function Test-Mnt04LocalVolume { param([string]$Letter,[int]$TimeoutSeconds) return $false }
    Assert-Cache $cache $p $root $false 'NotLocal'
    function Test-Mnt04LocalVolume { param([string]$Letter,[int]$TimeoutSeconds) return $true }
    function Test-Mnt04CacheAcl { param([string]$Path) return $false }
    Assert-Cache $cache $p $root $false 'AccessDenied'
    if ([IO.Directory]::GetFileSystemEntries($cache).Length -ne 0) { throw 'Preflight wrote to the cache.' }
} finally {
    # Remove only this test's reparse link, then its own GUID fixture.
    if ($junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    [IO.Directory]::Delete($fixture,$true)
}
Write-Output 'MNT-04 PASS: local Windows fixture, scope/overlap/reparse and access denial; no cache writes.'
