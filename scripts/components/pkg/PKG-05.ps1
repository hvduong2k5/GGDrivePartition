#requires -Version 7.2
# PKG-05: exact beginner README and private fresh PKG-01 staging only.
# No installer, OAuth, mount, credential/cache, binary copy or publication.
$script:Pkg05RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Assert-Pkg05ReadmeText {
    param([string]$Text)
    if ($Text.Length -lt 1000 -or $Text.Length -gt 32768 -or $Text.Contains([char]13) -or !$Text.EndsWith([string][char]10) -or
        $Text -match '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]') {throw 'PKG-05 bounded canonical UTF8 LF README required.'}
    foreach ($required in @(
        'Chưa phải bản phát hành dùng cho dữ liệu thật.',
        'Chưa xác minh đăng nhập Google Drive thật',
        'https://winfsp.dev/',
        'winfsp-2.2.26323.msi',
        'Get-AuthenticodeSignature',
        'không chứng minh chữ ký số của EXE/gói',
        'https://rclone.org/drive/',
        'drive.readonly',
        'drive-lab:GGDP-Lab',
        'X:',
        'Z:',
        '--read-only',
        '--rc=false',
        'Get-MountStatus',
        'Get-PendingUploadState',
        'Wait-UploadsComplete',
        'Stop-MountSafely',
        'UNKNOWN',
        'Ctrl+C',
        'Không đặt cơ sở dữ liệu SQLite đang mở',
        'Không đưa mật khẩu Google',
        'không xóa cache'
    )) {
        if (!$Text.Contains($required,[StringComparison]::Ordinal)) {throw 'PKG-05 missing required beginner safety/verification guidance.'}
    }
    # Documentation may warn about secrets, but never embed an assignment,
    # usable credential, unsafe unauthenticated RC or forced-stop command.
    if ($Text -match '(?im)^\s*(?:client_secret|access_token|refresh_token|password|token)\s*[:=]\s*[^\s<>]+' -or
        $Text -match '(?i)--rc-no-auth|taskkill\s+/f|Stop-Process[^\n]*-Force|AIza[A-Za-z0-9_-]{30,}|ya29\.[A-Za-z0-9_-]{10,}') {throw 'PKG-05 unsafe embedded value or command.'}
}
function Read-Pkg05TrackedCanonical {
    param([ValidateSet('docs/README-user.md','reports/pkg/PKG-01.json',IgnoreCase=$false)][string]$RelativePath,
        [int]$ExpectedBytes,[int]$Newlines,[string]$GitBlob,[string]$Sha256,
        [Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $repo=ConvertTo-Pkg01CanonicalRoot -Root $script:Pkg05RepoRoot
    Assert-Pkg01ExistingRoot -Root $repo -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $parts=$RelativePath.Split('/');$parent=$repo
    for ($i=0;$i -lt $parts.Count;$i++) {
        $parent=Resolve-Patch02ExactChild -Parent $parent -Name $parts[$i] -Directory ($i -lt ($parts.Count-1))
    }
    if (!(Test-PathWithinWorkspace -Path $parent -WorkspaceRoot $repo)) {throw 'PKG-05 unsafe tracked file path.'}
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($parent,65536,5000)
    $bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $ExpectedBytes -Newlines $Newlines -ExpectedBlob $GitBlob -ExpectedSHA256 $Sha256 -Kind 'PKG-05-readonly'
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    return ,$bytes
}
function Get-Pkg05Template {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $blob='83d701280b99011be830e6280c44a1dc309b67f9';$sha='b93f38a438b350fc5ca6f8c0e906a4b3b4621208a4764c3d8ef839cc4af88573'
    $bytes=Read-Pkg05TrackedCanonical -RelativePath 'docs/README-user.md' -ExpectedBytes 14726 -Newlines 118 -GitBlob $blob -Sha256 $sha -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    Assert-Pkg05ReadmeText -Text $text
    return [pscustomobject]@{Bytes=$bytes;GitBlob=$blob;SHA256=$sha}
}
function Get-Pkg05AcceptedStageEvidence {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # #192 raw closed/completed, accepted source and distinct final CI.
    $blob='4e80a83f05ce10780248ac316de3f487ba5c4656';$sha='406a5600dfdd3ab7cc2e14bc1db7a9aba0f7f4b82b84045ee2a75e2cacdc6c0a'
    $bytes=Read-Pkg05TrackedCanonical -RelativePath 'reports/pkg/PKG-01.json' -ExpectedBytes 5229 -Newlines 82 -GitBlob $blob -Sha256 $sha -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $report=[Text.UTF8Encoding]::new($false,$true).GetString($bytes) | ConvertFrom-Json -AsHashtable -Depth 40
    if ($report.id -cne 'PKG-01' -or $report.issue -ne 192 -or $report.status -cne 'PASS' -or
        $report.tested_head -cne '58ac8913d35b11650fc74b8c61733c5cd0bac606' -or
        $report.tested_blob_shas['scripts/components/pkg/PKG-01.ps1'] -cne 'edf3683e68ef0f9ae83797246b440849880e52d5' -or
        $report.tested_blob_shas['tests/unit/PKG-01.Tests.ps1'] -cne 'c2425ca179557d894c47492fd336fee9e33e41f7' -or
        $report.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52823010282' -or
        $report.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52823010282/job/163513259281' -or
        $report.artifact.id -ne 18271720731 -or $report.artifact.digest -cne 'sha256:38e23464c065a7f13fa3f29429d3eb1e9e342f8527d97001fe1e76517f260322') {throw 'PKG-05 exact accepted staging report mismatch.'}
    $actual=$report.actualVerifiedMetadata
    if ($actual.Id -cne 'PKG-01' -or $actual.Status -cne 'PASS' -or $actual.DistinctFreshUUIDs -ne 3 -or
        $actual.ActualFirstPlus.tag -cne 'v1.76.1' -or $actual.ActualFirstPlus.profile -cne 'plus' -or $actual.ActualFirstPlus.manifestSha256 -cne '327b40c7587b5171aad8994b7c8014f5533f6eda4f82ac78607ad0173781d123' -or
        $actual.ActualCore.profile -cne 'core' -or $actual.ActualCore.tag -cne 'v1.76.1') {throw 'PKG-05 actual accepted staging scope mismatch.'}
    foreach ($key in @('ActualStageCreationVerified','PreviousFixturePreserved','ProtectedSentinelUnchanged','NoPackagePublished','NoExecutableRun','NoExecutableCopy','NoInstall')) {
        if ($actual[$key] -isnot [bool] -or !$actual[$key]) {throw 'PKG-05 accepted staging scope mismatch.'}
    }
    return [pscustomobject]@{ReportGitBlob=$blob;ReportSHA256=$sha;SourceRunId='52823010282';FinalRunId='52823716851';FinalJobId='163515682929';FinalArtifactId='18272210019';FinalArtifactDigest='sha256:27ceb4555f3218a101dab1c39d3895994e5c900a49fa5bda783515dfb908b496';AcceptedMerge='da46601ff075f41eff9df6b6d2834c4a9d0c1140'}
}
function Resolve-Pkg05FreshStage {
    param([object]$Receipt,[string]$WorkspaceRoot,[string]$Version,[string]$ProfileName,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if ($Receipt -isnot [pscustomobject] -or $Receipt.Id -cne 'PKG-01' -or $Receipt.Status -cne 'PASS' -or $Receipt.Tag -cne $Version -or
        $Receipt.Profile -cne $ProfileName -or $Receipt.StagingId -cnotmatch '\A[0-9a-f]{32}\z' -or $Receipt.WorkspaceRoot -cne $WorkspaceRoot -or
        $Receipt.ManifestGitBlob -cne 'f882e121b24aac55d383a33e5586a6ad63389316' -or $Receipt.ManifestSha256 -cne '327b40c7587b5171aad8994b7c8014f5533f6eda4f82ac78607ad0173781d123') {throw 'PKG-05 exact private fresh stage receipt required.'}
    foreach ($flag in @('CreatedEmpty','NoOverwrite','NoDelete','NoPackagePublished','NoExecutableRun')) {
        if ($Receipt.$flag -isnot [bool] -or !$Receipt.$flag) {throw 'PKG-05 fresh stage scope mismatch.'}
    }
    $relative="dist/staging/$Version/$ProfileName/$($Receipt.StagingId)"
    $path=[IO.Path]::GetFullPath((Join-Path $WorkspaceRoot $relative))
    if ($Receipt.RelativePath -cne $relative -or $Receipt.Path -cne $path -or $Receipt.StagingPath -cne $path -or !(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $WorkspaceRoot)) {throw 'PKG-05 stage path mismatch.'}
    $parent=$WorkspaceRoot
    foreach ($part in @('dist','staging',$Version,$ProfileName,$Receipt.StagingId)) {
        $parent=Find-Pkg01ExactChildDirectory -Parent $parent -Name $part -WorkspaceRoot $WorkspaceRoot -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        if ($null -eq $parent) {throw 'PKG-05 exact stage disappeared.'}
    }
    if ($parent -cne $path) {throw 'PKG-05 stage identity changed.'}
    return $path
}
function Assert-Pkg05StageFiles {
    param([string]$Stage,[AllowEmptyCollection()][string[]]$Expected,[string]$WorkspaceRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if (!(Test-GgdpWorkspaceDirectory -Path $Stage) -or !(Test-PathWithinWorkspace -Path $Stage -WorkspaceRoot $WorkspaceRoot)) {throw 'PKG-05 unsafe private stage.'}
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Stage)) {
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        $name=[IO.Path]::GetFileName($entry)
        if ($Expected -cnotcontains $name -or !$seen.Add($name) -or $entry -cne [IO.Path]::Combine($Stage,$name) -or
            !(Test-PathWithinWorkspace -Path $entry -WorkspaceRoot $WorkspaceRoot)) {throw 'PKG-05 unexpected stage entry; no overwrite.'}
        if ([IO.File]::GetAttributes($entry) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Device)) {throw 'PKG-05 unsafe stage file.'}
    }
    if ($seen.Count -ne $Expected.Count) {throw 'PKG-05 private stage contents incomplete.'}
}
function Read-Pkg05ActualFile {
    param([string]$Path,[object]$Template,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $reader=Get-Patch02ReaderType
    $actual=$reader::ReadBounded($Path,65536,5000)
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($actual)).ToLowerInvariant()
    if ($actual.Length -ne $Template.Bytes.Length -or $digest -cne $Template.SHA256 -or
        [Convert]::ToBase64String($actual) -cne [Convert]::ToBase64String($Template.Bytes)) {throw 'PKG-05 actual README copy differs.'}
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    return [pscustomobject]@{Bytes=$actual.Length;Sha256=$digest}
}
function Generate-Readme {
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][Alias('Tag')][string]$Version,
        [Parameter(Mandatory)][Alias('Profile')][ValidateSet('core','plus',IgnoreCase=$false)][string]$ProfileName,
        [Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,
        [ValidateRange(10,90)][int]$TimeoutSeconds=60)
    # New private stage per call, no arbitrary destination or old package.
    if ($Version -cne 'v1.76.1') {throw 'PKG-05 only accepted build tag.'}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $root=Resolve-Pkg01ApprovedScope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $evidence=Get-Pkg05AcceptedStageEvidence -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $template=Get-Pkg05Template -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $remaining=[int][Math]::Floor($TimeoutSeconds-$clock.Elapsed.TotalSeconds)
    if ($remaining -lt 10) {throw 'PKG-05 insufficient deadline for new stage.'}
    $receipt=New-PackageStagingDirectory -Version $Version -Profile $ProfileName -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $remaining
    $stage=Resolve-Pkg05FreshStage -Receipt $receipt -WorkspaceRoot $root -Version $Version -ProfileName $ProfileName -Clock $clock -TimeoutSeconds $TimeoutSeconds
    Assert-Pkg05StageFiles -Stage $stage -Expected @() -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $temporary='.README-user-'+[Guid]::NewGuid().ToString('N')+'.partial'
    $temp=[IO.Path]::Combine($stage,$temporary);$destination=[IO.Path]::Combine($stage,'README-user.md')
    if (!(Test-PathWithinWorkspace -Path $temp -WorkspaceRoot $root) -or !(Test-PathWithinWorkspace -Path $destination -WorkspaceRoot $root)) {throw 'PKG-05 output path escaped.'}
    # Exclusive CreateNew, bounded fixed bytes, no arbitrary package data.
    # On error retain uniquely owned partial in disposable stage rather
    # than delete an entry whose identity may have changed.
    $stream=[IO.File]::Open($temp,'CreateNew','Write','None')
    try {$stream.Write($template.Bytes,0,$template.Bytes.Length);$stream.Flush($true)} finally {$stream.Dispose()}
    $stage=Resolve-Pkg05FreshStage -Receipt $receipt -WorkspaceRoot $root -Version $Version -ProfileName $ProfileName -Clock $clock -TimeoutSeconds $TimeoutSeconds
    Assert-Pkg05StageFiles -Stage $stage -Expected @($temporary) -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $null=Read-Pkg05ActualFile -Path $temp -Template $template -Clock $clock -TimeoutSeconds $TimeoutSeconds
    if (Test-Path -LiteralPath $destination) {throw 'PKG-05 destination exists; no overwrite.'}
    [IO.File]::Move($temp,$destination,$false)
    Assert-Pkg05StageFiles -Stage $stage -Expected @('README-user.md') -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $actual=Read-Pkg05ActualFile -Path $destination -Template $template -Clock $clock -TimeoutSeconds $TimeoutSeconds
    return [pscustomobject]@{Id='PKG-05';Status='PASS';Stage='complete';Tag=$Version;Profile=$ProfileName;StagingId=$receipt.StagingId;RelativePath=($receipt.RelativePath+'/README-user.md');Path=$destination
        Template='docs/README-user.md';TemplateGitBlob=$template.GitBlob;Bytes=$actual.Bytes;Sha256=$actual.Sha256;StagingEvidence=$evidence
        TemplateSafetyVerified=$true;ExactCopyVerified=$true;NoOverwrite=$true;NoDelete=$true;NoExecutableRun=$true;NoExecutableCopy=$true;NoInstall=$true;NoOAuth=$true;NoRealDrive=$true;NoCacheOrCredentialCopy=$true;NoPackagePublished=$true;NoSignatureClaim=$true}
}
