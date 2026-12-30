#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
if (!(Get-Command Read-UpstreamGoVersion -CommandType Function -ErrorAction SilentlyContinue)) { throw 'Fetch facade missing Go metadata function.' }
function Assert-Src09Case([bool]$Condition,[string]$Case) { if (!$Condition) { throw "SRC-09 fixture failed: $Case" } }
function Assert-Src09Reject([scriptblock]$Action,[string]$Case) {
    $didThrow=$false
    try { $null=& $Action } catch {$didThrow=$true}
    Assert-Src09Case $didThrow $Case
}
$nl=[char]10
$goModFixture=@(
    'module github.com/rclone/rclone'
    'go 1.26.0 // minimum'
    'require ('
    '    example.invalid/dependency v1.0.0'
    ')'
) -join $nl
$goModResult=Read-Src09GoMod -Text $goModFixture
Assert-Src09Case ($goModResult.RequiredGoVersion -ceq '1.26.0' -and !$goModResult.ToolchainDirective) 'minimum go directive'
Assert-Src09Reject { Read-Src09GoMod -Text 'module github.com/rclone/rclone' } 'missing go directive'
Assert-Src09Reject { Read-Src09GoMod -Text ($goModFixture+$nl+'go 1.27.5') } 'duplicate go'
Assert-Src09Reject { Read-Src09GoMod -Text ($goModFixture.Replace('1.26.0','1.26rc1')) } 'malformed version'
Assert-Src09Reject { Read-Src09GoMod -Text ($goModFixture.Replace('github.com/rclone/rclone','example.invalid/not-rclone')) } 'wrong module'
Assert-Src09Reject { Read-Src09GoMod -Text ($goModFixture+$nl+'toolchain latest') } 'unrecognized override'
Assert-Src09Reject { Read-Src09GoMod -Text ($goModFixture+$nl+'toolchain go1.27.5'+$nl+'toolchain default') } 'duplicate override'
Assert-Src09Reject { Read-Src09GoMod -Text ('module github.com/rclone/rclone'+$nl+'require ('+$nl+'  go 1.26.0'+$nl+')') } 'nested fake go directive'
$compat=Read-Src09GoMod -Text ($goModFixture.Replace('1.26.0','1.26')+$nl+'toolchain default')
Assert-Src09Case ($compat.RequiredGoVersion -ceq '1.26' -and $compat.ToolchainDirective -ceq 'default') 'minor-only minimum and default directive'
$workflowFixture=@(
    'jobs:'
    '  build:'
    '    strategy:'
    '      matrix:'
    '        include:'
    '          - job_name: linux'
    '            os: ubuntu-latest'
    "            go: '~1.28.0'"
    '            deploy: true'
    '          - job_name: windows'
    '            os: windows-latest'
    "            go: '~1.27.5'"
    '            deploy: true'
    '          - job_name: go1.26'
    '            os: ubuntu-latest'
    "            go: '~1.26.12'"
    '    steps:'
    '      - name: Install Go'
    '        uses: actions/setup-go@v7'
    '        with:'
    '          go-version: ${{ matrix.go }}'
    '          check-latest: true'
    '  other:'
    '    steps:'
    '      - name: unrelated'
    '        uses: actions/setup-go@v7'
    '        with:'
    "          go-version: '2.0.0'"
) -join $nl
$workflowResult=Read-Src09WindowsWorkflow -Text $workflowFixture
Assert-Src09Case ($workflowResult.PinCandidate -ceq '1.27.5' -and $workflowResult.Range -and $workflowResult.CheckLatest) 'Windows publishing matrix range, not Linux/lint/other'
Assert-Src09Reject { Read-Src09WindowsWorkflow -Text ($workflowFixture.Replace('job_name: windows','job_name: linux2')) } 'missing Windows row'
Assert-Src09Reject { Read-Src09WindowsWorkflow -Text ($workflowFixture.Replace("go: '~1.27.5'","go: latest")) } 'dynamic version'
Assert-Src09Reject { Read-Src09WindowsWorkflow -Text ($workflowFixture.Replace('go-version: ${{ matrix.go }}','go-version: 1.99.0')) } 'unexpected setup-go binding'
Assert-Src09Reject { Read-Src09WindowsWorkflow -Text ($workflowFixture.Replace('check-latest: true',('check-latest: true'+$nl+'          go-version-file: go.mod'))) } 'unexpected version-file override'
Assert-Src09Reject { Read-Src09WindowsWorkflow -Text ($workflowFixture.Replace('    strategy:',('    env:'+$nl+'      GOTOOLCHAIN: go1.28.0'+$nl+'    strategy:'))) } 'workflow GOTOOLCHAIN override'
$changelogFixture=@(
    '## v1.76.1 - 2026-12-09'
    '- Security'
    '  - build'
    '    - Synthetic upgrade by upgrading to go1.27.5'
    '    - Synthetic prior upgrade by upgrading to go1.27.4'
    '## v1.76.0 - 2026-11-06'
    '    - Synthetic older release upgrading to go1.99.0'
) -join $nl
$changes=Read-Src09ChangelogGo -Text $changelogFixture -ReleaseTag 'v1.76.1'
Assert-Src09Case ($changes.Count -eq 2 -and '1.27.5' -cin $changes -and '1.27.4' -cin $changes -and '1.99.0' -cnotin $changes) 'exact release section only'
Assert-Src09Reject { Read-Src09ChangelogGo -Text $changelogFixture -ReleaseTag 'v1.77.0' } 'missing candidate changelog'
$resolved=Resolve-Src09Versions -Module $goModResult -Workflow $workflowResult -ReleaseGoVersions $changes
Assert-Src09Case ($resolved.RequiredGoVersion -ceq '1.26.0' -and $resolved.PinnedGoVersion -ceq '1.27.5' -and !$resolved.ExactReleaseCompilerVerified) 'required vs deterministic pin, no exact compiler assertion'
Assert-Src09Reject { Resolve-Src09Versions -Module $goModResult -Workflow $workflowResult -ReleaseGoVersions @('1.27.4') } 'unsubstantiated tilde floor'
Assert-Src09Reject { Resolve-Src09Versions -Module $goModResult -Workflow $workflowResult -ReleaseGoVersions @('1.27.5','1.27.6') } 'newer release upgrade requires review'
$tooNew=Read-Src09GoMod -Text ($goModFixture.Replace('1.26.0','1.28.0'))
Assert-Src09Reject { Resolve-Src09Versions -Module $tooNew -Workflow $workflowResult -ReleaseGoVersions $changes } 'pin below minimum'
$override=Read-Src09GoMod -Text ($goModFixture+$nl+'toolchain go1.28.0')
Assert-Src09Reject { Resolve-Src09Versions -Module $override -Workflow $workflowResult -ReleaseGoVersions $changes } 'toolchain suggestion exceeds pin'
$exactWorkflow=Read-Src09WindowsWorkflow -Text ($workflowFixture.Replace("go: '~1.27.5'","go: '1.27.5'"))
$exactResolved=Resolve-Src09Versions -Module $goModResult -Workflow $exactWorkflow -ReleaseGoVersions @()
Assert-Src09Case (!$exactWorkflow.Range -and $exactResolved.PinnedGoVersion -ceq '1.27.5' -and !$exactResolved.ExactReleaseCompilerVerified) 'exact workflow deterministic pin not actual build log'

# Public wrapper never treats an unauthenticated fixture as official proof.
$blockedProof=[pscustomobject]@{Id='SRC-08';Status='BLOCKED'}
$denied=Read-UpstreamGoVersion -SourcePath 'C:\unread-fixture' -Extraction $blockedProof -LabRoot 'C:\unread-fixture' -ProtectedRoots @('C:\unread-protected-fixture')
Assert-Src09Case ($denied.Status -ceq 'BLOCKED' -and $denied.Stage -ceq 'proof' -and !$denied.PinnedGoVersion) 'unverified source rejected before path access'

# Bounded reader tests are explicitly synthetic, never a verified extraction.
$fixtureParent=ConvertTo-Src05LocalPath ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()))
if (!(Test-GgdpWorkspaceLocalVolume -Letter ([IO.Path]::GetPathRoot($fixtureParent).Substring(0,2).ToUpperInvariant()))) { throw 'Fixture parent not a verified fixed local volume.' }
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($fixtureParent))
$fixtureRoot=Join-Path $fixtureParent ('GGDP-SRC09-reader-'+[guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $fixtureRoot) { throw 'Unexpected fixture path collision.' }
[void][IO.Directory]::CreateDirectory($fixtureRoot)
$fixtureMod=Join-Path $fixtureRoot 'go.mod'; $fixtureVersion=Join-Path $fixtureRoot 'VERSION'
try {
    [IO.File]::WriteAllText($fixtureMod,$goModFixture,[Text.UTF8Encoding]::new($false))
    $read=Read-Src09SourceFile -SourceRoot $fixtureRoot -RelativePath 'go.mod' -TimeoutSeconds 5
    Assert-Src09Case ($read.Text -ceq $goModFixture -and $read.SHA256 -ceq (Get-FileHash -LiteralPath $fixtureMod -Algorithm SHA256).Hash.ToLowerInvariant()) 'bounded fixture reader preserves original bytes'
    Assert-Src09Reject { Read-Src09SourceFile -SourceRoot $fixtureRoot -RelativePath 'VERSION' -TimeoutSeconds 5 } 'missing metadata file'
    [IO.File]::WriteAllText($fixtureVersion,('X'*129),[Text.UTF8Encoding]::new($false))
    Assert-Src09Reject { Read-Src09SourceFile -SourceRoot $fixtureRoot -RelativePath 'VERSION' -TimeoutSeconds 5 } 'oversized metadata file'
    Assert-Src09Reject { Read-Src09SourceFile -SourceRoot $fixtureRoot -RelativePath '../unrelated' -TimeoutSeconds 5 } 'unknown metadata relative path'
    Assert-Src09Case ([IO.File]::ReadAllText($fixtureMod) -ceq $goModFixture) 'fixture reader did not alter bytes'
} finally {
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($fixtureRoot))
    foreach ($ownedFile in @($fixtureMod,$fixtureVersion)) {
        if ([IO.File]::Exists($ownedFile)) {
            if ([IO.File]::GetAttributes($ownedFile) -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsafe temporary fixture cleanup.' }
            [IO.File]::Delete($ownedFile)
        }
    }
    [IO.Directory]::Delete($fixtureRoot,$false)
}
'FIXTURE SRC-09 PASS: bounded read, go.mod minimum, exact Windows release matrix, corroboration, malformed/duplicate/override and unverified source rejection.'


$isBatch=($env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-053(?:-|\z)')
if ($Live -or $isBatch) {
    # Fresh official artifact download -> accepted signed verification and
    # extraction -> metadata only. SRC-08 compiles trusted extraction helper
    # with GOTOOLCHAIN=local; no archived source execution or toolchain fetch.
    $tempParent=ConvertTo-Src05LocalPath ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()))
    if (!(Test-GgdpWorkspaceLocalVolume -Letter ([IO.Path]::GetPathRoot($tempParent).Substring(0,2).ToUpperInvariant()))) { throw 'Live fixture temp parent not accepted local fixed volume.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($tempParent))
    $token=[guid]::NewGuid().ToString('N'); $base=Join-Path $tempParent ('GGDP-SRC09-'+$token); $created=$false; $ownerText='GGDP-SRC09-fixture '+$token
    try {
        if (Test-Path -LiteralPath $base) { throw 'Unexpected existing fixture path.' }
        [void][IO.Directory]::CreateDirectory($base)
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($base))
        $ownerFile=Join-Path $base '.ggdp-owner'
        $ownerHandle=[IO.File]::Open($ownerFile,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $ownerBytes=[Text.Encoding]::ASCII.GetBytes($ownerText); $ownerHandle.Write($ownerBytes,0,$ownerBytes.Length); $ownerHandle.Flush($true) } finally { $ownerHandle.Dispose() }
        $created=$true
        $labRoot=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
        $protectedRoot=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
        $sentinel=Join-Path $protectedRoot 'sentinel.txt'; [IO.File]::WriteAllText($sentinel,'must remain unchanged')
        $workspace=New-Workspace -Root (Join-Path $labRoot 'workspace')
        $downloads=[IO.Directory]::CreateDirectory((Join-Path $workspace 'upstream/downloads')).FullName
        $tag='v1.76.1'; $assetName="rclone-$tag.tar.gz"; $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $asset=@($selected.assets | Where-Object name -ceq $assetName)
        if ($asset.Count -ne 1 -or $asset[0].size -ne 17326632) { throw 'Pinned official source metadata changed.' }
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $downloads $assetName) -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.HashVerified -or $download.Length -ne $asset[0].size) { throw 'Official archive transfer did not pass.' }
        $destination=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $destination -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 45
        if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z' -or $expanded.Destination -cne $destination) { throw 'BLOCKED: accepted SRC-08 authenticated extraction required before metadata read.' }
        $actualResult=Read-UpstreamGoVersion -SourcePath $expanded.Destination -Extraction $expanded -LabRoot $labRoot -ProtectedRoots @($protectedRoot)
        $sentinelSafe=([IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged')
        $unrelated=Read-UpstreamGoVersion -SourcePath (Join-Path $workspace 'upstream/not-verified') -Extraction $expanded -LabRoot $labRoot -ProtectedRoots @($protectedRoot)
        $rejectedDifferentPath=($unrelated.Status -ceq 'BLOCKED' -and $unrelated.Stage -ceq 'isolation')
        $unchanged=($actualResult.Status -ceq 'PASS')
        foreach ($record in @($actualResult.Sources)) {
            if (!$record -or (Get-FileHash -LiteralPath (Join-Path $expanded.Destination $record.RelativePath) -Algorithm SHA256).Hash.ToLowerInvariant() -cne $record.SHA256) { $unchanged=$false }
        }
        [pscustomobject]@{Id='SRC-09';Status=$actualResult.Status;Stage=$actualResult.Stage;Version=$actualResult.Version;Archive=$actualResult.Archive;AuthenticatedDigest=$actualResult.AuthenticatedDigest;RequiredGoVersion=$actualResult.RequiredGoVersion;PinnedGoVersion=$actualResult.PinnedGoVersion;WindowsGoSetting=$actualResult.WindowsGoSetting;ToolchainDirective=$actualResult.ToolchainDirective;CheckLatest=$actualResult.CheckLatest;PinBasis=$actualResult.PinBasis;ExactReleaseCompilerVerified=$actualResult.ExactReleaseCompilerVerified;PublishedReleaseGoUpgrades=$actualResult.PublishedReleaseGoUpgrades;Sources=$actualResult.Sources;SentinelSafe=$sentinelSafe;SourceFilesUnchanged=$unchanged;DifferentPathRejected=$rejectedDifferentPath;Reason=$actualResult.Reason} | ConvertTo-Json -Depth 5 -Compress
        if ($actualResult.Status -cne 'PASS' -or $actualResult.AuthenticatedDigest -cne $expanded.AuthenticatedDigest -or
            $actualResult.RequiredGoVersion -cne '1.26.0' -or $actualResult.PinnedGoVersion -cne '1.27.5' -or $actualResult.WindowsGoSetting -cne '~1.27.5' -or
            $actualResult.ExactReleaseCompilerVerified -or @($actualResult.Sources).Count -ne 4 -or !$sentinelSafe -or !$unchanged -or !$rejectedDifferentPath) {
            throw 'BLOCKED: actual upstream Go metadata or release pin did not match authenticated source.'
        }
        'ACTUAL SRC-09 PASS: source minimum and deterministic pin verified from authenticated official files; exact historical build compiler not independently verified.'
    } finally {
        # Only this unique disposable lab, never a caller path. Verify ancestors
        # and reject reparse points in bounded staging tree before deletion.
        if ($created -and [IO.Directory]::Exists($base)) {
            if ([IO.Path]::GetDirectoryName($base) -cne $tempParent -or [IO.Path]::GetFileName($base) -cne "GGDP-SRC09-$token" -or
                !(Test-GgdpWorkspaceLocalVolume -Letter ([IO.Path]::GetPathRoot($tempParent).Substring(0,2).ToUpperInvariant()))) { throw 'Unverified fixture cleanup parent.' }
            Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($base))
            $ownerInfo=Get-Item -LiteralPath (Join-Path $base '.ggdp-owner') -Force
            if ($ownerInfo -isnot [IO.FileInfo] -or ($ownerInfo.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $ownerInfo.Length -ne $ownerText.Length -or [IO.File]::ReadAllText($ownerInfo.FullName) -cne $ownerText) { throw 'Fixture ownership marker invalid.' }
            $queue=[Collections.Generic.Queue[string]]::new(); $queue.Enqueue($base); $count=0
            while ($queue.Count -gt 0) {
                foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($queue.Dequeue())) {
                    $count++
                    if ($count -gt 60000) { throw 'Fixture cleanup bound exceeded.' }
                    $attrs=[IO.File]::GetAttributes($entry)
                    if ($attrs -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsafe fixture cleanup target.' }
                    if ($attrs -band [IO.FileAttributes]::Directory) {$queue.Enqueue($entry)}
                }
            }
            [IO.Directory]::Delete($base,$true)
        }
    }
} else { 'LIVE SKIP SRC-09: requires -Live or designated batch with bounded -053 token.' }
