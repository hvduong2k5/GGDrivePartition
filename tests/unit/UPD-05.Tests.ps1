#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/update.ps1')
if (!(Get-Command Get-UpstreamSecurityAdvisories -CommandType Function -ErrorAction SilentlyContinue)) { throw 'Advisory facade did not expose expected entry point.' }
function Assert-Case([bool]$Condition,[string]$Case) { if (!$Condition) { throw "Failed: $Case" } }
function Assert-Throws([scriptblock]$Action) { $thrown=$false; try {$null=& $Action} catch {$thrown=$true}; Assert-Case $thrown 'Expected exception' }
$before=[version]'1.76.0'; $after=[version]'1.76.1'
Assert-Case ((Test-Upd05AffectedVersion $before '>= 1.75.0, < 1.76.1') -eq 'Affected') 'conjunction matches'
Assert-Case ((Test-Upd05AffectedVersion $after '>= 1.75.0, < 1.76.1') -eq 'OutsidePublishedRange') 'boundary excluded'
Assert-Case ((Test-Upd05AffectedVersion $after '>= 1.0.0 || < 2.0.0') -eq 'Unknown') 'unsupported range not interpreted'
Assert-Case ((Test-Upd05AffectedVersion $after '') -eq 'Unknown') 'unknown missing range'
Assert-Case ((Test-Upd05AffectedVersion $after '1.76.1') -eq 'Affected') 'exact range'

# Synthetic advisory fixture, not an actual security finding.
$mock=[pscustomobject]@{
    ghsa_id='GHSA-2222-3333-4444'; state='published'; cve_id=$null; severity='high'; summary='Synthetic fixture'
    html_url='https://github.com/rclone/rclone/security/advisories/GHSA-2222-3333-4444'; published_at='2026-01-01'; updated_at='2026-01-02'
    vulnerabilities=@(
        [pscustomobject]@{package=[pscustomobject]@{name='github.com/rclone/rclone/backend/drive';ecosystem='go'};vulnerable_version_range='>= 1.75.0, < 1.76.1';patched_versions='1.76.1'}
        [pscustomobject]@{package=[pscustomobject]@{name='example.invalid/dependency';ecosystem='go'};vulnerable_version_range='< 2.0.0';patched_versions='2.0.0'}
    )
}
$records=Convert-Upd05Advisories @($mock) $after $before @('drive','vfs')
Assert-Case ($records.Count -eq 1 -and $records[0].Severity -ceq 'high' -and $null -eq $records[0].CVE) 'published severity, no invented CVE'
Assert-Case ($records[0].Vulnerabilities[0].Relevance -eq 'SelectedComponent' -and $records[0].Vulnerabilities[0].Baseline -eq 'Affected' -and $records[0].Vulnerabilities[0].Candidate -eq 'OutsidePublishedRange' -and $records[0].Vulnerabilities[0].PublishedPatchedVersions -eq '1.76.1') 'version and component'
Assert-Case ($records[0].Vulnerabilities[1].Candidate -eq 'Unknown') 'dependency version is not rclone version'
Assert-Throws { Convert-Upd05Advisories @($mock,$mock) $after $before @('drive') }

$md=@(
    '## v1.76.1 - 2026-12-09'
    '- Security'
    '  - config'
    '    - Synthetic fix GHSA-2222-3333-4444 CVE-PENDING'
    '  - build'
    '    - Synthetic dependency patch without identifier'
    '- VFS'
    '  - Synthetic selected component fix'
    '- OtherBackend'
    '  - Synthetic unrelated change'
    '## v1.76.0 - 2026-11-06'
    '- Security'
    '  - Synthetic baseline note'
) -join [char]10
$entries=Convert-Upd05Changelog $md $after $before @('drive','vfs')
# Diagnostics identify only synthetic fixture labels and counts; no real source data.
$fixtureLabels=@($entries | ForEach-Object { "$($_.Section)/$($_.Component):$($_.SecurityExplicit)" })
Assert-Case ($entries.Count -eq 3) ("exact candidate, security and relevant component entries; observed "+$entries.Count+" ["+($fixtureLabels -join ', ')+"]")
Assert-Case (($entries.PublishedNote -join '|') -ceq 'Synthetic fix GHSA-2222-3333-4444 CVE-PENDING|Synthetic dependency patch without identifier|Synthetic selected component fix') 'exact synthetic findings retained; headings and baseline excluded'
Assert-Case (($entries.Component -join '|') -ceq 'config|build|VFS') 'component labels correspond to actual Markdown nesting'
Assert-Case (@($entries | Where-Object { $_.SecurityExplicit }).Count -eq 2) 'security classification'
Assert-Case (@($entries | Where-Object { $_.CVE.Count -ne 0 }).Count -eq 0) 'CVE-PENDING remains no CVE'
Assert-Case (@($entries | Where-Object { $_.Relevance -eq 'SelectedComponent' -and !$_.SecurityExplicit }).Count -eq 1) 'VFS not mislabeled security'
Assert-Throws { Convert-Upd05Changelog $md ([version]'1.76.2') $before @('drive') }


# Regression: direct security bullet, nested heading, direct component prefix,
# standalone short security note, and selected component's plain/nested bullets.
$md2=@(
    '## v1.76.1 - 2026-12-09'
    '- Security'
    '  - rc: Synthetic direct fix GHSA-2222-3333-4444'
    '  - build'
    '    - Synthetic dependency patch'
    '  - Short standalone note'
    '- Changes to be aware of'
    '  - drive: Synthetic fix GHSA-2222-3333-4444'
    '- VFS'
    '  - Fix plain sentence'
    '    - Additional selected component detail'
    '- OtherBackend'
    '  - Exclude unrelated note'
) -join [char]10
$expanded=Convert-Upd05Changelog $md2 $after $before @('drive','vfs')
$labels=@($expanded | ForEach-Object { "$($_.Section)/$($_.Component):$($_.SecurityExplicit)" })
Assert-Case ($expanded.Count -eq 6) ("direct and nested bullet regression; observed "+$expanded.Count+" ["+($labels -join ', ')+"]")
Assert-Case (@($expanded | Where-Object { $_.SecurityExplicit }).Count -eq 4) 'all explicit security findings retained'
Assert-Case (@($expanded | Where-Object { $_.SecurityExplicit -and $_.PublishedNote -ceq 'Short standalone note' -and !$_.Component }).Count -eq 1) 'short standalone security finding not discarded as heading'
Assert-Case (@($expanded | Where-Object { $_.Component -ceq 'VFS' -and !$_.SecurityExplicit }).Count -eq 2) 'top-level selected component preserved in plain and nested bullets'
Assert-Case (@($expanded | Where-Object { $_.Component -ceq 'drive' -and $_.SecurityExplicit -and $_.Relevance -eq 'SelectedComponent' }).Count -eq 1) 'explicit component/advisory link outside Security kept'

# Real authorized public metadata only in this issue's designated shared batch.
# Later batches run deterministic fixtures, but cannot provide live acceptance.
$liveHead = [string]$env:GITHUB_HEAD_REF
if ($liveHead -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $liveHead -cmatch '-220(?:-|\z)') {
$r=Get-UpstreamSecurityAdvisories -Version 'v1.76.1' -BaselineVersion 'v1.76.0'
$security=@($r.ChangelogFindings | Where-Object { $_ -and $_.SecurityExplicit })
$selected=@($r.ChangelogFindings | Where-Object { $_ -and $_.Relevance -eq 'SelectedComponent' })
[pscustomobject]@{Id='UPD-05';Status=$r.Status;Version=$r.Version;Baseline=$r.Baseline;AdvisorySource=$r.AdvisorySource;ChangelogSource=$r.ChangelogSource;AdvisoryStatus=$r.AdvisoryStatus;ChangelogStatus=$r.ChangelogStatus;AdvisoryCount=@($r.Advisories | Where-Object {$_}).Count;SecurityNoteCount=$security.Count;SelectedComponentCount=$selected.Count;PublishedGHSA=@($r.Advisories | ForEach-Object {$_.GHSA});SampleSecurity=if ($security.Count) {$security[0].Section} else {$null};Reasons=$r.Reasons} | ConvertTo-Json -Depth 5 -Compress
Assert-Case ($r.Status -eq 'PASS' -and $r.AdvisoryStatus -eq 'Retrieved' -and $r.ChangelogStatus -eq 'Retrieved' -and $security.Count -gt 0 -and $selected.Count -gt 0) 'official read and identified patches'
} else { 'UPD-05 live source probe SKIPPED: requires issue 220 in a designated batch branch.' }
# Stub transport only after the optional live read; inaccessible differs from empty success.
function Get-Upd05PublicPage { param([uri]$Uri,[int]$TimeoutSeconds) throw 'Synthetic inaccessible source' }
$blocked=Get-UpstreamSecurityAdvisories
Assert-Case ($blocked.Status -eq 'BLOCKED' -and $blocked.AdvisoryStatus -eq 'Unavailable' -and $null -eq $blocked.Advisories) 'network failure not zero advisories'

function Get-Upd05PublicPage {
    param([uri]$Uri,[int]$TimeoutSeconds)
    if ($Uri.Host -ceq 'api.github.com') { return [pscustomobject]@{Text='[]';Link=''} }
    return [pscustomobject]@{Text=$md;Link=''}
}
$empty=Get-UpstreamSecurityAdvisories
Assert-Case ($empty.Status -eq 'PASS' -and $empty.AdvisoryStatus -eq 'Retrieved' -and $empty.Advisories.Count -eq 0) 'verified empty advisory result'
