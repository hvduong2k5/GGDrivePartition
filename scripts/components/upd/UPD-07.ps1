#requires -Version 7.2
# Official public GitHub search only, no authentication, no PR checkout/apply.
# https://docs.github.com/en/rest/search/search#search-issues-and-pull-requests
# https://github.com/rclone/rclone/releases
# Trusted package dependencies, not caller-provided scripts.
. (Join-Path $PSScriptRoot '../com/COM-13.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
function Resolve-Upd07ReportTarget {
    param([string]$Path,[string]$ApprovedRoot)
    # Require ordinary physical-drive syntax before resolving the PS provider;
    # never accept relative, UNC, provider-qualified, alias, or ADS targets.
    if (-not $IsWindows) { throw [IO.IOException]::new('A verified local Windows report directory is required.') }
    foreach ($raw in @($Path,$ApprovedRoot)) {
        if ($raw -cnotmatch '\A[A-Za-z]:[\\/]' -or $raw.Substring(2) -match '[:<>"|?*\p{Cc}]|(^|[\\/])\.\.?([\\/]|$)|~[0-9]+') {
            throw [IO.IOException]::new('Report path must use an absolute ordinary local filesystem path.')
        }
    }
    try {
        $provider=$null; $drive=$null
        $target=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path,[ref]$provider,[ref]$drive)
        if ($provider.Name -cne 'FileSystem' -or -not $target.Equals([IO.Path]::GetFullPath($Path),[StringComparison]::Ordinal)) { throw 'Unexpected provider or alias.' }
        $rootProvider=$null; $rootDrive=$null
        $rootResolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ApprovedRoot,[ref]$rootProvider,[ref]$rootDrive)
        $root=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($ApprovedRoot))
        if ($rootProvider.Name -cne 'FileSystem' -or -not ([IO.Path]::TrimEndingDirectorySeparator($rootResolved)).Equals($root,[StringComparison]::Ordinal)) { throw 'Unexpected root provider or alias.' }
        if ([IO.Path]::GetFileName($target) -cne 'relevant-open-issues.json' -or
            -not $target.StartsWith($root+'\',[StringComparison]::Ordinal) -or
            -not (Test-GgdpWorkspaceLocalVolume -Letter $target.Substring(0,2).ToUpperInvariant())) { throw 'Report scope or volume rejected.' }
        if (-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $root) -or
            -not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($target)) -or
            [IO.Directory]::Exists($target)) { throw 'Report parent or target is unsafe.' }
        return $target
    } catch { throw [IO.IOException]::new('Report target is outside the approved local non-reparse report directory or cannot be verified.') }
}

function Invoke-Upd07PublicSearch {
    param([string]$Query,[int]$PageSize,[int]$TimeoutSeconds)
    $uri = 'https://api.github.com/search/issues?q=' + [Uri]::EscapeDataString($Query) + '&per_page=' + $PageSize + '&sort=updated&order=desc'
    try {
        return Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec $TimeoutSeconds -MaximumRedirection 0 -MaximumRetryCount 0 -Headers @{
            Accept='application/vnd.github+json'
            'X-GitHub-Api-Version'='2022-11-28'
            'User-Agent'='GGDrivePartition-upstream-issue-watch'
        } -ErrorAction Stop
    } catch {
        $status=0
        $response=$_.Exception.PSObject.Properties['Response']
        if ($null -ne $response -and $null -ne $response.Value) {
            $statusProp=$response.Value.PSObject.Properties['StatusCode']
            if ($null -ne $statusProp) { $status=[int]$statusProp.Value }
        }
        throw [IO.IOException]::new("Public Rclone issue search unavailable (HTTP $status; 0 means unavailable). No retry or partial report.")
    }
}
function Convert-Upd07Date {
    param([AllowNull()][object]$Date)
    $parsed=[DateTimeOffset]::MinValue
    if ($Date -is [datetime] -or $Date -is [DateTimeOffset]) { $parsed=[DateTimeOffset]$Date }
    elseif ($Date -isnot [string] -or -not [DateTimeOffset]::TryParse($Date,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$parsed)) {
        throw [IO.InvalidDataException]::new('Issue search date is invalid.')
    }
    return $parsed.ToUniversalTime().ToString('o')
}
function Get-RelevantOpenIssues {
    <#
    .SYNOPSIS
    Returns public Rclone issue/PR monitoring leads, not confirmed bugs or patches.
    .PARAMETER Modules
    One to eight explicit module keywords (e.g. drive, vfs, winfsp, mount,
    crypt, union). One bounded unauthenticated search page per module.
    .PARAMETER Labels
    Optional explicit GitHub label filters applied with each keyword.
    .PARAMETER State
    Defaults to open; closed/all also allowed. Closed does not establish fixed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory,Position=0)][ValidateCount(1,8)][string[]]$Modules,
        [ValidateCount(0,4)][string[]]$Labels=@(),
        [ValidateSet('open','closed','all')][string]$State='open',
        [ValidateRange(1,50)][int]$PageSize=25,
        [ValidateRange(5,15)][int]$TimeoutSeconds=10,
        [ValidateNotNullOrEmpty()][string]$ReportPath=([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../reports/upstream/relevant-open-issues.json'))),
        [ValidateNotNullOrEmpty()][string]$ApprovedReportRoot=([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../reports/upstream')))
    )
    $stateLower=$State.ToLowerInvariant()
    $unique=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $requested=[Collections.Generic.List[string]]::new()
    foreach ($module in $Modules) {
        if ($module -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_-]{0,31}\z') {
            throw [ArgumentException]::new('Invalid module keyword.')
        }
        $m=$module.ToLowerInvariant()
        if ($unique.Add($m)) { $requested.Add($m) }
    }
    foreach ($label in $Labels) {
        if ($label -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9 _.:/-]{0,63}\z') {
            throw [ArgumentException]::new('Invalid label filter.')
        }
    }
    # Verify the existing, independently chosen report parent before any GET.
    $target=Resolve-Upd07ReportTarget -Path $ReportPath -ApprovedRoot $ApprovedReportRoot
    $items=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $queries=[Collections.Generic.List[object]]::new()
    $bounded=$false
    foreach ($m in $requested) {
        $term = switch ($m) {
            'drive' { 'Google Drive'; break }
            'local' { 'local backend'; break }
            default { $m }
        }
        $query='repo:rclone/rclone in:title,body "'+$term+'"'
        if ($stateLower -ne 'all') { $query += ' is:'+$stateLower }
        foreach ($label in $Labels) { $query += ' label:"'+$label+'"' }
        $result=Invoke-Upd07PublicSearch -Query $query -PageSize $PageSize -TimeoutSeconds $TimeoutSeconds
        if ($null -eq $result -or $null -eq $result.PSObject.Properties['total_count'] -or
            $null -eq $result.PSObject.Properties['incomplete_results'] -or $null -eq $result.PSObject.Properties['items'] -or
            ($result.total_count -isnot [int] -and $result.total_count -isnot [long]) -or $result.total_count -lt 0 -or
            $result.incomplete_results -isnot [bool] -or $result.items -isnot [array]) {
            throw [IO.InvalidDataException]::new('Malformed Rclone issue search response.')
        }
        $page=@($result.items)
        if ($page.Count -gt $PageSize -or $page.Count -gt $result.total_count) { throw [IO.InvalidDataException]::new('Unexpected search result size.') }
        $partial=$result.incomplete_results -or ($result.total_count -gt $page.Count)
        if ($partial) { $bounded=$true }
        $queries.Add([pscustomobject]@{module=$m; query=$query; total_count=$result.total_count; returned=$page.Count; incomplete_results=$result.incomplete_results; bounded=$partial})
        foreach ($row in $page) {
            if ($null -eq $row) { throw [IO.InvalidDataException]::new('Missing issue search item.') }
            foreach ($key in @('html_url','number','state','created_at','updated_at','title')) {
                if ($null -eq $row.PSObject.Properties[$key]) { throw [IO.InvalidDataException]::new('Issue search item missing metadata.') }
            }
            if (($row.number -isnot [int] -and $row.number -isnot [long]) -or $row.number -le 0 -or
                $row.state -isnot [string] -or $row.state -cnotin @('open','closed') -or
                ($stateLower -ne 'all' -and $row.state -cne $stateLower) -or $row.title -isnot [string] -or $row.html_url -isnot [string]) {
                throw [IO.InvalidDataException]::new('Issue search item has unexpected fields.')
            }
            $isPr=$null -ne $row.PSObject.Properties['pull_request'] -and $null -ne $row.pull_request
            $kind=if ($isPr) {'pull_request'} else {'issue'}
            $path=if ($isPr) {'pull'} else {'issues'}
            $url="https://github.com/rclone/rclone/$path/$($row.number)"
            if ($row.html_url -cne $url) { throw [IO.InvalidDataException]::new('Issue search result is outside the official Rclone namespace.') }
            $created=Convert-Upd07Date $row.created_at
            $updated=Convert-Upd07Date $row.updated_at
            $title=$row.title -replace '[\p{Cc}\u2028\u2029]',' '
            if ($title.Length -gt 500) { $title=$title.Substring(0,500) }
            $classification=if ($isPr) {
                if ($row.state -eq 'open') {'open-pr-candidate-unmerged'} else {'closed-pr-merge-unverified'}
            } else {
                if ($row.state -eq 'open') {'open-issue-report-unverified'} else {'closed-issue-report-unverified'}
            }
            if ($items.ContainsKey($url)) {
                $existing=$items[$url]
                if ($existing.state -cne $row.state -or $existing.kind -cne $kind) { throw [IO.InvalidDataException]::new('Search observations changed during sampling; retry manually later.') }
                $existing.modules=@($existing.modules)+@($m)
            } else {
                $items[$url]=[pscustomobject][ordered]@{
                    url=$url; number=$row.number; kind=$kind; state=$row.state; title=$title
                    created_at=$created; updated_at=$updated; modules=@($m)
                    classification=$classification; verification='not-verified'; patch_release_status='not-verified'
                }
            }
        }
    }
    $keys=[string[]]@($items.Keys); [Array]::Sort($keys,[StringComparer]::Ordinal)
    $records=@(foreach ($key in $keys) { $items[$key] })
    $report=[pscustomobject][ordered]@{
        source='https://api.github.com/search/issues'; repository='rclone/rclone'
        checked_at=[DateTimeOffset]::UtcNow.ToString('o'); requested_state=$stateLower
        page_size=$PageSize; bounded_or_incomplete=$bounded; queries=@($queries.ToArray()); items=$records
        interpretation='Keyword/label matches are monitoring leads only; no vulnerability confirmed, PR applied, or released fix verified.'
    }
    # Stage only a known metadata filename under its chosen local report parent.
    # COM-08 atomically writes JSON and preserves old contents on failure.
    # Recheck immediately before writing; this is not an atomic TOCTOU lock.
    $checked=Resolve-Upd07ReportTarget -Path $target -ApprovedRoot $ApprovedReportRoot
    if ($checked -cne $target) { throw [IO.IOException]::new('Report target changed.') }
    Write-JsonFile -Path $target -Data $report
    return $report
}
