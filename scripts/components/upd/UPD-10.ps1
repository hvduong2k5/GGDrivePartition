#requires -Version 7.2
# Fail-closed preparation gate. No candidate/new source may be created
# from stale historical metadata, an assessment HOLD, or caller assertions.
# https://github.com/rclone/rclone/releases
. (Join-Path $PSScriptRoot 'UPD-01.ps1')
. (Join-Path $PSScriptRoot 'UPD-03.ps1')
$script:Upd10RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Upd10Pins {
    return [ordered]@{
        'reports/src/SRC-13.json'=@{Blob='d80d7c013c00902008358ec378bcd4c8e83a1a11';SHA256='3be7b3bd813798c778c02122057a08626021f8828fd72c1eb0b96c2d73991185';Bytes=4801;LF=61}
        'scripts/components/src/SRC-13.ps1'=@{Blob='c1e11380cc8dc8d10cafafae11a1da2987f61bdc';SHA256='0eac93a04a68ebc5fc35fb7b053a543d3e1f5bc2d709e189c3344e9dc3de4320';Bytes=15008;LF=187}
        'tests/unit/SRC-13.Tests.ps1'=@{Blob='ab776208d5d8c6cf2928efa2fc4f4ae4d4fb2380';SHA256='e156d06374e1959b1464682d62e3367dfb974b22e88bebd35653246c3d28b3af';Bytes=11492;LF=135}
        'scripts/components/src/SRC-13.go'=@{Blob='a0eca136fbc64c39ddb8f9ec4c1ae27c77d5cc1b';SHA256='b4ef36609ae56d9400db72a8cd9af431513133dcae98f08d67928ff750d08ad9';Bytes=13433;LF=341}
        'config/upstream-lock.json'=@{Blob='f373cb4d9748b208638604a60d3bfb81012c08b7';SHA256='041e80a5714ef18d2d808f2ce529d2a35ad679db469f26ea0addc84dda442678';Bytes=2176;LF=51}
        'reports/src/SRC-07.json'=@{Blob='527dd3a2d796d5326ca2137b4c3b0455abfe9dbf';SHA256='b90cafc64e8960a4f2c85f589b8e2b0601868daf39eee7379eb76d7958cfba73';Bytes=3015;LF=45}
        'reports/src/SRC-09.json'=@{Blob='ac38bcb0c0b987d16c24cceea249a7571eededf1';SHA256='dcc6cdd72603cba884fff008dfe95b93c4d249f32ab142beca9f9a67a463751f';Bytes=5336;LF=80}
        'reports/src/SRC-10.json'=@{Blob='11940d6e5601ebb6d16f276e782e44ce145eb375';SHA256='890a8076ba46ca66685cbb9d2dd9fc0902845dd9ff4ece71de61a73ab9ebf05f';Bytes=2856;LF=56}
        'reports/upd/UPD-09.json'=@{Blob='8fc3985d1b33a13b2c162d0ed4f77b0c21950f2f';SHA256='f10898affcd0cd5c347e7da0532e575925372e7186c941ae75830b3ee8940f09';Bytes=14042;LF=260}
        'scripts/components/upd/UPD-09.ps1'=@{Blob='19bf2177da0701259dec3f62d83383bc35b7622f';SHA256='a59b647edd7236954a96251bfbc983a880a80045a3c47733dafb6ba6cdf745a3';Bytes=27601;LF=329}
        'tests/unit/UPD-09.Tests.ps1'=@{Blob='8ac263447e71453beb9dd8dfbe1c069ed1a7ee83';SHA256='0789948c32328f05b1dc575a82b62732b195e5a450af09947fb6a502fe5c4d99';Bytes=14334;LF=144}
        'docs/UPD-09-assessment.md'=@{Blob='7799fd11e3d11847cc57bba84f6ca58679c431ca';SHA256='907df06c0a4fff498d1a3058a9e95ac4b6334736fe39cdb1823108f1d956602b';Bytes=2364;LF=9}
    }
}
function Read-Upd10PinnedFile {
    param([string]$RelativePath)
    $pins=Get-Upd10Pins;$name=@($pins.Keys|Where-Object {Test-Patch11ExactString -Actual $_ -Expected $RelativePath})
    if($name.Count -ne 1){throw 'Unreviewed source preparation evidence path.'}
    $pin=$pins[$name[0]];$root=Resolve-Build01Root -Root $script:Upd10RepoRoot
    $parts=$RelativePath.Split('/');$file=$root
    for($i=0;$i -lt $parts.Count;$i++){$file=Resolve-Patch02ExactChild -Parent $file -Name $parts[$i] -Directory ($i -lt $parts.Count-1)}
    if(-not (Test-PathWithinWorkspace -Path $file -WorkspaceRoot $root)){throw 'Unsafe source preparation evidence path.'}
    $reader=Get-Patch02ReaderType;$raw=$reader::ReadBounded($file,131072,5000)
    $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.LF -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.SHA256 -Kind $RelativePath
    return [Text.UTF8Encoding]::new($false,$true).GetString($canonical)
}
function Get-Upd10RequestedTag {
    param([AllowNull()][object]$Value)
    # Candidate source identity must be an upstream stable tag, not a Lite
    # custom build, prerelease, arbitrary URL, path, alias or shell text.
    if($Value -isnot [string] -or $Value.Length -gt 32 -or $Value -cnotmatch '\Av(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\z'){
        throw 'Exact bounded upstream stable release tag required.'
    }
    return $Value
}
function Get-Upd10PreparationPlan {
    # Pure future prerequisites, not a candidate authorization or verified
    # release. This helper performs no path probes or source/toolchain calls.
    param([string]$CurrentTag,[string]$RequestedTag)
    $current=Get-Upd10RequestedTag -Value $CurrentTag
    $requested=Get-Upd10RequestedTag -Value $RequestedTag
    $comparison=Compare-ReleaseVersions -Current $current -Latest $requested
    if($comparison.Status -cne 'PASS' -or -not $comparison.LatestStable){throw 'Stable version comparison unavailable.'}
    $newer=($comparison.Comparison -lt 0)
    return [pscustomobject][ordered]@{
        CurrentTag=$current;RequestedTag=$requested;RequestedTagSyntaxValid=$true;RequestedTagVerified=$false;RequestedVersionNewer=$newer
        RelativeCandidatePath=if($newer){'upstream/'+$requested}else{$null}
        PlanOnly=$true;CandidateCreated=$false;Authorized=$false
        RequiredFutureChecks=@(
            'Fresh official stable release metadata and accepted newer-version assessment; separately approved candidate preparation scope.',
            'SRC-01 through SRC-04: resolve exact official upstream tag/full commit and independently reviewed uploaded source asset URL/identity for that tag.',
            'SRC-05 through SRC-07: bounded official source archive, fresh independently authenticated signed publisher SHA-256 for exact asset and actual local match; no old digest reuse.',
            'SRC-08: bounded, link/traversal/alias-safe extraction into new private upstream/<new-tag> only; never reuse current source or overwrite a directory.',
            'SRC-09 through SRC-10: derive Go requirement from new authenticated source, independently verify official portable toolchain archive/hash/target and exact isolated probe with separately approved scope; no current pin assumption or global install.',
            'SRC-11 through SRC-13: new candidate-specific lock, clean isolated work copy and signed original before/after content+metadata proof; retain existing upstream, source, binaries and config unchanged.',
            'Review all required regression evidence and obtain separate authorization before any build, release or installation.'
        )
    }
}
function Get-Upd10HistoricalBaseline {
    $pins=Get-Upd10Pins;$textByPath=[ordered]@{}
    foreach($p in @('reports/src/SRC-13.json','scripts/components/src/SRC-13.ps1','tests/unit/SRC-13.Tests.ps1','scripts/components/src/SRC-13.go',
        'config/upstream-lock.json','reports/src/SRC-07.json','reports/src/SRC-09.json','reports/src/SRC-10.json')){$textByPath[$p]=Read-Upd10PinnedFile -RelativePath $p}
    $lock=ConvertFrom-Json -InputObject $textByPath['config/upstream-lock.json'] -Depth 30
    $unchanged=ConvertFrom-Json -InputObject $textByPath['reports/src/SRC-13.json'] -Depth 30
    $archiveProof=ConvertFrom-Json -InputObject $textByPath['reports/src/SRC-07.json'] -Depth 24
    $sourceToolchain=ConvertFrom-Json -InputObject $textByPath['reports/src/SRC-09.json'] -Depth 24
    $toolProof=ConvertFrom-Json -InputObject $textByPath['reports/src/SRC-10.json'] -Depth 24
    Assert-Upd01ExactFields -Record $lock -Expected ([ordered]@{
        schemaVersion=1;repository='https://github.com/rclone/rclone';tag='v1.76.1';commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b';sourceArchive='rclone-v1.76.1.tar.gz'
        sourceArchiveUrl='https://github.com/rclone/rclone/releases/download/v1.76.1/rclone-v1.76.1.tar.gz';sourceArchiveBytes=17326632
        sha256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2';checksumSource='https://downloads.rclone.org/v1.76.1/SHA256SUMS'
        signerFingerprint='FBF737ECE9F8AB18604BD2AC93935E02FF3B54FA';primaryFingerprint='FBF737ECE9F8AB18604BD2AC93935E02FF3B54FA';signatureHashAlgorithm='8';target='windows/amd64'})
    Assert-Upd01ExactFields -Record $lock.toolchain -Expected ([ordered]@{
        requiredGoVersion='1.26.0';goVersion='1.27.5';archive='go1.27.5.windows-amd64.zip';url='https://go.dev/dl/go1.27.5.windows-amd64.zip'
        sha256='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847';goToolchain='local'})
    Assert-Upd01ExactFields -Record $unchanged -Expected ([ordered]@{id='SRC-13';issue=57;status='PASS';tested_head='2562738e011f4279bd25be190bbcd3d92a45c3d0';job_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52768631980/job/163327395612'})
    foreach($p in @('scripts/components/src/SRC-13.ps1','tests/unit/SRC-13.Tests.ps1','scripts/components/src/SRC-13.go')){
        $props=@($unchanged.tested_blob_shas.PSObject.Properties|Where-Object {Test-Patch11ExactString -Actual $_.Name -Expected $p})
        if($props.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $props[0].Value -Expected $pins[$p].Blob)){throw 'SRC13 source/test identity mismatch.'}
    }
    $source=$unchanged.actualVerifiedMetadata
    Assert-Upd01ExactFields -Record $source -Expected ([ordered]@{
        Id='SRC-13';Status='PASS';Stage='complete';Version=$lock.tag;Archive=$lock.sourceArchive;Commit=$lock.commit;AuthenticatedDigest=$lock.sha256
        Files=2850;Directories=562;Bytes=41878722;OriginalUnchanged=$true;ReferenceContentHash='4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f'
        SourceBeforeContentHash='4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f'
        SourceAfterContentHash='4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f'
        SourceRegistryUnchanged=$true;NoBuild=$true})
    if($source.SourceBeforeMetadataHash -cnotmatch '\A[0-9a-f]{64}\z' -or -not (Test-Patch11ExactString -Actual $source.SourceBeforeMetadataHash -Expected $source.SourceAfterMetadataHash)){throw 'Historical original source metadata differs.'}
    Assert-Upd01ExactFields -Record $archiveProof -Expected ([ordered]@{id='SRC-07';issue=51;status='PASS';tested_head='ae5f6fa0009cfc7e5f2aa1710c3c460de881c8dd'})
    Assert-Upd01ExactFields -Record $archiveProof.actualArchiveVerification -Expected ([ordered]@{
        Id='SRC-07';Status='PASS';Version=$lock.tag;Artifact=$lock.sourceArchive;Bytes=$lock.sourceArchiveBytes;HashVerified=$true;ExpectedHash=$lock.sha256
        SignatureHashAlgorithm=$lock.signatureHashAlgorithm;SourceUrl=$lock.checksumSource;SignerFingerprint=$lock.signerFingerprint;PrimaryFingerprint=$lock.primaryFingerprint})
    Assert-Upd01ExactFields -Record $sourceToolchain -Expected ([ordered]@{id='SRC-09';issue=53;status='PASS';tested_head='7d5018f41b1a369873c874bfb96418426063555d'})
    Assert-Upd01ExactFields -Record $sourceToolchain.actualUpstreamGoMetadata -Expected ([ordered]@{
        Id='SRC-09';Status='PASS';Stage='complete';Version=$lock.tag;Archive=$lock.sourceArchive;AuthenticatedDigest=$lock.sha256
        RequiredGoVersion=$lock.toolchain.requiredGoVersion;PinnedGoVersion=$lock.toolchain.goVersion;ExactReleaseCompilerVerified=$false;SourceFilesUnchanged=$true})
    Assert-Upd01ExactFields -Record $toolProof -Expected ([ordered]@{id='SRC-10';issue=54;status='PASS';tested_head='7aa56cdfe7b06ce32d7befdf5e201d252ee1841e'})
    Assert-Upd01ExactFields -Record $toolProof.actualGoLab -Expected ([ordered]@{
        Id='SRC-10';Status='PASS';Stage='complete';Asset=$lock.toolchain.archive;OfficialUrl=$lock.toolchain.url;ExpectedSha256=$lock.toolchain.sha256
        ActualSha256=$lock.toolchain.sha256;RequiredVersion=$lock.toolchain.requiredGoVersion;PinnedVersion=$lock.toolchain.goVersion;ActualVersion=$lock.toolchain.goVersion
        SourceDigest=$lock.sha256;Platform=$lock.target;VerifiedArchive=$true;SelectedVerifiedExecutable=$true;ParentPathRestored=$true;ProbeToolchain='local'
        CanBuild=$true;UnitLiveExit=0;NoBuild=$true;NoMachineInstall=$true;NoMachinePathChange=$true})
    return [pscustomobject][ordered]@{
        HistoricalOnly=$true;Tag=$lock.tag;Commit=$lock.commit;Archive=$lock.sourceArchive;SourceArchiveSHA256=$lock.sha256
        SourceArchiveBytes=$lock.sourceArchiveBytes;ChecksumSource=$lock.checksumSource;PrimaryFingerprint=$lock.primaryFingerprint
        OriginalSourceReferenceContentHash=$source.ReferenceContentHash;HistoricalOriginalUnchanged=$source.OriginalUnchanged
        Files=$source.Files;Directories=$source.Directories;Bytes=$source.Bytes
        RequiredGo=$lock.toolchain.requiredGoVersion;PinnedGo=$lock.toolchain.goVersion;ToolchainArchive=$lock.toolchain.archive
        ToolchainSHA256=$lock.toolchain.sha256;Target=$lock.target;HistoricalToolchainProbeVerified=$true
        SourceReportBlob=$pins['reports/src/SRC-13.json'].Blob;SourceJob=$unchanged.job_url;ArchiveReceiptBlob=$pins['reports/src/SRC-07.json'].Blob
        SourceToolchainReceiptBlob=$pins['reports/src/SRC-09.json'].Blob;ToolchainReceiptBlob=$pins['reports/src/SRC-10.json'].Blob;ToolchainJob=$toolProof.job_url
        LockGitBlob=$pins['config/upstream-lock.json'].Blob;NewSourceVerified=$false;NewToolchainVerified=$false;FreshlyRecheckedCurrentSource=$false
    }
}
function Get-Upd10AcceptedAssessment {
    # Read exact committed #227 evidence, not a caller-supplied assessment or
    # an assessment generated from synthetic should-build fixtures.
    $pins=Get-Upd10Pins
    $raw=Read-Upd10PinnedFile -RelativePath 'reports/upd/UPD-09.json'
    $report=ConvertFrom-Json -InputObject $raw -Depth 40 -ErrorAction Stop
    Assert-Upd01ExactFields -Record $report -Expected ([ordered]@{
        id='UPD-09';issue=227;status='PASS';tested_head='f711967be4de00dc603b9afbd57e9fba6da6a1e0'
        run_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52842156125'
        job_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52842156125/job/163578285765'
        artifact_id=18278223375;artifact_digest='sha256:9c17e6e5f51df752034897d8f57eb4a56bad1bb6b8dfbcd6ada9a580b7acedd3'})
    foreach($p in @('scripts/components/upd/UPD-09.ps1','tests/unit/UPD-09.Tests.ps1','docs/UPD-09-assessment.md')){
        $null=Read-Upd10PinnedFile -RelativePath $p
        $props=@($report.tested_blob_shas.PSObject.Properties | Where-Object {Test-Patch11ExactString -Actual $_.Name -Expected $p})
        if($props.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $props[0].Value -Expected $pins[$p].Blob)){throw 'UPD09 source/test/docs identity mismatch.'}
    }
    $meta=$report.actualVerifiedMetadata
    Assert-Upd01ExactFields -Record $meta -Expected ([ordered]@{
        Id='UPD-09';Status='PASS';OutputPairVerified=$true;ProtectedSentinelUnchanged=$true
        NoNetwork=$true;NoUserDataWrite=$true;NoBuild=$true;NoInstall=$true;NoExecutableRun=$true;NoScheduling=$true;NoReleasePublication=$true;RuntimeVerified=$false})
    $assessment=$meta.Assessment
    Assert-Upd01ExactFields -Record $assessment -Expected ([ordered]@{
        SchemaVersion=1;Id='UPD-09';EvidenceMode='ExactAcceptedHistoricalDependencies';Tag='v1.76.1'
        ReleaseURL='https://github.com/rclone/rclone/releases/tag/v1.76.1';Decision='hold';CandidateBuildRecommended=$false
        MappingStatus='PASS';RegressionGate='BLOCKED';VerifiedReproductions=0
        FreshLatestVerified=$false;UserInstalledStateVerified=$false;BuildAuthorized=$false;ReleaseAuthorized=$false
        AppliedPatch=$false;ReleasedFixVerified=$false;NoNetwork=$true;NoExecutableRun=$true;NoBuild=$true;NoInstall=$true
        NoScheduling=$true;NoReleasePublication=$true;RuntimeVerified=$false})
    $expectedReasons=@('HistoricalEvidenceOnly','NoNewerUpstreamVersion','RequiredRegressionEvidenceBlocked')
    if(@($assessment.ReasonCodes).Count -ne $expectedReasons.Count){throw 'Unexpected historical assessment reasons.'}
    for($i=0;$i -lt $expectedReasons.Count;$i++){
        if(-not (Test-Patch11ExactString -Actual $assessment.ReasonCodes[$i] -Expected $expectedReasons[$i])){throw 'Unexpected historical assessment reason.'}
    }
    $profiles=@($assessment.Profiles)
    $expectedProfiles=@('stock','core','plus')
    if($profiles.Count -ne 3){throw 'Historical assessment profile count mismatch.'}
    for($i=0;$i -lt $profiles.Count;$i++){
        Assert-Upd01ExactFields -Record $profiles[$i] -Expected ([ordered]@{
            Profile=$expectedProfiles[$i];CurrentUpstreamVersion='v1.76.1';Relation='Equal';Comparison=0;UpdateAvailable=$false})
    }
    $requirements=@($assessment.RequiredTests)
    if($requirements.Count -ne 6){throw 'Historical assessment requirement count mismatch.'}
    foreach($requirement in $requirements){
        Assert-Upd01ExactFields -Record $requirement -Expected ([ordered]@{
            Required=$true;ReproductionStatus='UNKNOWN';ExecutionStatus='BLOCKED'})
    }
    return [pscustomobject][ordered]@{
        HistoricalOnly=$true;Tag=$assessment.Tag;Decision=$assessment.Decision;ReasonCodes=$expectedReasons
        CandidateBuildRecommended=$false;BuildAuthorized=$false;ReleaseAuthorized=$false;RegressionGate=$assessment.RegressionGate
        VerifiedReproductions=$assessment.VerifiedReproductions;RequiredTestCount=$requirements.Count;FreshLatestVerified=$false
        ReportBlob=$pins['reports/upd/UPD-09.json'].Blob;TestedHead=$report.tested_head;Run=$report.run_url;Job=$report.job_url
        ArtifactId=$report.artifact_id;ArtifactDigest=$report.artifact_digest
    }
}
function Prepare-NewUpstreamSource {
    <#
    .SYNOPSIS
    Historical source preparation gate, not a downloader or updater. An
    actual newer official release and separately accepted should-build
    assessment are absent. No source/toolchain candidate or lock is created.
    The prior exact current-source proof is historical, not fresh current
    user/installation inspection, and must never be reused for a new tag.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowNull()][object]$RequestedTag,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots
    )
    $r=[ordered]@{Id='UPD-10';Status='BLOCKED';Stage='tag-input';ReasonCode='InvalidStableTag';RequestedTag=$null;RequestedTagSyntaxValid=$false;RequestedTagVerified=$false;
        NewSourceVerified=$false;NewToolchainVerified=$false;CandidateCreated=$false;CandidatePath=$null;CandidateLockCreated=$false;HistoricalBaseline=$null;Assessment=$null;Plan=$null;
        NoNetwork=$true;NoWrites=$true;NoSourceChanges=$true;NoExeChanges=$true;NoBuild=$true;NoExecution=$true;NoInstall=$true;NoScheduling=$true;NoReleasePublication=$true;
        UserMachineInspected=$false;RuntimeVerified=$false;Reason=$null}
    try{
        $requested=Get-Upd10RequestedTag -Value $RequestedTag
        $r.RequestedTag=$requested;$r.RequestedTagSyntaxValid=$true
        $r.Stage='scope';$r.ReasonCode='UnsafePrivateScope'
        $workspace=Resolve-Upd01PrivateWorkspace -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $repoRoot=Resolve-Build01Root -Root $script:Upd10RepoRoot
        if($workspace.StartsWith($repoRoot+'\',[StringComparison]::OrdinalIgnoreCase) -or $repoRoot.StartsWith($workspace+'\',[StringComparison]::OrdinalIgnoreCase) -or
            [string]::Equals($workspace,$repoRoot,[StringComparison]::OrdinalIgnoreCase)){throw 'Tracked repository cannot be candidate workspace.'}
        $r.Stage='historical-baseline';$r.ReasonCode='HistoricalBaselineUnverified'
        $baseline=Get-Upd10HistoricalBaseline
        $r.HistoricalBaseline=$baseline
        $r.Plan=Get-Upd10PreparationPlan -CurrentTag $baseline.Tag -RequestedTag $requested
        $r.Stage='assessment-gate';$r.ReasonCode='HistoricalAssessmentUnverified'
        $assessment=Get-Upd10AcceptedAssessment
        $r.Assessment=$assessment
        if(-not $r.Plan.RequestedVersionNewer){$r.ReasonCode='RequestedTagNotNewer'}
        elseif($assessment.Decision -ceq 'hold'){$r.ReasonCode='AssessmentHold'}
        else{$r.ReasonCode='NewReleaseAuthorizationMissing'}
        # This accepted historical implementation has no candidate creation
        # path by design. Even forged caller metadata cannot trigger action;
        # fresh independently reviewed future source/toolchain gates and
        # separately approved scope must be implemented and validated first.
        $r.Reason='No verified and approved newer upstream candidate. Source and toolchain preparation remain blocked.'
    }catch{$r.Reason='Source preparation refused; see Stage and ReasonCode. No candidate created or current source changed.'}
    return [pscustomobject]$r
}
