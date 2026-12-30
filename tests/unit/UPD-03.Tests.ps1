#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'UPD-03 Windows CI required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
if(-not (Get-Command Compare-ReleaseVersions -CommandType Function -ErrorAction SilentlyContinue)){throw 'Update facade missing UPD-03.'}
function Assert-Upd03Test([bool]$Condition,[string]$Label){if(-not $Condition){throw ('UPD-03 assertion failed: '+$Label)}}
function Assert-Upd03NoSideEffects([object]$Result){
    Assert-Upd03Test ($Result.NoNetwork -and $Result.NoWrites -and $Result.NoBuild -and $Result.NoInstall -and $Result.NoScheduling -and
        $Result.NoReleasePublication -and -not $Result.RuntimeVerified -and -not $Result.ProvenanceVerified) 'pure comparator no action or provenance claim'
}
$fixtureCases=[Collections.Generic.List[object]]::new()
function Test-Upd03Order([string]$Label,[string]$Current,[string]$Latest,[int]$Order,[bool]$Update,[bool]$Stable){
    $result=Compare-ReleaseVersions -Current $Current -Latest $Latest
    $relation=if($Order -lt 0){'Older'}elseif($Order -gt 0){'Newer'}else{'Equal'}
    Assert-Upd03Test ($result.Status -ceq 'PASS' -and $result.Stage -ceq 'complete' -and $result.Comparison -eq $Order -and
        $result.Relation -ceq $relation -and $result.UpdateAvailable -eq $Update -and $result.StableUpdateEligible -eq $Update -and $result.LatestStable -eq $Stable -and $null -eq $result.Reason) $Label
    Assert-Upd03NoSideEffects $result
    $fixtureCases.Add([pscustomobject]@{Case=$Label;Comparison=$result.Comparison;Relation=$result.Relation;Update=$result.UpdateAvailable;LatestStable=$result.LatestStable})
    return $result
}
$null=Test-Upd03Order 'numeric-minor-9-before-10' 'v1.9.0' 'v1.10.0' -1 $true $true
$null=Test-Upd03Order 'numeric-major' '2.0.0' '10.0.0' -1 $true $true
$null=Test-Upd03Order 'numeric-patch' 'v1.9.9' 'v1.9.10' -1 $true $true
$null=Test-Upd03Order 'equal' 'rclone v1.76.1' 'v1.76.1' 0 $false $true
$null=Test-Upd03Order 'latest-older' 'v1.10.0' 'v1.9.0' 1 $false $true
$null=Test-Upd03Order 'large-numeric-no-overflow' 'v9999999999999999999999999999999999.0.0' 'v10000000000000000000000000000000000.0.0' -1 $true $true
$null=Test-Upd03Order 'pre-release-before-final' 'v1.76.1-rc.12' 'v1.76.1' -1 $true $true
$null=Test-Upd03Order 'stable-above-prerelease' 'v1.76.1' 'v1.76.1-rc.1' 1 $false $false
$null=Test-Upd03Order 'higher-prerelease-not-update' 'v1.76.1' 'v1.77.0-beta.1' -1 $false $false
$null=Test-Upd03Order 'numeric-prerelease' 'v1.76.1-beta.9' 'v1.76.1-beta.10' -1 $false $false
$null=Test-Upd03Order 'large-prerelease-numeric' 'v1.76.1-999999999999999999999' 'v1.76.1-1000000000000000000000' -1 $false $false
$null=Test-Upd03Order 'numeric-below-alpha' 'v1.76.1-9' 'v1.76.1-alpha' -1 $false $false
$null=Test-Upd03Order 'ordinal-case-sensitive-alpha' 'v1.76.1-Beta' 'v1.76.1-beta' -1 $false $false
$null=Test-Upd03Order 'prerelease-prefix-count' 'v1.76.1-alpha' 'v1.76.1-alpha.1' -1 $false $false
$null=Test-Upd03Order 'pre-release-equal' 'v1.76.1-beta.01a' 'v1.76.1-beta.01a' 0 $false $false
$null=Test-Upd03Order 'build-metadata-ignored' 'v1.76.1+build.001' 'v1.76.1+sha.456' 0 $false $true
$plus=Test-Upd03Order 'custom-plus-same-upstream-stable' 'rclone v1.76.1-lite-plus' 'v1.76.1' 0 $false $true
Assert-Upd03Test ($plus.Current.CustomSuffix -ceq '-lite-plus' -and $plus.Current.UpstreamVersion -ceq 'v1.76.1' -and -not $plus.Current.IsPrerelease) 'custom Plus packaging not upstream prerelease'
$core=Test-Upd03Order 'custom-core-older' 'v1.9.0-lite-core' 'v1.10.0' -1 $true $true
Assert-Upd03Test ($core.Current.CustomSuffix -ceq '-lite-core' -and $core.Current.UpstreamVersion -ceq 'v1.9.0') 'custom Core stripped'
$pre=Test-Upd03Order 'custom-plus-upstream-prerelease' 'v1.76.1-beta.2-lite-plus+fixture.001' 'v1.76.1' -1 $true $true
Assert-Upd03Test ($pre.Current.CustomSuffix -ceq '-lite-plus' -and $pre.Current.Prerelease -ceq 'beta.2' -and
    $pre.Current.UpstreamVersion -ceq 'v1.76.1-beta.2' -and $pre.Current.BuildMetadata -ceq 'fixture.001') 'upstream prerelease/custom/metadata separately parsed'
$semverOrder=@('alpha','alpha.1','alpha.beta','beta','beta.2','beta.11','rc.1')
for($i=0;$i -lt $semverOrder.Count-1;$i++){
    $null=Test-Upd03Order ('semver-sequence-'+$i) ('v1.0.0-'+$semverOrder[$i]) ('v1.0.0-'+$semverOrder[$i+1]) -1 $false $false
}
$invalidCount=0
foreach($invalid in @($null,42,@{Version='v1.76.1'},'','v1.9','v1.9.0.1','v01.9.0','v1.09.0','v1.9.00','v1.9.0-01','v1.9.0-alpha.01',
    'v1.9.0-','v1.9.0-alpha..1','v1.9.0+','v1.9.0+foo..bar','V1.9.0','v1.9.0 ',' v1.9.0','v1.9.0;command',
    'v1.9.0-lite-unknown','v1.9.0-LITE-CORE','v1.9.0-lite-core-lite-plus','v1.9.0-lite-core.beta',
    ('v1.9.0'+[char]0),('v1.9.0'+[char]10),('v1.9.0'+[char]0x202E),('v1.9.0-beta'+[char]0x00e9),('v'+('9'*220)+'.0.0'))){
    foreach($side in @('Current','Latest')){
        $result=if($side -ceq 'Current'){Compare-ReleaseVersions -Current $invalid -Latest 'v1.10.0'}else{Compare-ReleaseVersions -Current 'v1.9.0' -Latest $invalid}
        Assert-Upd03Test ($result.Status -ceq 'BLOCKED' -and $null -eq $result.Comparison -and $null -eq $result.Relation -and
            -not $result.UpdateAvailable -and -not $result.StableUpdateEligible -and $null -eq $result.Current -and $null -eq $result.Latest) 'malformed input refused no payload'
        Assert-Upd03NoSideEffects $result
        $invalidCount++
    }
}
foreach($customLatest in @('v1.76.1-lite-core','v1.76.1-lite-plus','v1.76.1-beta.2-lite-plus')){
    $result=Compare-ReleaseVersions -Current 'v1.70.0' -Latest $customLatest
    Assert-Upd03Test ($result.Status -ceq 'BLOCKED' -and $result.Stage -ceq 'latest-input' -and -not $result.UpdateAvailable) 'latest custom package refused'
    $invalidCount++
}
Write-Host ('UPD-03 fixture PASS '+(ConvertTo-Json -InputObject ([ordered]@{Cases=$fixtureCases.ToArray();MalformedRefusals=$invalidCount}) -Depth 5 -Compress))
function Test-Upd03OwningBranch {
    param([AllowNull()][string]$EventName,[AllowNull()][string]$HeadRef,[AllowNull()][string]$RefName)
    # For pull_request, GITHUB_REF_NAME is the merge ref (e.g. 347/merge),
    # not the reviewed task branch. Use GITHUB_HEAD_REF, never fall back
    # from a missing or malformed PR head to another unverified ref.
    $taskBranch=if($EventName -ceq 'pull_request'){$HeadRef}else{$RefName}
    return ($taskBranch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $taskBranch -cmatch '-214(?:-|\z)')
}
Assert-Upd03Test (Test-Upd03OwningBranch -EventName 'pull_request' -HeadRef 'batch/20261230-214-252' -RefName '347/merge') 'owning PR head ref resolves actual dependency evidence'
Assert-Upd03Test (-not (Test-Upd03OwningBranch -EventName 'pull_request' -HeadRef 'batch/20261230-213' -RefName 'batch/20261230-214')) 'non-owning PR cannot fall back to ref name'
Assert-Upd03Test (-not (Test-Upd03OwningBranch -EventName 'pull_request' -HeadRef '' -RefName 'batch/20261230-214')) 'missing PR head fails closed'
Assert-Upd03Test (-not (Test-Upd03OwningBranch -EventName 'pull_request' -HeadRef 'other/batch/20261230-214' -RefName '347/merge')) 'unanchored PR branch refused'
Assert-Upd03Test (-not (Test-Upd03OwningBranch -EventName 'pull_request' -HeadRef 'batch/20261230-2140' -RefName '347/merge')) 'non-exact task token refused'
Assert-Upd03Test (Test-Upd03OwningBranch -EventName 'push' -HeadRef '' -RefName 'batch/20261230-214') 'ordinary non-PR exact branch'
$owned=$Live -or (Test-Upd03OwningBranch -EventName $env:GITHUB_EVENT_NAME -HeadRef $env:GITHUB_HEAD_REF -RefName $env:GITHUB_REF_NAME)
if(-not $owned){Write-Host 'UPD-03 actual dependency evidence not requested.';exit 0}
# The dependency evidence is historical and exact, not a new latest release
# API check nor user-PC inspection. Only known tracked report/source/tests
# under the safe checkout are read. Actual input version strings come from
# accepted dependency receipts; the production comparator remains pure.
function Read-Upd03TestPinnedRepoFile {
    param([string]$Path,[string]$Blob,[string]$SHA256,[int]$Bytes,[int]$LF)
    $root=Resolve-Build01Root -Root $repo
    $parts=$Path.Split('/');$file=$root
    for($i=0;$i -lt $parts.Count;$i++){$file=Resolve-Patch02ExactChild -Parent $file -Name $parts[$i] -Directory ($i -lt $parts.Count-1)}
    if(-not (Test-PathWithinWorkspace -Path $file -WorkspaceRoot $root)){throw 'Unsafe dependency evidence file.'}
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($file,131072,5000)
    $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $Bytes -Newlines $LF -ExpectedBlob $Blob -ExpectedSHA256 $SHA256 -Kind $Path
    return [Text.UTF8Encoding]::new($false,$true).GetString($canonical)
}
$latestProof=ConvertFrom-Json -InputObject (Read-Upd03TestPinnedRepoFile -Path 'reports/upd/UPD-02.json' -Blob '9c1973d9725ab67d3a6a51df0a673d91d4009280' -SHA256 '8d5faf62a1f311aa6130672f679eb050099bb9403963572f4f2e2c323efd00e7' -Bytes 1703 -LF 34) -Depth 24
$null=Read-Upd03TestPinnedRepoFile -Path 'scripts/components/upd/UPD-02.ps1' -Blob 'db5cf8f94a50485595d385321defe97fdc797b82' -SHA256 'b05c6d47967bb9ff8c08fa6413aca8766c56316899aa217994b91eea415a0a08' -Bytes 4275 -LF 80
$null=Read-Upd03TestPinnedRepoFile -Path 'tests/unit/UPD-02.Tests.ps1' -Blob '4aa452143d7d42c7e06f542eb63a9c9849f293de' -SHA256 'ca742f02b01ab00712210e10ded96dedfdca7100c585220baa658cf052b73780' -Bytes 5451 -LF 82
Assert-Upd03Test ($latestProof.id -ceq 'UPD-02' -and $latestProof.issue -eq 212 -and $latestProof.status -ceq 'PASS' -and
    $latestProof.source_head -ceq 'fb10cb56d7b5d461c085c3a9e8815e8ecc1f78ca' -and
    $latestProof.tested_blob_shas.'scripts/components/upd/UPD-02.ps1' -ceq 'db5cf8f94a50485595d385321defe97fdc797b82' -and
    $latestProof.tested_blob_shas.'tests/unit/UPD-02.Tests.ps1' -ceq '4aa452143d7d42c7e06f542eb63a9c9849f293de' -and
    $latestProof.job -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52722098383/job/163170209703' -and
    $latestProof.liveRelease.tag_name -ceq 'v1.76.1' -and $latestProof.liveRelease.html_url -ceq 'https://github.com/rclone/rclone/releases/tag/v1.76.1') 'accepted historical actual latest stable release'
$currentProof=ConvertFrom-Json -InputObject (Read-Upd03TestPinnedRepoFile -Path 'reports/upd/UPD-01.json' -Blob '1764cffa8766b82c2eb45ac85991ddd3669d572e' -SHA256 'a6473fdcf3dc652c01c9339cc4dd30f52fe56b74c529cd545b03215e7f86eb52' -Bytes 13806 -LF 297) -Depth 36
$null=Read-Upd03TestPinnedRepoFile -Path 'scripts/components/upd/UPD-01.ps1' -Blob '891698041f413b374cbf217ac56326cbac331d29' -SHA256 'cadf8beeb2f2d36c5233d80c2cf15204c0f937243b3b1853d03b5b848c61bce5' -Bytes 21992 -LF 258
$null=Read-Upd03TestPinnedRepoFile -Path 'tests/unit/UPD-01.Tests.ps1' -Blob 'bb22714a3397e35132a0c10f5d32e813113f0ac7' -SHA256 'cc2a9a84b4d8fb7943dde0d59116dca565b49a34daf731befb0c80eb6df5350e' -Bytes 14123 -LF 168
Assert-Upd03Test ($currentProof.id -ceq 'UPD-01' -and $currentProof.issue -eq 210 -and $currentProof.status -ceq 'PASS' -and
    $currentProof.tested_head -ceq '3b8b9def9387170600eb4e9b3058536756f088d6' -and
    $currentProof.tested_blob_shas.'scripts/components/upd/UPD-01.ps1' -ceq '891698041f413b374cbf217ac56326cbac331d29' -and
    $currentProof.tested_blob_shas.'tests/unit/UPD-01.Tests.ps1' -ceq 'bb22714a3397e35132a0c10f5d32e813113f0ac7' -and
    $currentProof.manualLab.task -ceq '099-174-210' -and $currentProof.manualLab.run_url -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52826976605' -and
    $currentProof.manualLab.job_url -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52826976605/job/163526735372' -and
    $currentProof.manualLab.artifact.id -eq 18271931941 -and $currentProof.manualLab.dispatchMain -ceq '56b1871245c77f1fd9dd9bae1149110fe84289fc') 'exact accepted actual UPD-01 private artifact version report'
$actual=$currentProof.actualVerifiedMetadata
Assert-Upd03Test ($actual.Id -ceq 'UPD-01' -and $actual.Status -ceq 'PASS' -and $actual.EvidenceMode -ceq 'ApprovedRetainedArtifactLab' -and
    $actual.ArtifactTask -ceq '099-174-210' -and $actual.ReviewedHead -ceq $currentProof.tested_head -and $actual.ReviewedBranch -ceq 'batch/20261230-099-174-210' -and
    $actual.ManualRunId -ceq '52826976605' -and $actual.DispatchHead -ceq $currentProof.manualLab.dispatchMain -and
    $actual.ActualAcceptedEXEHashIdentified -is [bool] -and $actual.ActualAcceptedEXEHashIdentified -and $actual.ActualAcceptedEXEReceipts.Count -eq 3 -and
    $actual.NoArtifactProvisioning -and $actual.NoExecutableRun -and $actual.NoUserMachineInspection -and $actual.NoRealInstall -and $actual.NoBuild -and
    $actual.NoRemoteCommand -and -not $actual.RuntimeVerified) 'actual three physical retained artifact receipts, not user installed state'
Assert-Upd03Test ($actual.AbsentExecutable.Status -ceq 'SKIP' -and -not $actual.AbsentExecutable.InstalledVersionVerified -and $null -eq $actual.AbsentExecutable.FullVersion -and
    $actual.ManifestOnly.Status -ceq 'SKIP' -and -not $actual.ManifestOnly.InstalledVersionVerified -and $null -eq $actual.ManifestOnly.FullVersion) 'absent executable and manifest-only did not assert installed version'
$comparisons=[Collections.Generic.List[object]]::new()
foreach($name in @('stock','core','plus')){
    $matching=@($actual.ActualAcceptedEXEReceipts | Where-Object {Test-Patch11ExactString -Actual $_.Profile -Expected $name})
    Assert-Upd03Test ($matching.Count -eq 1) 'unique exact physical profile receipt'
    $row=$matching[0]
    $pin=Get-Build08ReviewedPin -Profile $name
    $expectedSuffix=if($name -ceq 'core'){'-lite-core'}elseif($name -ceq 'plus'){'-lite-plus'}else{''}
    Assert-Upd03Test ($row.Id -ceq 'UPD-01' -and $row.Status -ceq 'PASS' -and $row.Stage -ceq 'complete' -and $row.Scope -ceq 'ExplicitPrivateLabOnly' -and
        $row.ExecutablePresent -and $row.InstalledVersionVerified -and $row.Installed -and -not $row.UserMachineInspected -and -not $row.ExecutableExecuted -and
        $row.NoUserConfig -and $row.NoRemoteCommand -and $row.NoInstall -and $row.NoBuild -and $row.NoWrites -and -not $row.RuntimeVerified -and
        (Test-Patch11ExactString -Actual $row.Artifact -Expected $pin.Artifact) -and $row.ArtifactBytes -eq $pin.Bytes -and
        (Test-Patch11ExactString -Actual $row.ArtifactSHA256 -Expected $pin.Sha256) -and (Test-Patch11ExactString -Actual $row.VersionLine -Expected $pin.Version) -and
        (Test-Patch11ExactString -Actual $row.UpstreamVersion -Expected 'v1.76.1') -and (Test-Patch11ExactString -Actual $row.CustomSuffix -Expected $expectedSuffix) -and
        (Test-Patch11ExactString -Actual $row.FullVersion -Expected ('v1.76.1'+$expectedSuffix))) 'exact physical hash and prior observed version'
    $result=Compare-ReleaseVersions -Current $row.FullVersion -Latest $latestProof.liveRelease.tag_name
    Assert-Upd03Test ($result.Status -ceq 'PASS' -and $result.Stage -ceq 'complete' -and $result.Comparison -eq 0 -and $result.Relation -ceq 'Equal' -and
        -not $result.UpdateAvailable -and -not $result.StableUpdateEligible -and $result.LatestStable -and
        (Test-Patch11ExactString -Actual $result.Current.UpstreamVersion -Expected $row.UpstreamVersion) -and
        (Test-Patch11ExactString -Actual $result.Current.CustomSuffix -Expected $expectedSuffix) -and
        (Test-Patch11ExactString -Actual $result.Latest.UpstreamVersion -Expected $latestProof.liveRelease.tag_name)) 'real accepted version comparison equals historical stable latest'
    Assert-Upd03NoSideEffects $result
    $comparisons.Add([pscustomobject]@{Profile=$name;CurrentFullVersion=$row.FullVersion;CurrentUpstreamVersion=$row.UpstreamVersion;CurrentCustomSuffix=$row.CustomSuffix;
        ArtifactSHA256=$row.ArtifactSHA256;ArtifactBytes=$row.ArtifactBytes;LatestUpstreamVersion=$latestProof.liveRelease.tag_name;
        Comparison=$result.Comparison;Relation=$result.Relation;UpdateAvailable=$result.UpdateAvailable;LatestStable=$result.LatestStable})
}
$evidence=[ordered]@{Id='UPD-03';Status='PASS';EvidenceMode='ExactAcceptedHistoricalDependencies';CurrentEvidenceBlob='1764cffa8766b82c2eb45ac85991ddd3669d572e';
    CurrentManualRun=$currentProof.manualLab.run_url;CurrentReceiptScope='ExplicitPrivateLabOnly';
    CurrentAcceptedMerge='1437b78d7fb52b6eb72789581cd4114649933116';CurrentFinalHead='7a9dc14c8f5aaa2dd57e27ddde4eb9d1b4896e86';
    CurrentFinalManualRun='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52827928916';CurrentFinalManualJob='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52827928916/job/163529969054';
    CurrentFinalManualArtifactId=18272686469;CurrentFinalManualArtifactDigest='sha256:7e6f868cd10bd1768a478a590ff964ec9fb76882f9e643c058455ccf2b523677';
    CurrentFinalOrdinaryRun='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52827828663';CurrentFinalOrdinaryJob='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52827828663/job/163529612592';
    CurrentFinalOrdinaryArtifactId=18271354178;CurrentFinalOrdinaryArtifactDigest='sha256:6f6714bad490d34351bf6f8e587ba25f8fc0666613b140df5b3bb636c8b10ef5';LatestEvidenceBlob='9c1973d9725ab67d3a6a51df0a673d91d4009280';
    LatestHistoricalJob=$latestProof.job;LatestHistoricalCheckedAt=$latestProof.liveRelease.checked_at;Comparisons=$comparisons.ToArray();MalformedRefusals=$invalidCount;
    SemanticFixtures=$fixtureCases.ToArray();NoFreshInstalledStateClaim=$true;NoFreshLatestReleaseClaim=$true;NoNetwork=$true;NoWrites=$true;NoInstall=$true;
    NoBuild=$true;NoScheduling=$true;NoReleasePublication=$true;RuntimeVerified=$false}
Write-Host ('UPD-03 ACTUAL RESULT '+(ConvertTo-Json -InputObject $evidence -Depth 8 -Compress))
