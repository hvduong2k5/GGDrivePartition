#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'MOD-07 assertion failed' } }
function Assert-Throws([scriptblock]$Action) {
    try { $null=& $Action } catch { return }
    throw 'Expected a terminating source-inventory rejection.'
}
function Write-FixtureGo([string]$RelativePath,[string]$Content) {
    $file=Join-Path $script:sourceTree $RelativePath
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
    [IO.File]::WriteAllText($file,$Content,[Text.UTF8Encoding]::new($false))
}
$lab=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp MOD07-' + [Guid]::NewGuid().ToString('N')))).FullName
$script:sourceTree=[IO.Directory]::CreateDirectory((Join-Path $lab 'source')).FullName
try {
    $registry=@'
package all
import (
    _ "github.com/rclone/rclone/cmd"
    _ "github.com/rclone/rclone/cmd/mount"
    _ "github.com/rclone/rclone/cmd/cmount"
    _ "github.com/rclone/rclone/cmd/archive"
    _ "github.com/rclone/rclone/cmd/archive/create"
)
'@
    $linuxMount=@'
//go:build linux

package mount
import "github.com/rclone/rclone/cmd/mountlib"
func init() {
    mountlib.NewMountCommand("mount", false, mount)
}
'@
    $windowsMount=@'
//go:build cmount && ((linux && cgo) || (darwin && cgo) || (freebsd && cgo) || (openbsd && cgo) || windows)

package cmount
import (
    "runtime"
    "github.com/rclone/rclone/cmd/mountlib"
    "github.com/winfsp/cgofuse/fuse"
)
func init() {
    name := "cmount"
    cmountOnly := runtime.GOOS != "linux"
    if cmountOnly {
        name = "mount"
    }
    cmd := mountlib.NewMountCommand(name, false, mount)
    if cmountOnly {
        cmd.Aliases = append(cmd.Aliases, "cmount")
    }
}
'@
    Write-FixtureGo -RelativePath 'cmd/all/all.go' -Content $registry
    Write-FixtureGo -RelativePath 'cmd/cmd.go' -Content ('package cmd'+[Environment]::NewLine)
    Write-FixtureGo -RelativePath 'cmd/mount/mount.go' -Content $linuxMount
    Write-FixtureGo -RelativePath 'cmd/cmount/mount.go' -Content $windowsMount
    Write-FixtureGo -RelativePath 'cmd/archive/archive.go' -Content ('package archive'+[Environment]::NewLine)
    Write-FixtureGo -RelativePath 'cmd/archive/create/create.go' -Content ('package create'+[Environment]::NewLine)
    Write-FixtureGo -RelativePath 'cmd/helper/helper.go' -Content ('package helper'+[Environment]::NewLine)
    Write-FixtureGo -RelativePath 'cmd/testdata/not-a-package.go' -Content 'bad fixture'
    Write-FixtureGo -RelativePath 'cmd/archive/archive_test.go' -Content ('package archive_test'+[Environment]::NewLine)
    $hashes=[ordered]@{}
    foreach ($rel in @('cmd/all/all.go','cmd/mount/mount.go','cmd/cmount/mount.go')) {
        $hashes[$rel]=Get-Sha256 -Path (Join-Path $script:sourceTree $rel)
    }
    # Internal bounded fixture scanner only; public wrapper cannot bypass extraction verification.
    $result=Get-Mod07CommandInventory -Source $script:sourceTree -WorkspaceRoot $lab -TimeoutSeconds 90
    Assert ($result.RegistryPath -ceq 'cmd/all/all.go' -and $result.Packages.Count -eq 7 -and $result.RegistryImports.Count -eq 5)
    $nested=@($result.Packages | Where-Object RelativePath -ceq 'cmd/archive/create')
    $helper=@($result.Packages | Where-Object RelativePath -ceq 'cmd/helper')
    Assert ($nested.Count -eq 1 -and $nested[0].RegistryImported -and $nested[0].PackageNames[0] -ceq 'create' -and $nested[0].GoFiles[0] -ceq 'cmd/archive/create/create.go')
    Assert ($helper.Count -eq 1 -and -not $helper[0].RegistryImported -and $helper[0].Role -ceq 'helper-or-unregistered')
    Assert (-not $result.WindowsMount.MountEligibleOnWindows -and $result.WindowsMount.CmountEligibleWithWindowsCmountTag -and $result.WindowsMount.ObservedWindowsPrimaryCommand -ceq 'mount' -and $result.WindowsMount.ObservedWindowsAlias -ceq 'cmount' -and -not $result.WindowsMount.RuntimeVerified)
    foreach ($rel in $hashes.Keys) { Assert ((Get-Sha256 -Path (Join-Path $script:sourceTree $rel)) -ceq $hashes[$rel]) }
    Write-Output 'PASS: fixture registry AST, nested command inventory, helper distinction, Windows build constraints and unchanged source'

    Assert-Throws { Find-UpstreamCommandPackages -Source $script:sourceTree -WorkspaceRoot $lab -VerifiedExtraction ([pscustomobject]@{fixture=$true}) -LabRoot $lab -ProtectedRoots @($lab) }
    Assert-Throws { Get-Mod07CommandInventory -Source $lab -WorkspaceRoot $lab -TimeoutSeconds 90 }
    Write-Output 'PASS: invalid authenticated extraction receipt rejected; source root must be strict lab descendant'

    foreach ($badRegistry in @(
        $registry.Replace('_ "github.com/rclone/rclone/cmd/archive/create"','_ "github.com/rclone/rclone/cmd/archive"'),
        $registry.Replace('_ "github.com/rclone/rclone/cmd/archive/create"','_ "github.com/rclone/rclone/cmd/missing"'),
        $registry.Replace('_ "github.com/rclone/rclone/cmd/archive/create"','_ "github.com/rclone/rclone/cmd/../escape"')
    )) {
        Write-FixtureGo -RelativePath 'cmd/all/all.go' -Content $badRegistry
        Assert-Throws { Get-Mod07CommandInventory -Source $script:sourceTree -WorkspaceRoot $lab -TimeoutSeconds 90 }
    }
    Write-FixtureGo -RelativePath 'cmd/all/all.go' -Content $registry
    Write-Output 'PASS: duplicate, missing and traversal registry imports reject'

    Write-FixtureGo -RelativePath 'cmd/mount/mount.go' -Content ($linuxMount.Replace('//go:build linux','//go:build windows'))
    Assert-Throws { Get-Mod07CommandInventory -Source $script:sourceTree -WorkspaceRoot $lab -TimeoutSeconds 90 }
    Write-FixtureGo -RelativePath 'cmd/mount/mount.go' -Content $linuxMount

    $outside=[IO.Directory]::CreateDirectory((Join-Path $lab 'outside-source')).FullName
    $sentinel=Join-Path $outside 'fixture.go'
    $sentinelText='package outsideFixture'+[Environment]::NewLine
    [IO.File]::WriteAllText($sentinel,$sentinelText)
    $link=Join-Path $script:sourceTree 'cmd/linked'
    if ($IsWindows) { [void](New-Item -ItemType Junction -Path $link -Target $outside -ErrorAction Stop) }
    else { [void][IO.Directory]::CreateSymbolicLink($link,$outside) }
    try {
        Assert-Throws { Get-Mod07CommandInventory -Source $script:sourceTree -WorkspaceRoot $lab -TimeoutSeconds 90 }
        Assert ([IO.File]::ReadAllText($sentinel) -ceq $sentinelText)
    } finally { [IO.Directory]::Delete($link,$false) }
    Write-Output 'PASS: changed mount build constraint and linked subtree refuse scan'
} finally { [IO.Directory]::Delete($lab,$true) }


# Live official archive check runs after all defensive fixtures, only for the
# explicitly related -064 cohort or an explicit -Live. Never use a pre-existing
# workspace or shared archive. No upstream source build or execution.
function Get-Mod07CmdSnapshot([string]$RootPath) {
    [string[]]$lines=@(
        foreach ($filePath in [IO.Directory]::EnumerateFiles((Join-Path $RootPath 'cmd'),'*',[IO.SearchOption]::AllDirectories)) {
            if (-not (Test-PathWithinWorkspace -Path $filePath -WorkspaceRoot $RootPath)) { throw 'Unsafe snapshot path.' }
            $stream=[IO.File]::OpenRead($filePath)
            try { $hex=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)).ToLowerInvariant() }
            finally { $stream.Dispose() }
            [IO.Path]::GetRelativePath($RootPath,$filePath).Replace('\','/') + ':' + $hex
        }
    )
    [Array]::Sort($lines,[StringComparer]::Ordinal)
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.UTF8Encoding]::new($false).GetBytes(($lines -join [char]10)))).ToLowerInvariant()
}
$isBatch=($env:GITHUB_HEAD_REF -cmatch '^batch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -match '-064(?:-|$)')
if ($Live -or $isBatch) {
    if (-not $IsWindows) { throw 'BLOCKED: authenticated MOD-07 extraction requires Windows lab.' }
    $liveBase=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp MOD07 live-' + [Guid]::NewGuid().ToString('N')))).FullName
    try {
        $liveLab=[IO.Directory]::CreateDirectory((Join-Path $liveBase 'private-lab')).FullName
        $protectedRoot=[IO.Directory]::CreateDirectory((Join-Path $liveBase 'protected-fixture')).FullName
        $sentinel=Join-Path $protectedRoot 'sentinel.txt'
        [IO.File]::WriteAllText($sentinel,'must remain unchanged')
        $workspace=New-Workspace -Root (Join-Path $liveLab 'workspace')
        $downloads=[IO.Directory]::CreateDirectory((Join-Path $workspace 'upstream/downloads')).FullName
        $tag='v1.76.1';$assetName="rclone-$tag.tar.gz"
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $asset=@($selected.assets | Where-Object name -ceq $assetName)
        Assert ($asset.Count -eq 1 -and $asset[0].size -eq 17326632)
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $downloads $assetName) -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        Assert ($download.Status -ceq 'PASS' -and -not $download.HashVerified -and $download.Length -eq $asset[0].size)
        $destination=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $destination -LabRoot $liveLab -ProtectedRoots @($protectedRoot) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 35
        Assert ($expanded.Status -ceq 'PASS' -and $expanded.Stage -ceq 'complete' -and $expanded.Destination -ceq $destination -and $expanded.Files -eq 2850 -and $expanded.Directories -eq 562 -and $expanded.Bytes -eq 41878722)
        $before=Get-Mod07CmdSnapshot -RootPath $destination
        $actual=Find-UpstreamCommandPackages -Source $destination -WorkspaceRoot $workspace -VerifiedExtraction $expanded -LabRoot $liveLab -ProtectedRoots @($protectedRoot) -TimeoutSeconds 35
        $after=Get-Mod07CmdSnapshot -RootPath $destination
        Assert ($before -ceq $after -and $actual.Version -ceq $tag -and $actual.AuthenticatedDigest -ceq $expanded.AuthenticatedDigest.ToLowerInvariant() -and $actual.RegistryImports.Count -eq 78)
        foreach ($required in @('cmd','cmd/archive/create','cmd/mount','cmd/cmount','cmd/config','cmd/sync','cmd/bisync')) {
            Assert ($actual.RegistryImports -ccontains $required)
        }
        Assert (-not $actual.WindowsMount.MountEligibleOnWindows -and $actual.WindowsMount.CmountEligibleWithWindowsCmountTag -and $actual.WindowsMount.ObservedWindowsPrimaryCommand -ceq 'mount' -and $actual.WindowsMount.ObservedWindowsAlias -ceq 'cmount' -and -not $actual.WindowsMount.RuntimeVerified)
        Assert ([IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged')
        Write-Output ("ACTUAL MOD-07 PASS: tag={0}; signedArchiveSha256={1}; registeredImports={2}; packages={3}; goFiles={4}; directories={5}; cmdTreeSha256BeforeAfter={6}; mountBuild={7}; cmountBuild={8}; observedWindowsPrimary={9}; observedAlias={10}; runtimeVerified=false" -f $tag,$actual.AuthenticatedDigest,$actual.RegistryImports.Count,$actual.Packages.Count,$actual.GoFileCount,$actual.DirectoryCount,$after,$actual.WindowsMount.Mount.BuildConstraint,$actual.WindowsMount.Cmount.BuildConstraint,$actual.WindowsMount.ObservedWindowsPrimaryCommand,$actual.WindowsMount.ObservedWindowsAlias)
    } finally { [IO.Directory]::Delete($liveBase,$true) }
} else { Write-Output 'LIVE SKIP: actual MOD-07 signed source scan requires -Live or batch -064.' }
