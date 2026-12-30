#requires -Version 7.2
# Repeatability of the exact thin Core import patch in two independent
# authenticated private workspaces. No git apply, formatter rerun, build,
# module resolver, release, installation, user data or upstream mutation.
# Approved upstream commit and registry:
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/all/all.go
$script:Patch14RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Patch14AcceptedReportPin {
    # Exact accepted #79 tracked report and reviewed source/test, after
    # actual export CI and final PR330 retest/merge. Pin canonical LF bytes.
    return [pscustomobject]@{Blob='9b5db7bbe8aa960e5166951869112de860313339';SHA256='6e1004f366e37fe31ede42a5b1227894fb4e4bdd87dc9b3ff573244a3bbe2319';Bytes=5269;Newlines=86
        TestedHead='deaccbcc0bcd323677573781f6dd0c3c1d771462';RunUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52795358942';JobUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52795358942/job/163418942475'
        SourceBlob='8ecc7cae21914d84bab44a7f6f4ee1c761914150';SourceSHA256='2f567ea709834b99cd8f923feb45c9dcb5eaa4331876400e141c054137c7a9fe';SourceBytes=32691;SourceNewlines=393
        TestBlob='55ac4da533be0175c68cddcf21bd29c6dffc9ea9';TestSHA256='64b59bc269977b7321cda6cc2334fa64dae8b9844f7d104e7907f2a055af567b';TestBytes=24754;TestNewlines=237
        FinalRunUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52796460100';FinalJobUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52796460100/job/163422712685'}
}
function Get-Patch14ArtifactPin {
    # Actual #79 exported and tracked exact bytes, independently equal to
    # prior accepted PATCH-10 Core diff. LF canonical Git blob and SHA256.
    return [pscustomobject]@{RelativePath='patches/v1.76.1-core.patch';Blob='e593208599694f91fef07a6d3c7ab411a03b190c';SHA256='97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa';Bytes=7066;Newlines=168}
}
function Assert-Patch14ReportFields {
    param([object]$Record,[string[]]$Required)
    if ($null -eq $Record -or $Record -is [array]) { throw 'Missing exact tracked report record.' }
    $names=if ($Record -is [Collections.IDictionary]) {@($Record.Keys)} else {@($Record.PSObject.Properties.Name)}
    foreach ($name in $names) {
        # Repository report headers use underscores; fresh pipeline receipt
        # names below are independently checked by PATCH-11's stricter helper.
        if ($name -isnot [string] -or $name -cnotmatch '\A[A-Za-z][A-Za-z0-9_]*\z') { throw 'Malformed tracked report field.' }
    }
    foreach ($keyName in $Required) {
        if (@($names | Where-Object {[string]::Equals($_,$keyName,[StringComparison]::Ordinal)}).Count -ne 1 -or
            @($names | Where-Object {[string]::Equals($_,$keyName,[StringComparison]::OrdinalIgnoreCase)}).Count -ne 1) { throw 'Missing or ambiguous tracked report field.' }
    }
}
function Read-Patch14AcceptedArtifact {
    # Only exact reviewed package checkout, never caller-selected paths. The
    # native read guard refuses final link/reparse and bounds the file; exact
    # canonical Git blob and strong SHA pins also handle full CRLF checkouts
    # without pretending that normalized checkout bytes were exported anew.
    $reportPin=Get-Patch14AcceptedReportPin;$artifactPin=Get-Patch14ArtifactPin
    if ($reportPin.Blob -cnotmatch '\A[0-9a-f]{40}\z' -or $reportPin.SHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        $reportPin.Bytes -lt 1 -or $reportPin.Bytes -gt 64KB -or $reportPin.Newlines -lt 1 -or $reportPin.TestedHead -cnotmatch '\A[0-9a-f]{40}\z' -or
        $reportPin.RunUrl -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z' -or
        $reportPin.JobUrl -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*/job/[1-9][0-9]*\z') { throw 'Accepted PATCH-13 report pins not yet bound.' }
    $repo=ConvertTo-Patch12ExactLocalRoot -Root $script:Patch14RepositoryRoot
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $repo.Substring(0,2).ToUpperInvariant())) { throw 'Verified package checkout must be local.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($repo))
    $reports=Resolve-Patch02ExactChild -Parent $repo -Name 'reports' -Directory $true
    $patchReports=Resolve-Patch02ExactChild -Parent $reports -Name 'patch' -Directory $true
    $reportPath=Resolve-Patch02ExactChild -Parent $patchReports -Name 'PATCH-13.json' -Directory $false
    $patches=Resolve-Patch02ExactChild -Parent $repo -Name 'patches' -Directory $true
    $artifactPath=Resolve-Patch02ExactChild -Parent $patches -Name 'v1.76.1-core.patch' -Directory $false
    $scriptsDir=Resolve-Patch02ExactChild -Parent $repo -Name 'scripts' -Directory $true
    $componentsDir=Resolve-Patch02ExactChild -Parent $scriptsDir -Name 'components' -Directory $true
    $patchDir=Resolve-Patch02ExactChild -Parent $componentsDir -Name 'patch' -Directory $true
    $sourcePath=Resolve-Patch02ExactChild -Parent $patchDir -Name 'PATCH-13.ps1' -Directory $false
    $testsDir=Resolve-Patch02ExactChild -Parent $repo -Name 'tests' -Directory $true
    $unitDir=Resolve-Patch02ExactChild -Parent $testsDir -Name 'unit' -Directory $true
    $testPath=Resolve-Patch02ExactChild -Parent $unitDir -Name 'PATCH-13.Tests.ps1' -Directory $false
    foreach ($path in @($reportPath,$artifactPath,$sourcePath,$testPath)) {
        if (-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)) { throw 'Unsafe tracked #79 file path.' }
    }
    $reader=Get-Patch02ReaderType
    $reportBytes=$reader::ReadBounded($reportPath,65536,5000)
    $reportBytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $reportBytes -ExpectedBytes $reportPin.Bytes -Newlines $reportPin.Newlines -ExpectedBlob $reportPin.Blob -ExpectedSHA256 $reportPin.SHA256 -Kind 'PATCH-13 report'
    $sourceBytes=$reader::ReadBounded($sourcePath,65536,5000)
    $null=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $sourceBytes -ExpectedBytes $reportPin.SourceBytes -Newlines $reportPin.SourceNewlines -ExpectedBlob $reportPin.SourceBlob -ExpectedSHA256 $reportPin.SourceSHA256 -Kind 'PATCH-13 source'
    $testBytes=$reader::ReadBounded($testPath,65536,5000)
    $null=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $testBytes -ExpectedBytes $reportPin.TestBytes -Newlines $reportPin.TestNewlines -ExpectedBlob $reportPin.TestBlob -ExpectedSHA256 $reportPin.TestSHA256 -Kind 'PATCH-13 unit'
    $report=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($reportBytes)) -Depth 40 -ErrorAction Stop
    Assert-Patch14ReportFields -Record $report -Required @('id','issue','status','tested_head','run_url','job_url','actualVerifiedMetadata','tested_blob_shas','actual_patch')
    if (-not (Test-Patch11ExactString -Actual $report.id -Expected 'PATCH-13') -or $report.issue -ne 79 -or -not (Test-Patch11ExactString -Actual $report.status -Expected 'PASS') -or
        -not (Test-Patch11ExactString -Actual $report.tested_head -Expected $reportPin.TestedHead) -or -not (Test-Patch11ExactString -Actual $report.run_url -Expected $reportPin.RunUrl) -or
        -not (Test-Patch11ExactString -Actual $report.job_url -Expected $reportPin.JobUrl)) { throw 'Accepted PATCH-13 report identity mismatch.' }
    foreach ($tracked in @(@{Path='scripts/components/patch/PATCH-13.ps1';Blob=$reportPin.SourceBlob},@{Path='tests/unit/PATCH-13.Tests.ps1';Blob=$reportPin.TestBlob})) {
        $matching=@($report.tested_blob_shas.PSObject.Properties | Where-Object {[string]::Equals($_.Name,$tracked.Path,[StringComparison]::Ordinal)})
        if ($matching.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $matching[0].Value -Expected $tracked.Blob)) { throw 'Accepted export tested source/test blob mismatch.' }
    }
    $actualPatch=$report.actual_patch
    Assert-Patch14ReportFields -Record $actualPatch -Required @('path','size_bytes','lf_count','sha256','encoding','bom','derived_from_actual_log')
    if (-not (Test-Patch11ExactString -Actual $actualPatch.path -Expected $artifactPin.RelativePath) -or
        -not (Test-Patch11ExactString -Actual $actualPatch.sha256 -Expected $artifactPin.SHA256) -or
        -not (Test-Patch11ExactString -Actual $actualPatch.encoding -Expected 'UTF-8') -or $actualPatch.bom -isnot [bool] -or $actualPatch.bom -or
        $actualPatch.derived_from_actual_log -isnot [bool] -or -not $actualPatch.derived_from_actual_log -or
        -not (Test-Patch11Integer -Value $actualPatch.size_bytes -Expected $artifactPin.Bytes) -or -not (Test-Patch11Integer -Value $actualPatch.lf_count -Expected $artifactPin.Newlines)) { throw 'Actual exported artifact record differs.' }
    $meta=$report.actualVerifiedMetadata
    Assert-Patch11ReceiptFields -Record $meta -Required @('Id','Status','Stage','Valid','Profile','Version','SourceCommit','AuthenticatedDigest','RelativePath','PatchSHA256','Bytes','ArtifactEncoding','Bom',
        'ChangedPaths','RemovedLines','AddedLines','GitCommand','GitCheckExitCode','GitCheckPassed','Published','SourceUnchanged','CleanWorkUnchanged','PatchedWorkUnchanged','NoApply','NoBuild','RuntimeVerified',
        'OriginalContentHash','PatchedWorkContentHash','CleanContentHashBefore','CleanContentHashAfter','CleanMetadataHashBefore','CleanMetadataHashAfter')
    Assert-Patch10True -Record $meta -Names @('Valid','GitCheckPassed','Published','SourceUnchanged','CleanWorkUnchanged','PatchedWorkUnchanged','NoApply','NoBuild')
    $expected=[ordered]@{Id='PATCH-13';Status='PASS';Stage='complete';Profile='core';Version='v1.76.1';SourceCommit='90b51bb9bccc1df9ab0edb9524b30345315ab00b';
        AuthenticatedDigest='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2';RelativePath=$artifactPin.RelativePath;PatchSHA256=$artifactPin.SHA256;ArtifactEncoding='UTF-8';
        GitCommand='git apply --check';OriginalContentHash='4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f';PatchedWorkContentHash='8cdca827cffa9b78438722336418d3f7faf4b558ff0441218988cf350ef3a587'}
    foreach ($fieldName in $expected.Keys) {
        if (-not (Test-Patch11ExactString -Actual $meta.$fieldName -Expected $expected[$fieldName])) { throw 'Accepted export artifact provenance differs.' }
    }
    if ($meta.Bom -isnot [bool] -or $meta.Bom -or $meta.RuntimeVerified -isnot [bool] -or $meta.RuntimeVerified -or
        -not (Test-Patch11Integer -Value $meta.Bytes -Expected $artifactPin.Bytes) -or -not (Test-Patch11Integer -Value $meta.RemovedLines -Expected 118) -or
        -not (Test-Patch11Integer -Value $meta.AddedLines -Expected 0) -or -not (Test-Patch11Integer -Value $meta.GitCheckExitCode -Expected 0) -or
        -not (Test-Patch12ExactArray -Actual $meta.ChangedPaths -Expected @('backend/all/all.go','cmd/all/all.go')) -or
        -not (Test-Patch11ExactString -Actual $meta.CleanContentHashBefore -Expected $meta.CleanContentHashAfter) -or
        -not (Test-Patch11ExactString -Actual $meta.CleanMetadataHashBefore -Expected $meta.CleanMetadataHashAfter)) { throw 'Accepted export applicability/scope evidence incomplete.' }
    foreach ($fieldName in @('CleanContentHashBefore','CleanMetadataHashBefore')) {
        if ($meta.$fieldName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Malformed accepted clean scope hash.' }
    }
    $artifactBytes=$reader::ReadBounded($artifactPath,65536,5000)
    $artifactCheckoutBytes=$artifactBytes.Length
    $artifactCheckoutSHA256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($artifactBytes)).ToLowerInvariant()
    # Full CRLF checkout representation is accepted only if normalization
    # independently proves exact canonical Git blob AND SHA256, never silently
    # treated as actual exported bytes. Report raw checkout mode/hash.
    $artifactCheckoutMode=if ($artifactCheckoutBytes -eq $artifactPin.Bytes) {'ExactLF'} else {'FullCRLFCheckoutCanonicalized'}
    $artifactBytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $artifactBytes -ExpectedBytes $artifactPin.Bytes -Newlines $artifactPin.Newlines -ExpectedBlob $artifactPin.Blob -ExpectedSHA256 $artifactPin.SHA256 -Kind 'PATCH-13 artifact'
    return [pscustomobject]@{Text=[Text.UTF8Encoding]::new($false,$true).GetString($artifactBytes);Bytes=$artifactBytes.Length;SHA256=$artifactPin.SHA256;GitBlob=$artifactPin.Blob
        RelativePath=$artifactPin.RelativePath;ReportBlob=$reportPin.Blob;ReportSHA256=$reportPin.SHA256;ReportRun=$reportPin.RunUrl;ReportJob=$reportPin.JobUrl
        ReportFinalRun=$reportPin.FinalRunUrl;ReportFinalJob=$reportPin.FinalJobUrl;ArtifactCheckoutMode=$artifactCheckoutMode;ArtifactCheckoutBytes=$artifactCheckoutBytes;ArtifactCheckoutSHA256=$artifactCheckoutSHA256
        SourceCommit=$meta.SourceCommit;AuthenticatedDigest=$meta.AuthenticatedDigest;OriginalContentHash=$meta.OriginalContentHash;PatchedWorkContentHash=$meta.PatchedWorkContentHash}
}
function Assert-Patch14RegeneratedBytes {
    param([object]$Diff,[object]$Allowed,[object]$Artifact)
    $pin=Get-Patch14ArtifactPin
    if ($Diff.UnifiedDiff -isnot [string] -or $Diff.UnifiedDiff -cmatch '[^\x09\x0a\x20-\x7e]' -or
        -not (Test-Patch11ExactString -Actual $Diff.UnifiedDiff -Expected $Artifact.Text)) { throw 'Regenerated patch bytes differ from accepted export.' }
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($Diff.UnifiedDiff)
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    if ($bytes.Length -ne $Artifact.Bytes -or $bytes.Length -ne $pin.Bytes -or -not (Test-Patch11ExactString -Actual $hash -Expected $Artifact.SHA256) -or
        -not (Test-Patch11ExactString -Actual $hash -Expected $pin.SHA256) -or -not (Test-Patch11ExactString -Actual (Get-Patch10GitBlobIdentity -Bytes $bytes) -Expected $pin.Blob) -or
        -not (Test-Patch11ExactString -Actual $Diff.DiffSha256 -Expected $hash) -or -not (Test-Patch11ExactString -Actual $Allowed.DiffSha256 -Expected $hash) -or
        -not (Test-Patch12ExactArray -Actual $Allowed.ChangedPaths -Expected @('backend/all/all.go','cmd/all/all.go')) -or
        -not (Test-Patch11Integer -Value $Allowed.RemovedLines -Expected 118) -or -not (Test-Patch11Integer -Value $Allowed.AddedLines -Expected 0)) { throw 'Regenerated patch hash, byte count or change scope differs.' }
    return [pscustomobject]@{SHA256=$hash;Bytes=$bytes.Length;GitBlob=$pin.Blob;RemovedLines=118;AddedLines=0;ByteIdentical=$true}
}
function Assert-Patch14WorkspacePair {
    param([string[]]$WorkspaceRoots,[string]$LabRoot,[object[]]$ProtectedRoots)
    if ($WorkspaceRoots.Count -ne 2) { throw 'Exactly two independent clean workspaces required.' }
    $lab=ConvertTo-Patch12ExactLocalRoot -Root $LabRoot
    foreach ($protectedRoot in $ProtectedRoots) { $null=ConvertTo-Patch12ExactLocalRoot -Root $protectedRoot }
    [string[]]$roots=@(foreach ($root in $WorkspaceRoots) { ConvertTo-Patch12ExactLocalRoot -Root $root })
    if ([string]::Equals($roots[0],$roots[1],[StringComparison]::OrdinalIgnoreCase) -or
        $roots[0].StartsWith(($roots[1]+[IO.Path]::DirectorySeparatorChar),[StringComparison]::OrdinalIgnoreCase) -or
        $roots[1].StartsWith(($roots[0]+[IO.Path]::DirectorySeparatorChar),[StringComparison]::OrdinalIgnoreCase)) { throw 'Workspaces overlap or alias.' }
    foreach ($root in $roots) { Assert-Patch13Isolation -Workspace $root -LabRoot $lab -ProtectedRoots $ProtectedRoots }
    return ,$roots
}
function Assert-Patch14ExtractionIdentity {
    param([object]$Extraction,[object]$Copy,[object]$Reference,[string]$Original)
    Assert-Patch11ReceiptFields -Record $Extraction -Required @('Id','Status','Stage','Version','Archive','Destination','AuthenticatedDigest','Files','Directories','Bytes','Diagnostic','Reason')
    $expected=[ordered]@{Id='SRC-08';Status='PASS';Stage='complete';Version=$Reference.Version;Archive=$Copy.Archive;Destination=$Original;AuthenticatedDigest=$Reference.AuthenticatedDigest}
    foreach ($fieldName in $expected.Keys) { if (-not (Test-Patch11ExactString -Actual $Extraction.$fieldName -Expected $expected[$fieldName])) { throw 'Extraction receipt differs from exact independent source.' } }
    if ($null -ne $Extraction.Reason -or $null -ne $Extraction.Diagnostic -or $Extraction.Files -ne $Copy.Files -or $Extraction.Directories -ne $Copy.Directories -or $Extraction.Bytes -ne $Copy.Bytes) { throw 'Independent extraction counts/proof differ.' }
}
function Get-Patch14SafeEnum {
    param([AllowNull()][object]$Value,[string[]]$Allowed,[string]$Default='UNKNOWN')
    foreach ($candidate in $Allowed) { if (Test-Patch11ExactString -Actual $Value -Expected $candidate) { return $candidate } }
    return $Default
}
function Test-RepeatablePatch {
    <#
    .SYNOPSIS
    Regenerate the exact Core patch independently from two pristine signed
    work copies and compare complete bytes to accepted #79 actual export.
    Each workspace's own SRC12/08 receipts and isolation are required, never
    clone the first patched tree. Rerunning PATCH08 on a non-pristine work
    copy must be safely refused before writes; prove unchanged exact AST and
    fresh signed whole-tree scope. Refusal is not a second successful apply.
    The only mutations are the expected two-registry patches per private work
    tree. No git apply, formatter rerun, export overwrite, upstream build.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateNotNull()][object]$Manifest,
        [Parameter(Mandatory)][string[]]$WorkspaceRoots,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$VerifiedCopies,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$VerifiedExtractions,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(120,300)][int]$TimeoutSeconds=260
    )
    $r=[ordered]@{Id='PATCH-14';Status='BLOCKED';Stage='input';Valid=$false;Profile=$null;Version=$null;SourceCommit=$null;AuthenticatedDigest=$null
        AcceptedPatchSHA256=$null;AcceptedPatchBytes=$null;AcceptedArtifactBlob=$null;AcceptedReportBlob=$null;AcceptedReportRun=$null;AcceptedReportJob=$null;AcceptedReportFinalRun=$null;AcceptedReportFinalJob=$null
        ArtifactCheckoutMode=$null;ArtifactCheckoutBytes=$null;ArtifactCheckoutSHA256=$null
        WorkspaceCount=0;CompletedRuns=0;PatchAttempts=0;ActiveWorkspaceIndex=0;ElapsedMs=0;LastOperationStatus=$null;LastOperationStage=$null;Runs=@();Repeatable=$false;MatchesAcceptedArtifact=$false;NoDuplicateImports=$false
        OriginalUnchanged=$false;ProtectedCoreUnchanged=$false;RerunNoMutation=$false;NoApplyOfExportedPatch=$true;NoBuild=$true;FormatterRerun=$false;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $results=[Collections.Generic.List[object]]::new()
    try {
        if (-not $IsWindows -or $VerifiedCopies.Count -ne 2 -or $VerifiedExtractions.Count -ne 2) { throw 'Two independent Windows signed source/work receipts required.' }
        Assert-Patch11ReceiptFields -Record $Manifest -Required @('profile','backends','commands')
        if (-not (Test-Patch11ExactString -Actual $Manifest.profile -Expected 'core') -or $Manifest.backends -isnot [array] -or $Manifest.commands -isnot [array]) { throw 'Exact Core manifest required.' }
        foreach ($identifier in @($Manifest.backends)+@($Manifest.commands)) {
            if ($identifier -isnot [string] -or $identifier -cnotmatch '\A[a-z0-9]+\z') { throw 'Malformed module identifier.' }
        }
        $plan=@(New-Patch10Plan -Manifest $Manifest)
        $ref=$plan[0].Generated
        $r.Profile=$ref.Profile;$r.Version=$ref.Version;$r.SourceCommit=$ref.SourceCommit;$r.AuthenticatedDigest=$ref.AuthenticatedDigest
        $roots=Assert-Patch14WorkspacePair -WorkspaceRoots $WorkspaceRoots -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $r.WorkspaceCount=2
        $r.Stage='artifact'
        $artifact=Read-Patch14AcceptedArtifact
        $formatReport=Read-Patch10AcceptedFormatReport
        $formatProof=$formatReport.actualVerifiedMetadata
        if (-not (Test-Patch11ExactString -Actual $artifact.SourceCommit -Expected $r.SourceCommit) -or -not (Test-Patch11ExactString -Actual $artifact.AuthenticatedDigest -Expected $r.AuthenticatedDigest)) { throw 'Accepted patch source identity mismatch.' }
        $r.AcceptedPatchSHA256=$artifact.SHA256;$r.AcceptedPatchBytes=$artifact.Bytes;$r.AcceptedArtifactBlob=$artifact.GitBlob;$r.AcceptedReportBlob=$artifact.ReportBlob;$r.AcceptedReportRun=$artifact.ReportRun;$r.AcceptedReportJob=$artifact.ReportJob
        $r.AcceptedReportFinalRun=$artifact.ReportFinalRun;$r.AcceptedReportFinalJob=$artifact.ReportFinalJob
        $r.ArtifactCheckoutMode=$artifact.ArtifactCheckoutMode;$r.ArtifactCheckoutBytes=$artifact.ArtifactCheckoutBytes;$r.ArtifactCheckoutSHA256=$artifact.ArtifactCheckoutSHA256
        # Pure preflight: refuse a different user selection before touching
        # either candidate, even if the alternate Core manifest is otherwise
        # valid. Actual diff bytes will independently be regenerated later.
        $expectedSections=@(foreach ($entry in $plan) { New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Modified.Text })
        if (-not (Test-Patch11ExactString -Actual ($expectedSections.UnifiedDiff -join '') -Expected $artifact.Text)) { throw 'Manifest selection differs from accepted exact export.' }
        # Preflight exact pristine registry pins in BOTH independent rooms
        # before any patch. Each actual PATCH08 also freshly authenticates its
        # entire signed source/work tree; these receipts are not substitutes.
        $r.Stage='pristine'
        for ($i=0;$i -lt 2;$i++) {
            $workspace=$roots[$i];$copy=$VerifiedCopies[$i];$expanded=$VerifiedExtractions[$i]
            $original=[IO.Path]::Combine($workspace,'upstream',$r.Version)
            $work=[IO.Path]::Combine($workspace,'work',$r.Profile,$r.Version)
            Assert-Patch12CopyIdentity -Copy $copy -Reference $ref -Original $original -Work $work
            Assert-Patch14ExtractionIdentity -Extraction $expanded -Copy $copy -Reference $ref -Original $original
            $lock=Get-Src12VerifiedLock -WorkspaceRoot $workspace
            if (-not (Test-Patch11ExactString -Actual $lock['tag'] -Expected $r.Version) -or -not (Test-Patch11ExactString -Actual $lock['commit'] -Expected $r.SourceCommit) -or
                -not (Test-Patch11ExactString -Actual $lock['sha256'] -Expected $r.AuthenticatedDigest) -or -not (Test-Patch11ExactString -Actual $copy.ReferenceContentHash -Expected $artifact.OriginalContentHash)) { throw 'Independent source lock differs from accepted artifact.' }
            Assert-Src13CopyEvidence -Evidence $copy -Lock $lock -Source $original -Work $work -ProfileName 'core'
            $null=Get-Patch13CleanRegistryPins -Workspace $workspace -Plan $plan
        }
        foreach ($i in 0,1) {
            $r.ActiveWorkspaceIndex=$i+1
            $workspace=$roots[$i];$copy=$VerifiedCopies[$i];$expanded=$VerifiedExtractions[$i]
            $original=[IO.Path]::Combine($workspace,'upstream',$r.Version);$work=[IO.Path]::Combine($workspace,'work',$r.Profile,$r.Version)
            $paths=[string[]]@([IO.Path]::Combine($work,'backend','all','all.go'),[IO.Path]::Combine($work,'cmd','all','all.go'))
            $blocks=@($plan[0].Generated,$plan[1].Generated)
            $patchArgs=@{Path=$paths;Block=$blocks;Manifest=$Manifest;WorkspaceRoot=$workspace;VerifiedCopy=$copy;VerifiedExtraction=$expanded;LabRoot=$LabRoot;ProtectedRoots=$ProtectedRoots}
            $r.Stage='regenerate-patch'
            $patchBudget=Get-Patch08Budget -Timer $timer -Total $TimeoutSeconds -Max 100 -Min 60 -Reserve 35
            $r.PatchAttempts++
            $patch=Replace-RegistryImportBlock @patchArgs -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60 -ParserTimeoutSeconds 25 -TotalTimeoutSeconds $patchBudget
            $r.LastOperationStatus=Get-Patch14SafeEnum -Value $patch.Status -Allowed @('PASS','BLOCKED')
            $r.LastOperationStage=Get-Patch14SafeEnum -Value $patch.Stage -Allowed @('input','isolation','structure','scope-before','module-paths','plans','stage','publish','scope-after','complete')
            if (-not (Test-Patch11ExactString -Actual $patch.Status -Expected 'PASS') -or $patch.PublishedCount -ne 2 -or $patch.CommitAttempts -ne 2 -or -not $patch.OnlyImportBlocksChanged -or -not $patch.OriginalUnchanged) { throw 'Independent exact pair patch failed; do not reuse candidate.' }

            $r.Stage='regenerate-diff'
            $diffBudget=Get-Patch08Budget -Timer $timer -Total $TimeoutSeconds -Max 90 -Min 45 -Reserve 25
            $diff=Get-SourceDiff -Original $original -Modified $work -Manifest $Manifest -WorkspaceRoot $workspace -VerifiedCopy $copy -PatchEvidence $patch -FormatEvidence $formatProof -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $diffBudget -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
            $r.LastOperationStatus=Get-Patch14SafeEnum -Value $diff.Status -Allowed @('PASS','BLOCKED')
            $r.LastOperationStage=Get-Patch14SafeEnum -Value $diff.Stage -Allowed @('input','isolation','scope','registry','complete')
            if (-not (Test-Patch11ExactString -Actual $diff.Status -Expected 'PASS') -or -not $diff.SourceScopeRechecked -or $diff.FormatterRerun -or -not (Test-Patch11ExactString -Actual $diff.FormatEvidenceMode -Expected 'PreviouslyVerifiedIdenticalBytes')) { throw 'Independent fresh signed source diff failed.' }
            $allowed=Test-AllowedChangedPaths -Diff $diff -Manifest $Manifest
            if (-not (Test-Patch11ExactString -Actual $allowed.Status -Expected 'PASS') -or -not $allowed.Valid) { throw 'Independent exact diff scope rejected.' }
            $patchBytes=Assert-Patch14RegeneratedBytes -Diff $diff -Allowed $allowed -Artifact $artifact

            $r.Stage='protected-core'
            $coreBudget=Get-Patch08Budget -Timer $timer -Total $TimeoutSeconds -Max 90 -Min 45 -Reserve 20
            $core=Test-CoreSourceUnchanged -WorkspaceRoot $workspace -Manifest $Manifest -VerifiedCopy $copy -Diff $diff -AllowedEvidence $allowed -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $coreBudget -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
            $r.LastOperationStatus=Get-Patch14SafeEnum -Value $core.Status -Allowed @('PASS','BLOCKED')
            $r.LastOperationStage=Get-Patch14SafeEnum -Value $core.Stage -Allowed @('input','isolation','signed-scope','registries','protected-hashes','complete')
            if (-not (Test-Patch11ExactString -Actual $core.Status -Expected 'PASS') -or -not $core.Valid -or -not $core.CoreSourceUnchanged -or -not $core.OriginalUnchanged -or -not $core.SourceScopeRechecked -or $core.ProtectedCount -ne 11 -or
                -not (Test-Patch11ExactString -Actual $core.DiffSha256 -Expected $patchBytes.SHA256) -or
                -not (Test-Patch11ExactString -Actual $core.OriginalContentHash -Expected $artifact.OriginalContentHash) -or
                -not (Test-Patch11ExactString -Actual $core.WorkContentHash -Expected $artifact.PatchedWorkContentHash)) { throw 'Independent actual protected-source proof failed.' }

            # Existing safe patcher deliberately accepts only pristine work.
            # Require exact documented refusal for this already-patched
            # copy; no repeated apply, duplicate imports or false success.
            $r.Stage='rerun'
            foreach ($entry in $plan) {
                $candidate=Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName 'core' -Kind $entry.Kind
                $current=Read-Patch02ExactFile -Path $candidate -ExpectedSHA256 $entry.Modified.SHA256 -ExpectedBytes $entry.Modified.Bytes -TimeoutSeconds 5
                if (Test-Patch11ExactString -Actual $current.SHA256 -Expected $entry.Stock.SHA256) { throw 'Rerun candidate unexpectedly resembles pristine stock.' }
            }
            $rerunBudget=Get-Patch08Budget -Timer $timer -Total $TimeoutSeconds -Max 60 -Min 45 -Reserve 15
            $rerun=Replace-RegistryImportBlock @patchArgs -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45 -ParserTimeoutSeconds 25 -TotalTimeoutSeconds $rerunBudget
            $r.LastOperationStatus=Get-Patch14SafeEnum -Value $rerun.Status -Allowed @('PASS','BLOCKED')
            $r.LastOperationStage=Get-Patch14SafeEnum -Value $rerun.Stage -Allowed @('input','isolation','structure','scope-before','module-paths','plans','stage','publish','scope-after','complete')
            if (-not (Test-Patch11ExactString -Actual $rerun.Status -Expected 'BLOCKED') -or -not (Test-Patch11ExactString -Actual $rerun.Stage -Expected 'structure') -or $rerun.CommitAttempts -ne 0 -or
                $rerun.PublishedCount -ne 0 -or $rerun.PartialOrUnknown -ne $false -or -not $rerun.NoBuild) { throw 'Already-patched repeat did not safely refuse before any write.' }
            $r.Stage='rerun-ast'
            $registryResults=[Collections.Generic.List[object]]::new()
            foreach ($entry in $plan) {
                $registryPath=Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName 'core' -Kind $entry.Kind
                $budget=Get-Patch08Budget -Timer $timer -Total $TimeoutSeconds -Max 25 -Min 1 -Reserve 10
                $shape=Assert-Patch05RegistryShape -Path $registryPath -Layout $entry.Modified -FileDigest $entry.Modified.SHA256 -FileBytes $entry.Modified.Bytes -TimeoutSeconds $budget
                $prior=@($core.RegistryChecks | Where-Object {Test-Patch11ExactString -Actual $_.RelativePath -Expected $entry.RelativePath})
                if ($prior.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $shape.RegistrySha256 -Expected $prior[0].WorkSHA256) -or
                    -not (Test-Patch11ExactString -Actual $shape.ImportListSha256 -Expected $entry.Generated.ImportListSha256) -or
                    $shape.ImportCount -ne $entry.Generated.ImportCount -or $shape.BlankImportsOnly -ne $true -or $shape.ExactReviewedLayout -ne $true) { throw 'Rerun changed exact selected registry AST or bytes.' }
                # Assert-Patch05RegistryShape independently rejects duplicate
                # imports and requires exact reviewed order and raw bytes.
                $registryResults.Add([pscustomobject]@{RelativePath=$entry.RelativePath;OriginalSHA256=$prior[0].OriginalSHA256;WorkSHA256=$shape.RegistrySha256
                    ImportListSHA256=$shape.ImportListSha256;ImportCount=$shape.ImportCount;Bytes=$shape.Bytes;ExactReviewedLayout=$true;DuplicateFree=$true})
            }
            $r.Stage='rerun-signed-scope'
            $helperBudget=Get-Patch08Budget -Timer $timer -Total $TimeoutSeconds -Max 45 -Min 10 -Reserve 20 -Divisor 2
            $scope=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName core -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $copy -IncludeRelativeChanges -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds $helperBudget
            Assert-Patch12Scope -Scope $scope -Copy $copy -Allowed $allowed
            if (-not (Test-Patch11ExactString -Actual $scope.WorkContentHash -Expected $core.WorkContentHash) -or
                -not (Test-Patch11ExactString -Actual $scope.WorkMetadataHash -Expected $core.WorkMetadataHash) -or
                -not (Test-Patch11ExactString -Actual $scope.SourceAfterContentHash -Expected $core.OriginalContentHash) -or
                -not (Test-Patch11ExactString -Actual $scope.SourceAfterMetadataHash -Expected $core.OriginalMetadataHash)) { throw 'Rerun changed signed original or whole work snapshot.' }
            $results.Add([pscustomobject]@{WorkspaceIndex=$i+1;PatchSHA256=$patchBytes.SHA256;PatchBytes=$patchBytes.Bytes;PatchGitBlob=$patchBytes.GitBlob
                RemovedLines=118;AddedLines=0;OriginalContentHash=$core.OriginalContentHash;OriginalMetadataHash=$core.OriginalMetadataHash
                WorkContentHash=$core.WorkContentHash;WorkMetadataHashBeforeRerun=$core.WorkMetadataHash;WorkMetadataHashAfterRerun=$scope.WorkMetadataHash
                ProtectedChecks=$core.ProtectedChecks;ProtectedCount=$core.ProtectedCount;RegistryChecks=$registryResults.ToArray()
                RerunStatus='BLOCKED';RerunStage='structure';RerunCommitAttempts=0;RerunPublishedCount=0;RerunNoMutation=$true;DuplicateFree=$true;SignedScopeRechecked=$true;MatchesAcceptedArtifact=$true})
            $r.CompletedRuns=$results.Count
        }
        $r.Stage='compare'
        if ($results.Count -ne 2 -or -not (Test-Patch11ExactString -Actual $results[0].PatchSHA256 -Expected $results[1].PatchSHA256) -or
            $results[0].PatchBytes -ne $results[1].PatchBytes -or -not (Test-Patch11ExactString -Actual $results[0].PatchGitBlob -Expected $results[1].PatchGitBlob) -or
            -not (Test-Patch11ExactString -Actual $results[0].WorkContentHash -Expected $results[1].WorkContentHash) -or
            -not (Test-Patch11ExactString -Actual $results[0].OriginalContentHash -Expected $results[1].OriginalContentHash) -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            throw 'Independent regenerated patch or source snapshot differs.'
        }
        # Cross-workspace metadata may differ because the two independent
        # extractions have their own local times; each is strictly compared
        # to its own before/after snapshot, never assert equal across labs.
        for ($j=0;$j -lt 11;$j++) {
            $a=$results[0].ProtectedChecks[$j];$b=$results[1].ProtectedChecks[$j]
            if (-not (Test-Patch11ExactString -Actual $a.RelativePath -Expected $b.RelativePath) -or
                -not (Test-Patch11ExactString -Actual $a.OriginalSHA256 -Expected $b.OriginalSHA256) -or
                -not (Test-Patch11ExactString -Actual $a.WorkSHA256 -Expected $b.WorkSHA256) -or $a.Bytes -ne $b.Bytes) { throw 'Independent protected file hashes differ.' }
        }
        $r.Repeatable=$true;$r.MatchesAcceptedArtifact=$true;$r.NoDuplicateImports=$true;$r.OriginalUnchanged=$true;$r.ProtectedCoreUnchanged=$true;$r.RerunNoMutation=$true
        $r.Valid=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Repeatability verification refused or incomplete; see Stage. Use fresh private work copies; do not build.'
    } finally { $r.Runs=$results.ToArray();$r.ElapsedMs=$timer.ElapsedMilliseconds }
    return [pscustomobject]$r
}
