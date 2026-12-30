#requires -Version 7.2
# PKG-02: copy only the verified retained Plus EXE as data into a fresh PKG-01
# UUID staging directory. No arbitrary destination, overwrite/delete, EXE run,
# installer, packaging/archive, publish, account, config, cache or user data.
# https://winfsp.dev/ (WinFsp is obtained separately, not bundled here).
$script:Pkg02RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))

function Get-Pkg02AcceptedStagingPin {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # Actual source and final independent UUID stage proof reviewed on
    # immutable successful Windows CI. #192 raw closed completed.
    $pin=[pscustomobject]@{
        ReportGitBlob='4e80a83f05ce10780248ac316de3f487ba5c4656';ReportSha256='406a5600dfdd3ab7cc2e14bc1db7a9aba0f7f4b82b84045ee2a75e2cacdc6c0a'
        ReportBytes=5229;ReportLF=82;SourceGitBlob='edf3683e68ef0f9ae83797246b440849880e52d5'
        SourceSha256='a164c770da9bcc0190ca3561d4b1637f37714e4bbd1fcde2dc600d994500b685';SourceBytes=13115;SourceLF=184
        SourceTestBlob='c2425ca179557d894c47492fd336fee9e33e41f7';Head='58ac8913d35b11650fc74b8c61733c5cd0bac606'
        RunId='52823010282';JobId='163513259281';ArtifactId='18271720731';ArtifactDigest='sha256:38e23464c065a7f13fa3f29429d3eb1e9e342f8527d97001fe1e76517f260322'
        FinalHead='1fa0a203afeab72eff7b8fb7de1129b905a5984a';FinalRunId='52823716851';FinalJobId='163515682929';FinalArtifactId='18272210019';FinalArtifactDigest='sha256:27ceb4555f3218a101dab1c39d3895994e5c900a49fa5bda783515dfb908b496'
        AcceptedMerge='da46601ff075f41eff9df6b6d2834c4a9d0c1140';FinalAcceptanceVerified=$true
    }
    if ($pin.FinalAcceptanceVerified -isnot [bool] -or -not $pin.FinalAcceptanceVerified -or
        $pin.AcceptedMerge -cnotmatch '\A[0-9a-f]{40}\z' -or $pin.FinalRunId -cnotmatch '\A[1-9][0-9]*\z' -or
        $pin.FinalJobId -cnotmatch '\A[1-9][0-9]*\z' -or $pin.FinalArtifactId -cnotmatch '\A[1-9][0-9]*\z' -or
        $pin.FinalArtifactDigest -cnotmatch '\Asha256:[0-9a-f]{64}\z') { throw 'Accepted final PKG-01 evidence is not yet available.' }
    $raw=Read-Pkg02TrackedBytes -RelativePath 'reports/pkg/PKG-01.json' -ExpectedBytes $pin.ReportBytes -Newlines $pin.ReportLF -ExpectedBlob $pin.ReportGitBlob -ExpectedSha256 $pin.ReportSha256 -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $report=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($raw)) -AsHashtable -Depth 40 -ErrorAction Stop
    $runUrl="https://github.com/hvduong2k5/GGDrivePartition/actions/runs/$($pin.RunId)"
    if ($report.id -cne 'PKG-01' -or $report.issue -ne 192 -or $report.pull_request -ne 343 -or $report.status -cne 'PASS' -or
        $report.tested_head -cne $pin.Head -or $report.tested_blob_shas['scripts/components/pkg/PKG-01.ps1'] -cne $pin.SourceGitBlob -or
        $report.tested_blob_shas['tests/unit/PKG-01.Tests.ps1'] -cne $pin.SourceTestBlob -or
        $report.run_url -cne $runUrl -or $report.job_url -cne "$runUrl/job/$($pin.JobId)" -or
        [string]$report.artifact_id -cne $pin.ArtifactId -or $report.artifact_digest -cne $pin.ArtifactDigest -or
        $report.artifact_url -cne "$runUrl/artifacts/$($pin.ArtifactId)" -or
        [string]$report.artifact.id -cne $pin.ArtifactId -or $report.artifact.digest -cne $pin.ArtifactDigest) { throw 'Accepted PKG-01 report identity mismatch.' }
    $meta=$report.actualVerifiedMetadata
    if ($meta.Id -cne 'PKG-01' -or $meta.Status -cne 'PASS' -or $meta.DistinctFreshUUIDs -ne 3) { throw 'Actual PKG-01 stage proof missing.' }
    foreach ($flag in @('ActualStageCreationVerified','PreviousFixturePreserved','ProtectedSentinelUnchanged','NoPackagePublished','NoExecutableRun','NoExecutableCopy','NoInstall')) {
        if ($meta[$flag] -isnot [bool] -or -not $meta[$flag]) { throw 'Actual PKG-01 scope/integrity evidence incomplete.' }
    }
    $rows=@($meta.ActualFirstPlus,$meta.ActualSecondPlus,$meta.ActualCore)
    $names=@('plus','plus','core')
    $ids=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    for ($i=0;$i -lt 3;$i++) {
        $row=$rows[$i];$name=$names[$i]
        if ($row.Id -cne 'PKG-01' -or $row.status -cne 'PASS' -or $row.tag -cne 'v1.76.1' -or $row.profile -cne $name -or
            $row.uuid -cnotmatch '\A[0-9a-f]{32}\z' -or -not $ids.Add($row.uuid) -or $row.relativePath -cne "dist/staging/v1.76.1/$name/$($row.uuid)") {
            throw 'Actual unique staging identity mismatch.'
        }
        if ($i -eq 0) {
            if ($row.emptyAtCreation -isnot [bool] -or -not $row.emptyAtCreation -or
                $row.manifestSha256 -cne '327b40c7587b5171aad8994b7c8014f5533f6eda4f82ac78607ad0173781d123' -or
                $row.artifact -cne 'dist/rclone-lite-plus.exe') { throw 'Accepted first Plus fresh staging evidence mismatch.' }
        } elseif ($row.empty -isnot [bool] -or -not $row.empty) { throw 'Accepted stage not empty.' }
    }
    if ($meta.ActualSecondPlus.priorBytesPreserved -ne $true -or $meta.ActualCore.protectedSentinelUnchanged -ne $true -or
        $meta.ActualCore.noPackagePublished -ne $true -or $meta.ActualCore.noExecutableRun -ne $true) { throw 'Accepted staging preservation evidence missing.' }
    # Pin actual loaded dependency source file, not a caller-provided receipt.
    $source=Read-Pkg02TrackedBytes -RelativePath 'scripts/components/pkg/PKG-01.ps1' -ExpectedBytes $pin.SourceBytes -Newlines $pin.SourceLF -ExpectedBlob $pin.SourceGitBlob -ExpectedSha256 $pin.SourceSha256 -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if ($source.Length -ne $pin.SourceBytes) { throw 'Accepted PKG-01 source length mismatch.' }
    $loaded=Get-Command New-PackageStagingDirectory -CommandType Function -ErrorAction Stop
    $sourcePath=[IO.Path]::GetFullPath((Join-Path $script:Pkg02RepositoryRoot 'scripts/components/pkg/PKG-01.ps1'))
    if ($loaded.ScriptBlock.File -cne $sourcePath) { throw 'Untrusted staging function origin.' }
    return $pin
}
function Read-Pkg02TrackedBytes {
    param([ValidateSet('reports/build/BUILD-12.json','dist/SHA256SUMS.txt','reports/pkg/PKG-01.json','scripts/components/pkg/PKG-01.ps1',IgnoreCase=$false)][string]$RelativePath,
        [int]$ExpectedBytes,[int]$Newlines,[string]$ExpectedBlob,[string]$ExpectedSha256,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $repo=ConvertTo-Pkg01CanonicalRoot -Root $script:Pkg02RepositoryRoot
    Assert-Pkg01ExistingRoot -Root $repo -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $parts=$RelativePath.Split('/')
    $parent=$repo
    for ($i=0;$i -lt ($parts.Count-1);$i++) {
        $parent=Resolve-Patch02ExactChild -Parent $parent -Name $parts[$i] -Directory $true
    }
    $path=Resolve-Patch02ExactChild -Parent $parent -Name $parts[-1] -Directory $false
    if (-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)) { throw 'Unsafe trusted package dependency path.' }
    $native=Get-Patch02ReaderType
    $raw=$native::ReadBounded($path,65536,5000)
    $bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $ExpectedBytes -Newlines $Newlines -ExpectedBlob $ExpectedBlob -ExpectedSHA256 $ExpectedSha256 -Kind 'PKG-02-dependency'
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    return ,$bytes
}
function Get-Pkg02AcceptedChecksumEvidence {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # Exact accepted BUILD-12 report and final accepted historical evidence
    # pinned in accepted BUILD-13 canonical manifest. Source and final
    # distinct runs; source report not a substitute for final acceptance.
    $reportBlob='1c29d823fe9ef09df7027a7be7034c851e6178e7'
    $reportSha='d06026caffa9c8663bd3efd424147fc74dbc57fcd3bddba2726eb18929e92666'
    $checksumBlob='1f53051bdd0d21f8788c9dc63c25b5b0604b5221'
    $checksumSha='346c0cd0ab653a5169ab930f0e13f8c2958551a85e164824c3b2fbb62ee04aea'
    $read=Read-Pkg02TrackedBytes -RelativePath 'reports/build/BUILD-12.json' -ExpectedBytes 8252 -Newlines 138 -ExpectedBlob $reportBlob -ExpectedSha256 $reportSha -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $report=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($read)) -AsHashtable -Depth 40 -ErrorAction Stop
    $meta=$report.actualVerifiedMetadata
    if ($report.id -cne 'BUILD-12' -or $report.issue -ne 92 -or $report.pull_request -ne 336 -or $report.status -cne 'PASS' -or
        $report.tested_head -cne 'f25f3a5582e33acfcb264e007eee717a31c80347' -or
        $report.manualLab.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52810461199' -or
        $report.manualLab.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52810461199/job/163470596662' -or
        $report.manualLab.artifact.id -ne 18265386799 -or $report.manualLab.artifact.digest -cne 'sha256:12ba8958bb974161b4d1817531deed731b5c5621f17dba9a17c68e0a02e2cdb2' -or
        $meta.Id -cne 'BUILD-12' -or $meta.Status -cne 'PASS' -or $meta.Stage -cne 'complete' -or $meta.Manifest.RelativePath -cne 'dist/SHA256SUMS.txt' -or
        $meta.Manifest.Bytes -ne 257 -or $meta.Manifest.Sha256 -cne $checksumSha -or $meta.ManifestGitBlob -cne $checksumBlob -or
        $meta.RuntimeVerified -isnot [bool] -or $meta.RuntimeVerified -or $meta.Artifacts -isnot [array] -or $meta.Artifacts.Count -ne 3) { throw 'Accepted checksum report mismatch.' }
    foreach ($flag in @('FreshRehashVerified','SingularAllVerified','Idempotent','NoExecution')) {
        if ($meta[$flag] -isnot [bool] -or -not $meta[$flag]) { throw 'Accepted checksum actual proof incomplete.' }
    }
    $plus=$meta.Artifacts[2]
    if ($plus.Profile -cne 'plus' -or $plus.Artifact -cne 'dist/rclone-lite-plus.exe' -or
        $plus.FileName -cne 'rclone-lite-plus.exe' -or $plus.Bytes -ne 26883584 -or
        $plus.Sha256 -cne 'f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c' -or
        $plus.RunId -cne '52804144988' -or $plus.ArtifactId -cne '18261389592' -or
        $plus.Tag -cne 'v1.76.1' -or $plus.Commit -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b') { throw 'Accepted Plus checksum evidence mismatch.' }
    $sumBytes=Read-Pkg02TrackedBytes -RelativePath 'dist/SHA256SUMS.txt' -ExpectedBytes 257 -Newlines 3 -ExpectedBlob $checksumBlob -ExpectedSha256 $checksumSha -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $sums=ConvertFrom-Build12ManifestBytes -Bytes $sumBytes
    # Canonical tracked bytes must include exact Plus SHA and filename.
    $line=$plus.Sha256+'  rclone-lite-plus.exe'
    if (@(([Text.UTF8Encoding]::new($false,$true).GetString($sumBytes) -split '\n') | Where-Object { $_ -ceq $line }).Count -ne 1 -or $sums.Count -ne 3) { throw 'Accepted canonical checksum manifest mismatch.' }
    [pscustomobject]@{ReportGitBlob=$reportBlob;ReportSha256=$reportSha;ChecksumGitBlob=$checksumBlob;ChecksumSha256=$checksumSha;Plus=$plus
        SourceRunId='52810461199';FinalRunId='52811428080';FinalJobId='163473908579';FinalArtifactId='18264319434';FinalArtifactSha256='c62f28d9299dcb4fc5488543cb56db52fe616f16e159c97a59c22c975649b8f9';AcceptedMerge='4435bae27851c778a2fb3a41abd596eb6648551e'}
}
function Resolve-Pkg02FreshStage {
    param([object]$Staging,[string]$WorkspaceRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # Public origin must be the direct return of this call's PKG-01 create.
    # No arbitrary staging directory input to Copy-ReleaseExecutable.
    if ($Staging -isnot [pscustomobject] -or $Staging.Id -cne 'PKG-01' -or $Staging.Status -cne 'PASS' -or
        $Staging.Profile -cne 'plus' -or $Staging.Tag -cne 'v1.76.1' -or $Staging.StagingId -cnotmatch '\A[0-9a-f]{32}\z' -or
        $Staging.WorkspaceRoot -cne $WorkspaceRoot -or $Staging.Path -cne $Staging.StagingPath -or
        $Staging.Artifact -cne 'dist/rclone-lite-plus.exe' -or $Staging.ArtifactBytes -ne 26883584 -or
        $Staging.ArtifactSha256 -cne 'f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c' -or
        $Staging.ManifestGitBlob -cne 'f882e121b24aac55d383a33e5586a6ad63389316' -or
        $Staging.ManifestSha256 -cne '327b40c7587b5171aad8994b7c8014f5533f6eda4f82ac78607ad0173781d123' -or $Staging.ManifestBytes -ne 9468) { throw 'Fresh exact PKG-01 Plus receipt required.' }
    foreach ($flag in @('CreatedEmpty','NoOverwrite','NoDelete','NoPackagePublished','NoExecutableRun')) {
        if ($Staging.$flag -isnot [bool] -or -not $Staging.$flag) { throw 'Fresh stage scope mismatch.' }
    }
    $relative="dist/staging/v1.76.1/plus/$($Staging.StagingId)"
    $path=[IO.Path]::GetFullPath((Join-Path $WorkspaceRoot $relative))
    if ($Staging.RelativePath -cne $relative -or $Staging.Path -cne $path -or
        -not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe staging receipt path.' }
    $parent=$WorkspaceRoot
    foreach ($name in @('dist','staging','v1.76.1','plus',$Staging.StagingId)) {
        $child=Find-Pkg01ExactChildDirectory -Parent $parent -Name $name -WorkspaceRoot $WorkspaceRoot -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        if ($null -eq $child) { throw 'Fresh staging path no longer exists.' }
        $parent=$child
    }
    if ($parent -cne $path) { throw 'Staging path identity mismatch.' }
    return $path
}
function Assert-Pkg02StageContents {
    param([string]$Stage,[string[]]$ExpectedNames,[string]$WorkspaceRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if (-not (Test-PathWithinWorkspace -Path $Stage -WorkspaceRoot $WorkspaceRoot) -or -not (Test-GgdpWorkspaceDirectory -Path $Stage)) { throw 'Unsafe staging directory.' }
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Stage)) {
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        $count++
        $name=[IO.Path]::GetFileName($entry)
        if ($count -gt 4 -or $ExpectedNames -cnotcontains $name -or -not $seen.Add($name) -or
            $entry -cne [IO.Path]::Combine($Stage,$name) -or -not (Test-PathWithinWorkspace -Path $entry -WorkspaceRoot $WorkspaceRoot)) { throw 'Unexpected staging entry; never overwrite.' }
        $attrs=[IO.File]::GetAttributes($entry)
        if ($attrs -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe staging entry type.' }
    }
    if ($count -ne $ExpectedNames.Count) { throw 'Stage contents do not match exact expected names.' }
}
function Copy-Pkg02StreamToFreshStage {
    param([IO.Stream]$InputStream,[object]$Staging,[string]$WorkspaceRoot,
        [string]$LabRoot,[object[]]$ProtectedRoots,[long]$ExpectedBytes,[string]$ExpectedSha256,[ValidateRange(10,90)][int]$TimeoutSeconds=60)
    # Internal isolated copy mechanics. Tests may use synthetic bytes with a
    # fresh PKG-01 directory; this helper returns facts, NOT actual PASS.
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $scope=Resolve-Pkg01ApprovedScope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $stage=Resolve-Pkg02FreshStage -Staging $Staging -WorkspaceRoot $scope -Clock $clock -TimeoutSeconds $TimeoutSeconds
    if ($ExpectedBytes -lt 1 -or $ExpectedBytes -gt 512MB -or $ExpectedSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        -not $InputStream.CanRead -or -not $InputStream.CanSeek -or $InputStream.Length -ne $ExpectedBytes) { throw 'Bounded input bytes invalid.' }
    Assert-Pkg02StageContents -Stage $stage -ExpectedNames @() -WorkspaceRoot $scope -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $target=[IO.Path]::Combine($stage,'rclone-lite-plus.exe')
    $tempName='.rclone-lite-plus-'+[Guid]::NewGuid().ToString('N')+'.partial'
    $temp=[IO.Path]::Combine($stage,$tempName)
    foreach ($candidate in @($temp,$target)) {
        if ($candidate.Length -gt 260 -or -not (Test-PathWithinWorkspace -Path $candidate -WorkspaceRoot $scope)) { throw 'Unsafe copy target path.' }
        try { $null=[IO.File]::GetAttributes($candidate);throw 'Copy destination already exists.' } catch [IO.FileNotFoundException] {}
    }
    $remaining=[int][Math]::Max(0,[Math]::Floor($TimeoutSeconds-$clock.Elapsed.TotalSeconds))
    if ($remaining -lt 1) { throw 'Package copy deadline exceeded.' }
    $cts=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($remaining))
    $out=$null
    try {
        $InputStream.Position=0
        $out=[IO.FileStream]::new($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,1048576,$true)
        Assert-Build08SingleLinkHandle -Stream $out
        $copied=Copy-Build08ExactStream -InputStream $InputStream -OutputStream $out -ExpectedBytes $ExpectedBytes -ExpectedSha256 $ExpectedSha256 -CancellationToken $cts.Token
        if ($copied -isnot [pscustomobject] -or @($copied).Count -ne 1 -or $copied.Bytes -ne $ExpectedBytes -or $copied.Sha256 -cne $ExpectedSha256) { throw 'Exact data-copy receipt mismatch.' }
        $out.Flush($true)
    } finally { if ($null -ne $out) { $out.Dispose() };$cts.Dispose() }
    # Verify temporary output actual bytes under native one-link read guard.
    Assert-Pkg02StageContents -Stage $stage -ExpectedNames @($tempName) -WorkspaceRoot $scope -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $remaining=[int][Math]::Min(45,[Math]::Max(0,[Math]::Floor($TimeoutSeconds-$clock.Elapsed.TotalSeconds)))
    if ($remaining -lt 1) { throw 'Temporary verification deadline.' }
    $guard=Open-Build12ReadGuard -Path $temp -Cap 512MB
    try { if ((Get-Build12LockedHash -Stream $guard -ExpectedBytes $ExpectedBytes -TimeoutSeconds $remaining) -cne $ExpectedSha256) { throw 'Temporary package byte hash mismatch.' } }
    finally { $guard.Dispose() }
    # Same directory atomic Move without overwrite; no deletion on failure,
    # unique partial retained in approved disposable private lab.
    if ((Resolve-Pkg02FreshStage -Staging $Staging -WorkspaceRoot $scope -Clock $clock -TimeoutSeconds $TimeoutSeconds) -cne $stage) { throw 'Staging path changed before final move.' }
    Assert-Pkg02StageContents -Stage $stage -ExpectedNames @($tempName) -WorkspaceRoot $scope -Clock $clock -TimeoutSeconds $TimeoutSeconds
    if (-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $scope)) { throw 'Unsafe final destination.' }
    try { $null=[IO.File]::GetAttributes($target);throw 'Final destination appeared.' } catch [IO.FileNotFoundException] {}
    [IO.File]::Move($temp,$target,$false)
    Assert-Pkg02StageContents -Stage $stage -ExpectedNames @('rclone-lite-plus.exe') -WorkspaceRoot $scope -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $remaining=[int][Math]::Min(45,[Math]::Max(0,[Math]::Floor($TimeoutSeconds-$clock.Elapsed.TotalSeconds)))
    if ($remaining -lt 1) { throw 'Final verification deadline.' }
    $guard=Open-Build12ReadGuard -Path $target -Cap 512MB
    try {
        $actualDigest=Get-Build12LockedHash -Stream $guard -ExpectedBytes $ExpectedBytes -TimeoutSeconds $remaining
        if ($actualDigest -cne $ExpectedSha256) { throw 'Final package byte hash mismatch.' }
        $actualBytes=$guard.Length
    } finally { $guard.Dispose() }
    [pscustomobject]@{Path=$target;RelativePath=($Staging.RelativePath+'/rclone-lite-plus.exe');Bytes=$actualBytes;Sha256=$actualDigest;TempRehashVerified=$true;FinalRehashVerified=$true;NoOverwrite=$true;NoDelete=$true}
}
function Copy-ReleaseExecutable {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [ValidateRange(10,90)][int]$TimeoutSeconds=90
    )
    # Pure exact path rejection before any source or destination metadata.
    $expected=[IO.Path]::Combine($WorkspaceRoot,'dist','rclone-lite-plus.exe')
    if ($Path -cne $expected -or [IO.Path]::GetFullPath($Path) -cne $Path) { throw 'Only the exact retained Plus dist executable is allowed.' }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $scope=Resolve-Pkg01ApprovedScope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $stagingPin=Get-Pkg02AcceptedStagingPin -Clock $clock -TimeoutSeconds $TimeoutSeconds
    # Scoped load avoids nested facade-loader variables at package import.
    # Only trusted definitions; never execute the actual Rclone executable.
    . (Join-Path $script:Pkg02RepositoryRoot 'scripts/env.ps1')
    . (Join-Path $script:Pkg02RepositoryRoot 'scripts/fetch.ps1')
    . (Join-Path $script:Pkg02RepositoryRoot 'scripts/prepare.ps1')
    . (Join-Path $script:Pkg02RepositoryRoot 'scripts/build.ps1')
    $checksum=Get-Pkg02AcceptedChecksumEvidence -Clock $clock -TimeoutSeconds $TimeoutSeconds
    Assert-Build12Com09
    $null=Assert-Build12Build08Evidence
    $receipt=Test-ExecutableExists -Path $Path -WorkspaceRoot $scope -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    if ($receipt.Status -cne 'PASS' -or $receipt.Profile -cne 'plus' -or $receipt.Bytes -ne $checksum.Plus.Bytes -or
        $receipt.Sha256 -cne $checksum.Plus.Sha256 -or $receipt.ArtifactId -cne $checksum.Plus.ArtifactId -or $receipt.RunId -cne $checksum.Plus.RunId) {
        throw 'Actual retained Plus artifact does not match accepted BUILD-12 checksum.'
    }
    Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $source=Open-Build12VerifiedArtifact -Receipt $receipt -WorkspaceRoot $scope -TimeoutSeconds 20
    try {
        foreach ($key in @('Profile','Artifact','FileName','Bytes','Sha256','RunId','TestedHead','DispatchHead','ArtifactId','ArtifactName','ArchiveBytes','ArchiveSha256','Tag','Commit')) {
            if ($source.Record.$key -cne $checksum.Plus[$key]) { throw 'Held native source receipt differs from accepted BUILD-12 Plus evidence.' }
        }
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        # Fresh stage created internally only after native locked source proof.
        $stage=New-PackageStagingDirectory -Version 'v1.76.1' -Profile plus -WorkspaceRoot $scope -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $null=Resolve-Pkg02FreshStage -Staging $stage -WorkspaceRoot $scope -Clock $clock -TimeoutSeconds $TimeoutSeconds
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $copy=Copy-Pkg02StreamToFreshStage -InputStream $source.Guard -Staging $stage -WorkspaceRoot $scope -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ExpectedBytes $source.Record.Bytes -ExpectedSha256 $source.Record.Sha256 -TimeoutSeconds $TimeoutSeconds
        if ((Get-Build12LockedHash -Stream $source.Guard -ExpectedBytes $source.Record.Bytes -TimeoutSeconds 20) -cne $source.Record.Sha256 -or
            $copy.Sha256 -cne $source.Record.Sha256 -or $copy.Bytes -ne $source.Record.Bytes) { throw 'Source or staged copy changed.' }
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        return [pscustomobject]@{Id='PKG-02';Status='PASS';Stage='complete';Profile='plus';Tag=$stage.Tag;Staging=$stage;StagingId=$stage.StagingId
            SourceArtifact=$source.Record.Artifact;SourceRunId=$source.Record.RunId;SourceArtifactId=$source.Record.ArtifactId;SourceSha256=$source.Record.Sha256;SourceBytes=$source.Record.Bytes
            SourceUnchanged=$true;DestinationPath=$copy.Path;RelativePath=$copy.RelativePath;Bytes=$copy.Bytes;Sha256=$copy.Sha256
            ChecksumReportGitBlob=$checksum.ReportGitBlob;ChecksumReportSha256=$checksum.ReportSha256;ChecksumManifestSha256=$checksum.ChecksumSha256;ChecksumFinalRunId=$checksum.FinalRunId
            StagingReportGitBlob=$stagingPin.ReportGitBlob;StagingReportSha256=$stagingPin.ReportSha256;StagingFinalRunId=$stagingPin.FinalRunId;StagingFinalArtifactId=$stagingPin.FinalArtifactId;StagingFinalArtifactDigest=$stagingPin.FinalArtifactDigest;StagingAcceptedMerge=$stagingPin.AcceptedMerge;TempRehashVerified=$copy.TempRehashVerified;FinalRehashVerified=$copy.FinalRehashVerified
            NoOverwrite=$true;NoDelete=$true;NoExecutableRun=$true;NoInstall=$true;NoPackagePublished=$true;NoSignatureClaim=$true}
    } finally { $source.Guard.Dispose() }
}
