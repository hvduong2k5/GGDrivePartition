#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
if (-not (Get-Command Compare-ReleaseVersions -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BLOCKED: accepted UPD-03 comparator unavailable.' }
function Assert([bool]$Condition,[string]$Label) { if (-not $Condition) { throw ('AUTO-04 assertion failed: '+$Label) } }
function New-LatestFixture([string]$Tag='v1.10.0') {
    [pscustomobject][ordered]@{tag_name=$Tag;html_url="https://github.com/rclone/rclone/releases/tag/$Tag";prerelease=$false;draft=$false
        published_at='2026-02-01T00:00:00Z';checked_at='2026-02-01T00:05:00Z'}
}
function New-StateFixture([string]$Tag='v1.9.0',[string]$Result='PASS',[string]$ProfileName='core') {
    [pscustomobject][ordered]@{schemaVersion=1;tag=$Tag;commit=('a'*40);profile=$ProfileName;patchDigest=('b'*64);result=$Result;evaluatedAtUtc='2026-01-31T00:00:00Z'}
}
$cases=[Collections.Generic.List[object]]::new()
function Assert-Decision([string]$Label,[AllowNull()][object]$Latest,[AllowNull()][object]$State,[AllowNull()][object]$Commit,[AllowNull()][object]$ProfileName,[AllowNull()][object]$Digest,[string]$Decision,[string]$Status,[string]$Reason) {
    $beforeLatest=ConvertTo-Json -InputObject $Latest -Depth 10 -Compress
    $beforeState=ConvertTo-Json -InputObject $State -Depth 10 -Compress
    $r=Test-UnseenUpstreamRelease -Latest $Latest -State $State -LatestCommit $Commit -Profile $ProfileName -PatchDigest $Digest
    Assert ($r.Id -ceq 'AUTO-04' -and $r.Decision -ceq $Decision -and $r.Status -ceq $Status -and $r.Reason -ceq $Reason) $Label
    Assert ($r.NeedsEvaluation -eq ($Decision -ceq 'Evaluate') -and $r.AlreadyEvaluated -eq ($Decision -ceq 'AlreadyEvaluated') -and
        -not $r.RetryAuthorized -and -not $r.ProvenanceVerified -and -not $r.FreshObservationVerified -and
        $r.NoNetwork -and $r.NoStateWrite -and $r.NoBuild -and $r.NoInstall -and $r.NoScheduling -and $r.NoReleasePublication) "$Label no action"
    Assert ((ConvertTo-Json -InputObject $Latest -Depth 10 -Compress) -ceq $beforeLatest -and
        (ConvertTo-Json -InputObject $State -Depth 10 -Compress) -ceq $beforeState) "$Label unchanged inputs"
    $cases.Add([pscustomobject]@{Case=$Label;Status=$r.Status;Decision=$r.Decision;Reason=$r.Reason;Comparison=$r.Comparison;Relation=$r.Relation;SameCandidate=$r.SameCandidate;NeedsEvaluation=$r.NeedsEvaluation;AlreadyEvaluated=$r.AlreadyEvaluated})
    return $r
}
$commit='a'*40;$newCommit='c'*40;$patch='b'*64;$newPatch='d'*64
$r=Assert-Decision -Label 'numeric 1.9 to 1.10' -Latest (New-LatestFixture) -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Evaluate -Status PASS -Reason NewerStableTag
Assert ($r.Comparison -eq -1 -and $r.Relation -ceq 'Older' -and -not $r.SameCandidate) 'new numeric candidate'
foreach ($terminal in @('PASS','FAIL')) {
    $r=Assert-Decision -Label ("exact "+$terminal+' terminal') -Latest (New-LatestFixture -Tag 'v1.9.0') -State (New-StateFixture -Result $terminal) -Commit $commit -ProfileName core -Digest $patch -Decision AlreadyEvaluated -Status PASS -Reason ExactCandidateAlreadyTerminal
    Assert ($r.Comparison -eq 0 -and $r.SameCandidate -and $r.PreviousResult -ceq $terminal) 'same terminal identity'
    $r=Assert-Decision -Label ("changed digest after "+$terminal) -Latest (New-LatestFixture -Tag 'v1.9.0') -State (New-StateFixture -Result $terminal) -Commit $commit -ProfileName core -Digest $newPatch -Decision Evaluate -Status PASS -Reason DifferentReviewedPatchDigest
    Assert ($r.Comparison -eq 0 -and -not $r.SameCandidate -and -not $r.RetryAuthorized) 'distinct digest not retry'
}
$r=Assert-Decision -Label 'Plus independent known state' -Latest (New-LatestFixture -Tag 'v1.9.0') -State (New-StateFixture -ProfileName plus) -Commit $commit -ProfileName plus -Digest $patch -Decision AlreadyEvaluated -Status PASS -Reason ExactCandidateAlreadyTerminal
$r=Assert-Decision -Label 'numeric rollback 1.10 to 1.9' -Latest (New-LatestFixture -Tag 'v1.9.0') -State (New-StateFixture -Tag 'v1.10.0') -Commit $commit -ProfileName core -Digest $patch -Decision Reject -Status FAIL -Reason VersionRollback
Assert ($r.Comparison -eq 1 -and $r.Relation -ceq 'Newer') 'rollback numeric comparison'
$null=Assert-Decision -Label 'same stable tag rewritten commit' -Latest (New-LatestFixture -Tag 'v1.9.0') -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Reject -Status FAIL -Reason StableTagIdentityChanged

foreach ($terminal in @('SKIP','BLOCKED')) {
    $null=Assert-Decision -Label ("unresolved same "+$terminal) -Latest (New-LatestFixture -Tag 'v1.9.0') -State (New-StateFixture -Result $terminal) -Commit $commit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason PreviousEvaluationUnresolved
    $null=Assert-Decision -Label ("unresolved newer "+$terminal) -Latest (New-LatestFixture) -State (New-StateFixture -Result $terminal) -Commit $newCommit -ProfileName core -Digest $newPatch -Decision Hold -Status BLOCKED -Reason PreviousEvaluationUnresolved
}
$null=Assert-Decision -Label 'missing state unknown not unseen' -Latest (New-LatestFixture) -State $null -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownEvaluationState
$null=Assert-Decision -Label 'missing latest unknown' -Latest $null -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownLatestMetadata
$null=Assert-Decision -Label 'wrong profile state' -Latest (New-LatestFixture) -State (New-StateFixture -ProfileName plus) -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason StateProfileMismatch
foreach ($flag in @('prerelease','draft')) {
    $later=New-LatestFixture;$later.$flag=$true
    $null=Assert-Decision -Label ("explicit "+$flag) -Latest $later -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Reject -Status FAIL -Reason DraftOrPrerelease
}
foreach ($tag in @('v1.10.0-rc.1','v1.10.0-lite-plus','v1.10.0+build.1')) {
    $null=Assert-Decision -Label ("non-stable "+$tag) -Latest (New-LatestFixture -Tag $tag) -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Reject -Status FAIL -Reason NonStableUpstreamTag
}
foreach ($tag in @('v01.10.0','v1.10','V1.10.0',' v1.10.0','v1.10.0;command')) {
    $null=Assert-Decision -Label 'malformed stable syntax' -Latest (New-LatestFixture -Tag $tag) -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownLatestMetadata
}
$later=New-LatestFixture;$later.html_url='https://example.invalid/rclone/releases/tag/v1.10.0'
$null=Assert-Decision -Label 'wrong metadata host' -Latest $later -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownLatestMetadata
$later=New-LatestFixture;$later.prerelease='false'
$null=Assert-Decision -Label 'nonboolean draft status' -Latest $later -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownLatestMetadata
$later=New-LatestFixture;$later.checked_at='2026-01-01T00:00:00Z';$later.published_at='2025-12-30T00:00:00Z'
$null=Assert-Decision -Label 'latest older than state observation' -Latest $later -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason LatestObservationOlderThanState
$later=New-LatestFixture;$later.checked_at='2026-01-01T00:00:00Z'
$null=Assert-Decision -Label 'checked before publication' -Latest $later -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownLatestMetadata
foreach ($bad in @($null,'short',('A'*40),('0'*40),'abc;command')) {
    $null=Assert-Decision -Label 'invalid resolved commit' -Latest (New-LatestFixture) -State (New-StateFixture) -Commit $bad -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownCandidateIdentity
}
foreach ($bad in @($null,'short',('B'*64),('0'*64))) {
    $null=Assert-Decision -Label 'invalid reviewed patch digest' -Latest (New-LatestFixture) -State (New-StateFixture) -Commit $newCommit -ProfileName core -Digest $bad -Decision Hold -Status BLOCKED -Reason UnknownCandidateIdentity
}
foreach ($bad in @($null,'stock','Core',42)) {
    $null=Assert-Decision -Label 'invalid profile' -Latest (New-LatestFixture) -State (New-StateFixture) -Commit $newCommit -ProfileName $bad -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownCandidateIdentity
}
foreach ($field in @('schemaVersion','tag','commit','profile','patchDigest','result','evaluatedAtUtc')) {
    $bad=New-StateFixture
    $bad.PSObject.Properties.Remove($field)
    $null=Assert-Decision -Label ("missing state field "+$field) -Latest (New-LatestFixture) -State $bad -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownEvaluationState
}
$bad=New-StateFixture;$bad.result='Pending'
$null=Assert-Decision -Label 'unknown state result' -Latest (New-LatestFixture) -State $bad -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownEvaluationState
$bad=New-StateFixture;$bad.evaluatedAtUtc='2026-01-31T00:00:00+07:00'
$null=Assert-Decision -Label 'invalid state timezone' -Latest (New-LatestFixture) -State $bad -Commit $newCommit -ProfileName core -Digest $patch -Decision Hold -Status BLOCKED -Reason UnknownEvaluationState
# Independently verify exact accepted historical dependency pins in this
# ordinary Windows test ONLY. Public policy still performs no filesystem or
# network operations. These reports do not establish current real state,
# latest freshness, or permission for a retry/production workflow.
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/components/build/BUILD-01.ps1')
function Read-Auto04PinnedTestEvidence([string]$Path,[string]$Blob,[string]$SHA256,[int]$Bytes,[int]$LF) {
    $root=Resolve-Build01Root -Root $repo
    $parts=$Path.Split('/');$file=$root
    for ($i=0;$i -lt $parts.Count;$i++) { $file=Resolve-Patch02ExactChild -Parent $file -Name $parts[$i] -Directory ($i -lt $parts.Count-1) }
    if (-not (Test-PathWithinWorkspace -Path $file -WorkspaceRoot $root)) { throw 'Unsafe fixed dependency evidence path.' }
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($file,65536,5000)
    $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $Bytes -Newlines $LF -ExpectedBlob $Blob -ExpectedSHA256 $SHA256 -Kind $Path
    return [Text.UTF8Encoding]::new($false,$true).GetString($canonical)
}
$upstreamReport=ConvertFrom-Json -InputObject (Read-Auto04PinnedTestEvidence -Path 'reports/upd/UPD-03.json' -Blob 'c44bea940ffc5f7386d08e8093b67a3a780d2e4b' -SHA256 'ab9c4a6e0efcbba2128a15fb19e4fd7d4f62cf0c543b250ff457eb4ce5cc0590' -Bytes 18971 -LF 284) -AsHashtable -Depth 40
$null=Read-Auto04PinnedTestEvidence -Path 'scripts/components/upd/UPD-03.ps1' -Blob '42bacf2551e0073f9330e5f0e419f7ae282aafb9' -SHA256 'd8cb0272bdbb1cb1f26caa4b4f5d43d2cd3aaf8b426338560e107f1ba51a4381' -Bytes 6996 -LF 128
$null=Read-Auto04PinnedTestEvidence -Path 'tests/unit/UPD-03.Tests.ps1' -Blob '343f18114e78e7b0a44cc2889a2bca318408d025' -SHA256 'a688bf330ba20d4dc211cf8cb5115a270659cbd4413ef932166a4b1f94afcb0c' -Bytes 17793 -LF 165
Assert ($upstreamReport.id -ceq 'UPD-03' -and $upstreamReport.issue -eq 214 -and $upstreamReport.status -ceq 'PASS' -and
    $upstreamReport.tested_head -ceq 'cf97ca415a1e5525318fdd3c14bec2cbc22eec59' -and
    $upstreamReport.artifact_id -eq 18273619355 -and $upstreamReport.artifact_digest -ceq 'sha256:28761aa263c20b8c878befb38fe6405ebeb33b76fad250b7be1d8f9685396689' -and
    $upstreamReport.run_url -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52830195466' -and
    $upstreamReport.tested_blob_shas['scripts/components/upd/UPD-03.ps1'] -ceq '42bacf2551e0073f9330e5f0e419f7ae282aafb9' -and
    $upstreamReport.tested_blob_shas['tests/unit/UPD-03.Tests.ps1'] -ceq '343f18114e78e7b0a44cc2889a2bca318408d025') 'exact accepted UPD03 historical source evidence'
$meta=$upstreamReport.actualVerifiedMetadata
Assert ($meta.Id -ceq 'UPD-03' -and $meta.Status -ceq 'PASS' -and $meta.EvidenceMode -ceq 'ExactAcceptedHistoricalDependencies' -and $meta.Comparisons.Count -eq 3 -and
    $meta.SemanticFixtures.Count -eq 25 -and $meta.MalformedRefusals -eq 59 -and $meta.NoFreshInstalledStateClaim -and $meta.NoFreshLatestReleaseClaim -and
    $meta.NoNetwork -and $meta.NoWrites -and $meta.NoInstall -and $meta.NoBuild -and $meta.NoScheduling -and $meta.NoReleasePublication) 'UPD03 actual historical comparisons and no fresh claim'
foreach ($item in $meta.Comparisons) { Assert ($item.Comparison -eq 0 -and $item.Relation -ceq 'Equal' -and -not $item.UpdateAvailable -and $item.LatestStable) 'historical exact comparison stable/equal' }
$stateReport=ConvertFrom-Json -InputObject (Read-Auto04PinnedTestEvidence -Path 'reports/auto/AUTO-03.json' -Blob '91b2a7dba6ce84a1f6102d394ee686b5497cfd26' -SHA256 'bb09e8fe119e4759a4d625cc1ce8c76550a6a37291932c2b300b3a5d65a00251' -Bytes 2816 -LF 40) -AsHashtable -Depth 20
$null=Read-Auto04PinnedTestEvidence -Path 'scripts/components/auto/AUTO-03.ps1' -Blob '708cd27315c68e5115cd140b4d1da290721588c3' -SHA256 '0a8fa0c3a9f516b2fa2dabb97126669613ed40b4fb179444713d9e47f1eb0c39' -Bytes 9956 -LF 154
Assert ($stateReport.id -ceq 'AUTO-03' -and $stateReport.issue -eq 250 -and $stateReport.status -ceq 'PASS' -and $stateReport.syntheticBranch -ceq 'test/auto-03-state' -and
    $stateReport.tested_blob_shas['scripts/components/auto/AUTO-03.ps1'] -ceq '708cd27315c68e5115cd140b4d1da290721588c3' -and
    $stateReport.producer.run -eq 52763996545 -and $stateReport.producer.artifact -eq 18246277125 -and $stateReport.consumer.run -eq 52764582305 -and
    $stateReport.consumer.artifactId -eq 18246702055 -and $stateReport.consumer.producerRun -eq $stateReport.producer.run -and
    $stateReport.consumer.commit -cne $stateReport.producer.sourceCommit -and $stateReport.consumer.sha256 -ceq $stateReport.producer.sha256 -and
    $stateReport.consumer.sha256 -ceq '04d96696257762d97e9e3da285eaeb94bdc4623b27bd1d7b709b11ace562da39') 'exact accepted synthetic AUTO03 durable-state proof only'
$dep=[ordered]@{UPD03Report='c44bea940ffc5f7386d08e8093b67a3a780d2e4b';UPD03AcceptedMerge='6d50e2e1b992fa7fc92625690d41c72601616b50'
    UPD03FinalHead='eb648e600660b20fc9bb183b5510ef5825c8747b';UPD03FinalRun='52831395606';UPD03FinalJob='163541759018';UPD03FinalArtifactId='18274034880';UPD03FinalArtifactSHA256='afae770f34142d3b714c47e68ea54ae8bdffdedf2a171f9e6e13f0c4085c2930'
    AUTO03Report='91b2a7dba6ce84a1f6102d394ee686b5497cfd26';AUTO03SyntheticProducerRun='52763996545';AUTO03SyntheticConsumerRun='52764582305';NoProductionStateClaim=$true;NoFreshLatestClaim=$true}
Write-Output ('ACTUAL AUTO-04 DEPENDENCY PINS: '+(ConvertTo-Json -InputObject $dep -Compress))
Write-Output ('ACTUAL AUTO-04 POLICY FIXTURES: '+(ConvertTo-Json -InputObject ([ordered]@{Id='AUTO-04';Status='PASS';CaseCount=$cases.Count;Cases=$cases.ToArray();NoNetwork=$true;NoStateWrite=$true;NoScheduling=$true;NoBuild=$true;NoInstall=$true;NoReleasePublication=$true;SyntheticInputsOnly=$true;NoFreshLatestClaim=$true}) -Depth 6 -Compress))
