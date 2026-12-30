#requires -Version 7.2
# BUILD-17 independent fresh same-source rebuild on explicit hosted -098 only.
# No binary upload/release, no user config/mount/Drive, no module download.
$script:Build17RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Build17ApprovedLab {
    param([object]$ProfileName)
    if ($ProfileName -isnot [string] -or $ProfileName -cnotin @('stock','core','plus') -or
        !$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
        $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GITHUB_WORKFLOW_REF -cne 'hvduong2k5/GGDrivePartition/.github/workflows/build17-rebuild-lab.yml@refs/heads/main' -or
        $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_BUILD17_APPROVED -cne 'true' -or
        $env:GGDP_BUILD17_PROFILE -cne $ProfileName -or $env:GGDP_BUILD17_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
        $env:GGDP_BUILD17_BRANCH -cnotmatch '-098(?:-|\z)' -or $env:GGDP_BUILD17_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]{0,19}\z' -or
        [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne [Runtime.InteropServices.Architecture]::X64) {return $false}
    try {
        $root=Resolve-Build01Root -Root $script:Build17RepoRoot
        $git=Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1
        $actualHead=& $git.Source -C $root rev-parse HEAD
        if ($LASTEXITCODE -ne 0 -or @($actualHead).Count -ne 1 -or ([string]$actualHead).Trim() -cne $env:GGDP_BUILD17_SHA) {return $false}
        $actualBranch=& $git.Source -C $root symbolic-ref --short HEAD
        if ($LASTEXITCODE -ne 0 -or @($actualBranch).Count -ne 1 -or ([string]$actualBranch).Trim() -cne $env:GGDP_BUILD17_BRANCH) {return $false}
        return $true
    } catch {return $false}
}
function Get-Build17ReviewedBaselinePins {
    # Actual #93 closed completed; exact immutable generated manifest/report
    # source-run files at accepted merge independently inspected. Separate
    # final manual replay log verified exact source result except tracked
    # manifest now true, and final ordinary job success.
    return [pscustomobject]@{
        ManifestBytes=9468;ManifestLF=256;ManifestGitBlob='f882e121b24aac55d383a33e5586a6ad63389316';ManifestSha256='327b40c7587b5171aad8994b7c8014f5533f6eda4f82ac78607ad0173781d123'
        ReportBytes=16146;ReportLF=337;ReportGitBlob='b10743282e4ed33e6872f1fcb3ffc213efd7556e';ReportSha256='57b26df50779298f0a3a088c28b9d25d7de07c9ca63e7d2ffa3ad3c695bab911'
        SourceBlob='7291cd733f6f85df0a0e26e96888f7fa82b6f5db';TestBlob='1a2b58f91d470e6469492ab17671458097a8d1ba'
        TestedHead='66748faf8423729339d546980d3e4687703f84fe';RunId='52813634703';ManualRunId='52813816191';ManualJob='163482049159';ManualArtifact='18265878501';ManualArtifactSHA256='e1bbcf61bc5f8c2b8a50f1bdb7ed75f07d2932b51947bffb4d52c3ce6f83182a'
        FinalHead='35d5e4e176378a614cf38c45e4a36680af91c8a3';FinalRunId='52814676939';FinalJob='163484974259';FinalArtifact='18267119510';FinalArtifactSHA256='e63079e77a41ac27a6326cf0299e9cd66e02fa2280abe4324eac013db1573806';FinalTrackedReplayVerified=$true
        FinalOrdinaryRunId='52814505719';FinalOrdinaryJob='163484361764';FinalOrdinaryArtifact='18266979777';FinalOrdinaryArtifactSHA256='7dae60b3e2105646fdc32b9a56b3b3e37a6806bdb0eacd98c445e6ed1898d7d0'
        MergeHead='654406ea366adfa10f476ac2c696839e3770f5bc';RawClosedCompleted=$true
    }
}
function Read-Build17Baseline {
    $p=Get-Build17ReviewedBaselinePins
    if ($p.RawClosedCompleted -isnot [bool] -or !$p.RawClosedCompleted -or $p.FinalTrackedReplayVerified -isnot [bool] -or !$p.FinalTrackedReplayVerified -or $p.FinalHead -ceq $p.TestedHead -or $p.FinalRunId -ceq $p.ManualRunId) {throw 'BUILD-17 exact separate final baseline replay required.'}
    $manifest=Read-Build13PinnedRepositoryBytes -Segments @('dist','BUILD-MANIFEST.json') -CanonicalBytes $p.ManifestBytes -Newlines $p.ManifestLF -GitBlob $p.ManifestGitBlob -SHA256 $p.ManifestSha256
    $reportBytes=Read-Build13PinnedRepositoryBytes -Segments @('reports','build','BUILD-13.json') -CanonicalBytes $p.ReportBytes -Newlines $p.ReportLF -GitBlob $p.ReportGitBlob -SHA256 $p.ReportSha256
    $report=[Text.UTF8Encoding]::new($false,$true).GetString($reportBytes) | ConvertFrom-Json -AsHashtable -Depth 48
    $doc=[Text.UTF8Encoding]::new($false,$true).GetString($manifest) | ConvertFrom-Json -AsHashtable -Depth 24
    if ($report.id -cne 'BUILD-13' -or $report.issue -ne 93 -or $report.status -cne 'PASS' -or $report.tested_head -cne $p.TestedHead -or
        $report.tested_blob_shas['scripts/components/build/BUILD-13.ps1'] -cne $p.SourceBlob -or $report.tested_blob_shas['tests/unit/BUILD-13.Tests.ps1'] -cne $p.TestBlob -or
        $report.run_url -cne ('https://github.com/hvduong2k5/GGDrivePartition/actions/runs/'+$p.RunId) -or
        $report.manualLab.run_url -cne ('https://github.com/hvduong2k5/GGDrivePartition/actions/runs/'+$p.ManualRunId) -or
        $report.manualLab.job_url -cne ('https://github.com/hvduong2k5/GGDrivePartition/actions/runs/'+$p.ManualRunId+'/job/'+$p.ManualJob) -or
        [string]$report.manualLab.artifact.id -cne $p.ManualArtifact -or $report.manualLab.artifact.digest -cne ('sha256:'+$p.ManualArtifactSHA256) -or
        $report.actualOutput.path -cne 'dist/BUILD-MANIFEST.json' -or $report.actualOutput.bytes -ne $p.ManifestBytes -or
        $report.actualOutput.sha256 -cne $p.ManifestSha256 -or $report.actualOutput.gitBlob -cne $p.ManifestGitBlob -or
        $report.actualOutput.derived_from_actual_log -isnot [bool] -or !$report.actualOutput.derived_from_actual_log) {throw 'BUILD-17 exact accepted BUILD-13 report mismatch.'}
    $result=$report.actualVerifiedMetadata
    if ($result.Id -cne 'BUILD-13' -or $result.Status -cne 'PASS' -or $result.Stage -cne 'complete' -or
        !$result.FreshArtifactsVerified -or !$result.Idempotent -or !$result.SchemaVerified -or !$result.NoExecutableRun -or !$result.NoBuild -or !$result.NoNetwork -or $result.RuntimeVerified -or
        $result.Manifest.RelativePath -cne 'dist/BUILD-MANIFEST.json' -or $result.Manifest.Bytes -ne $p.ManifestBytes -or $result.Manifest.Sha256 -cne $p.ManifestSha256 -or
        $result.ManifestGitBlob -cne $p.ManifestGitBlob) {throw 'BUILD-17 actual manifest report proof mismatch.'}
    Assert-Build13ManifestSchema -Document $doc
    Assert-Build13ManifestBytes -Actual $manifest -Expected (ConvertTo-Build13ManifestBytes -Document $result.Document)
    $lock=Read-Build13SourceLock
    if ($doc.source.tag -cne $lock.tag -or $doc.source.commit -cne $lock.commit -or $doc.source.archiveSha256 -cne $lock.sha256 -or
        $doc.toolchain.goVersion -cne $lock.toolchain.goVersion -or $doc.toolchain.archiveSha256 -cne $lock.toolchain.sha256 -or $doc.target -cne $lock.target) {throw 'BUILD-17 accepted manifest/lock conflict.'}
    return [pscustomobject]@{Document=$doc;Pins=$p}
}
function Get-Build17ExpectedRecord {
    param([object]$Baseline,[string]$ProfileName)
    if ($ProfileName -cnotin @('stock','core','plus')) {throw 'BUILD-17 exact profile required.'}
    $manifest=@($Baseline.Document.profiles | Where-Object profile -ceq $ProfileName)
    if ($manifest.Count -ne 1) {throw 'BUILD-17 one exact baseline profile required.'}
    $row=$manifest[0];$pin=Get-Build08AcceptedArtifact -Profile $ProfileName
    if ($row.artifact -cne $pin.Artifact -or $row.sha256 -cne $pin.Sha256 -or $row.bytes -ne $pin.Bytes -or $row.version -cne $pin.Version -or
        $row.buildEvidence.runId -cne $pin.RunId -or $row.buildEvidence.reportGitBlob -cne $pin.ReportGitBlob -or
        $row.buildEvidence.testedHead -cne $pin.TestedHead -or $row.buildEvidence.artifactId -cne $pin.ArtifactId -or $row.flags.Count -ne $pin.ArgVector.Count) {throw 'BUILD-17 baseline manifest/build profile pin mismatch.'}
    for ($i=0;$i -lt $pin.ArgVector.Count;$i++) {if ($row.flags[$i] -cne $pin.ArgVector[$i]) {throw 'BUILD-17 baseline manifest argv mismatch.'}}
    $reportBytes=Read-Build13PinnedRepositoryBytes -Segments @('reports','build',($pin.Id+'.json')) -CanonicalBytes $pin.ReportBytes -Newlines $pin.ReportLF -GitBlob $pin.ReportGitBlob -SHA256 $pin.ReportSha256
    $report=[Text.UTF8Encoding]::new($false,$true).GetString($reportBytes) | ConvertFrom-Json -AsHashtable -Depth 48
    $prior=$report.actualVerifiedMetadata[$pin.ResultKey]
    if ($prior.Status -cne 'PASS' -or $prior.Stage -cne 'complete' -or !$prior.BuildExecuted -or !$prior.ArgVectorExecuted -or !$prior.ChildSettingsObserved -or $prior.ArtifactSha256 -cne $pin.Sha256 -or $prior.ArtifactBytes -ne $pin.Bytes -or
        $prior.SourceTreeBefore.Sha256 -cne $prior.SourceTreeAfter.Sha256) {throw 'BUILD-17 accepted prior actual build receipt mismatch.'}
    return (ConvertTo-Build17Record -Receipt $prior -ProfileName $ProfileName -RelativeArtifact $row.artifact)
}
function ConvertTo-Build17Record {
    param([object]$Receipt,[string]$ProfileName,[string]$RelativeArtifact)
    # Controlled, bounded actual receipt values only; never absolute paths,
    # raw subprocess output, auth configuration, or arbitrary environment.
    if ($ProfileName -cnotin @('stock','core','plus') -or $RelativeArtifact -cne ('dist/'+(Get-Build12ArtifactName -Profile $ProfileName))) {throw 'BUILD-17 profile/path identity invalid.'}
    $record=[ordered]@{Profile=$ProfileName;Artifact=$RelativeArtifact}
    foreach ($key in @('Tag','Commit','SourceSha256','VendorSha256','SourceSigner','VendorSigner','GoVersion','GoExeSha256','GoZipSha256','Target','Version','Format','Machine','ArtifactSha256','ArtifactBytes','GoModSha256','RequiredModules','VendorModules','VendorPackages')) {$record[$key]=$Receipt.$key}
    foreach ($key in @('SourceSha256','VendorSha256','GoExeSha256','GoZipSha256','ArtifactSha256','GoModSha256')) {Assert-Build13Digest -Value $record[$key]}
    Assert-Build13Digest -Value $record.Commit -Length 40
    foreach ($key in @('SourceSigner','VendorSigner')) {if ($record[$key] -isnot [string] -or $record[$key] -cnotmatch '\A[0-9A-F]{40}\z') {throw 'BUILD-17 signer identity invalid.'}}
    if ($record.Tag -isnot [string] -or $record.Tag -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z' -or $record.GoVersion -isnot [string] -or $record.GoVersion -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+\z' -or
        $record.Version -isnot [string] -or $record.Version -cnotmatch '\Arclone v[0-9]+\.[0-9]+\.[0-9]+(?:-lite-(?:core|plus))?\z' -or $record.Target -cnotin @('windows/amd64','windows/arm64','windows/386') -or
        $record.Format -cnotin @('PE32+','PE32') -or $record.Machine -cnotin @('amd64','arm64','386')) {throw 'BUILD-17 unexpected build identity format.'}
    Assert-Build13Integer -Value $record.ArtifactBytes -Maximum 512MB
    foreach ($key in @('RequiredModules','VendorModules','VendorPackages')) {Assert-Build13Integer -Value $record[$key] -Maximum 20000}
    if ($Receipt.ArgVector -isnot [array] -or $Receipt.ArgVector.Count -ne 11) {throw 'BUILD-17 typed argv shape invalid.'}
    $safeVector=[Collections.Generic.List[string]]::new()
    foreach ($argument in $Receipt.ArgVector) {
        if ($argument -isnot [string] -or $argument.Length -gt 160 -or $argument -cnotmatch '\A[A-Za-z0-9. /_=+-]+\z' -or $argument.StartsWith('/') -or $argument.Contains('..') -and $argument -cne '.') {throw 'BUILD-17 unsafe argv value withheld.'}
        $safeVector.Add($argument)
    }
    $record.ArgVector=$safeVector.ToArray()
    $record.ChildSettings=[ordered]@{}
    $keys=@('GOOS','GOARCH','CGO_ENABLED','GOTOOLCHAIN','GOPROXY','GOSUMDB','GOVCS')
    if ($Receipt.ChildSettings -isnot [Collections.IDictionary] -or $Receipt.ChildSettings.Count -ne $keys.Count) {throw 'BUILD-17 exact child environment shape invalid.'}
    foreach ($key in $keys) {
        if (@($Receipt.ChildSettings.Keys | Where-Object {$_ -ceq $key}).Count -ne 1 -or $Receipt.ChildSettings[$key] -isnot [string] -or $Receipt.ChildSettings[$key] -cnotmatch '\A[A-Za-z0-9:*.-]{1,32}\z') {throw 'BUILD-17 unsafe child environment value withheld.'}
        $record.ChildSettings[$key]=$Receipt.ChildSettings[$key]
    }
    $record.SourceTree=[ordered]@{Sha256=$Receipt.SourceTreeBefore.Sha256;Files=$Receipt.SourceTreeBefore.Files;Directories=$Receipt.SourceTreeBefore.Directories;Bytes=$Receipt.SourceTreeBefore.Bytes}
    Assert-Build13Digest -Value $record.SourceTree.Sha256
    foreach ($key in @('Files','Directories','Bytes')) {Assert-Build13Integer -Value $record.SourceTree[$key] -Maximum 1GB}
    foreach ($key in @('Sha256','Files','Directories','Bytes')) {if ($Receipt.SourceTreeBefore.$key -cne $Receipt.SourceTreeAfter.$key) {throw 'BUILD-17 actual source tree changed during compile.'}}
    return $record
}
function Compare-Build17Records {
    param([Collections.IDictionary]$Expected,[Collections.IDictionary]$Observed)
    # Pure comparator used by synthetic tests and actual guarded rebuild.
    # No execution, no claim that a synthetic receipt is actual.
    $diff=[Collections.Generic.List[string]]::new()
    foreach ($key in @('Profile','Artifact','Tag','Commit','SourceSha256','VendorSha256','SourceSigner','VendorSigner','GoVersion','GoExeSha256','GoZipSha256','Target','Version','Format','Machine','GoModSha256','RequiredModules','VendorModules','VendorPackages')) {
        if ($Expected[$key] -cne $Observed[$key]) {$diff.Add($key)}
    }
    if ($Expected.ArgVector.Count -ne $Observed.ArgVector.Count) {$diff.Add('ArgVector')}
    else {for ($i=0;$i -lt $Expected.ArgVector.Count;$i++) {if ($Expected.ArgVector[$i] -cne $Observed.ArgVector[$i]) {$diff.Add('ArgVector');break}}}
    foreach ($key in @('GOOS','GOARCH','CGO_ENABLED','GOTOOLCHAIN','GOPROXY','GOSUMDB','GOVCS')) {if ($Expected.ChildSettings[$key] -cne $Observed.ChildSettings[$key]) {$diff.Add('ChildSettings.'+$key)}}
    foreach ($key in @('Sha256','Files','Directories','Bytes')) {if ($Expected.SourceTree[$key] -cne $Observed.SourceTree[$key]) {$diff.Add('SourceTree.'+$key)}}
    $shaEqual=($Expected.ArtifactSha256 -ceq $Observed.ArtifactSha256);$bytesEqual=($Expected.ArtifactBytes -eq $Observed.ArtifactBytes)
    $matched=($shaEqual -and $bytesEqual -and $diff.Count -eq 0)
    $diagnosis=if ($matched) {'Exact output SHA256 and byte length match; reviewed input/toolchain/flags/tree/child environment all agree.'}
        elseif ($diff.Count -gt 0) {'Observed input or build metadata differs; investigate listed fields before claiming reproducibility.'}
        else {'Output differs despite matching observed source/vendor/tree, toolchain, flags and environment; cause undetermined. Do not claim reproducible.'}
    return [pscustomobject]@{SameArtifactSHA256=$shaEqual;SameArtifactBytes=$bytesEqual;SameReviewedInputs=($diff.Count -eq 0);Differences=$diff.ToArray();Reproducible=$matched;Diagnosis=$diagnosis}
}
function Test-RebuildConsistency {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('stock','core','plus',IgnoreCase=$false)][string]$ProfileName,
        [Parameter(Mandatory)][object]$BuildReceipt,[Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,[ValidateRange(1,30)][int]$TimeoutSeconds=20)
    $r=[ordered]@{Id='BUILD-17';Profile=$ProfileName;Status='BLOCKED';Stage='approval';Reason=$null;RunId=$null;Head=$null;Branch=$null;BaselineManifestGitBlob=$null;BaselineManifestSHA256=$null;BaselineReportGitBlob=$null;BaselineSourceRunId=$null;BaselineFinalRunId=$null;BaselineFinalHead=$null;BaselineFinalJob=$null;BaselineFinalArtifact=$null;BaselineFinalArtifactSHA256=$null;BaselineMergeHead=$null
        FreshBuildAttempted=$null;FreshBuildExecuted=$null;FreshArtifactVerified=$false;Expected=$null;Observed=$null;Comparison=$null;Reproducible=$false;NoBinaryUpload=$true;NoRelease=$true;NoRuntimeMountOrDrive=$true}
    if (!(Test-Build17ApprovedLab -ProfileName $ProfileName)) {$r.Reason='Explicit approved hosted BUILD-17 task required; no comparison claimed.';return [pscustomobject]$r}
    $r.RunId=$env:GITHUB_RUN_ID;$r.Head=$env:GGDP_BUILD17_SHA;$r.Branch=$env:GGDP_BUILD17_BRANCH
    $guard=$null
    try {
        $r.Stage='baseline'
        $baseline=Read-Build17Baseline;$p=$baseline.Pins
        $r.BaselineManifestGitBlob=$p.ManifestGitBlob;$r.BaselineManifestSHA256=$p.ManifestSha256;$r.BaselineReportGitBlob=$p.ReportGitBlob;$r.BaselineSourceRunId=$p.ManualRunId;$r.BaselineFinalRunId=$p.FinalRunId;$r.BaselineFinalHead=$p.FinalHead;$r.BaselineFinalJob=$p.FinalJob;$r.BaselineFinalArtifact=$p.FinalArtifact;$r.BaselineFinalArtifactSHA256=$p.FinalArtifactSHA256;$r.BaselineMergeHead=$p.MergeHead
        $expected=Get-Build17ExpectedRecord -Baseline $baseline -ProfileName $ProfileName
        $r.Expected=$expected
        if ($r.RunId -ceq $p.ManualRunId -or $r.RunId -ceq $p.FinalRunId) {throw 'BUILD-17 independent rebuild run required.'}
        $pin=Get-Build08AcceptedArtifact -Profile $ProfileName
        if ($r.RunId -ceq $pin.RunId) {throw 'BUILD-17 original compiler run cannot be reused.'}
        $r.Stage='fresh-receipt'
        $baseFields=@('Id','Status','Stage','Reason','BuildAttempted','BuildExecuted')
        $fields=@($BuildReceipt.PSObject.Properties.Name)
        if (@($baseFields | Where-Object {$fields -cnotcontains $_}).Count -or $BuildReceipt.BuildAttempted -isnot [bool] -or $BuildReceipt.BuildExecuted -isnot [bool]) {throw 'BUILD-17 fresh compiler receipt shape invalid.'}
        $r.FreshBuildAttempted=$BuildReceipt.BuildAttempted;$r.FreshBuildExecuted=$BuildReceipt.BuildExecuted
        if ($BuildReceipt.Id -cne $pin.Id -or $BuildReceipt.Status -cne 'PASS' -or $BuildReceipt.Stage -cne 'complete' -or $null -ne $BuildReceipt.Reason -or
            !$BuildReceipt.BuildAttempted -or !$BuildReceipt.BuildExecuted -or $BuildReceipt.BuildExitCode -ne 0 -or $BuildReceipt.VersionExitCode -ne 0 -or
            !$BuildReceipt.ArgVectorChecked -or !$BuildReceipt.ArgVectorExecuted -or !$BuildReceipt.ChildSettingsObserved -or !$BuildReceipt.ArchivesUnchanged -or
            !$BuildReceipt.NoUserConfig -or !$BuildReceipt.ModuleDownloadDisabled -or $BuildReceipt.BuildElapsedMilliseconds -lt 1) {throw 'BUILD-17 new compiler success/verified inputs unavailable.'}
        if ($ProfileName -ceq 'stock') {if (!$BuildReceipt.NoPatch) {throw 'BUILD-17 stock source must remain unmodified.'}}
        else {
            if ($BuildReceipt.Profile -cne $ProfileName -or !$BuildReceipt.OriginalUnchanged -or !$BuildReceipt.ProfileSourceScopeVerified -or $BuildReceipt.ProtectedCount -ne 11 -or $BuildReceipt.RuntimeVerified) {throw 'BUILD-17 Lite fresh private registry scope incomplete.'}
            if ($ProfileName -ceq 'plus' -and !$BuildReceipt.PlusWrapperValidated) {throw 'BUILD-17 actual Plus wrapper proof incomplete.'}
        }
        $r.Stage='fresh-artifact'
        $workspace=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $name=Get-Build12ArtifactName -Profile $ProfileName
        $path=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $workspace -FileName $name
        if (![string]::Equals($BuildReceipt.Artifact,$path,[StringComparison]::Ordinal) -or (Resolve-Build08Path -Path $path -WorkspaceRoot $workspace).Profile -cne $ProfileName) {throw 'BUILD-17 fresh artifact exact path mismatch.'}
        $observed=ConvertTo-Build17Record -Receipt $BuildReceipt -ProfileName $ProfileName -RelativeArtifact ('dist/'+$name)
        $guard=Open-Build12ReadGuard -Path $path -Cap 512MB
        $digest=Get-Build12LockedHash -Stream $guard -ExpectedBytes $observed.ArtifactBytes -TimeoutSeconds $TimeoutSeconds
        if ($digest -cne $observed.ArtifactSha256 -or $guard.Length -ne $observed.ArtifactBytes) {throw 'BUILD-17 actual new executable differs from new compiler receipt.'}
        # Parse fresh PE with actual NEW hash, not the old hash, so a genuine
        # differing output can be investigated instead of falsely blocked.
        $pe=Invoke-Build10PeReader -Path $path -ExpectedSHA256 $digest -ExpectedBytes $guard.Length -TimeoutSeconds $TimeoutSeconds
        if ($pe.Sha256 -cne $digest -or $pe.Bytes -ne $guard.Length -or $pe.Format -cne $observed.Format -or $pe.Machine -cne $observed.Machine) {throw 'BUILD-17 actual new executable PE receipt mismatch.'}
        $r.FreshArtifactVerified=$true;$r.Observed=$observed
        $r.Stage='compare'
        $comparison=Compare-Build17Records -Expected $expected -Observed $observed
        $r.Comparison=$comparison;$r.Reproducible=$comparison.Reproducible
        if ($comparison.Reproducible) {$r.Status='PASS';$r.Stage='complete'}
        else {$r.Status='FAIL';$r.Stage='different-output-or-input';$r.Reason=$comparison.Diagnosis}
    } catch {
        $r.Status='BLOCKED';$r.Reproducible=$false
        # Controlled stage/type only, no raw runner paths or subprocess logs.
        $r.Reason='Independent rebuild comparison incomplete at '+$r.Stage+' ('+$_.Exception.GetType().Name+').'
    } finally {if ($null -ne $guard) {$guard.Dispose()}}
    return [pscustomobject]$r
}
