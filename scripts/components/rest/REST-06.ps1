#requires -Version 7.2
# REST-06: private synthetic Windows cache allocation only, not a restore or mount.
. (Join-Path $PSScriptRoot '../com/COM-13.ps1')
. (Join-Path $PSScriptRoot '../pkg/PKG-01.ps1')

function Get-Rest06TempRoot {
    if (-not $IsWindows) { throw 'Windows local lab required.' }
    return ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath())))
}
function Assert-Rest06Ntfs {
    param([string]$TempRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    Assert-Pkg01ExistingRoot -Root $TempRoot -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $volume=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($TempRoot))
    if ($volume.DriveType -ne [IO.DriveType]::Fixed -or -not $volume.IsReady -or
        -not [string]::Equals($volume.DriveFormat,'NTFS',[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Verified local NTFS volume required.'
    }
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
}
function Get-Rest06ExactEntry {
    param([string]$Parent,[string]$Name,[bool]$Directory,[switch]$AllowMissing,
          [Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if ($Name -cnotmatch '\A(?:ggdp-rest06-case-[0-9a-f]{32}|lab|workspace|old-cache|cache-[0-9a-f]{32}|\.ggdrivepartition-workspace)\z') {
        throw 'Unexpected private path segment.'
    }
    $target=[IO.Path]::Combine($Parent,$Name)
    if ($target.Length -gt 240) { throw 'Private path length exceeds bound.' }
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $found=$null;$count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Parent)) {
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        if (++$count -gt 4096) { throw 'Private directory entry bound exceeded.' }
        if ([IO.Path]::GetFileName($entry).Equals($Name,[StringComparison]::OrdinalIgnoreCase)) {
            if ($null -ne $found -or -not [string]::Equals($entry,$target,[StringComparison]::Ordinal)) {
                throw 'Case alias or duplicate path refused.'
            }
            $found=$entry
        }
    }
    if ($null -eq $found) {
        if ($AllowMissing) { return $null }
        throw 'Required private entry absent.'
    }
    $attrs=[IO.File]::GetAttributes($found)
    if (($attrs -band [IO.FileAttributes]::ReparsePoint) -or
        ([bool]($attrs -band [IO.FileAttributes]::Directory) -ne $Directory)) {
        throw 'Unsafe private entry type.'
    }
    return $found
}
function Resolve-Rest06Scope {
    param([string]$WorkspaceRoot,[string]$LabRoot,[string]$ProtectedOldCacheRoot,
          [Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $temp=Get-Rest06TempRoot
    $root=ConvertTo-Pkg01CanonicalRoot -Root $WorkspaceRoot
    $lab=ConvertTo-Pkg01CanonicalRoot -Root $LabRoot
    $old=ConvertTo-Pkg01CanonicalRoot -Root $ProtectedOldCacheRoot
    # Lexical containment and fixed synthetic layout before filesystem metadata.
    $case=[IO.Path]::GetDirectoryName($lab)
    $caseName=[IO.Path]::GetFileName($case)
    if ($caseName -cnotmatch '\Aggdp-rest06-case-[0-9a-f]{32}\z' -or
        -not [string]::Equals([IO.Path]::GetDirectoryName($case),$temp,[StringComparison]::Ordinal) -or
        -not [string]::Equals($lab,[IO.Path]::Combine($case,'lab'),[StringComparison]::Ordinal) -or
        -not [string]::Equals($root,[IO.Path]::Combine($lab,'workspace'),[StringComparison]::Ordinal) -or
        -not [string]::Equals($old,[IO.Path]::Combine($case,'old-cache'),[StringComparison]::Ordinal) -or
        (Test-GgdpIsolationOverlap -First $lab -Second $old)) { throw 'Exact private synthetic REST-06 layout required.' }
    Assert-Rest06Ntfs -TempRoot $temp -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $observedCase=Get-Rest06ExactEntry -Parent $temp -Name $caseName -Directory $true -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $observedLab=Get-Rest06ExactEntry -Parent $observedCase -Name 'lab' -Directory $true -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $observedRoot=Get-Rest06ExactEntry -Parent $observedLab -Name 'workspace' -Directory $true -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    # Inspect old-cache directory identity only. Never enumerate or read old cache.
    $observedOld=Get-Rest06ExactEntry -Parent $observedCase -Name 'old-cache' -Directory $true -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if (-not (Test-PathWithinWorkspace -Path $observedRoot -WorkspaceRoot $observedLab)) { throw 'Workspace containment refused.' }
    $marker=Get-Rest06ExactEntry -Parent $observedRoot -Name '.ggdrivepartition-workspace' -Directory $false -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $reader=Get-Patch02ReaderType
    $signature='GGDrivePartition dedicated workspace v1'
    $raw=$reader::ReadBounded($marker,64,5000)
    if (-not [string]::Equals([Convert]::ToHexString($raw),[Convert]::ToHexString([Text.Encoding]::ASCII.GetBytes($signature)),[StringComparison]::Ordinal)) {
        throw 'Unverified workspace marker.'
    }
    $verified=$null;$state=$null
    if (-not (Test-WorkspaceIsolation -Workspace $observedRoot -LabRoot $observedLab -ProtectedRoots @($observedOld) -CanonicalPath ([ref]$verified) -Status ([ref]$state)) -or
        -not [string]::Equals($verified,$root,[StringComparison]::Ordinal) -or
        -not [string]::Equals($state,'Isolated',[StringComparison]::Ordinal)) {
        throw 'Workspace isolation refused.'
    }
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    return $root
}
function New-Rest06ExclusiveCacheLeaf {
    param([string]$Root,[string]$Name,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if ($Name -cnotmatch '\Acache-[0-9a-f]{32}\z') { throw 'Fresh cache UUID required.' }
    $target=[IO.Path]::Combine($Root,$Name)
    $seen=Get-Rest06ExactEntry -Parent $Root -Name $Name -Directory $true -AllowMissing -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if ($null -ne $seen) { throw 'Existing cache cannot be reused.' }
    if (-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $Root)) { throw 'Cache path escaped workspace.' }
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $creator=Get-Pkg01NativeDirectoryType
    $creator::CreateNew($target)
    $actual=Get-Rest06ExactEntry -Parent $Root -Name $Name -Directory $true -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if (-not [string]::Equals($actual,$target,[StringComparison]::Ordinal) -or
        -not (Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $Root)) { throw 'Fresh cache identity mismatch.' }
    $entries=[IO.Directory]::EnumerateFileSystemEntries($actual).GetEnumerator()
    try {
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        if ($entries.MoveNext()) { throw 'Fresh cache is not empty.' }
    } finally { $entries.Dispose() }
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    return $actual
}
function Create-FreshCacheDirectory {
    [CmdletBinding()]
    param([switch]$FixtureOnly,
          [Parameter(Mandatory)][string]$Profile,
          [Parameter(Mandatory)][string]$WorkspaceRoot,
          [Parameter(Mandatory)][string]$LabRoot,
          [Parameter(Mandatory)][string]$ProtectedOldCacheRoot,
          [ValidateRange(10,60)][int]$TimeoutSeconds=35)
    if (-not $FixtureOnly) { throw 'Explicit synthetic fixture opt-in required.' }
    if ($Profile -cnotmatch '\A(?:stock|core|plus)\z') { throw 'Exact synthetic profile required.' }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $root=Resolve-Rest06Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedOldCacheRoot $ProtectedOldCacheRoot -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $name='cache-'+[Guid]::NewGuid().ToString('N')
    $fresh=New-Rest06ExclusiveCacheLeaf -Root $root -Name $name -Clock $clock -TimeoutSeconds $TimeoutSeconds
    [pscustomobject]@{
        Id='REST-06';Status='BLOCKED';LocalPortion='PASS';Scope='SyntheticLocalCacheAllocationOnly';Profile=$Profile
        Path=$fresh;RelativePath=$name;Empty=$true;PhysicalLocalNtfs=$true
        NoOverwrite=$true;NoDelete=$true;OldCacheContentsNotRead=$true
        RuntimeVerified=$false;RealRestoreVerified=$false;Test01Accepted=$false
        Acceptance='BLOCKED'
    }
}
