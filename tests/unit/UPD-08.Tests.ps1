#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if (-not $IsWindows) { throw 'UPD-08 report scope requires Windows.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/update.ps1')
foreach ($command in @('Read-ModuleManifest','Test-NoDuplicateModules','Test-RequiredModules','Classify-UpstreamChanges','Get-RelevantOpenIssues','Get-RegressionTestRequirements')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Get-FixtureClassification {
    return [pscustomobject]@{
        Id='UPD-06';Status='PASS';Version='v1.76.1';ReleaseBodySha256=('a'*64);NeedsReview=$true;ReleaseCandidateApproved=$false;AppliedPatch=$false;
        ReleaseSource='https://github.com/rclone/rclone/releases/tag/v1.76.1';AdvisorySource='https://api.github.com/repos/rclone/rclone/security-advisories';ChangelogSource='https://raw.githubusercontent.com/rclone/rclone/v1.76.1/docs/content/changelog.md';
        Entries=@([pscustomobject]@{Categories=@('VFS');RequiresReview=$true},[pscustomobject]@{Categories=@('Unknown');RequiresReview=$true});UnknownCount=1
    }
}
function Get-FixtureWatch {
    return [pscustomobject]@{
        source='https://api.github.com/search/issues';repository='rclone/rclone';checked_at='2026-12-30T00:00:00Z';bounded_or_incomplete=$true;queries=@([pscustomobject]@{module='vfs'});
        items=@(
            [pscustomobject]@{number=10806;kind='pull_request';state='open';url='https://github.com/rclone/rclone/pull/10806';verification='not-verified';patch_release_status='not-verified'},
            [pscustomobject]@{number=123;kind='issue';state='closed';url='https://github.com/rclone/rclone/issues/123';verification='not-verified';patch_release_status='not-verified'}
        )
    }
}
function Assert-NoRuntimePass([object]$Result) {
    Assert-Case ($Result.RegressionGate -ceq 'BLOCKED' -and $Result.VerifiedReproductions -eq 0 -and -not $Result.ReleaseCandidateApproved -and -not $Result.AppliedPatch) 'mapping never certifies runtime/release'
    foreach ($requirement in $Result.Requirements) {
        foreach ($profileResult in $requirement.Profiles) {
            if ($profileResult.Applicability -ceq 'REQUIRED') {
                Assert-Case ($profileResult.ReproductionStatus -ceq 'UNKNOWN' -and $profileResult.ExecutionStatus -ceq 'BLOCKED') 'selected reproduction not verified'
            } else {
                Assert-Case ($profileResult.Applicability -ceq 'NOT_SELECTED' -and $profileResult.ReproductionStatus -ceq 'NOT_APPLICABLE' -and $profileResult.ExecutionStatus -ceq 'SKIP') 'unselected optional feature not pass'
            }
        }
        if ($null -ne $requirement.Observation) { Assert-Case (-not $requirement.Observation.ReleasedFixVerified -and $requirement.Observation.Verification -ceq 'PUBLIC_STATUS_ONLY') 'public state not released fix' }
    }
}
$core=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plus=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('upd08-'+[Guid]::NewGuid().ToString('N')))).FullName
$totalTimer=[Diagnostics.Stopwatch]::StartNew()
$junction=$null
try {
    $approvedReportRoot=[IO.Directory]::CreateDirectory((Join-Path $fixture 'approved reports')).FullName
    $report=Join-Path $approvedReportRoot 'regression-requirements.json'
    $classification=Get-FixtureClassification
    $watch=Get-FixtureWatch
    function Invoke-Upd08IssueObservation([int]$Number,[int]$TimeoutSeconds) {
        $script:observed.Add($Number)
        if ($script:fixtureMode -eq 'denied' -and $Number -eq 9943) {
            $ex=[IO.IOException]::new('synthetic refused status');$ex.Data['HttpStatus']=403;throw $ex
        }
        $kind=if ($Number -eq 10806) {'pull'} else {'issues'}
        $row=[ordered]@{number=$Number;state=if ($Number -eq 9943) {'closed'} else {'open'};html_url="https://github.com/rclone/rclone/$kind/$Number";created_at='2026-01-01T00:00:00Z';updated_at='2026-12-30T00:00:00Z'}
        if ($Number -eq 10806) {$row.pull_request=[pscustomobject]@{merged_at=$null}}
        if ($script:fixtureMode -eq 'wrong-url' -and $Number -eq 10806) {$row.html_url='https://example.invalid/pull/10806'}
        return [pscustomobject]$row
    }

    $script:observed=[Collections.Generic.List[int]]::new();$script:fixtureMode='normal'
    $r=Get-RegressionTestRequirements -Classification $classification -IssueWatch $watch -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($r.Status -ceq 'PASS' -and $r.MappingStatus -ceq 'PASS' -and $r.ObservedStatusCount -eq 6 -and $script:observed.Count -eq 6 -and $r.Requirements.Count -eq 6) 'six mappings and exact status probes'
    $expected=@{10806='FS-21:155';9943='FS-18:150';10186='FS-22:154';10791='FS-22:154';10803='MNT-07:113';10731='FS-05:139'}
    foreach ($requirement in $r.Requirements) {
        $parts=$expected[$requirement.Number].Split(':')
        Assert-Case ($requirement.TestId -ceq $parts[0] -and $requirement.TestIssue -ceq "https://github.com/hvduong2k5/GGDrivePartition/issues/$($parts[1])" -and
            $requirement.TimeoutSeconds -gt 0 -and $requirement.MaxAttempts -gt 0 -and $requirement.ExpectedEvidencePath -cmatch '\Areports/(fs|mnt)/[A-Z]+-[0-9]+\.json\z') 'canonical mapped test and bounded expected evidence'
        Assert-Case ($requirement.Observation.Number -eq $requirement.Number -and $requirement.Observation.Kind -ceq $requirement.Kind) 'exact remote identity'
    }
    Assert-NoRuntimePass -Result $r
    $pr=@($r.Requirements | Where-Object Number -EQ 10806)[0]
    $closed=@($r.Requirements | Where-Object Number -EQ 9943)[0]
    Assert-Case ($pr.Observation.Kind -ceq 'pull_request' -and $pr.Observation.RemoteState -ceq 'open' -and
        $closed.Observation.Kind -ceq 'issue' -and $closed.Observation.RemoteState -ceq 'closed' -and -not $closed.Observation.ReleasedFixVerified) 'open PR and closed issue not release proof'
    $union=@($r.Requirements | Where-Object Number -EQ 10731)[0]
    $unionCore=@($union.Profiles | Where-Object Profile -CEQ 'core')[0]
    $unionPlus=@($union.Profiles | Where-Object Profile -CEQ 'plus')[0]
    Assert-Case ($unionCore.Applicability -ceq 'NOT_SELECTED' -and $unionPlus.Applicability -ceq 'REQUIRED') 'Union only selected Plus'
    $optionalPlus=[pscustomobject]@{profile='plus';backends=[string[]]@('drive','local');commands=[string[]]@('mount','config')}
    $optional=@(New-Upd08ProfileRequirements -Definition (@(Get-Upd08Definitions | Where-Object Number -EQ 10731)[0]) -Manifests @($optionalPlus))
    Assert-Case ($optional.Count -eq 1 -and $optional[0].Applicability -ceq 'NOT_SELECTED') 'Plus without optional Union not runtime pass'
    Assert-Case ($r.AdditionalReviewLeads.Count -eq 1 -and $r.AdditionalReviewLeads[0].Number -eq 123 -and
        $r.AdditionalReviewLeads[0].RequirementStatus -ceq 'REVIEW_REQUIRED' -and -not $r.AdditionalReviewLeads[0].ReleasedFixVerified) 'unverified search lead triage, no invented fix/test'
    $saved=[IO.File]::ReadAllText($report);$persisted=ConvertFrom-Json -InputObject $saved -Depth 20
    Assert-NoRuntimePass -Result $persisted

    $script:observed.Clear();$script:fixtureMode='denied'
    $blocked=Get-RegressionTestRequirements -Classification $classification -IssueWatch $watch -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.MappingStatus -ceq 'BLOCKED' -and $blocked.HttpStatus -eq 403 -and
        $script:observed.Count -eq 2 -and $blocked.ObservedStatusCount -eq 1 -and [IO.File]::ReadAllText($report) -ceq $saved) 'first HTTP403 stops all remaining probes and preserves prior report, no fallback'
    Assert-NoRuntimePass -Result $blocked
    $script:observed.Clear();$script:fixtureMode='wrong-url'
    $blocked=Get-RegressionTestRequirements -Classification $classification -IssueWatch $watch -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.ObservedStatusCount -eq 0 -and $script:observed.Count -eq 1) 'reject wrong public identity'
    $script:observed.Clear();$script:fixtureMode='normal'
    $badWatch=Get-FixtureWatch;$badWatch.items[0].verification='confirmed'
    $blocked=Get-RegressionTestRequirements -Classification $classification -IssueWatch $badWatch -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($blocked.Status -ceq 'BLOCKED' -and $script:observed.Count -eq 0) 'reject unverified issue-watch claim before GET'
    $badClassification=Get-FixtureClassification;$badClassification.Status='BLOCKED'
    $blocked=Get-RegressionTestRequirements -Classification $badClassification -IssueWatch $watch -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($blocked.Status -ceq 'BLOCKED' -and $script:observed.Count -eq 0) 'reject blocked classification before GET'
    $outside=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected sibling')).FullName
    $outsideFile=Join-Path $outside 'regression-requirements.json'
    [IO.File]::WriteAllText($outsideFile,'must remain unchanged')
    $junction=Join-Path $approvedReportRoot 'junction to sibling'
    $null=New-Item -ItemType Junction -Path $junction -Target $outside -ErrorAction Stop
    $missingRoot=Join-Path $fixture 'missing root'
    foreach ($case in @(
        [pscustomobject]@{Path=$outsideFile;Root=$approvedReportRoot},
        [pscustomobject]@{Path=(Join-Path $junction 'regression-requirements.json');Root=$approvedReportRoot},
        [pscustomobject]@{Path=(Join-Path $missingRoot 'regression-requirements.json');Root=$missingRoot},
        [pscustomobject]@{Path='\\example.invalid\share\regression-requirements.json';Root=$approvedReportRoot}
    )) {
        $blocked=Get-RegressionTestRequirements -Classification $classification -IssueWatch $watch -Manifest @($core,$plus) -ReportPath $case.Path -ApprovedReportRoot $case.Root
        Assert-Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.Reason -ceq 'InvalidReportPath' -and $script:observed.Count -eq 0) 'unsafe report path rejected before public GET'
    }
    Assert-Case ([IO.File]::ReadAllText($outsideFile) -ceq 'must remain unchanged' -and -not [IO.Directory]::Exists($missingRoot) -and [IO.File]::ReadAllText($report) -ceq $saved) 'no unapproved data mutation'
    [IO.Directory]::Delete($junction);$junction=$null
    Write-Output 'UPD-08 FIXTURES PASS: map six canonical task requirements, profile applicability, public-state distinctions and scope/failure controls; no actual reproduction proof.'

    $branch=[string]$env:GITHUB_HEAD_REF
    $batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-225(?:-|\z)'
    if ($Live -or $batchLive) {
        if ($totalTimer.Elapsed.TotalSeconds -gt 45) { throw 'BLOCKED: insufficient CI time for official input and six status requests.' }
        # Restore the actual transport via documented accepted update facade.
        . (Join-Path $repo 'scripts/update.ps1')
        $latest=Get-LatestStableRelease -ReportPath (Join-Path $approvedReportRoot 'latest-stable.json') -TimeoutSec 5
        $notes=Get-UpstreamChangelog -Release $latest -ReportPath (Join-Path $approvedReportRoot 'changelog.json') -TimeoutSec 5
        if ($notes.status -cne 'PASS') { throw 'BLOCKED: official release notes unavailable.' }
        $security=Get-UpstreamSecurityAdvisories -Version $latest.tag_name -BaselineVersion $latest.tag_name -Components @('drive','vfs','mount','winfsp','oauth','crypt','union') -TimeoutSeconds 5
        if ($security.Status -cne 'PASS') { throw 'BLOCKED: official security/changelog retrieval unavailable.' }
        $actualClassification=Classify-UpstreamChanges -Changelog $notes -SecurityReport $security -Manifest @($core,$plus) -ReportPath (Join-Path $approvedReportRoot 'classified-changes.json') -ApprovedReportRoot $approvedReportRoot
        if ($actualClassification.Status -cne 'PASS') { throw 'BLOCKED: actual accepted UPD-06 classification unavailable.' }
        $actualWatch=Get-RelevantOpenIssues -Modules @('vfs') -State open -PageSize 5 -TimeoutSeconds 5 -ReportPath (Join-Path $approvedReportRoot 'relevant-open-issues.json') -ApprovedReportRoot $approvedReportRoot
        $remaining=[int][Math]::Floor(112-$totalTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 15) { throw 'BLOCKED: insufficient budget for current issue status.' }
        $actual=Get-RegressionTestRequirements -Classification $actualClassification -IssueWatch $actualWatch -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot -TimeoutSeconds 5 -StatusBudgetSeconds ([Math]::Min(45,$remaining))
        if ($actual.Status -cne 'PASS' -or $actual.MappingStatus -cne 'PASS' -or $actual.ObservedStatusCount -ne 6) {
            Write-Output ("ACTUAL UPD-08 BLOCKED: reason={0}; httpStatus={1}; observed={2}/6; no runtime proof" -f $actual.Reason,$actual.HttpStatus,$actual.ObservedStatusCount)
            throw 'BLOCKED: current official status mapping incomplete.'
        }
        Assert-NoRuntimePass -Result $actual
        $states=@(foreach ($requirement in $actual.Requirements) {
            Assert-Case ($null -ne $requirement.Observation -and $requirement.Observation.Verification -ceq 'PUBLIC_STATUS_ONLY') 'actual exact public metadata'
            '{0}:{1}/{2}' -f $requirement.Number,$requirement.Observation.Kind,$requirement.Observation.RemoteState
        }) -join ','
        Write-Output ("ACTUAL UPD-08 PASS: tag={0}; mapping=PASS; live-status=6/6; states={1}; regression=BLOCKED; reproductions=0; no runtime test or released fix claimed" -f $actual.Version,$states)
    } else { Write-Output 'UPD-08 LIVE SKIP: exact public-status proof requires -Live or batch -225.' }
} finally {
    if ($junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    [IO.Directory]::Delete($fixture,$true)
}
'PASS UPD-08: requirement mapping fixture controls; actual official status proof separate; reproduction UNKNOWN/BLOCKED.'
