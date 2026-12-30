#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live,[string]$ArtifactWorkspaceRoot,[string]$LabRoot,[string[]]$ProtectedRoots)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/package.ps1')
if (-not $IsWindows) { throw 'BLOCKED: PKG-02 verified local Windows lab required.' }
function Assert([bool]$Condition) { if (-not $Condition) { throw 'PKG-02 assertion failed.' } }
function Assert-Throws([scriptblock]$Action) { try { $null=& $Action } catch { return };throw 'Expected package copy refusal.' }
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp PKG02 '+[Guid]::NewGuid().ToString('N')))).FullName
try {
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $fixture 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt'
    [IO.File]::WriteAllText($sentinel,'protected fixture unchanged')
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    $stock=Join-Path $workspace 'dist/rclone-stock.exe'
    $core=Join-Path $workspace 'dist/rclone-lite-core.exe'
    $plus=Join-Path $workspace 'dist/rclone-lite-plus.exe'
    # Read real accepted immutable dependency evidence; this verifies source
    # pins, not actual current EXE copy. Actual copy tested only under -Live.
    $pinClock=[Diagnostics.Stopwatch]::StartNew()
    $stagePin=Get-Pkg02AcceptedStagingPin -Clock $pinClock -TimeoutSeconds 60
    $checksumPin=Get-Pkg02AcceptedChecksumEvidence -Clock $pinClock -TimeoutSeconds 60
    Assert ($stagePin.FinalAcceptanceVerified -and $stagePin.FinalRunId -ceq '52823716851' -and $stagePin.FinalArtifactId -ceq '18272210019' -and
        $stagePin.AcceptedMerge -ceq 'da46601ff075f41eff9df6b6d2834c4a9d0c1140' -and $stagePin.ReportGitBlob -ceq '4e80a83f05ce10780248ac316de3f487ba5c4656' -and
        $checksumPin.FinalRunId -ceq '52811428080' -and $checksumPin.Plus.Sha256 -ceq 'f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c')
    Write-Output 'PASS read-only: accepted PKG01 source/report and BUILD12 checksum/source provenance pins verified; no artifact copy yet.'
    # Non-executable synthetic bytes only, never actual accepted artifact.
    $bytes=[Text.Encoding]::UTF8.GetBytes('PKG02 copy fixture; not a real PE or Rclone.')
    [IO.File]::WriteAllBytes($stock,$bytes);[IO.File]::WriteAllBytes($core,$bytes);[IO.File]::WriteAllBytes($plus,$bytes)
    $expected=([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))).ToLowerInvariant()
    foreach ($bad in @($stock,$core,($plus+':stream'),($workspace+'\dist\..\dist\rclone-lite-plus.exe'))) {
        Assert-Throws { Copy-ReleaseExecutable -Path $bad -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected) }
    }
    Assert-Throws { Copy-ReleaseExecutable -Path $plus -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected) }
    Assert (-not [IO.Directory]::Exists((Join-Path $workspace 'dist/staging')))
    Assert ((Get-Sha256 -Path $plus) -ceq $expected)
    Write-Output 'PASS fixture only: wrong profile, unsafe aliases and fake Plus refused by public entry before any staging creation.'

    # Actual fresh PKG01 UUID in private fixture; synthetic data only.
    $stage=New-PackageStagingDirectory -Version 'v1.76.1' -Profile plus -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected)
    $stream=[IO.MemoryStream]::new($bytes,$false)
    try {
        $copy=Copy-Pkg02StreamToFreshStage -InputStream $stream -Staging $stage -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected) -ExpectedBytes $bytes.Length -ExpectedSha256 $expected
        Assert ($copy.Bytes -eq $bytes.Length -and $copy.Sha256 -ceq $expected -and $copy.TempRehashVerified -and $copy.FinalRehashVerified -and $copy.NoOverwrite -and $copy.NoDelete)
        Assert ($copy.RelativePath -ceq ($stage.RelativePath+'/rclone-lite-plus.exe') -and (Get-Sha256 -Path $copy.Path) -ceq $expected)
        Assert (@(Get-ChildItem -LiteralPath $stage.Path -Force).Count -eq 1)
        $oldHash=Get-Sha256 -Path $copy.Path
        Assert-Throws { Copy-Pkg02StreamToFreshStage -InputStream $stream -Staging $stage -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected) -ExpectedBytes $bytes.Length -ExpectedSha256 $expected }
        Assert ((Get-Sha256 -Path $copy.Path) -ceq $oldHash)
    } finally { $stream.Dispose() }
    Write-Output 'PASS fixture only: bounded synthetic file copy, temporary/final rehash, no overwrite of existing stage.'

    # A genuinely fresh failed copy leaves no final .exe, only owned private
    # partial; no deletion, no byte substitution.
    $failed=New-PackageStagingDirectory -Version 'v1.76.1' -Profile plus -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected)
    $inputStream=[IO.MemoryStream]::new($bytes,$false)
    try {
        Assert-Throws { Copy-Pkg02StreamToFreshStage -InputStream $inputStream -Staging $failed -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected) -ExpectedBytes $bytes.Length -ExpectedSha256 ('0'*64) }
        Assert (-not [IO.File]::Exists((Join-Path $failed.Path 'rclone-lite-plus.exe')))
        Assert (@(Get-ChildItem -LiteralPath $failed.Path -Force | Where-Object Name -match '\A\.rclone-lite-plus-[0-9a-f]{32}\.partial\z').Count -eq 1)
    } finally { $inputStream.Dispose() }
    Assert ((Get-Sha256 -Path $copy.Path) -ceq $oldHash)
    Assert ([IO.File]::ReadAllText($sentinel) -ceq 'protected fixture unchanged')
    Write-Output 'PASS fixture only: wrong hash refused without final EXE; prior staging and protected bytes unchanged.'
} finally { [IO.Directory]::Delete($fixture,$true) }

if ($Live) {
    # Shared approved hosted artifact lab already materialized and verified
    # the exact three retained input files, removed its read-only token.
    if (-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
        $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_ARTIFACT_APPROVED -cne 'true' -or
        $env:GGDP_ARTIFACT_TASK -cne '194' -or $env:GGDP_ARTIFACT_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
        $env:GGDP_ARTIFACT_BRANCH -cnotmatch '-194(?:-|\z)' -or $env:GGDP_ARTIFACT_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z' -or -not [string]::IsNullOrEmpty($env:GGDP_ARTIFACT_READ_TOKEN) -or
        [string]::IsNullOrEmpty($ArtifactWorkspaceRoot) -or [string]::IsNullOrEmpty($LabRoot) -or @($ProtectedRoots).Count -lt 1) { throw 'BLOCKED: exact approved task194 hosted data-only artifact copy required.' }
    $path=[IO.Path]::Combine($ArtifactWorkspaceRoot,'dist','rclone-lite-plus.exe')
    $result=Copy-ReleaseExecutable -Path $path -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 90
    Assert ($result.Id -ceq 'PKG-02' -and $result.Status -ceq 'PASS' -and $result.Stage -ceq 'complete' -and $result.Profile -ceq 'plus' -and
        $result.SourceArtifact -ceq 'dist/rclone-lite-plus.exe' -and $result.SourceRunId -ceq '52804144988' -and $result.SourceArtifactId -ceq '18261389592' -and
        $result.SourceBytes -eq 26883584 -and $result.Bytes -eq $result.SourceBytes -and
        $result.SourceSha256 -ceq 'f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c' -and $result.Sha256 -ceq $result.SourceSha256 -and
        $result.StagingFinalRunId -ceq '52823716851' -and $result.StagingFinalArtifactId -ceq '18272210019' -and $result.StagingReportGitBlob -ceq '4e80a83f05ce10780248ac316de3f487ba5c4656' -and
        $result.SourceUnchanged -and $result.TempRehashVerified -and $result.FinalRehashVerified -and $result.NoOverwrite -and $result.NoDelete -and
        $result.NoExecutableRun -and $result.NoInstall -and $result.NoPackagePublished -and $result.NoSignatureClaim)
    $check=Get-Sha256 -Path $result.DestinationPath
    Assert ($check -ceq $result.Sha256 -and (Get-Sha256 -Path $path) -ceq $result.SourceSha256 -and
        $result.RelativePath -ceq ($result.Staging.RelativePath+'/rclone-lite-plus.exe') -and
        @(Get-ChildItem -LiteralPath $result.Staging.Path -Force).Count -eq 1)
    $proof=[ordered]@{Id=$result.Id;Status=$result.Status;Stage=$result.Stage;Tag=$result.Tag;Profile=$result.Profile;StagingId=$result.StagingId;RelativePath=$result.RelativePath
        SourceArtifact=$result.SourceArtifact;SourceRunId=$result.SourceRunId;SourceArtifactId=$result.SourceArtifactId;SourceBytes=$result.SourceBytes;SourceSha256=$result.SourceSha256;Bytes=$result.Bytes;Sha256=$result.Sha256
        SourceUnchanged=$result.SourceUnchanged;ChecksumReportGitBlob=$result.ChecksumReportGitBlob;ChecksumReportSha256=$result.ChecksumReportSha256;ChecksumManifestSha256=$result.ChecksumManifestSha256
        ChecksumFinalRunId=$result.ChecksumFinalRunId;StagingReportGitBlob=$result.StagingReportGitBlob;StagingReportSha256=$result.StagingReportSha256;StagingFinalRunId=$result.StagingFinalRunId;StagingFinalArtifactId=$result.StagingFinalArtifactId;StagingFinalArtifactDigest=$result.StagingFinalArtifactDigest;StagingAcceptedMerge=$result.StagingAcceptedMerge;TempRehashVerified=$result.TempRehashVerified;FinalRehashVerified=$result.FinalRehashVerified
        NoOverwrite=$result.NoOverwrite;NoDelete=$result.NoDelete;NoExecutableRun=$result.NoExecutableRun;NoInstall=$result.NoInstall;NoPackagePublished=$result.NoPackagePublished;NoSignatureClaim=$result.NoSignatureClaim
        Head=$env:GGDP_ARTIFACT_SHA;RunId=$env:GITHUB_RUN_ID}
    Write-Output ('ACTUAL PKG-02 PASS: '+(ConvertTo-Json -InputObject $proof -Depth 5 -Compress))
} else { Write-Output 'LIVE SKIP PKG-02: actual retained Plus copy requires separately approved task194 hosted artifact lab. Synthetic fixture cannot close issue.' }
