#requires -Version 7.2
# BUILD-06 owns shared private Lite compiler machinery; BUILD-07 is a fixed
# Plus wrapper. No actual user machine/Drive/mount/release or installation.
$script:Build06RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Build06Identity {
    param([object]$ProfileName)
    if ($ProfileName -isnot [string]) { throw 'Lite profile must be exact core or plus.' }
    if ([string]::Equals($ProfileName,'core',[StringComparison]::Ordinal)) {
        return [pscustomobject]@{Id='BUILD-06';Issue=86;Token='086';Profile='core';Output='dist/rclone-lite-core.exe';Suffix='-lite-core';BackendCount=2;CommandCount=27}
    }
    if ([string]::Equals($ProfileName,'plus',[StringComparison]::Ordinal)) {
        return [pscustomobject]@{Id='BUILD-07';Issue=87;Token='087';Profile='plus';Output='dist/rclone-lite-plus.exe';Suffix='-lite-plus';BackendCount=4;CommandCount=29}
    }
    throw 'Lite profile must be exact core or plus.'
}
function Test-Build06ApprovedLab {
    param([object]$ProfileName)
    try {$identity=Get-Build06Identity -ProfileName $ProfileName} catch {return $false}
    return ($IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:GITHUB_EVENT_NAME -ceq 'workflow_dispatch' -and
        $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and $env:GITHUB_REF -ceq 'refs/heads/main' -and
        $env:GGDP_RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:GGDP_LITE_LAB_APPROVED -ceq 'true' -and
        [string]::Equals($env:GGDP_LITE_LAB_PROFILE,$identity.Profile,[StringComparison]::Ordinal) -and
        $env:GGDP_LITE_LAB_BRANCH -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and
        $env:GGDP_LITE_LAB_BRANCH -cmatch ('-'+$identity.Token+'(?:-|\z)') -and
        $env:GGDP_LITE_LAB_SHA -cmatch '\A[0-9a-f]{40}\z' -and [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq [Runtime.InteropServices.Architecture]::X64)
}
function Read-Build06PinnedText {
    param([ValidateSet('StockReport','CorePatch','RepeatabilityReport')][string]$Kind)
    $root=Resolve-Build01Root -Root $script:Build06RepoRoot
    if ($Kind -ceq 'StockReport') {
        $relative='reports/build/BUILD-05.json';$bytes=8929;$lf=185
        $blob='fa3a1e2052e30dda528aea53f901c6a042017f5e';$digest='f7542ed49af31920cb5c142652d203f82fe190e750a02f1d992294b572d444cd'
    } elseif ($Kind -ceq 'RepeatabilityReport') {
        $relative='reports/patch/PATCH-14.json';$bytes=19344;$lf=359
        $blob='edf9cd2c9499a86144de0352552cf2d81345f318';$digest='148c02e558afa022c97e55b0fa430f3ab269e092439f0109ce869db93fa849a0'
    } else {
        $relative='patches/v1.76.1-core.patch';$bytes=7066;$lf=168
        $blob='e593208599694f91fef07a6d3c7ab411a03b190c';$digest='97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa'
    }
    $path=Join-Path $root $relative
    if (!(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $root)) { throw 'Unsafe reviewed Lite prerequisite path.' }
    $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -notin @($bytes,($bytes+$lf))) { throw 'Reviewed prerequisite bytes unavailable.' }
    $file=[IO.File]::Open($path,'Open','Read','Read')
    try {
        if ($file.Length -ne $item.Length) { throw 'Reviewed prerequisite changed.' }
        $raw=[byte[]]::new([int]$file.Length);$position=0
        while ($position -lt $raw.Length) {
            $got=$file.Read($raw,$position,$raw.Length-$position)
            if ($got -le 0) { throw 'Reviewed prerequisite truncated.' };$position+=$got
        }
        if ($file.ReadByte() -ne -1) { throw 'Reviewed prerequisite grew.' }
        $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $bytes -Newlines $lf -ExpectedBlob $blob -ExpectedSHA256 $digest -Kind ('BUILD06-'+$Kind)
        return [pscustomobject]@{Text=[Text.UTF8Encoding]::new($false,$true).GetString($canonical);Bytes=$canonical.Length;SHA256=$digest;GitBlob=$blob;RelativePath=$relative}
    } finally {$file.Dispose()}
}
function Read-Build06PriorStock {
    param([object]$Lock)
    $file=Read-Build06PinnedText -Kind StockReport
    $report=ConvertFrom-Json -InputObject $file.Text -AsHashtable -Depth 30 -ErrorAction Stop
    $actual=$report.actualVerifiedMetadata
    $stock=$actual.StockBuild
    if ($report.id -cne 'BUILD-05' -or $report.issue -ne 85 -or $report.status -cne 'PASS' -or
        $report.tested_head -cne '591e9ce813e05ed80330687c553b60e7aa5a9c0d' -or $actual.Status -cne 'PASS' -or $actual.Stage -cne 'complete' -or
        $actual.RunId -cne '52778544880' -or $actual.Head -cne $report.tested_head -or !$actual.SelectedVerifiedExecutable -or !$actual.ParentPathRestored -or
        $stock.Id -cne 'BUILD-05' -or $stock.Status -cne 'PASS' -or $stock.Tag -cne $Lock.tag -or $stock.Commit -cne $Lock.commit -or
        $stock.SourceSha256 -cne $Lock.sha256 -or $stock.GoVersion -cne $Lock.toolchain.goVersion -or $stock.GoZipSha256 -cne $Lock.toolchain.sha256 -or
        $stock.VendorSha256 -cne 'ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e' -or
        !$stock.BuildExecuted -or $stock.BuildExitCode -ne 0 -or $stock.VersionExitCode -ne 0 -or $stock.Version -cne "rclone $($Lock.tag)" -or
        $stock.ArtifactSha256 -cne 'b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d' -or $stock.ArtifactBytes -ne 84347392 -or
        $stock.Format -cne 'PE32+' -or $stock.Machine -cne 'amd64' -or !$stock.ArtifactPathValidated -or !$stock.ArchivesUnchanged -or !$stock.NoPatch -or
        !$stock.ModuleDownloadDisabled -or !$stock.ArgVectorChecked -or !$stock.ArgVectorExecuted -or !$stock.ChildSettingsObserved) { throw 'Exact prior accepted stock build evidence mismatch.' }
    return [pscustomobject]@{ReportGitBlob=$file.GitBlob;ReportSHA256=$file.SHA256;TestedHead=$report.tested_head;ManualRunId=$actual.RunId;ArtifactBytes=$stock.ArtifactBytes;ArtifactSHA256=$stock.ArtifactSha256;BuildElapsedMilliseconds=$stock.BuildElapsedMilliseconds;ArgVector=$stock.ArgVector;ChildSettings=$stock.ChildSettings;GoExeSha256=$stock.GoExeSha256}
}
function Assert-Build06RepeatabilityReport {
    param([object]$Report,[object]$Lock,[object]$ReportFile,[object]$Artifact)
    # Exact historical source report and separately reviewed final acceptance
    # of #80. The pinned report records initial actual source evidence; the
    # final exact evidence-head run was independently verified before this
    # code was staged. No runtime GitHub lookup or fabricated report fields.
    if ($ReportFile.GitBlob -cne 'edf9cd2c9499a86144de0352552cf2d81345f318' -or $ReportFile.SHA256 -cne '148c02e558afa022c97e55b0fa430f3ab269e092439f0109ce869db93fa849a0' -or $ReportFile.Bytes -ne 19344 -or
        $Report.id -cne 'PATCH-14' -or $Report.issue -ne 80 -or $Report.status -cne 'PASS' -or
        $Report.tested_head -cne 'f244d1ffbd21fe05e9bf7d746e03b548e9c530d1' -or
        $Report.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52798942183' -or
        $Report.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52798942183/job/163431124100' -or
        $Report.artifact_id -ne 18262190537 -or $Report.artifact_digest -cne 'sha256:89d349ce81c266a8cc44a84b0deb26bb524abff8690bd2275dfc20ee4b3e68cb' -or
        $Report.artifact_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52798942183/artifacts/18262190537' -or
        $Report.tested_blob_shas['scripts/components/patch/PATCH-14.ps1'] -cne '86e357bd5b5b2eeaa49827725fba312613fae917' -or
        $Report.tested_blob_shas['tests/unit/PATCH-14.Tests.ps1'] -cne 'ae141636f8191e141e4fb6f0e3fe6e17524f1865' -or
        $Report.tested_blob_shas['.github/workflows/windows-unit.yml'] -cne '753e99d39b99f154206c89f47a5940a0de3b5c5a') { throw 'Exact historical PATCH-14 report provenance mismatch.' }
    $actual=$Report.actualVerifiedMetadata
    if ($actual.Id -cne 'PATCH-14' -or $actual.Status -cne 'PASS' -or $actual.Stage -cne 'complete' -or $actual.Profile -cne 'core' -or
        $actual.Version -cne $Lock.tag -or $actual.SourceCommit -cne $Lock.commit -or $actual.AuthenticatedDigest -cne $Lock.sha256 -or
        $actual.WorkspaceCount -ne 2 -or $actual.CompletedRuns -ne 2 -or $actual.Runs.Count -ne 2 -or
        $actual.AcceptedPatchSHA256 -cne $Artifact.SHA256 -or $actual.AcceptedPatchBytes -ne $Artifact.Bytes -or $actual.AcceptedArtifactBlob -cne $Artifact.GitBlob -or
        $actual.AcceptedReportBlob -cne '9b5db7bbe8aa960e5166951869112de860313339' -or
        $actual.AcceptedReportRun -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52795358942' -or
        $actual.AcceptedReportJob -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52795358942/job/163418942475' -or
        $actual.AcceptedReportFinalRun -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52796460100' -or
        $actual.AcceptedReportFinalJob -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52796460100/job/163422712685' -or
        $actual.ArtifactCheckoutMode -cne 'FullCRLFCheckoutCanonicalized' -or $actual.ArtifactCheckoutBytes -ne 7234 -or
        $actual.ArtifactCheckoutSHA256 -cne '82ca169183f46694642602a9900e5faba176e072e65354a722bfba3ca9e55ce2') { throw 'Actual complete PATCH-14 repeatability/accepted artifact identity mismatch.' }
    foreach ($fieldName in @('Repeatable','MatchesAcceptedArtifact','NoDuplicateImports','OriginalUnchanged','ProtectedCoreUnchanged','RerunNoMutation','NoApplyOfExportedPatch','NoBuild')) {
        if ($actual[$fieldName] -isnot [bool] -or !$actual[$fieldName]) { throw 'Actual repeatability proof flags incomplete.' }
    }
    foreach ($fieldName in @('FormatterRerun','RuntimeVerified')) {
        if ($actual[$fieldName] -isnot [bool] -or $actual[$fieldName]) { throw 'Actual repeatability proof scope mismatch.' }
    }
    $protectedPins=@(Get-Patch12ProtectedPins)
    if ($protectedPins.Count -ne 11) { throw 'Exact protected pin set missing.' }
    for ($i=0;$i -lt 2;$i++) {
        $run=$actual.Runs[$i]
        if ($run.WorkspaceIndex -ne ($i+1) -or $run.PatchSHA256 -cne $Artifact.SHA256 -or $run.PatchBytes -ne $Artifact.Bytes -or $run.PatchGitBlob -cne $Artifact.GitBlob -or
            $run.RemovedLines -ne 118 -or $run.AddedLines -ne 0 -or $run.OriginalContentHash -cne '4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f' -or
            $run.WorkContentHash -cne '8cdca827cffa9b78438722336418d3f7faf4b558ff0441218988cf350ef3a587' -or $run.OriginalMetadataHash -cnotmatch '\A[0-9a-f]{64}\z' -or
            $run.WorkMetadataHashBeforeRerun -cnotmatch '\A[0-9a-f]{64}\z' -or $run.WorkMetadataHashAfterRerun -cne $run.WorkMetadataHashBeforeRerun -or
            $run.ProtectedCount -ne 11 -or $run.ProtectedChecks.Count -ne 11 -or $run.RegistryChecks.Count -ne 2 -or
            $run.RerunStatus -cne 'BLOCKED' -or $run.RerunStage -cne 'structure' -or $run.RerunCommitAttempts -ne 0 -or $run.RerunPublishedCount -ne 0) {
            throw 'Independent actual repeatability run or rerun refusal mismatch.'
        }
        foreach ($fieldName in @('RerunNoMutation','DuplicateFree','SignedScopeRechecked','MatchesAcceptedArtifact')) {
            if ($run[$fieldName] -isnot [bool] -or !$run[$fieldName]) { throw 'Independent actual repeatability run flag missing.' }
        }
        foreach ($pin in $protectedPins) {
            $observed=@($run.ProtectedChecks | Where-Object { [string]::Equals($_.RelativePath,$pin.RelativePath,[StringComparison]::Ordinal) })
            if ($observed.Count -ne 1 -or $observed[0].OfficialGitBlobSHA1 -cne $pin.GitBlobSHA1 -or $observed[0].Unchanged -isnot [bool] -or
                !$observed[0].Unchanged -or $observed[0].OriginalSHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or $observed[0].OriginalSHA256 -cne $observed[0].WorkSHA256) { throw 'Independent protected proof mismatch.' }
        }
        $backend=@($run.RegistryChecks | Where-Object RelativePath -CEQ 'backend/all/all.go')
        $command=@($run.RegistryChecks | Where-Object RelativePath -CEQ 'cmd/all/all.go')
        if ($backend.Count -ne 1 -or $command.Count -ne 1 -or $backend[0].ImportCount -ne 2 -or $command[0].ImportCount -ne 28 -or
            $backend[0].WorkSHA256 -cne '598ceafe63ce2797260e1eed118f65c2dc5887e6619af366d4c06fe0650bf688' -or
            $command[0].WorkSHA256 -cne '67e780312220a838fe3d787823a4750ec7d9ed02be792415f6ad75d2b149a2a1' -or
            $backend[0].OriginalSHA256 -cne 'e059ee8a99fb77e9a7f8dfbe48a3baf8e2f183c7c81df53877179193a93dfd35' -or
            $command[0].OriginalSHA256 -cne '11e0282f2441fd9cde5dcc2944436a36ef23eee6ff1ea65deda4673f4652ebe5') {
            throw 'Independent exact registry proof mismatch.'
        }
        foreach ($registry in @($backend[0],$command[0])) {
            if ($registry.ExactReviewedLayout -isnot [bool] -or !$registry.ExactReviewedLayout -or $registry.DuplicateFree -isnot [bool] -or !$registry.DuplicateFree) { throw 'Exact duplicate-free registry proof missing.' }
        }
    }
    return [pscustomobject]@{ReportGitBlob=$ReportFile.GitBlob;ReportSHA256=$ReportFile.SHA256;ReportBytes=$ReportFile.Bytes;TestedHead=$Report.tested_head;RunUrl=$Report.run_url;JobUrl=$Report.job_url;ReportArtifactId=$Report.artifact_id;ReportArtifactDigest=$Report.artifact_digest;ArtifactRelativePath=$Artifact.RelativePath;ArtifactSHA256=$Artifact.SHA256;ArtifactBytes=$Artifact.Bytes;ArtifactGitBlob=$Artifact.GitBlob;HistoricalProfile='core';WorkspaceCount=2;CompletedRuns=2;Repeatable=$true;NoDuplicateImports=$true;RerunNoMutation=$true;PriorPatchReportBlob=$actual.AcceptedReportBlob;PriorPatchFinalRun=$actual.AcceptedReportFinalRun;WorkContentHash=$actual.Runs[0].WorkContentHash;AcceptedMerge='65edb621e0f84280b58ad772eaabbc3c024cd154';FinalEvidenceHead='4a93997c8c5da23ca89c13cd43ed9952dfffdb69';FinalRunUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52800189834';FinalJobUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52800189834/job/163435399352';FinalArtifactId=18261853005;FinalArtifactDigest='sha256:a3ed34aa12b0b251881742200fd4b7be3ed2cbd8b00509bb811acb61e8e9f6e5';FinalArtifactBytes=34645;FinalJobExitCode=0;FinalStableProofVerified=$true;FinalGateSource='Reviewed exact final job and artifact metadata, source report bytes unchanged'}
}
function Read-Build06RepeatabilityGate {
    param([object]$Lock)
    $reportFile=Read-Build06PinnedText -Kind RepeatabilityReport
    $report=ConvertFrom-Json -InputObject $reportFile.Text -AsHashtable -Depth 40 -ErrorAction Stop
    $artifact=Read-Build06PinnedText -Kind CorePatch
    Assert-Build06RepeatabilityReport -Report $report -Lock $Lock -ReportFile $reportFile -Artifact $artifact
}
function Get-Build06ReviewedManifest {
    param([object]$Identity)
    $root=Resolve-Build01Root -Root $script:Build06RepoRoot
    $path=Join-Path $root "config/modules-$($Identity.Profile).json"
    if (!(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $root)) { throw 'Unsafe Lite manifest path.' }
    $manifest=Read-ModuleManifest -Path $path
    if (![string]::Equals($manifest.profile,$Identity.Profile,[StringComparison]::Ordinal) -or $manifest.backends.Count -ne $Identity.BackendCount -or $manifest.commands.Count -ne $Identity.CommandCount) { throw 'Lite profile manifest identity/count mismatch.' }
    $expectedBackends=if ($Identity.Profile -ceq 'core') {@('drive','local')} else {@('crypt','drive','local','union')}
    if (($manifest.backends -join '|') -cne ($expectedBackends -join '|')) { throw 'Lite backend roster mismatch.' }
    return [pscustomobject]@{Manifest=$manifest;SHA256=(Get-Build05FileHash -Path $path)}
}
function Assert-Build06Profile {
    param([object]$Identity,[Alias('Profile')][object]$buildProfile,[object]$Manifest,[string[]]$Vector,[string]$WorkspaceRoot,[object]$Stock)
    if (![string]::Equals($buildProfile.Profile,$Identity.Profile,[StringComparison]::Ordinal) -or $buildProfile.Tag -cne 'v1.76.1' -or $buildProfile.Target -cne 'windows/amd64' -or
        $buildProfile.Output -cne $Identity.Output -or $buildProfile.VersionSuffix -cne $Identity.Suffix -or $buildProfile.BuildExecuted -or $buildProfile.RuntimeVerified -or
        ![string]::Equals($Manifest.Manifest.profile,$Identity.Profile,[StringComparison]::Ordinal) -or $Manifest.SHA256 -cne $buildProfile.ModuleManifestSha256) { throw 'Wrong Lite normalized profile or reviewed manifest.' }
    [string[]]$expected=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags',('-s -X github.com/rclone/rclone/fs.Version='+$buildProfile.Tag+$Identity.Suffix),'-o',[IO.Path]::GetFullPath((Join-Path $WorkspaceRoot $Identity.Output)),'.')
    if ($Vector.Count -ne $expected.Count -or $Stock.ArgVector.Count -ne $expected.Count) { throw 'Lite typed argument shape mismatch.' }
    for ($i=0;$i -lt $expected.Count;$i++) {
        if (![string]::Equals($Vector[$i],$expected[$i],[StringComparison]::Ordinal) -or ($i -notin @(7,9) -and ![string]::Equals($Vector[$i],$Stock.ArgVector[$i],[StringComparison]::Ordinal))) { throw 'Lite build flag differs from exact stock/profile vector.' }
    }
}
function Get-Build06ProtectedChecks {
    param([string]$Original,[string]$Work)
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $checks=[Collections.Generic.List[object]]::new()
    foreach ($pin in @(Get-Patch12ProtectedPins)) {
        $a=Get-Patch12ProtectedFileHash -Root $Original -RelativePath $pin.RelativePath -Timer $timer -TimeoutSeconds 120
        $b=Get-Patch12ProtectedFileHash -Root $Work -RelativePath $pin.RelativePath -Timer $timer -TimeoutSeconds 120
        if ($a.GitBlobSHA1 -cne $pin.GitBlobSHA1 -or $b.GitBlobSHA1 -cne $pin.GitBlobSHA1 -or $a.SHA256 -cne $b.SHA256 -or $a.Bytes -ne $b.Bytes) { throw 'Protected Lite source unexpectedly changed.' }
        $checks.Add([pscustomobject]@{RelativePath=$pin.RelativePath;OfficialGitBlobSHA1=$pin.GitBlobSHA1;OriginalSHA256=$a.SHA256;WorkSHA256=$b.SHA256;Bytes=$a.Bytes;Unchanged=$true})
    }
    if ($checks.Count -ne 11) { throw 'Complete protected Lite source checks required.' }
    return ,($checks.ToArray())
}
function Invoke-Build06Lite {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$ProfileName,[Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][string]$GoArchivePath,[Parameter(Mandatory)][string]$GoRoot,[Parameter(Mandatory)][object]$VerifiedExtraction)
    $identity=Get-Build06Identity -ProfileName $ProfileName
    $r=[ordered]@{Id=$identity.Id;Profile=$identity.Profile;Status='BLOCKED';Stage='approval';Reason=$null;Tag=$null;Commit=$null;Target='windows/amd64'
        SourceSha256=$null;VendorSha256=$null;SourceSigner=$null;VendorSigner=$null;GoVersion=$null;GoExeSha256=$null;GoZipSha256=$null;GoModSha256=$null
        PriorStock=$null;PriorRepeatability=$null;SelectedBackends=@();SelectedCommands=@();RegistryChecks=@();ProtectedCount=0;ProtectedChecks=@();ProfileSourceScopeVerified=$false;OriginalUnchanged=$false;PatchProof=$null
        VendorExtraction=$null;RequiredModules=$null;VendorModules=$null;VendorPackages=$null
        BuildAttempted=$false;BuildExecuted=$false;ArgVectorChecked=$false;ArgVectorExecuted=$false;ArgVector=$null;ChildSettingsObserved=$false;ChildSettings=$null
        BuildExitCode=$null;VersionExitCode=$null;Version=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null;Format=$null;Machine=$null;SizeDeltaVsStockBytes=$null
        SourceTreeBefore=$null;SourceTreeAfter=$null;OriginalBefore=$null;OriginalAfter=$null;ArchivesUnchanged=$false;StdoutBytes=$null;StderrBytes=$null;BuildElapsedMilliseconds=$null;LogPath=$null
        NoUserConfig=$true;ModuleDownloadDisabled=$true;PrivateRegistryPatchOnly=$true;RuntimeVerified=$false}
    if (!(Test-Build06ApprovedLab -ProfileName $ProfileName)) { $r.Reason='Exact approved hosted manual Lite profile workflow required; no build.';return [pscustomobject]$r }
    $tools=$null;$ordinaryGuard=$null;$vendorGuard=$null
    try {
        $r.Stage='isolation'
        $workspace=$null;$isolation=$null
        if (!(Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$workspace) -Status ([ref]$isolation)) -or
            $workspace -cne $WorkspaceRoot -or $isolation -cne 'Isolated' -or [IO.Path]::GetDirectoryName($workspace) -cne $LabRoot) { throw 'Exact isolated Lite workspace required.' }
        $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
        if ([IO.Path]::GetDirectoryName($LabRoot) -cne $runnerTemp -or [IO.Path]::GetFileName($LabRoot) -cnotmatch '\Aggdp-lite-[0-9a-f]{32}\z') { throw 'Exact disposable Lite lab required.' }
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $workspace
        $r.Tag=$lock.tag;$r.Commit=$lock.commit;$r.GoZipSha256=$lock.toolchain.sha256
        $r.PriorStock=Read-Build06PriorStock -Lock $lock
        $r.PriorRepeatability=Read-Build06RepeatabilityGate -Lock $lock
        $comPath=Join-Path (Resolve-Build01Root -Root $script:Build06RepoRoot) 'reports/com/COM-11.json'
        if (!(Test-PathWithinWorkspace -Path $comPath -WorkspaceRoot $script:Build06RepoRoot)) { throw 'Unsafe COM-11 evidence.' }
        $com=Read-Build01ExactJson -Path $comPath -MaxBytes 1MB
        if ($com.id -cne 'COM-11' -or $com.issue -ne 41 -or $com.status -cne 'PASS' -or !(Get-Command Invoke-CheckedCommand -CommandType Function -ErrorAction SilentlyContinue)) { throw 'COM-11 prerequisite missing.' }
        $r.Stage='profile-preflight'
        $buildProfile=Read-BuildProfile -Path (Join-Path $workspace 'config/build.json') -WorkspaceRoot $workspace
        $manifestEvidence=Get-Build06ReviewedManifest -Identity $identity
        $manifest=$manifestEvidence.Manifest
        $vector=New-BuildFlags -Profile $buildProfile -WorkspaceRoot $workspace
        Assert-Build06Profile -Identity $identity -Profile $buildProfile -Manifest $manifestEvidence -Vector $vector -WorkspaceRoot $workspace -Stock $r.PriorStock
        $r.SelectedBackends=[string[]]@($manifest.backends);$r.SelectedCommands=[string[]]@($manifest.commands)
        $outPath=$vector[9]
        $original=Join-Path $workspace "upstream/$($lock.tag)"
        if ($VerifiedExtraction.Id -cne 'SRC-08' -or $VerifiedExtraction.Status -cne 'PASS' -or $VerifiedExtraction.Stage -cne 'complete' -or $null -ne $VerifiedExtraction.Reason -or
            $null -ne $VerifiedExtraction.Diagnostic -or $VerifiedExtraction.Version -cne $lock.tag -or $VerifiedExtraction.Archive -cne $lock.sourceArchive -or
            $VerifiedExtraction.AuthenticatedDigest -cne $lock.sha256 -or $VerifiedExtraction.Destination -cne $original -or $VerifiedExtraction.Files -ne 2850 -or $VerifiedExtraction.Directories -ne 562 -or $VerifiedExtraction.Bytes -ne 41878722) { throw 'Actual signed original extraction required.' }
        $r.Stage='toolchain'
        $tools=Get-Patch09VerifiedToolchain -LabRoot $LabRoot -GoArchivePath $GoArchivePath -GoRoot $GoRoot -TimeoutSeconds 8
        if ($tools.Version -cne $lock.toolchain.goVersion -or $tools.Platform -cne 'windows/amd64' -or $tools.ArchiveSHA256 -cne $lock.toolchain.sha256 -or $tools.GoMember.SHA256 -cne $r.PriorStock.GoExeSha256) { throw 'Exact portable Go does not match stock baseline.' }
        $r.GoVersion=$tools.Version;$r.GoExeSha256=$tools.GoMember.SHA256
        $private=New-Build05PrivateEnvironment -WorkspaceRoot $workspace -GoExe $tools.GoExe

        $r.Stage='signed-inputs'
        $sourcePath=Join-Path $workspace "upstream/downloads/$($lock.sourceArchive)"
        $vendorAsset="rclone-$($lock.tag)-vendor.tar.gz";$vendorPath=Join-Path $workspace "upstream/downloads/$vendorAsset"
        if ($Source -cne $sourcePath -or !(Test-PathWithinWorkspace -Path $Source -WorkspaceRoot $workspace) -or !(Test-PathWithinWorkspace -Path $vendorPath -WorkspaceRoot $workspace) -or !(Test-PathWithinWorkspace -Path $original -WorkspaceRoot $workspace)) { throw 'Exact signed archive path required.' }
        $ordinary=Get-Src07CheckedArchive -Path $Source;$vendor=Get-Src07CheckedArchive -Path $vendorPath
        if ($ordinary.Length -ne $lock.sourceArchiveBytes -or $vendor.Length -ne 17562899) { throw 'Lite archive byte count mismatch.' }
        $ordinaryGuard=[IO.File]::Open($ordinary.Path,'Open','Read','Read');$vendorGuard=[IO.File]::Open($vendor.Path,'Open','Read','Read')
        $vendorReport=Read-Build04Report -Relative 'reports/build/BUILD-03.json'
        $priorVendor=$vendorReport.actualVerifiedMetadata
        if ($vendorReport.id -cne 'BUILD-03' -or $vendorReport.status -cne 'PASS' -or $priorVendor.status -cne 'PASS' -or $priorVendor.stage -cne 'complete' -or
            $priorVendor.sourceDigest -cne $lock.sha256 -or $priorVendor.vendorSigner -cne $lock.primaryFingerprint -or !$priorVendor.metadataConsistent -or $priorVendor.vendorDigest -cne 'ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e') { throw 'Exact accepted vendor proof unavailable.' }
        $ordinaryProof=Verify-SourceArchive -Path $ordinary.Path -Hash $lock.sha256 -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $ordinaryProof -Tag $lock.tag -Asset $lock.sourceArchive -Digest $lock.sha256 -Primary $lock.primaryFingerprint -Bytes $ordinaryGuard.Length
        if ($ordinaryProof.SignerFingerprint -cne $lock.signerFingerprint -or $ordinaryProof.SignatureHashAlgorithm -cne $lock.signatureHashAlgorithm) { throw 'Lite source signature differs from lock.' }
        $vendorProof=Verify-SourceArchive -Path $vendor.Path -Hash $priorVendor.vendorDigest -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $vendorProof -Tag $lock.tag -Asset $vendorAsset -Digest $priorVendor.vendorDigest -Primary $priorVendor.vendorSigner -Bytes $vendorGuard.Length
        $r.SourceSha256=$ordinaryProof.ExpectedHash;$r.SourceSigner=$ordinaryProof.PrimaryFingerprint;$r.VendorSha256=$vendorProof.ExpectedHash;$r.VendorSigner=$vendorProof.PrimaryFingerprint
        $r.OriginalBefore=Get-Build05TreeDigest -Root $original

        $r.Stage='exact-private-patch'
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName $identity.Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 100
        if ($copied.Status -cne 'PASS' -or $copied.Profile -cne $identity.Profile -or $copied.AuthenticatedDigest -cne $lock.sha256) { throw 'Fresh signed Lite source copy failed.' }
        $work=$copied.Destination
        if ($work -cne (Join-Path $workspace "work/$($identity.Profile)/$($lock.tag)")) { throw 'Lite work path not exact.' }
        $paths=@((Join-Path $work 'backend/all/all.go'),(Join-Path $work 'cmd/all/all.go'))
        $backend=Generate-BackendImportBlock -Manifest $manifest;$command=Generate-CommandImportBlock -Manifest $manifest
        $patch=Replace-RegistryImportBlock -Path $paths -Block @($backend,$command) -Manifest $manifest -WorkspaceRoot $workspace -VerifiedCopy $copied -VerifiedExtraction $VerifiedExtraction -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90 -ParserTimeoutSeconds 30 -TotalTimeoutSeconds 180
        if ($patch.Status -cne 'PASS' -or $patch.Profile -cne $identity.Profile -or !$patch.OriginalUnchanged -or !$patch.OnlyImportBlocksChanged -or $patch.PartialOrUnknown) { throw 'Fresh exact private Lite registry patch failed.' }
        $formatted=Format-GoSource -Path $paths -Manifest $manifest -PatchEvidence $patch -VerifiedCopy $copied -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -GoArchivePath $GoArchivePath -GoRoot $GoRoot -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90 -TotalTimeoutSeconds 270
        if ($formatted.Status -cne 'PASS' -or $formatted.Profile -cne $identity.Profile -or $formatted.FormattedCount -ne 2 -or !$formatted.OriginalUnchanged -or !$formatted.ScopeUnchanged -or !$formatted.NoRegistryWrite) { throw 'Fresh verified formatter proof failed.' }
        $diff=Get-SourceDiff -Original $original -Modified $work -Manifest $manifest -WorkspaceRoot $workspace -VerifiedCopy $copied -PatchEvidence $patch -FormatEvidence $formatted -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 120 -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90
        if ($diff.Status -cne 'PASS' -or $diff.Profile -cne $identity.Profile -or $diff.FormatEvidenceMode -cne 'DirectSuccessfulReceipt' -or !$diff.SourceScopeRechecked) { throw 'Fresh exact Lite diff failed.' }
        $allowed=Test-AllowedChangedPaths -Diff $diff -Manifest $manifest
        if ($allowed.Status -cne 'PASS' -or !$allowed.Valid -or $allowed.ChangedCount -ne 2 -or $allowed.AddedLines -ne 0) { throw 'Lite change scope includes unreviewed content.' }
        if ($identity.Profile -ceq 'core') {
            $artifact=Read-Build06PinnedText -Kind CorePatch
            if ($diff.DiffSha256 -cne $artifact.SHA256 -or ![string]::Equals($diff.UnifiedDiff,$artifact.Text,[StringComparison]::Ordinal) -or $allowed.DiffSha256 -cne $r.PriorRepeatability.ArtifactSHA256) { throw 'Fresh Core patch differs from accepted tracked repeatable artifact.' }
            $core=Test-CoreSourceUnchanged -WorkspaceRoot $workspace -Manifest $manifest -VerifiedCopy $copied -Diff $diff -AllowedEvidence $allowed -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 120 -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90
            if ($core.Status -cne 'PASS' -or !$core.Valid -or !$core.CoreSourceUnchanged -or !$core.OriginalUnchanged -or $core.ProtectedCount -ne 11 -or
                $core.DiffSha256 -cne $artifact.SHA256 -or $core.WorkContentHash -cne $r.PriorRepeatability.WorkContentHash) { throw 'Fresh Core protected scope failed.' }
            $r.ProtectedChecks=$core.ProtectedChecks;$r.ProtectedCount=$core.ProtectedCount
            $mode='FreshCorePATCH12'
        } else {
            # Actual Plus independent whole-tree signed scope and all the same
            # protected representative files, not a reused Core-only report.
            $scope=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName plus -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $copied -IncludeRelativeChanges -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 100
            Assert-Patch12Scope -Scope $scope -Copy $copied -Allowed $allowed
            $r.ProtectedChecks=Get-Build06ProtectedChecks -Original $original -Work $work
            $r.ProtectedCount=$r.ProtectedChecks.Count
            $mode='FreshPlusIndependentSignedScope'
        }
        $registry=[Collections.Generic.List[object]]::new()
        foreach ($fmt in $formatted.Files) {
            $prior=@($allowed.Files | Where-Object RelativePath -CEQ $fmt.RelativePath)
            if ($prior.Count -ne 1 -or $prior[0].AfterSHA256 -cne $fmt.OutputSHA256 -or !$fmt.ByteIdentical -or !$fmt.AstUnchanged) { throw 'Actual Lite registry proof mismatch.' }
            $selectedCount=if ($fmt.RelativePath -ceq 'backend/all/all.go') {$manifest.backends.Count} elseif ($fmt.RelativePath -ceq 'cmd/all/all.go') {$manifest.commands.Count} else {throw 'Unexpected registry proof.'}
            $registry.Add([pscustomobject]@{RelativePath=$fmt.RelativePath;BeforeSHA256=$prior[0].BeforeSHA256;AfterSHA256=$fmt.OutputSHA256;ImportCount=$fmt.ImportCount;SelectedCount=$selectedCount;ByteIdentical=$fmt.ByteIdentical;AstUnchanged=$fmt.AstUnchanged})
        }
        if ($registry.Count -ne 2 -or $r.ProtectedCount -ne 11) { throw 'Incomplete Lite registry/protected proofs.' }
        $r.RegistryChecks=$registry.ToArray();$r.ProfileSourceScopeVerified=$true
        $r.PatchProof=[ordered]@{Mode=$mode;ManifestSHA256=$manifestEvidence.SHA256;DiffSHA256=$allowed.DiffSha256;ChangedPaths=$allowed.ChangedPaths;WorkContentHash=$allowed.WorkContentHash;WorkMetadataHash=$allowed.WorkMetadataHash;OriginalUnchanged=$true;OnlyRegistryChanges=$true;FreshFormatterCount=$formatted.FormattedCount}

        $r.Stage='signed-vendor'
        $vendorRoot=Join-Path $work 'vendor'
        if (!(Test-PathWithinWorkspace -Path $work -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $vendorRoot)) { throw 'Unsafe Lite work or vendor overlay refused.' }
        [void][IO.Directory]::CreateDirectory($vendorRoot)
        $extracted=Invoke-Build05Extractor -GoExe $tools.GoExe -Archive $vendor.Path -Destination $vendorRoot -Prefix 'vendor' -Private $private
        if ($extracted.Prefix -cne 'vendor' -or $extracted.Files -ne $priorVendor.vendorFiles -or $extracted.Directories -ne $priorVendor.vendorDirectories -or $extracted.Bytes -ne $priorVendor.vendorBytes) { throw 'Actual signed Lite vendor count mismatch.' }
        $r.VendorExtraction=[ordered]@{Files=$extracted.Files;Directories=$extracted.Directories;Bytes=$extracted.Bytes}
        $r.GoModSha256=Get-Build05FileHash -Path (Join-Path $work 'go.mod')
        if ($r.GoModSha256 -cne $priorVendor.authenticatedGoModDigest) { throw 'Lite go.mod differs from signed source.' }
        $catalog=Test-Build03VendorConsistency -Source $work -WorkspaceRoot $workspace -TimeoutSeconds 90
        if (!$catalog.MetadataConsistent -or $catalog.GoVersion -cne $lock.toolchain.requiredGoVersion -or $catalog.RequiredModules -ne $priorVendor.requiredModules -or
            $catalog.VendorModules -ne $priorVendor.vendorModules -or $catalog.VendorPackages -ne $priorVendor.vendorPackages) { throw 'Fresh Lite vendor consistency mismatch.' }
        $r.RequiredModules=$catalog.RequiredModules;$r.VendorModules=$catalog.VendorModules;$r.VendorPackages=$catalog.VendorPackages
        $r.SourceTreeBefore=Get-Build05TreeDigest -Root $work

        $r.Stage='compile'
        $probe=Test-PinnedToolchain -RequiredVersion $lock.toolchain.requiredGoVersion -PinnedVersion $lock.toolchain.goVersion -TimeoutSeconds 8
        if ($probe.Status -cne 'PASS' -or $probe.Executable -cne $tools.GoExe -or $probe.ActualVersion -cne $tools.Version -or
            $probe.Platform -cne 'windows/amd64' -or $probe.ProbeToolchain -cne 'local' -or (Get-Build05FileHash -Path $tools.GoExe) -cne $tools.GoMember.SHA256) { throw 'Exact selected Go changed before Lite compile.' }
        $again=New-BuildFlags -Profile $buildProfile -WorkspaceRoot $workspace
        Assert-Build06Profile -Identity $identity -Profile $buildProfile -Manifest $manifestEvidence -Vector $again -WorkspaceRoot $workspace -Stock $r.PriorStock
        if ((ConvertTo-Json -InputObject $again -Compress) -cne (ConvertTo-Json -InputObject $vector -Compress)) { throw 'Exact Lite argument vector changed.' }
        $receiptVector=[string[]]$again.Clone();$receiptVector[9]=$identity.Output
        $r.ArgVector=$receiptVector;$r.ArgVectorChecked=$true;$r.BuildAttempted=$true
        $build=Invoke-Build05BoundedChild -Exe $tools.GoExe -Arguments $vector -WorkingDirectory $work -Settings $private.Settings -TimeoutSeconds 1200 -MaxOutputBytes 1048576
        $r.BuildExecuted=$true;$r.ArgVectorExecuted=$true;$r.ChildSettingsObserved=$true;$r.ChildSettings=$build.ObservedEnvironment
        $r.BuildExitCode=$build.ExitCode;$r.StdoutBytes=$build.StdOutBytes;$r.StderrBytes=$build.StdErrBytes;$r.BuildElapsedMilliseconds=$build.ElapsedMilliseconds
        foreach ($keyName in @('GOOS','GOARCH','CGO_ENABLED','GOTOOLCHAIN','GOPROXY','GOSUMDB','GOVCS')) {
            if ($r.ChildSettings[$keyName] -cne $r.PriorStock.ChildSettings[$keyName]) { throw 'Actual Lite child architecture/offline settings differ from stock.' }
        }
        $logParent=Join-Path $workspace 'reports/build'
        if (!(Test-PathWithinWorkspace -Path $logParent -WorkspaceRoot $workspace)) { throw 'Unsafe Lite log parent.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($logParent))
        $logPath=Join-Path $logParent "$($identity.Id).native.json"
        if (!(Test-PathWithinWorkspace -Path $logPath -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $logPath)) { throw 'Fresh Lite native log required.' }
        $safeOut=$build.StdOut.Replace($LabRoot,'<LAB>',[StringComparison]::OrdinalIgnoreCase).Replace($script:Build06RepoRoot,'<REPO>',[StringComparison]::OrdinalIgnoreCase)
        $safeErr=$build.StdErr.Replace($LabRoot,'<LAB>',[StringComparison]::OrdinalIgnoreCase).Replace($script:Build06RepoRoot,'<REPO>',[StringComparison]::OrdinalIgnoreCase)
        Write-JsonFile -Path $logPath -Data ([ordered]@{ExitCode=$build.ExitCode;StdOut=$safeOut;StdErr=$safeErr;ElapsedMilliseconds=$build.ElapsedMilliseconds})
        $r.LogPath=$logPath
        if ($build.ExitCode -ne 0) { throw 'Lite compiler failed.' }
        $r.Stage='verify-executable'
        if (!(Test-PathWithinWorkspace -Path $outPath -WorkspaceRoot $workspace)) { throw 'Unsafe Lite output.' }
        $pe=Get-Build05PeIdentity -Path $outPath
        $r.ArtifactSha256=$pe.Sha256;$r.ArtifactBytes=$pe.Bytes;$r.Format=$pe.Format;$r.Machine=$pe.Machine;$r.SizeDeltaVsStockBytes=$r.PriorStock.ArtifactBytes-$pe.Bytes
        $configProbe=Join-Path $private.Home 'lite-version.conf'
        $versionResult=Invoke-Build05BoundedChild -Exe $outPath -Arguments @('--config',$configProbe,'version') -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 30 -MaxOutputBytes 16384
        $r.VersionExitCode=$versionResult.ExitCode
        $firstLine=($versionResult.StdOut -split '\r?\n')[0]
        if ($versionResult.ExitCode -ne 0 -or $firstLine -cne ("rclone "+$lock.tag+$identity.Suffix) -or (Get-Build05FileHash -Path $outPath) -cne $pe.Sha256) { throw 'Actual Lite version or binary integrity mismatch.' }
        $r.Version=$firstLine;$r.Artifact=$outPath
        $r.Stage='source-unchanged'
        $r.SourceTreeAfter=Get-Build05TreeDigest -Root $work
        $r.OriginalAfter=Get-Build05TreeDigest -Root $original
        foreach ($pair in @(@{Before=$r.SourceTreeBefore;After=$r.SourceTreeAfter},@{Before=$r.OriginalBefore;After=$r.OriginalAfter})) {
            if ($pair.Before.Sha256 -cne $pair.After.Sha256 -or $pair.Before.Files -ne $pair.After.Files -or $pair.Before.Directories -ne $pair.After.Directories -or $pair.Before.Bytes -ne $pair.After.Bytes) { throw 'Lite source tree content changed during compile.' }
        }
        if ((Get-Build05FileHash -Path $ordinary.Path) -cne $lock.sha256 -or (Get-Build05FileHash -Path $vendor.Path) -cne $priorVendor.vendorDigest) { throw 'Lite signed archives changed.' }
        $r.ArchivesUnchanged=$true;$r.OriginalUnchanged=$true;$r.Stage='complete';$r.Status='PASS'
    } catch { $r.Reason='Lite build blocked at '+$r.Stage+' ('+$_.Exception.GetType().Name+').' }
    finally {
        if ($null -ne $ordinaryGuard) {$ordinaryGuard.Dispose()};if ($null -ne $vendorGuard) {$vendorGuard.Dispose()}
        Close-Patch09Toolchain -Tools $tools
    }
    return [pscustomobject]$r
}
function Build-LiteCore {
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][string]$Source,[Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,[Parameter(Mandatory)][string]$GoArchivePath,[Parameter(Mandatory)][string]$GoRoot,[Parameter(Mandatory)][object]$VerifiedExtraction)
    Invoke-Build06Lite -ProfileName core -Source $Source -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -GoArchivePath $GoArchivePath -GoRoot $GoRoot -VerifiedExtraction $VerifiedExtraction
}
