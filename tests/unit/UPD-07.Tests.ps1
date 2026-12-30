#requires -Version 7.2
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
if (-not (Get-Command Get-RelevantOpenIssues -CommandType Function -ErrorAction SilentlyContinue)) { throw 'UPD-07 facade did not load public search helper.' }
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('upd07-'+[guid]::NewGuid().ToString('N')))).FullName
$approved=[IO.Directory]::CreateDirectory((Join-Path $fixture 'approved')).FullName
$outside=[IO.Directory]::CreateDirectory((Join-Path $fixture 'outside')).FullName
$report=Join-Path $approved 'relevant-open-issues.json'
$junction=$null
function Assert-Rejected([scriptblock]$Action) {
    $threw=$false
    try { $null=& $Action } catch { $threw=$true }
    if (-not $threw) { throw 'Expected terminating error.' }
}
try {
    # Only the bounded batch containing ID 222 (or explicit -Live) performs
    # a genuine public read. Later routine PRs exercise offline fixtures.
    $headRef=[Environment]::GetEnvironmentVariable('GITHUB_HEAD_REF')
    $runLive=$Live -or ($headRef -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $headRef -match '-222(?:-|$)')
    if ($runLive) {
    $liveResult=Get-RelevantOpenIssues -Modules drive -PageSize 5 -ReportPath $report -ApprovedReportRoot $approved
    if ($liveResult.repository -cne 'rclone/rclone' -or $liveResult.queries.Count -ne 1 -or
        $liveResult.queries[0].module -cne 'drive' -or -not [IO.File]::Exists($report)) { throw 'Live search metadata invalid.' }
    foreach ($item in $liveResult.items) {
        if ($item.url -cnotmatch '\Ahttps://github\.com/rclone/rclone/(issues|pull)/[0-9]+\z' -or
            $item.state -cne 'open' -or $item.verification -cne 'not-verified' -or $item.patch_release_status -cne 'not-verified') {
            throw 'Live search item violated scope/classification.'
        }
    }
    Write-Output ("UPD-07 LIVE PASS: official public GET returned " + $liveResult.queries[0].returned)
    } else { Write-Output "UPD-07 LIVE SKIPPED: fixture-only regression outside owning batch." }
    # Deterministic fixture: issue labeled security is still just a report;
    # an open PR is still a candidate. Both match two requested scopes.
    $fixtureResponse=[pscustomobject]@{
        total_count=30; incomplete_results=$false; items=@(
            [pscustomobject]@{number=123; state='open'; html_url='https://github.com/rclone/rclone/issues/123'; title='Synthetic security report'; created_at='2026-01-01T00:00:00Z'; updated_at='2026-01-02T00:00:00Z'; labels=@(@{name='security'})},
            [pscustomobject]@{number=124; state='open'; html_url='https://github.com/rclone/rclone/pull/124'; title='Synthetic candidate PR'; created_at='2026-01-01T00:00:00Z'; updated_at='2026-01-02T00:00:00Z'; pull_request=[pscustomobject]@{url='https://api.github.com/repos/rclone/rclone/pulls/124'}}
        )
    }
    function Invoke-Upd07PublicSearch {
        param([string]$Query,[int]$PageSize,[int]$TimeoutSeconds)
        if (-not $Query.StartsWith('repo:rclone/rclone in:title,body ') -or -not $Query.Contains(' is:open') -or -not $Query.Contains(' label:"security"')) { throw 'Query scope/filter missing.' }
        return $fixtureResponse
    }
    $fixed=Get-RelevantOpenIssues -Modules @('drive','vfs','drive') -Labels @('security') -PageSize 5 -ReportPath $report -ApprovedReportRoot $approved
    if ($fixed.queries.Count -ne 2 -or $fixed.items.Count -ne 2 -or -not $fixed.bounded_or_incomplete) { throw 'Deduplication/completeness gate failed.' }
    foreach ($item in $fixed.items) {
        if (($item.modules -join ',') -cne 'drive,vfs' -or $item.verification -cne 'not-verified') { throw 'Scope or verification incorrect.' }
        if ($item.kind -eq 'issue' -and $item.classification -cne 'open-issue-report-unverified') { throw 'Issue falsely verified.' }
        if ($item.kind -eq 'pull_request' -and $item.classification -cne 'open-pr-candidate-unmerged') { throw 'PR falsely treated as applied.' }
    }
    $saved=[IO.File]::ReadAllText($report) | ConvertFrom-Json
    if ($saved.items.Count -ne 2) { throw 'Saved metadata missing.' }
    # Closed does not mean fixed, even if the search PR metadata contains a merge date.
    foreach ($row in $fixtureResponse.items) { $row.state='closed' }
    $fixtureResponse.items[1].pull_request | Add-Member -NotePropertyName merged_at -NotePropertyValue '2026-01-02T00:00:00Z'
    function Invoke-Upd07PublicSearch {
        param([string]$Query,[int]$PageSize,[int]$TimeoutSeconds)
        if (-not $Query.Contains(' is:closed')) { throw 'Closed-state qualifier missing.' }
        return $fixtureResponse
    }
    $closed=Get-RelevantOpenIssues -Modules drive -State closed -ReportPath $report -ApprovedReportRoot $approved
    if ($closed.items.Count -ne 2 -or @($closed.items | Where-Object {$_.verification -ne 'not-verified' -or $_.patch_release_status -ne 'not-verified'}).Count -ne 0 -or
        @($closed.items | Where-Object {$_.classification -eq 'closed-pr-merge-unverified'}).Count -ne 1) { throw 'Closed state falsely confirmed a patch.' }
    function Invoke-Upd07PublicSearch {
        param([string]$Query,[int]$PageSize,[int]$TimeoutSeconds)
        if ($Query.Contains(' is:')) { throw 'All-state query should not restrict state.' }
        return [pscustomobject]@{total_count=0; incomplete_results=$false; items=@()}
    }
    $empty=Get-RelevantOpenIssues -Modules drive -State all -ReportPath $report -ApprovedReportRoot $approved
    if ($empty.items.Count -ne 0 -or $empty.bounded_or_incomplete) { throw 'Empty result not handled.' }
    $before=[Convert]::ToBase64String([IO.File]::ReadAllBytes($report))
    # Disallow non-filesystem providers, relative and outside-root paths, a
    # fixture junction escaping the approved parent, and a mapped-volume mock.
    function Invoke-Upd07PublicSearch { param([string]$Query,[int]$PageSize,[int]$TimeoutSeconds) throw 'HTTP must not be attempted for an unsafe report path.' }
    Assert-Rejected { Resolve-Upd07ReportTarget -Path 'HKCU:\relevant-open-issues.json' -ApprovedRoot $approved }
    Assert-Rejected { Resolve-Upd07ReportTarget -Path 'relevant-open-issues.json' -ApprovedRoot $approved }
    $outsideReport=Join-Path $outside 'relevant-open-issues.json'
    Assert-Rejected { Resolve-Upd07ReportTarget -Path $outsideReport -ApprovedRoot $approved }
    $junction=Join-Path $approved 'outside-link'
    $null=New-Item -ItemType Junction -Path $junction -Target $outside -ErrorAction Stop
    Assert-Rejected { Resolve-Upd07ReportTarget -Path (Join-Path $junction 'relevant-open-issues.json') -ApprovedRoot $approved }
    if ([IO.File]::Exists($outsideReport)) { throw 'Report escaped into outside fixture.' }
    $savedVolumeHelper=(Get-Command Test-GgdpWorkspaceLocalVolume -CommandType Function).ScriptBlock
    function Test-GgdpWorkspaceLocalVolume { param([string]$Letter,[int]$TimeoutSeconds) return $false }
    Assert-Rejected { Resolve-Upd07ReportTarget -Path $report -ApprovedRoot $approved }
    Set-Item -Path Function:Test-GgdpWorkspaceLocalVolume -Value $savedVolumeHelper

    Assert-Rejected { Get-RelevantOpenIssues -Modules 'drive is:closed' -ReportPath $report -ApprovedReportRoot $approved }
    Assert-Rejected { Get-RelevantOpenIssues -Modules 'drive' -Labels 'security" repo:other/repo' -ReportPath $report -ApprovedReportRoot $approved }
    function Invoke-Upd07PublicSearch { param([string]$Query,[int]$PageSize,[int]$TimeoutSeconds) throw 'Fixture 429' }
    Assert-Rejected { Get-RelevantOpenIssues -Modules drive -ReportPath $report -ApprovedReportRoot $approved }
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($report)) -cne $before) { throw 'Failure overwrote old report.' }
    function Invoke-Upd07PublicSearch { param([string]$Query,[int]$PageSize,[int]$TimeoutSeconds) return [pscustomobject]@{total_count=1; incomplete_results=$false; items=@([pscustomobject]@{number=9; state='open'; html_url='https://github.com/other/repo/issues/9'; title='Outside scope'; created_at='2026-01-01'; updated_at='2026-01-01'})} }
    Assert-Rejected { Get-RelevantOpenIssues -Modules drive -ReportPath $report -ApprovedReportRoot $approved }
    if ([Convert]::ToBase64String([IO.File]::ReadAllBytes($report)) -cne $before) { throw 'Malformed/outside result overwrote old report.' }
} finally {
    if ($junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    [IO.Directory]::Delete($fixture,$true)
}
if ($runLive) { Write-Output 'UPD-07 PASS: official public GET and fixtures; leads never verified or applied.' }
else { Write-Output 'UPD-07 PASS: fixture regression only; live public GET not run.' }
