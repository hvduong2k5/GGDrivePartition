#requires -Version 7.2
# PKG-01: prepare only a new empty Lite package staging directory.
# BUILD-13's accepted actual manifest binds the tag/profile; COM-13 plus
# ENV-09/10 restrict local paths. No packaging, copy, installer or release.
# https://winfsp.dev/ (WinFsp is separate; never bundled here).
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-10.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-02.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-10.ps1')
$script:Pkg01RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))

function Assert-Pkg01Deadline {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if ($Clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Package staging deadline exceeded.' }
}
function ConvertTo-Pkg01CanonicalRoot {
    param([object]$Root)
    if (-not $IsWindows -or $Root -isnot [string] -or $Root -cnotmatch '\A[A-Za-z]:\\' -or
        $Root.Substring(2) -match '[:<>"|?*\p{Cc}/]|(^|\\)\.\.?(\\|$)|~[0-9]+') { throw 'Canonical local Windows directory required.' }
    foreach ($segment in ($Root.Substring(3) -split '\\')) {
        if ([string]::IsNullOrEmpty($segment) -or $segment -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') {
            throw 'Unsafe or ambiguous root component.'
        }
    }
    $canonical=ConvertTo-GgdpIsolationPath -Path $Root
    if ($canonical -cne $Root -or $canonical -ceq [IO.Path]::GetPathRoot($canonical)) { throw 'Noncanonical or volume root not allowed.' }
    return $canonical
}
function Assert-Pkg01ExistingRoot {
    param([string]$Root,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # Always verify fixed physical partition before filesystem/provider metadata.
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $Root.Substring(0,2).ToUpperInvariant() -TimeoutSeconds 5)) { throw 'Verified physical local partition required.' }
    $volume=[IO.Path]::GetPathRoot($Root);$current=$volume
    if (-not (Test-GgdpWorkspaceDirectory -Path $current)) { throw 'Local volume unavailable.' }
    foreach ($part in $Root.Substring($volume.Length).Split('\')) {
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        $current=[IO.Path]::Combine($current,$part)
        if (-not (Test-GgdpWorkspaceDirectory -Path $current)) { throw 'Missing or unsafe local root ancestor.' }
    }
    $provider=$null;$drive=$null
    $resolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root,[ref]$provider,[ref]$drive)
    if ($null -eq $provider -or $provider.Name -cne 'FileSystem' -or $resolved -cne $Root) { throw 'Root provider alias not permitted.' }
}
function Resolve-Pkg01ApprovedScope {
    param([string]$WorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $root=ConvertTo-Pkg01CanonicalRoot -Root $WorkspaceRoot
    $lab=ConvertTo-Pkg01CanonicalRoot -Root $LabRoot
    if (-not $root.StartsWith($lab+'\',[StringComparison]::Ordinal) -or $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1) { throw 'Private lab and explicit protected roots required.' }
    $protected=@(foreach ($one in $ProtectedRoots) {
        $candidate=ConvertTo-Pkg01CanonicalRoot -Root $one
        if ((Test-GgdpIsolationOverlap -First $root -Second $candidate) -or (Test-GgdpIsolationOverlap -First $lab -Second $candidate)) { throw 'Protected data overlap refused.' }
        $candidate
    })
    foreach ($one in @($lab,$root)+$protected) { Assert-Pkg01ExistingRoot -Root $one -Clock $Clock -TimeoutSeconds $TimeoutSeconds }
    $verified=$null;$isolation=$null
    if (-not (Test-WorkspaceIsolation -Workspace $root -LabRoot $lab -ProtectedRoots $protected -CanonicalPath ([ref]$verified) -Status ([ref]$isolation)) -or
        $verified -cne $root -or $isolation -cne 'Isolated') { throw 'Marked disposable workspace isolation not verified.' }
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    return $root
}
function Get-Pkg01AcceptedManifest {
    param([string]$Version,[string]$Profile,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # Actual accepted BUILD-13 tracked canonical output from PR338; no
    # caller receipt, synthetic build or stock package is substituted.
    $repo=ConvertTo-Pkg01CanonicalRoot -Root $script:Pkg01RepositoryRoot
    Assert-Pkg01ExistingRoot -Root $repo -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $dist=Resolve-Patch02ExactChild -Parent $repo -Name 'dist' -Directory $true
    $path=Resolve-Patch02ExactChild -Parent $dist -Name 'BUILD-MANIFEST.json' -Directory $false
    if (-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)) { throw 'Unsafe accepted manifest path.' }
    $reader=Get-Patch02ReaderType
    $read=$reader::ReadBounded($path,65536,5000)
    $digest='327b40c7587b5171aad8994b7c8014f5533f6eda4f82ac78607ad0173781d123'
    $blob='f882e121b24aac55d383a33e5586a6ad63389316'
    $bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $read -ExpectedBytes 9468 -Newlines 256 -ExpectedBlob $blob -ExpectedSHA256 $digest -Kind 'BUILD-13-manifest'
    $json=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    $manifest=ConvertFrom-Json -InputObject $json -AsHashtable -Depth 40 -ErrorAction Stop
    if ($manifest.schemaVersion -ne 1 -or $manifest.source.tag -cne $Version -or
        $manifest.source.commit -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -or $manifest.target -cne 'windows/amd64' -or
        $manifest.runtimeMountVerified -isnot [bool] -or $manifest.runtimeMountVerified -or
        $manifest.binaryExecutedByManifest -isnot [bool] -or $manifest.binaryExecutedByManifest) { throw 'Accepted build manifest identity or scope mismatch.' }
    $one=@($manifest.profiles | Where-Object {$_.profile -ceq $Profile})
    $expectedArtifact=if ($Profile -ceq 'core') {'dist/rclone-lite-core.exe'} else {'dist/rclone-lite-plus.exe'}
    if ($one.Count -ne 1 -or $one[0].artifact -cne $expectedArtifact -or $one[0].architecture -cne 'amd64' -or
        $one[0].sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or $one[0].bytes -lt 1) { throw 'Accepted Lite profile missing.' }
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    [pscustomobject]@{Tag=$Version;Profile=$Profile;ManifestGitBlob=$blob;ManifestSha256=$digest;ManifestBytes=$bytes.Length;Artifact=$expectedArtifact;ArtifactSha256=$one[0].sha256;ArtifactBytes=[long]$one[0].bytes}
}
function Get-Pkg01NativeDirectoryType {
    if (-not ('GGDP.Pkg01ExactDirectory' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace GGDP {
    public static class Pkg01ExactDirectory {
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="CreateDirectoryW")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool CreateDirectory(string path, IntPtr attributes);
        public static void CreateNew(string path) {
            // Windows atomic fail-if-exists directory creation. No overwrite.
            if (!CreateDirectory(path, IntPtr.Zero))
                throw new System.IO.IOException("Exclusive directory creation failed.");
        }
    }
}
'@ -ErrorAction Stop
    }
    return [GGDP.Pkg01ExactDirectory]
}
function Find-Pkg01ExactChildDirectory {
    param([string]$Parent,[string]$Name,[string]$WorkspaceRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if ($Name -cnotmatch '\A(?:dist|staging|v[0-9]+\.[0-9]+\.[0-9]+|core|plus|[0-9a-f]{32})\z') { throw 'Unexpected staging path segment.' }
    $target=[IO.Path]::Combine($Parent,$Name)
    if ($target.Length -gt 240 -or -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe staging child path.' }
    $found=$null;$count=0
    # Enumerate names only in the private workspace to refuse case aliases,
    # duplicate names and reparse/file entries without inspecting past data.
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Parent)) {
        $count++
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        if ($count -gt 4096) { throw 'Private staging parent entry bound exceeded.' }
        if ([IO.Path]::GetFileName($entry).Equals($Name,[StringComparison]::OrdinalIgnoreCase)) {
            if ($null -ne $found -or [IO.Path]::GetFileName($entry) -cne $Name -or $entry -cne $target) { throw 'Ambiguous or case-aliased staging child.' }
            $found=$entry
        }
    }
    if ($null -ne $found -and -not (Test-GgdpWorkspaceDirectory -Path $found)) { throw 'Unsafe staging directory.' }
    return $found
}
function New-Pkg01ExclusiveChild {
    param([string]$Parent,[string]$Name,[string]$WorkspaceRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $existing=Find-Pkg01ExactChildDirectory -Parent $Parent -Name $Name -WorkspaceRoot $WorkspaceRoot -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if ($null -ne $existing) { throw 'Existing staging child cannot be reused as fresh.' }
    $target=[IO.Path]::Combine($Parent,$Name)
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if (-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe staging child before exclusive create.' }
    $native=Get-Pkg01NativeDirectoryType
    # No Directory.CreateDirectory idempotent race on the leaf. A colliding
    # or newly appeared directory causes the native atomic create to fail.
    $native::CreateNew($target)
    $observed=Find-Pkg01ExactChildDirectory -Parent $Parent -Name $Name -WorkspaceRoot $WorkspaceRoot -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if ($observed -cne $target) { throw 'Exclusive staging directory identity mismatch.' }
    $entries=[IO.Directory]::EnumerateFileSystemEntries($target).GetEnumerator()
    try { if ($entries.MoveNext()) { throw 'Fresh staging directory is not empty.' } }
    finally { $entries.Dispose() }
    return $target
}
function New-PackageStagingDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][Alias('Tag')][string]$Version,
        [Parameter(Mandatory)][ValidateSet('core','plus',IgnoreCase=$false)][string]$Profile,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [ValidateRange(10,90)][int]$TimeoutSeconds=45
    )
    # Current accepted BUILD-13 artifact pins apply only to this reviewed tag.
    # Future release changes need their own accepted actual build manifest.
    if ($Version -cne 'v1.76.1') { throw 'Only the accepted stable build tag is authorized.' }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $root=Resolve-Pkg01ApprovedScope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $proof=Get-Pkg01AcceptedManifest -Version $Version -Profile $Profile -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $parent=Find-Pkg01ExactChildDirectory -Parent $root -Name 'dist' -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
    if ($null -eq $parent) { throw 'Expected existing workspace dist directory.' }
    foreach ($name in @('staging',$Version,$Profile)) {
        $child=Find-Pkg01ExactChildDirectory -Parent $parent -Name $name -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if ($null -eq $child) { $child=New-Pkg01ExclusiveChild -Parent $parent -Name $name -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds }
        $parent=$child
    }
    $uuid=[Guid]::NewGuid().ToString('N')
    $relative="dist/staging/$Version/$Profile/$uuid"
    $target=[IO.Path]::GetFullPath((Join-Path $root $relative))
    # Verify fixed canonical identity before exclusive leaf creation.
    if ($target -cne [IO.Path]::Combine($parent,$uuid) -or -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $root)) { throw 'Staging UUID escaped exact approved path.' }
    $fresh=New-Pkg01ExclusiveChild -Parent $parent -Name $uuid -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
    Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
    if ($fresh -cne $target) { throw 'Fresh staging path mismatch.' }
    # The empty directory is the deliverable; no marker/package bytes placed
    # in it. Never delete on any error or touch an older staging directory.
    [pscustomobject]@{Id='PKG-01';Status='PASS';Tag=$Version;Profile=$Profile;StagingId=$uuid;Path=$fresh;StagingPath=$fresh;RelativePath=$relative;WorkspaceRoot=$root
        ManifestGitBlob=$proof.ManifestGitBlob;ManifestSha256=$proof.ManifestSha256;ManifestBytes=$proof.ManifestBytes;Artifact=$proof.Artifact;ArtifactSha256=$proof.ArtifactSha256;ArtifactBytes=$proof.ArtifactBytes
        CreatedAtUtc=[DateTime]::UtcNow.ToString('o');CreatedEmpty=$true;NoOverwrite=$true;NoDelete=$true;NoPackagePublished=$true;NoExecutableRun=$true}
}
