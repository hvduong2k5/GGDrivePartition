#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/update.ps1')
foreach ($command in @('Read-ModuleManifest','Test-NoDuplicateModules','Test-RequiredModules','Get-LatestStableRelease','Get-UpstreamChangelog','Get-UpstreamSecurityAdvisories','Classify-UpstreamChanges')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Get-FixtureChangelog([string]$Body) {
    [pscustomobject]@{
        status='PASS'; tag_name='v1.2.3'; published_at='2025-01-02T00:00:00Z';
        release_url='https://github.com/rclone/rclone/releases/tag/v1.2.3';
        api_url='https://api.github.com/repos/rclone/rclone/releases/tags/v1.2.3';changelog_url='https://rclone.org/changelog/';
        body=$Body;body_length=$Body.Length;body_sha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Body))).ToLowerInvariant()
    }
}
function Get-FixtureSecurityReport {
    [pscustomobject]@{
        Id='UPD-05';Status='PASS';Version='v1.2.3';Baseline='v1.2.2';AdvisoryStatus='Retrieved';ChangelogStatus='Retrieved';
        AdvisorySource='https://api.github.com/repos/rclone/rclone/security-advisories';
        ChangelogSource='https://raw.githubusercontent.com/rclone/rclone/v1.2.3/docs/content/changelog.md';
        ChangelogFindings=@([pscustomobject]@{Release='v1.2.3';Component='Drive';Section='Security';SecurityExplicit=$true;GHSA=@();CVE=@();Severity=$null;PublishedNote='OAuth refresh token handling described in official note.'});
        Advisories=@([pscustomobject]@{GHSA='GHSA-2345-6789-cfgh';CVE=$null;Severity='high';Summary='Crypt dependency vulnerability disclosed.';
            Source='https://github.com/rclone/rclone/security/advisories/GHSA-2345-6789-cfgh';Published='2025-01-02T00:00:00Z';Updated='2025-01-03T00:00:00Z';
            Vulnerabilities=@([pscustomobject]@{Package='github.com/rclone/rclone/backend/crypt';Ecosystem='go';AffectedRange='<1.2.3';PublishedPatchedVersions='1.2.3';Baseline='Affected';Candidate='OutsidePublishedRange';Relevance='SelectedComponent'})
        })
    }
}
function Get-CategoryRelevance([object]$Entry,[string]$ProfileName,[string]$Category) {
    $profileResult=@($Entry.Relevance | Where-Object Profile -CEQ $ProfileName)
    if ($profileResult.Count -ne 1) { throw 'Missing profile classification.' }
    $detail=@($profileResult[0].Categories | Where-Object Category -CEQ $Category)
    if ($detail.Count -ne 1) { throw 'Missing category relevance.' }
    return $detail[0].Relevance
}
$core=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plus=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('upd06-'+[Guid]::NewGuid().ToString('N')))).FullName
$totalTimer=[Diagnostics.Stopwatch]::StartNew()
$junction=$null
try {
    $approvedReportRoot=[IO.Directory]::CreateDirectory((Join-Path $fixture 'approved reports')).FullName
    $report=Join-Path $approvedReportRoot 'classified-changes.json'
    $body=@'
## Bug fixes
- Drive
  - Improve Google Drive and VFS cache behaviour
  - OAuth refresh token handling
- Windows mount
  - WinFsp and cgofuse interoperability
- Crypt
  - Refine filename mapping
- Union
  - Adjust upstream policy
- bisync
  - Shared VFS validation changed
- S3
  - Remote tuning adjustment
## Misc
- drive letter label suggestion without context
- sync metadata and union of sets
- possible unresolved upstream issue mentioned, not a fix
~~~text
synthetic fenced content must not execute
~~~
'@
    $changelog=Get-FixtureChangelog $body
    $security=Get-FixtureSecurityReport
    $classification=Classify-UpstreamChanges -Changelog $changelog -SecurityReport $security -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($classification.Status -ceq 'PASS' -and $classification.NeedsReview -and -not $classification.ReleaseCandidateApproved -and -not $classification.AppliedPatch) 'classification is read-only review, not release approval'
    $foundCategories=@($classification.Entries | ForEach-Object Categories | Sort-Object -Unique)
    foreach ($expected in @('Drive','VFS','WinFspGlue','OAuth','Crypt','Union','RemovedModules','Unknown')) {
        Assert-Case ($foundCategories -ccontains $expected) "classify $expected"
    }
    $driveVfs=@($classification.Entries | Where-Object {$_.Categories -ccontains 'Drive' -and $_.Categories -ccontains 'VFS'})
    Assert-Case ($driveVfs.Count -ge 1) 'multi-category Drive and VFS retained'
    $removedVfs=@($classification.Entries | Where-Object {$_.Categories -ccontains 'RemovedModules' -and $_.Categories -ccontains 'VFS'})
    Assert-Case ($removedVfs.Count -ge 1 -and (Get-CategoryRelevance -Entry $removedVfs[0] -ProfileName core -Category RemovedModules) -ceq 'ExcludedPublicModuleReviewSharedRisk' -and
        (Get-CategoryRelevance -Entry $removedVfs[0] -ProfileName core -Category VFS) -ceq 'CoreSharedReview') 'removed module may affect shared core'
    $cryptEntry=@($classification.Entries | Where-Object {$_.Kind -ceq 'ReleaseNotes' -and $_.Categories -ccontains 'Crypt'})[0]
    Assert-Case ((Get-CategoryRelevance -Entry $cryptEntry -ProfileName core -Category Crypt) -ceq 'OptionalNotSelectedReview' -and
        (Get-CategoryRelevance -Entry $cryptEntry -ProfileName plus -Category Crypt) -ceq 'SelectedComponent') 'manifest-specific optional relevance'
    $unionEntry=@($classification.Entries | Where-Object {$_.Categories -ccontains 'Union'})[0]
    Assert-Case ((Get-CategoryRelevance -Entry $unionEntry -ProfileName core -Category Union) -ceq 'OptionalNotSelectedReview' -and
        (Get-CategoryRelevance -Entry $unionEntry -ProfileName plus -Category Union) -ceq 'SelectedComponent') 'union profile relevance'
    Assert-Case ($classification.UnknownCount -ge 3 -and @($classification.Entries | Where-Object {$_.Unknown -and -not $_.RequiresReview}).Count -eq 0) 'ambiguity/unknown require review'
    $advisory=@($classification.Entries | Where-Object Kind -CEQ 'PublishedAdvisory')[0]
    Assert-Case ($advisory.PublishedSecurity.Severity -ceq 'high' -and $null -eq $advisory.PublishedSecurity.CVE -and
        $advisory.PublishedSecurity.Candidate -ceq 'OutsidePublishedRange' -and -not $advisory.PublishedSecurity.FixConfirmed -and
        $advisory.Source -ceq $security.Advisories[0].Source) 'published severity/range only; no invented CVE or fix'
    $finding=@($classification.Entries | Where-Object Kind -CEQ 'PublishedChangelogFinding')[0]
    Assert-Case ($finding.Categories -ccontains 'OAuth' -and $finding.Categories -ccontains 'Drive' -and $null -eq $finding.PublishedSecurity.Severity -and -not $finding.PublishedSecurity.FixConfirmed) 'security note is evidence, not confirmed fix'
    Assert-Case (@($classification.Entries | Where-Object {$_.TextSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or [string]::IsNullOrWhiteSpace($_.Source) -or [string]::IsNullOrWhiteSpace($_.Location)}).Count -eq 0) 'each record has precise provenance and text digest'
    $saved=[IO.File]::ReadAllText($report)
    $loaded=ConvertFrom-Json -InputObject $saved -Depth 20
    Assert-Case ($loaded.Status -ceq 'PASS' -and $loaded.Entries.Count -eq $classification.Entries.Count -and $loaded.ReleaseBodySha256 -ceq $changelog.body_sha256) 'classification report preserves provenance'
    $bad=Get-FixtureChangelog $body;$bad.body_sha256='a'*64
    $blocked=Classify-UpstreamChanges -Changelog $bad -SecurityReport $security -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($blocked.Status -ceq 'BLOCKED' -and -not $blocked.ReleaseCandidateApproved -and [IO.File]::ReadAllText($report) -ceq $saved) 'reject altered official body'
    $bad=Get-FixtureSecurityReport;$bad.Version='v9.9.9'
    $blocked=Classify-UpstreamChanges -Changelog $changelog -SecurityReport $bad -Manifest $core -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($blocked.Status -ceq 'BLOCKED' -and [IO.File]::ReadAllText($report) -ceq $saved) 'reject mismatched security source version'
    $bad=Get-FixtureSecurityReport;$bad.Advisories[0].Source='https://example.invalid/advisory'
    $blocked=Classify-UpstreamChanges -Changelog $changelog -SecurityReport $bad -Manifest $core -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($blocked.Status -ceq 'BLOCKED' -and [IO.File]::ReadAllText($report) -ceq $saved) 'reject unverified advisory provenance'
    $bad=Get-FixtureSecurityReport;$bad.Status='BLOCKED'
    $blocked=Classify-UpstreamChanges -Changelog $changelog -SecurityReport $bad -Manifest $core -ReportPath $report -ApprovedReportRoot $approvedReportRoot
    Assert-Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.Entries.Count -eq 0) 'blocked security retrieval cannot be passed from stale cached report'
    # Real local path-scope negatives. Never create missing roots/parents,
    # traverse a junction, access a UNC share, or overwrite another report.
    $outside=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected sibling')).FullName
    $outsideTarget=Join-Path $outside 'classified-changes.json'
    [IO.File]::WriteAllText($outsideTarget,'must remain unchanged')
    $missingRoot=Join-Path $fixture 'missing root'
    $missingParent=Join-Path $approvedReportRoot 'missing parent'
    $junction=Join-Path $approvedReportRoot 'junction to protected sibling'
    $null=New-Item -ItemType Junction -Path $junction -Target $outside -ErrorAction Stop
    $invalidTargets=@(
        [pscustomobject]@{Path=$outsideTarget;Root=$approvedReportRoot}
        [pscustomobject]@{Path=$report;Root=[IO.Path]::GetPathRoot($report)}
        [pscustomobject]@{Path=(Join-Path $missingRoot 'classified-changes.json');Root=$missingRoot}
        [pscustomobject]@{Path=(Join-Path $missingParent 'classified-changes.json');Root=$approvedReportRoot}
        [pscustomobject]@{Path=(Join-Path $junction 'classified-changes.json');Root=$approvedReportRoot}
        [pscustomobject]@{Path='\\example.invalid\share\classified-changes.json';Root=$approvedReportRoot}
        [pscustomobject]@{Path='relative\classified-changes.json';Root=$approvedReportRoot}
        [pscustomobject]@{Path='Env:\classified-changes.json';Root=$approvedReportRoot}
        [pscustomobject]@{Path=(Join-Path $approvedReportRoot 'other.json');Root=$approvedReportRoot}
    )
    foreach ($case in $invalidTargets) {
        $blocked=Classify-UpstreamChanges -Changelog $changelog -SecurityReport $security -Manifest @($core,$plus) -ReportPath $case.Path -ApprovedReportRoot $case.Root
        Assert-Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.Reason -ceq 'InvalidReportPath') 'reject unauthorized, nonlocal, reparse or missing report root/parent'
    }
    Assert-Case (-not [IO.Directory]::Exists($missingRoot) -and -not [IO.Directory]::Exists($missingParent) -and
        [IO.File]::ReadAllText($outsideTarget) -ceq 'must remain unchanged' -and [IO.File]::ReadAllText($report) -ceq $saved) 'no changes to protected/missing targets or previous good report'
    [IO.Directory]::Delete($junction);$junction=$null
    Write-Output 'UPD-06 FIXTURES PASS: multi-category relevance, unknown review, published advisory evidence only, provenance validation; not actual official-input acceptance.'

    $branch=[string]$env:GITHUB_HEAD_REF
    $batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-223(?:-|\z)'
    if ($Live -or $batchLive) {
        if ($totalTimer.Elapsed.TotalSeconds -gt 40) { throw 'BLOCKED: insufficient Windows CI budget for live official input.' }
        # Fresh official accepted retrieval chain; no issue/PR lead scraping or
        # retry of refused requests. A denied/missing source blocks acceptance.
        $latest=Get-LatestStableRelease -ReportPath (Join-Path $fixture 'latest-stable.json') -TimeoutSec 8
        $actualNotes=Get-UpstreamChangelog -Release $latest -ReportPath (Join-Path $fixture 'changelog.json') -TimeoutSec 8
        if ($actualNotes.status -cne 'PASS') { throw 'BLOCKED: official release notes not verified.' }
        $actualSecurity=Get-UpstreamSecurityAdvisories -Version $latest.tag_name -BaselineVersion $latest.tag_name -Components @('drive','vfs','mount','winfsp','oauth','crypt','union') -TimeoutSeconds 8
        if ($actualSecurity.Status -cne 'PASS') { throw 'BLOCKED: actual published advisory/changelog provenance unavailable.' }
        $actual=Classify-UpstreamChanges -Changelog $actualNotes -SecurityReport $actualSecurity -Manifest @($core,$plus) -ReportPath $report -ApprovedReportRoot $approvedReportRoot
        Assert-Case ($actual.Status -ceq 'PASS' -and $actual.Version -ceq $latest.tag_name -and $actual.Entries.Count -gt 0 -and
            $actual.NeedsReview -and -not $actual.ReleaseCandidateApproved -and -not $actual.AppliedPatch -and
            $actual.ReleaseBodySha256 -ceq $actualNotes.body_sha256) 'actual official-input classification persisted as review only'
        Assert-Case (@($actual.Entries | Where-Object {$_.Unknown -and -not $_.RequiresReview}).Count -eq 0) 'unknown cannot auto-pass review'
        Assert-Case (@($actual.Entries | Where-Object {$null -ne $_.PublishedSecurity -and $_.PublishedSecurity.FixConfirmed}).Count -eq 0) 'no invented fixes'
        $categoryCounts=@(foreach ($category in @('Drive','VFS','WinFspGlue','OAuth','Crypt','Union','RemovedModules','Unknown')) {
            '{0}={1}' -f $category,@($actual.Entries | Where-Object {$_.Categories -ccontains $category}).Count
        }) -join ','
        # No raw upstream Markdown, vulnerability details or local paths in CI logs.
        Write-Output ("ACTUAL UPD-06 PASS: tag={0}; release body SHA256={1}; entries={2}; {3}; unknown-review={4}; source={5}; advisory={6}; changelog={7}; no patch or release" -f $actual.Version,$actual.ReleaseBodySha256,$actual.Entries.Count,$categoryCounts,$actual.UnknownCount,$actual.ReleaseSource,$actual.AdvisorySource,$actual.ChangelogSource)
    } else { Write-Output 'UPD-06 LIVE SKIP: official-input acceptance requires -Live or exact batch -223.' }
} finally {
    if ($junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    [IO.Directory]::Delete($fixture,$true)
}
'PASS UPD-06: classification fixture controls; actual official proof separate as required.'
