#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'UPD-09 Windows private lab required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
if(-not (Get-Command Write-UpdateAssessment -CommandType Function -ErrorAction SilentlyContinue)){throw 'Update facade missing UPD-09.'}
function Assert-Upd09Test([bool]$Condition,[string]$Label){if(-not $Condition){throw ('UPD-09 assertion failed: '+$Label)}}
$shouldBuild=Get-Upd09Decision -OlderProfiles 3 -EqualProfiles 0 -NewerProfiles 0 -LatestStable $true -MappingComplete $true -RegressionGatePassed $true -HistoricalOnly $false
Assert-Upd09Test ($shouldBuild.Decision -ceq 'should-build' -and $shouldBuild.CandidateBuildRecommended -and -not $shouldBuild.BuildAuthorized -and
    -not $shouldBuild.ReleaseAuthorized -and $shouldBuild.ReasonCodes -ccontains 'NewerStableWithCompletedRegressionGate') 'synthetic positive recommendation not authorization'
$hold=Get-Upd09Decision -OlderProfiles 0 -EqualProfiles 3 -NewerProfiles 0 -LatestStable $true -MappingComplete $true -RegressionGatePassed $false -HistoricalOnly $true
Assert-Upd09Test ($hold.Decision -ceq 'hold' -and -not $hold.CandidateBuildRecommended -and $hold.ReasonCodes -ccontains 'HistoricalEvidenceOnly' -and
    $hold.ReasonCodes -ccontains 'NoNewerUpstreamVersion' -and $hold.ReasonCodes -ccontains 'RequiredRegressionEvidenceBlocked') 'historical no new version and blocked gate hold'
foreach($testCase in @(
    @{OlderProfiles=3;EqualProfiles=0;NewerProfiles=0;LatestStable=$false;MappingComplete=$true;RegressionGatePassed=$true;HistoricalOnly=$false;Expected='LatestNotStable'},
    @{OlderProfiles=3;EqualProfiles=0;NewerProfiles=0;LatestStable=$true;MappingComplete=$false;RegressionGatePassed=$true;HistoricalOnly=$false;Expected='RequiredTestMappingIncomplete'},
    @{OlderProfiles=3;EqualProfiles=0;NewerProfiles=0;LatestStable=$true;MappingComplete=$true;RegressionGatePassed=$false;HistoricalOnly=$false;Expected='RequiredRegressionEvidenceBlocked'},
    @{OlderProfiles=2;EqualProfiles=0;NewerProfiles=1;LatestStable=$true;MappingComplete=$true;RegressionGatePassed=$true;HistoricalOnly=$false;Expected='DowngradeRisk'},
    @{OlderProfiles=3;EqualProfiles=0;NewerProfiles=0;LatestStable=$true;MappingComplete=$true;RegressionGatePassed=$true;HistoricalOnly=$true;Expected='HistoricalEvidenceOnly'}
)){
    $reason=$testCase.Expected;$testCase.Remove('Expected')
    $result=Get-Upd09Decision @testCase
    Assert-Upd09Test ($result.Decision -ceq 'hold' -and $result.ReasonCodes -ccontains $reason -and -not $result.BuildAuthorized -and -not $result.ReleaseAuthorized) ('synthetic hold '+$reason)
}
$badCountRefused=$false
try{$null=Get-Upd09Decision -OlderProfiles 3 -EqualProfiles 3 -NewerProfiles 0 -LatestStable $true -MappingComplete $true -RegressionGatePassed $true -HistoricalOnly $false}catch{$badCountRefused=$true}
Assert-Upd09Test $badCountRefused 'impossible profile count refused'
Write-Host 'UPD-09 decision fixtures PASS: should-build recommendation without authorization, equal/stale/newer/pre-release/mapping/blocked/downgrade HOLD; no historical artifact claim.'
$branch=if($env:GITHUB_EVENT_NAME -ceq 'pull_request'){$env:GITHUB_HEAD_REF}else{$env:GITHUB_REF_NAME}
$owned=$Live -or ($branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-227(?:-|\z)')
if(-not $owned){Write-Host 'UPD-09 actual assessment evidence not requested.';exit 0}
function Assert-Upd09Blocked([object]$Receipt,[string]$Stage){
    Assert-Upd09Test ($Receipt.Id -ceq 'UPD-09' -and $Receipt.Status -ceq 'BLOCKED' -and $Receipt.Stage -ceq $Stage -and -not $Receipt.OutputPairVerified -and
        $null -eq $Receipt.Assessment -and $null -eq $Receipt.JSONPath -and $null -eq $Receipt.MarkdownPath) ('blocked at '+$Stage+' actual='+$Receipt.Stage)
}
function Assert-Upd09Safe([object]$Receipt){
    Assert-Upd09Test ($Receipt.NoNetwork -and $Receipt.NoBuild -and $Receipt.NoExecutableRun -and $Receipt.NoInstall -and $Receipt.NoScheduling -and
        $Receipt.NoReleasePublication -and $Receipt.NoUserDataWrite -and -not $Receipt.RuntimeVerified) 'assessment no production side effects'
}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-UPD09-'+[guid]::NewGuid().ToString('N')))).FullName
try{
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt'
    [IO.File]::WriteAllText($sentinel,'private protected sentinel',[Text.UTF8Encoding]::new($false))
    $sentinelSHA=(Get-FileHash -LiteralPath $sentinel -Algorithm SHA256).Hash
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $inputs=@{WorkspaceRoot=$workspace;LabRoot=$lab;ProtectedRoots=@($protected)}
    $written=Write-UpdateAssessment @inputs
    Assert-Upd09Test ($written.Status -ceq 'PASS' -and $written.Stage -ceq 'complete' -and $written.Disposition -ceq 'CreatedNew' -and $written.OutputPairVerified -and
        -not $written.PartialOutputPossible) ('actual new assessment pair: '+$written.Stage+'/'+$written.Status)
    Assert-Upd09Safe $written
    $jsonPath=Join-Path $workspace 'reports/update/assessment-v1.76.1.json'
    $mdPath=Join-Path $workspace 'reports/update/assessment-v1.76.1.md'
    Assert-Upd09Test ($written.JSONPath -ceq 'reports/update/assessment-v1.76.1.json' -and $written.MarkdownPath -ceq 'reports/update/assessment-v1.76.1.md') 'exact two output paths'
    $jsonBytes=[IO.File]::ReadAllBytes($jsonPath);$mdBytes=[IO.File]::ReadAllBytes($mdPath)
    $jsonDigest=Get-Upd09ByteSHA -Bytes $jsonBytes;$mdDigest=Get-Upd09ByteSHA -Bytes $mdBytes
    Assert-Upd09Test ($jsonBytes.Length -eq $written.JSONBytes -and $mdBytes.Length -eq $written.MarkdownBytes -and
        $jsonDigest -ceq $written.JSONSHA256 -and $mdDigest -ceq $written.MarkdownSHA256 -and $jsonBytes[-1] -eq 10 -and $mdBytes[-1] -eq 10 -and
        $jsonBytes -cnotcontains 13 -and $mdBytes -cnotcontains 13) 'actual canonical LF bytes and digest receipt'
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $doc=ConvertFrom-Json -InputObject ($utf8.GetString($jsonBytes)) -Depth 32
    $md=$utf8.GetString($mdBytes)
    Assert-Upd09Test ($doc.Id -ceq 'UPD-09' -and $doc.Decision -ceq 'hold' -and $doc.Tag -ceq 'v1.76.1' -and
        $doc.ReleaseURL -ceq 'https://github.com/rclone/rclone/releases/tag/v1.76.1' -and $doc.EvidenceMode -ceq 'ExactAcceptedHistoricalDependencies' -and
        $doc.ReasonCodes -ccontains 'HistoricalEvidenceOnly' -and $doc.ReasonCodes -ccontains 'NoNewerUpstreamVersion' -and
        $doc.ReasonCodes -ccontains 'RequiredRegressionEvidenceBlocked' -and $doc.RegressionGate -ceq 'BLOCKED' -and $doc.VerifiedReproductions -eq 0 -and
        $doc.MappingStatus -ceq 'PASS' -and -not $doc.BuildAuthorized -and -not $doc.ReleaseAuthorized -and -not $doc.FreshLatestVerified -and
        -not $doc.UserInstalledStateVerified -and -not $doc.ReleasedFixVerified -and $doc.NoNetwork -and $doc.NoInstall -and $doc.NoBuild) 'actual historical equal and blocked HOLD not approval'
    Assert-Upd09Test ($doc.Profiles.Count -eq 3 -and @($doc.Profiles|Where-Object {$_.Comparison -eq 0 -and $_.Relation -ceq 'Equal' -and -not $_.UpdateAvailable}).Count -eq 3) 'three exact historical profile equal results'
    $ids=[ordered]@{'10806'='FS-21';'9943'='FS-18';'10186'='FS-22';'10791'='FS-22';'10803'='MNT-07';'10731'='FS-05'}
    Assert-Upd09Test ($doc.RequiredTests.Count -eq 6 -and $doc.Evidence.Count -eq 3) 'six exact requirement rows and three historical dependency refs'
    foreach($key in $ids.Keys){
        $rows=@($doc.RequiredTests|Where-Object {[string]$_.UpstreamNumber -ceq $key})
        Assert-Upd09Test ($rows.Count -eq 1 -and $rows[0].TestId -ceq $ids[$key] -and $rows[0].Required -and $rows[0].ExecutionStatus -ceq 'BLOCKED' -and
            $rows[0].ReproductionStatus -ceq 'UNKNOWN' -and $rows[0].HistoricalRemoteState -ceq 'open' -and
            $rows[0].TimeoutSeconds -gt 0 -and $rows[0].MaxAttempts -gt 0 -and $rows[0].Scenario -and $rows[0].Expected -and $rows[0].RequiredLab -and
            $md.Contains($rows[0].TestId,[StringComparison]::Ordinal) -and $md.Contains($rows[0].SourceURL,[StringComparison]::Ordinal) -and
            $md.Contains($rows[0].TestIssueURL,[StringComparison]::Ordinal)) 'exact mapped test and Markdown content'
    }
    Assert-Upd09Test ($md.Contains('Decision: **hold**',[StringComparison]::Ordinal) -and $md.Contains($doc.ReleaseURL,[StringComparison]::Ordinal) -and
        $md.Contains('Regression gate: BLOCKED; verified reproductions: 0.',[StringComparison]::Ordinal)) 'Markdown decision URL reasons and required gate'
    $jsonWriteUtc=[IO.File]::GetLastWriteTimeUtc($jsonPath);$mdWriteUtc=[IO.File]::GetLastWriteTimeUtc($mdPath)
    $again=Write-UpdateAssessment @inputs
    Assert-Upd09Test ($again.Status -ceq 'PASS' -and $again.Disposition -ceq 'AlreadyExact' -and $again.JSONSHA256 -ceq $jsonDigest -and
        $again.MarkdownSHA256 -ceq $mdDigest -and [IO.File]::GetLastWriteTimeUtc($jsonPath) -eq $jsonWriteUtc -and [IO.File]::GetLastWriteTimeUtc($mdPath) -eq $mdWriteUtc) 'exact pair idempotent no overwrite'
    $outside=Write-UpdateAssessment -WorkspaceRoot $protected -LabRoot $lab -ProtectedRoots @($protected)
    Assert-Upd09Blocked $outside 'scope'
    $nul=Write-UpdateAssessment -WorkspaceRoot ($workspace+[char]0) -LabRoot $lab -ProtectedRoots @($protected)
    Assert-Upd09Blocked $nul 'scope'
    # Deliberately conflicting existing pair in this test-owned fixture only.
    [IO.File]::WriteAllText($mdPath,'synthetic conflicting file',[Text.UTF8Encoding]::new($false))
    $conflictDigest=(Get-FileHash -LiteralPath $mdPath -Algorithm SHA256).Hash
    $conflict=Write-UpdateAssessment @inputs
    Assert-Upd09Blocked $conflict 'existing-pair'
    Assert-Upd09Test ((Get-FileHash -LiteralPath $mdPath -Algorithm SHA256).Hash -ceq $conflictDigest -and (Get-Upd09ByteSHA -Bytes ([IO.File]::ReadAllBytes($jsonPath))) -ceq $jsonDigest) 'conflicting pair intact'
    $partialWorkspace=New-Workspace -Root (Join-Path $lab 'partial')
    $partialDir=[IO.Directory]::CreateDirectory((Join-Path $partialWorkspace 'reports/update')).FullName
    $partialJSON=Join-Path $partialDir 'assessment-v1.76.1.json'
    [IO.File]::WriteAllText($partialJSON,'partial synthetic report',[Text.UTF8Encoding]::new($false))
    $partialSHA=(Get-FileHash -LiteralPath $partialJSON -Algorithm SHA256).Hash
    $partial=Write-UpdateAssessment -WorkspaceRoot $partialWorkspace -LabRoot $lab -ProtectedRoots @($protected)
    Assert-Upd09Blocked $partial 'output-scope'
    Assert-Upd09Test ((Get-FileHash -LiteralPath $partialJSON -Algorithm SHA256).Hash -ceq $partialSHA -and
        -not [IO.File]::Exists((Join-Path $partialDir 'assessment-v1.76.1.md'))) 'partial pre-existing output not altered'
    $aliasWorkspace=New-Workspace -Root (Join-Path $lab 'alias')
    [void][IO.Directory]::CreateDirectory((Join-Path $aliasWorkspace 'reports/UPDATE'))
    $alias=Write-UpdateAssessment -WorkspaceRoot $aliasWorkspace -LabRoot $lab -ProtectedRoots @($protected)
    Assert-Upd09Blocked $alias 'output-scope'
    # Byte-exact existing JSON reached through a second hardlink must be
    # refused, even though its digest would otherwise satisfy the pair.
    $linkWorkspace=New-Workspace -Root (Join-Path $lab 'hardlink')
    $linkDir=[IO.Directory]::CreateDirectory((Join-Path $linkWorkspace 'reports/update')).FullName
    $origin=Join-Path $linkWorkspace 'dist/canonical-fixture.json'
    [IO.File]::WriteAllBytes($origin,$jsonBytes)
    [void](New-Item -ItemType HardLink -Path (Join-Path $linkDir 'assessment-v1.76.1.json') -Target $origin -ErrorAction Stop)
    [IO.File]::WriteAllBytes((Join-Path $linkDir 'assessment-v1.76.1.md'),$mdBytes)
    $links=Write-UpdateAssessment -WorkspaceRoot $linkWorkspace -LabRoot $lab -ProtectedRoots @($protected)
    Assert-Upd09Blocked $links 'existing-pair'
    Assert-Upd09Test ((Get-Upd09ByteSHA -Bytes ([IO.File]::ReadAllBytes($origin))) -ceq $jsonDigest) 'hardlink origin unchanged'
    # Actual junction path to a dedicated protected fixture is refused before
    # the assessment writes anywhere through the linked directory.
    $junctionWorkspace=New-Workspace -Root (Join-Path $lab 'junction')
    $junctionPath=Join-Path $junctionWorkspace 'reports/update'
    try{
        [void](New-Item -ItemType Junction -Path $junctionPath -Target $protected -ErrorAction Stop)
        $linked=Write-UpdateAssessment -WorkspaceRoot $junctionWorkspace -LabRoot $lab -ProtectedRoots @($protected)
        Assert-Upd09Blocked $linked 'output-scope'
        Assert-Upd09Test (-not [IO.File]::Exists((Join-Path $protected 'assessment-v1.76.1.json')) -and
            -not [IO.File]::Exists((Join-Path $protected 'assessment-v1.76.1.md'))) 'junction target untouched'
    }finally{if([IO.Directory]::Exists($junctionPath)){[IO.Directory]::Delete($junctionPath,$false)}}
    Assert-Upd09Test ((Get-FileHash -LiteralPath $sentinel -Algorithm SHA256).Hash -ceq $sentinelSHA) 'protected sentinel unchanged'
    $proof=[ordered]@{Id='UPD-09';Status='PASS';Assessment=$written.Assessment;JSONPath=$written.JSONPath;MarkdownPath=$written.MarkdownPath;JSONBytes=$written.JSONBytes;
        MarkdownBytes=$written.MarkdownBytes;JSONSHA256=$written.JSONSHA256;MarkdownSHA256=$written.MarkdownSHA256;CanonicalLF=$true;OutputPairVerified=$true;
        NewPair=$true;ExactExistingIdempotent=$true;ConflictingPairPreserved=$true;PartialPairPreserved=$true;AliasRefused=$true;ProtectedScopeRefused=$true;NULRefused=$true;ExactByteHardlinkRefused=$true;JunctionRefused=$true;
        ProtectedSentinelUnchanged=$true;SyntheticShouldBuildRecommendationOnly=$true;NoNetwork=$true;NoUserDataWrite=$true;NoBuild=$true;NoInstall=$true;NoExecutableRun=$true;
        NoScheduling=$true;NoReleasePublication=$true;RuntimeVerified=$false}
    Write-Host ('UPD-09 ACTUAL RESULT '+(ConvertTo-Json -InputObject $proof -Depth 24 -Compress))
}finally{
    if([IO.Directory]::Exists($base) -and [IO.Path]::GetFileName($base) -cmatch '\AGGDP-UPD09-[0-9a-f]{32}\z'){[IO.Directory]::Delete($base,$true)}
}
