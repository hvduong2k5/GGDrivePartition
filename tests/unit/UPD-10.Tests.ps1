#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'UPD-10 Windows private lab required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
if(-not (Get-Command Prepare-NewUpstreamSource -CommandType Function -ErrorAction SilentlyContinue)){throw 'Update facade missing UPD-10.'}
function Assert-Upd10Test([bool]$Condition,[string]$Label){if(-not $Condition){throw ('UPD-10 assertion failed: '+$Label)}}
$syntheticPlan=Get-Upd10PreparationPlan -CurrentTag 'v1.9.0' -RequestedTag 'v1.10.0'
Assert-Upd10Test ($syntheticPlan.RequestedVersionNewer -and $syntheticPlan.PlanOnly -and -not $syntheticPlan.Authorized -and -not $syntheticPlan.RequestedTagVerified -and
    -not $syntheticPlan.CandidateCreated -and $syntheticPlan.RelativeCandidatePath -ceq 'upstream/v1.10.0' -and $syntheticPlan.RequiredFutureChecks.Count -eq 7) 'synthetic newer plan only, no actual tag/source/toolchain verified'
foreach($version in @('v1.8.0','v1.9.0')){
    $plan=Get-Upd10PreparationPlan -CurrentTag 'v1.9.0' -RequestedTag $version
    Assert-Upd10Test (-not $plan.RequestedVersionNewer -and $null -eq $plan.RelativeCandidatePath -and -not $plan.Authorized -and -not $plan.CandidateCreated) 'older/equal tags no candidate path'
}
$malformedCount=0
foreach($invalid in @($null,42,@{tag='v1.77.0'},'','1.77.0','V1.77.0','v01.77.0','v1.077.0','v1.77.00','v1.77','v1.77.0-beta.1','v1.77.0-lite-plus',
    'v1.77.0+build','v1.77.0 ','../v1.77.0','v1.77.0/../current','v1.77.0:stream','https://github.com/rclone/rclone/releases/tag/v1.77.0',
    ('v1.77.0'+[char]0),('v1.77.0'+[char]10),('v1.77.0'+[char]0x202e),('v'+('1'*90)+'.0.0'))){
    $denied=$false;try{$null=Get-Upd10RequestedTag -Value $invalid}catch{$denied=$true}
    Assert-Upd10Test $denied 'malformed or nonstable tag refused'
    $malformedCount++
}
Write-Host ('UPD-10 pure plan/tag fixtures PASS; malformed refusals='+$malformedCount+'; no real candidate prepared.')
$branch=if($env:GITHUB_EVENT_NAME -ceq 'pull_request'){$env:GITHUB_HEAD_REF}else{$env:GITHUB_REF_NAME}
$owned=$Live -or ($branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-229(?:-|\z)')
if(-not $owned){Write-Host 'UPD-10 actual historical evidence not requested; preparation remains unverified.';exit 0}
# Exact accepted #227 is pinned before the owning historical
# test is run. No genuine fresh newer candidate or live source/toolchain
# operation is authorized. This script verifies the blocked contract only.
$assessment=Get-Upd10AcceptedAssessment
Assert-Upd10Test ($assessment.Decision -ceq 'hold' -and $assessment.Tag -ceq 'v1.76.1' -and -not $assessment.CandidateBuildRecommended -and
    -not $assessment.BuildAuthorized -and -not $assessment.ReleaseAuthorized -and $assessment.RegressionGate -ceq 'BLOCKED' -and
    $assessment.VerifiedReproductions -eq 0 -and $assessment.HistoricalOnly -and -not $assessment.FreshLatestVerified -and $assessment.RequiredTestCount -eq 6 -and
    $assessment.ReportBlob -ceq '8fc3985d1b33a13b2c162d0ed4f77b0c21950f2f') 'accepted historical HOLD, no approved candidate'
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-UPD10-'+[guid]::NewGuid().ToString('N')))).FullName
try{
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    # These are ordinary synthetic sentinels in our private workspace only,
    # not actual current source, official archive, verified tool or EXE.
    $sourceDir=[IO.Directory]::CreateDirectory((Join-Path $workspace 'upstream/v1.76.1')).FullName
    $sourceSentinel=Join-Path $sourceDir 'fixture-current-source.txt'
    $exeSentinel=Join-Path $workspace 'dist/rclone-lite-plus.exe'
    $protectedSentinel=Join-Path $protected 'fixture-protected.txt'
    foreach($item in @($sourceSentinel,$exeSentinel,$protectedSentinel)){
        [IO.File]::WriteAllText($item,'synthetic fixture, never execute or modify',[Text.UTF8Encoding]::new($false))
    }
    $originalSHA=(Get-FileHash -LiteralPath $sourceSentinel -Algorithm SHA256).Hash
    $exeSHA=(Get-FileHash -LiteralPath $exeSentinel -Algorithm SHA256).Hash
    $protectedSHA=(Get-FileHash -LiteralPath $protectedSentinel -Algorithm SHA256).Hash
    $initialPaths=@([IO.Directory]::EnumerateFileSystemEntries($workspace,'*',[IO.SearchOption]::AllDirectories)|Sort-Object)
    $inputs=@{WorkspaceRoot=$workspace;LabRoot=$lab;ProtectedRoots=@($protected)}
    $rows=[Collections.Generic.List[object]]::new()
    foreach($case in @(
        @{Tag='v1.76.1';Reason='RequestedTagNotNewer';Newer=$false},
        @{Tag='v1.75.0';Reason='RequestedTagNotNewer';Newer=$false},
        @{Tag='v1.76.2';Reason='AssessmentHold';Newer=$true}
    )){
        $receipt=Prepare-NewUpstreamSource @inputs -RequestedTag $case.Tag
        Assert-Upd10Test ($receipt.Status -ceq 'BLOCKED' -and $receipt.Stage -ceq 'assessment-gate' -and $receipt.ReasonCode -ceq $case.Reason -and
            $receipt.RequestedTagSyntaxValid -and $receipt.RequestedTag -ceq $case.Tag -and $receipt.Plan.RequestedVersionNewer -eq $case.Newer -and
            -not $receipt.RequestedTagVerified -and -not $receipt.NewSourceVerified -and -not $receipt.NewToolchainVerified -and -not $receipt.CandidateCreated -and
            $null -eq $receipt.CandidatePath -and -not $receipt.CandidateLockCreated -and $receipt.Plan.PlanOnly -and -not $receipt.Plan.Authorized) ('actual blocked candidate decision '+$case.Reason+' at '+$receipt.Stage+'/'+$receipt.ReasonCode)
        Assert-Upd10Test ($receipt.NoNetwork -and $receipt.NoWrites -and $receipt.NoSourceChanges -and $receipt.NoExeChanges -and $receipt.NoBuild -and $receipt.NoExecution -and
            $receipt.NoInstall -and $receipt.NoScheduling -and $receipt.NoReleasePublication -and -not $receipt.UserMachineInspected -and -not $receipt.RuntimeVerified) 'no source preparation side effects'
        $historical=$receipt.HistoricalBaseline
        Assert-Upd10Test ($historical.HistoricalOnly -and $historical.Tag -ceq 'v1.76.1' -and $historical.Commit -ceq '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -and
            $historical.SourceArchiveSHA256 -ceq '94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2' -and $historical.HistoricalOriginalUnchanged -and
            $historical.PinnedGo -ceq '1.27.5' -and $historical.RequiredGo -ceq '1.26.0' -and $historical.ToolchainSHA256 -ceq 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847' -and
            $historical.HistoricalToolchainProbeVerified -and -not $historical.NewSourceVerified -and -not $historical.NewToolchainVerified -and
            -not $historical.FreshlyRecheckedCurrentSource) 'exact historical source and Go receipts, no transfer to new tag'
        $rows.Add($receipt)
    }
    $bad=Prepare-NewUpstreamSource @inputs -RequestedTag ('v1.77.0'+[char]0)
    Assert-Upd10Test ($bad.Status -ceq 'BLOCKED' -and $bad.Stage -ceq 'tag-input' -and -not $bad.RequestedTagSyntaxValid -and $null -eq $bad.RequestedTag -and $null -eq $bad.HistoricalBaseline) 'malformed public tag refused before scope/evidence'
    $badScope=Prepare-NewUpstreamSource -RequestedTag 'v1.76.2' -WorkspaceRoot $protected -LabRoot $lab -ProtectedRoots @($protected)
    Assert-Upd10Test ($badScope.Status -ceq 'BLOCKED' -and $badScope.Stage -ceq 'scope' -and $null -eq $badScope.HistoricalBaseline -and -not $badScope.CandidateCreated) 'outside private workspace refused'
    $finalPaths=@([IO.Directory]::EnumerateFileSystemEntries($workspace,'*',[IO.SearchOption]::AllDirectories)|Sort-Object)
    Assert-Upd10Test ($initialPaths.Count -eq $finalPaths.Count -and @(Compare-Object -ReferenceObject $initialPaths -DifferenceObject $finalPaths -CaseSensitive).Count -eq 0) 'no files or directories added'
    Assert-Upd10Test (-not [IO.Directory]::Exists((Join-Path $workspace 'upstream/v1.76.2')) -and
        (Get-FileHash -LiteralPath $sourceSentinel -Algorithm SHA256).Hash -ceq $originalSHA -and
        (Get-FileHash -LiteralPath $exeSentinel -Algorithm SHA256).Hash -ceq $exeSHA -and
        (Get-FileHash -LiteralPath $protectedSentinel -Algorithm SHA256).Hash -ceq $protectedSHA) 'no candidate path, current synthetic source, EXE and protected sentinel unchanged'
    $proof=[ordered]@{Id='UPD-10';Status='BLOCKED';GateTestStatus='PASS';NewCandidateAcceptance='BLOCKED';ReasonCode='NoVerifiedApprovedNewerCandidate';
        Assessment=$assessment;HistoricalBaseline=$rows[0].HistoricalBaseline;Requests=@($rows|ForEach-Object {[pscustomobject]@{RequestedTag=$_.RequestedTag;Status=$_.Status;ReasonCode=$_.ReasonCode;NewerSyntaxOnly=$_.Plan.RequestedVersionNewer;CandidateCreated=$_.CandidateCreated}});
        NewTagVerified=$false;NewSourceVerified=$false;NewToolchainVerified=$false;CandidateCreated=$false;NoNewPaths=$true;SyntheticSourceExeProtectedUnchanged=$true;
        MalformedTagRefused=$true;ProtectedScopeRefused=$true;NoNetwork=$true;NoWritesByPreparation=$true;NoBuild=$true;NoExecution=$true;NoInstall=$true;NoScheduling=$true;NoReleasePublication=$true;RuntimeVerified=$false}
    Write-Host ('UPD-10 ACTUAL BLOCKED GATE '+(ConvertTo-Json -InputObject $proof -Depth 20 -Compress))
    # Exit zero means only that the refusal test passed. It cannot be
    # used as issue acceptance; new candidate criteria remain BLOCKED.
}finally{
    if([IO.Directory]::Exists($base) -and [IO.Path]::GetFileName($base) -cmatch '\AGGDP-UPD10-[0-9a-f]{32}\z'){[IO.Directory]::Delete($base,$true)}
}
