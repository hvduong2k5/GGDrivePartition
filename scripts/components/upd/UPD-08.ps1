#requires -Version 7.2
# UPD-08: formulate regression requirements, not runtime results or patches.
# Public source descriptions are reports/PR leads, even if state is closed.
# https://github.com/rclone/rclone/pull/10806
# https://github.com/rclone/rclone/issues/9943
# https://github.com/rclone/rclone/issues/10186
# https://github.com/rclone/rclone/issues/10791
# https://github.com/rclone/rclone/issues/10803
# https://github.com/rclone/rclone/issues/10731
. (Join-Path $PSScriptRoot '../com/COM-13.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')

function Get-Upd08Definitions {
    # Existing project test issues, not new issue creation or proof of closure.
    return @(
        [pscustomobject]@{
            Number=10806;Kind='pull_request';Category='VFS';Feature='mount';TestId='FS-21';TestIssue=155;Evidence='reports/fs/FS-21.json'
            Scenario='Use synthetic known bytes; overlap a cache download and write to the same range, exercise cache-level synchronization when available and a separate actual mounted path.'
            Expected='Direct backend after writeback equals the intended new bytes and size; no stale overwrite or false success.'
            RequiredLab='Approved isolated Windows WinFsp mount and pinned candidate binary; cache-level reproduction requires an approved verified harness; a mounted pass alone is not proof of the reported race.'
            MaxAttempts=20;TimeoutSeconds=120;Notes='Upstream report is a proposed patch; neither merge nor release nor local reproduction assumed.'
        },
        [pscustomobject]@{
            Number=9943;Kind='issue';Category='VFS/WinFspGlue';Feature='mount';TestId='FS-18';TestIssue=150;Evidence='reports/fs/FS-18.json'
            Scenario='Keep a synthetic destination handle open on an isolated Windows full-cache mount, write temporary replacement, exercise rename/replace and close; repeat concurrent case.'
            Expected='Successful rename yields exact new bytes after direct backend verification. Explicit sharing failure preserves old data; never success with zero-length/truncated content.'
            RequiredLab='Approved isolated Windows WinFsp mount, local synthetic backend, separate cache and config.'
            MaxAttempts=20;TimeoutSeconds=120;Notes='Reported on another backend; cross-backend applicability remains unknown until verified.'
        },
        [pscustomobject]@{
            Number=10186;Kind='issue';Category='VFS';Feature='mount';TestId='FS-22';TestIssue=154;Evidence='reports/fs/FS-22.json'
            Scenario='Keep handle A open; mutate only backend timestamp, allow directory-cache refresh, open B, write/flush/close A; separately grow backend bytes while A remains open and read via B.'
            Expected='Direct backend reflects acknowledged write or explicit conflict; enlarged read matches complete new bytes or explicit error, never silent lost writes or zero-filled success.'
            RequiredLab='Approved isolated mount with actual concurrent open handles, controlled backend and known deterministic test bytes.'
            MaxAttempts=10;TimeoutSeconds=120;Notes='Linux report does not establish Windows candidate behaviour.'
        },
        [pscustomobject]@{
            Number=10791;Kind='issue';Category='Drive';Feature='drive';TestId='FS-22';TestIssue=154;Evidence='reports/fs/FS-22.json'
            Scenario='Use approved loopback fake Drive provider with deterministic file/folder set and synthetic access errors at root and nested listings. Exercise candidate read-only size and lsjson/ls listing, including repeated recursive requests.'
            Expected='Refused listing is surfaced as error/incomplete; never return exit zero as complete for partial/empty results. Verify fixture hashes independently; no source/destination deletion.'
            RequiredLab='Approved isolated Windows pinned candidate and actual loopback provider harness with synthetic credentials only. No real Google account or cloud data.'
            MaxAttempts=30;TimeoutSeconds=120;Notes='The original report also mentions sync deletion; Lite excludes sync/bisync, so do not run them or any destructive command.'
        },
        [pscustomobject]@{
            Number=10803;Kind='issue';Category='VFS/Buffer';Feature='buffer';TestId='MNT-07';TestIssue=113;Evidence='reports/mnt/MNT-07.json'
            Scenario='Check the existing invalid finite cap guard below a required buffer/chunk. For separately approved pinned binary lab, bound synthetic local transfer with undersized cap and compatible-cap control; observe process status.'
            Expected='Lite rejects an incompatible cap before launch; valid control completes with exact hash. Never hang silently; timeout is failure or indeterminate, not pass.'
            RequiredLab='Approved isolated candidate-binary local lab with hard process timeout; static MNT-07 unit evaluation alone is not runtime reproduction.'
            MaxAttempts=3;TimeoutSeconds=45;Notes='Static guard report is a separate control; do not mark upstream hang reproduced or fixed.'
        },
        [pscustomobject]@{
            Number=10731;Kind='issue';Category='Union';Feature='union';TestId='FS-05';TestIssue=139;Evidence='reports/fs/FS-05.json'
            Scenario='For Plus with Union selected, create separate synthetic local source and writeback roots; instrument repeated range/Open operations on the same union object (or verified chunked path) with a fresh writeback cache.'
            Expected='Returned bytes exact; first writeback only, no subsequent self-copy or duplicate upstream objects. Record writeback counts and transfer bytes.'
            RequiredLab='Approved pinned Plus candidate with Union writeback enabled, separate local synthetic roots and instrumented same-object observation; independent reads alone cannot verify the reported defect.'
            MaxAttempts=10;TimeoutSeconds=120;Notes='Core and Plus without Union are not selected; do not imply a runtime pass for unselected feature.'
        }
    )
}

function Resolve-Upd08ReportTarget {
    param([string]$Path,[string]$ApprovedRoot)
    if (-not $IsWindows) { throw [IO.IOException]::new('Verified local Windows report directory required.') }
    foreach ($raw in @($Path,$ApprovedRoot)) {
        if ($raw -cnotmatch '\A[A-Za-z]:[\\/]' -or $raw.Substring(2) -match '[:<>"|?*\p{Cc}]|(^|[\\/])\.\.?([\\/]|$)|~[0-9]+') {
            throw [IO.IOException]::new('Expected ordinary absolute local report paths.')
        }
        foreach ($part in ($raw.Substring(2) -split '[\\/]')) {
            if ($part -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') { throw [IO.IOException]::new('Unsafe report path component.') }
        }
    }
    try {
        # Pure scope and physical volume check before any path metadata.
        $root=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($ApprovedRoot))
        $full=[IO.Path]::GetFullPath($Path)
        if ($root -ceq [IO.Path]::GetPathRoot($root) -or [IO.Path]::GetFileName($full) -cne 'regression-requirements.json' -or
            -not $full.StartsWith($root+'\',[StringComparison]::Ordinal) -or
            -not (Test-GgdpWorkspaceLocalVolume -Letter $full.Substring(0,2).ToUpperInvariant())) { throw 'Unsafe report scope or volume.' }
        $targetProvider=$null;$targetDrive=$null;$rootProvider=$null;$rootDrive=$null
        $target=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path,[ref]$targetProvider,[ref]$targetDrive)
        $rootResolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ApprovedRoot,[ref]$rootProvider,[ref]$rootDrive)
        if ($null -eq $targetProvider -or $targetProvider.Name -cne 'FileSystem' -or $target -cne $full -or
            $null -eq $rootProvider -or $rootProvider.Name -cne 'FileSystem' -or ([IO.Path]::TrimEndingDirectorySeparator($rootResolved)) -cne $root -or
            -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $root) -or
            -not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($target)) -or [IO.Directory]::Exists($target)) { throw 'Unsafe report parent/target.' }
        return [pscustomobject]@{Target=$target;Root=$root;Parent=[IO.Path]::GetDirectoryName($target)}
    } catch { throw [IO.IOException]::new('Report target not within an approved existing local non-reparse root.') }
}
function Invoke-Upd08IssueObservation {
    param([ValidateSet('10806','9943','10186','10791','10803','10731')][int]$Number,[ValidateRange(5,15)][int]$TimeoutSeconds)
    # Fixed official REST issue endpoint only. No comments, PR checkout, auth,
    # alternate endpoint, retries, or applying proposed changes.
    try {
        return Invoke-RestMethod -Uri "https://api.github.com/repos/rclone/rclone/issues/$Number" -Method Get -TimeoutSec $TimeoutSeconds -MaximumRedirection 0 -MaximumRetryCount 0 -Headers @{
            Accept='application/vnd.github+json'
            'X-GitHub-Api-Version'='2022-11-28'
            'User-Agent'='GGDrivePartition-regression-requirements'
        } -ErrorAction Stop
    } catch {
        $statusCode=0
        $response=$_.Exception.PSObject.Properties['Response']
        if ($null -ne $response -and $null -ne $response.Value) {
            $statusProperty=$response.Value.PSObject.Properties['StatusCode']
            if ($null -ne $statusProperty) { $statusCode=[int]$statusProperty.Value }
        }
        $failure=[IO.IOException]::new("Official issue status unavailable (HTTP $statusCode); no retry.")
        $failure.Data['HttpStatus']=$statusCode
        throw $failure
    }
}
function Convert-Upd08Date {
    param([AllowNull()][object]$Date)
    $parsed=[DateTimeOffset]::MinValue
    if ($Date -is [datetime] -or $Date -is [DateTimeOffset]) {$parsed=[DateTimeOffset]$Date}
    elseif ($Date -isnot [string] -or -not [DateTimeOffset]::TryParse($Date,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$parsed)) { throw 'Invalid public issue date.' }
    return $parsed.ToUniversalTime().ToString('o')
}
function Convert-Upd08PublicObservation {
    param([object]$Response,[object]$Definition)
    if ($null -eq $Response -or $Response -is [array] -or
        ($Response.number -isnot [int] -and $Response.number -isnot [long]) -or $Response.number -ne $Definition.Number -or
        $Response.state -isnot [string] -or $Response.state -cnotin @('open','closed')) { throw 'Invalid public issue response.' }
    $kind=if ($null -ne $Response.PSObject.Properties['pull_request'] -and $null -ne $Response.pull_request) {'pull_request'} else {'issue'}
    $path=if ($kind -ceq 'pull_request') {'pull'} else {'issues'}
    $canonicalUrl="https://github.com/rclone/rclone/$path/$($Definition.Number)"
    if ($kind -cne $Definition.Kind -or $Response.html_url -cne $canonicalUrl) { throw 'Public issue identity mismatched.' }
    return [pscustomobject]@{
        Number=$Definition.Number;Kind=$kind;RemoteState=$Response.state;Source=$canonicalUrl;
        ObservedAt=[DateTimeOffset]::UtcNow.ToString('o');CreatedAt=(Convert-Upd08Date -Date $Response.created_at);UpdatedAt=(Convert-Upd08Date -Date $Response.updated_at);
        Interpretation='Public report or PR status only; local reproduction, merged patch, and released fix not established.'
        Verification='PUBLIC_STATUS_ONLY';ReleasedFixVerified=$false
    }
}
function New-Upd08ProfileRequirements {
    param([object]$Definition,[object[]]$Manifests)
    return @(foreach ($oneManifest in $Manifests) {
        $profileName=if ($oneManifest -is [Collections.IDictionary]) {$oneManifest['profile']} else {$oneManifest.profile}
        $backends=if ($oneManifest -is [Collections.IDictionary]) {$oneManifest['backends']} else {$oneManifest.backends}
        $commands=if ($oneManifest -is [Collections.IDictionary]) {$oneManifest['commands']} else {$oneManifest.commands}
        $applicable=switch ($Definition.Feature) {
            'mount' { $commands -ccontains 'mount' -or $commands -ccontains 'cmount' }
            'drive' { $backends -ccontains 'drive' }
            'buffer' { $backends -ccontains 'local' -or $backends -ccontains 'drive' }
            'union' { $backends -ccontains 'union' }
            default {$false}
        }
        [pscustomobject]@{
            Profile=$profileName;Applicability=if ($applicable) {'REQUIRED'} else {'NOT_SELECTED'};
            ReproductionStatus=if ($applicable) {'UNKNOWN'} else {'NOT_APPLICABLE'};
            ExecutionStatus=if ($applicable) {'BLOCKED'} else {'SKIP'};
            Actual=if ($applicable) {'Not executed in an approved actual reproduction lab. No runtime result or fix claim.'} else {'Optional component not selected; no runtime PASS claimed.'}
        }
    })
}

function Get-RegressionTestRequirements {
    <#
    .SYNOPSIS
    Map actual public issue status to requirements. MappingStatus can PASS
    with current status evidence, but RegressionGate is always BLOCKED here:
    this mapper has no authority to run real WinFsp, Drive or union workloads.
    Pass the actual in-process UPD-06 and UPD-07 results from the accepted
    facade; shape checks are not independent authentication of arbitrary data.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowNull()][object]$Classification,
        [Parameter(Mandatory)][AllowNull()][object]$IssueWatch,
        [Parameter(Mandatory)][AllowNull()][AllowEmptyCollection()][object[]]$Manifest,
        [ValidateRange(5,15)][int]$TimeoutSeconds=8,
        [ValidateRange(10,60)][int]$StatusBudgetSeconds=45,
        [ValidateNotNullOrEmpty()][string]$ReportPath=([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../reports/upstream/regression-requirements.json'))),
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$ApprovedReportRoot
    )
    $summary=[ordered]@{
        Id='UPD-08';Status='BLOCKED';MappingStatus='BLOCKED';Reason='ManifestPolicy';Version=$null;ClassificationSource=$null;IssueWatchSource=$null;
        Requirements=@();AdditionalReviewLeads=@();ObservedStatusCount=0;HttpStatus=$null;RegressionGate='BLOCKED';VerifiedReproductions=0;
        ReleaseCandidateApproved=$false;AppliedPatch=$false
    }
    if ($null -eq $Manifest -or $Manifest.Count -lt 1 -or $Manifest.Count -gt 2) { return [pscustomobject]$summary }
    $seenProfiles=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    try {
        foreach ($oneManifest in $Manifest) {
            if ($null -eq $oneManifest -or -not (Test-NoDuplicateModules -Manifest $oneManifest) -or -not (Test-RequiredModules -Manifest $oneManifest)) { return [pscustomobject]$summary }
            $profileName=if ($oneManifest -is [Collections.IDictionary]) {$oneManifest['profile']} else {$oneManifest.profile}
            if (-not $seenProfiles.Add($profileName)) { return [pscustomobject]$summary }
        }
        $summary.Reason='UnverifiedClassification'
        if ($null -eq $Classification -or $Classification.Id -cne 'UPD-06' -or $Classification.Status -cne 'PASS' -or
            $Classification.NeedsReview -isnot [bool] -or -not $Classification.NeedsReview -or
            $Classification.ReleaseCandidateApproved -isnot [bool] -or $Classification.ReleaseCandidateApproved -or
            $Classification.AppliedPatch -isnot [bool] -or $Classification.AppliedPatch -or
            $Classification.Version -isnot [string] -or $Classification.Version -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z' -or
            $Classification.ReleaseBodySha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
            $Classification.ReleaseSource -cne "https://github.com/rclone/rclone/releases/tag/$($Classification.Version)" -or
            $Classification.AdvisorySource -cne 'https://api.github.com/repos/rclone/rclone/security-advisories' -or
            $Classification.ChangelogSource -cne "https://raw.githubusercontent.com/rclone/rclone/$($Classification.Version)/docs/content/changelog.md" -or
            $Classification.Entries -isnot [array] -or $Classification.Entries.Count -lt 1 -or $Classification.Entries.Count -gt 30000 -or
            ($Classification.UnknownCount -isnot [int] -and $Classification.UnknownCount -isnot [long]) -or
            $Classification.UnknownCount -lt 0 -or $Classification.UnknownCount -gt $Classification.Entries.Count) { return [pscustomobject]$summary }
        $categorySet=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $unknownSeen=0
        foreach ($classifiedEntry in $Classification.Entries) {
            if ($null -eq $classifiedEntry -or $classifiedEntry.RequiresReview -isnot [bool] -or -not $classifiedEntry.RequiresReview -or
                $classifiedEntry.Categories -isnot [array] -or $classifiedEntry.Categories.Count -lt 1) { return [pscustomobject]$summary }
            foreach ($categoryName in $classifiedEntry.Categories) {
                if ($categoryName -isnot [string] -or $categoryName -cnotin @('Drive','VFS','WinFspGlue','OAuth','Crypt','Union','RemovedModules','Unknown')) { return [pscustomobject]$summary }
                [void]$categorySet.Add($categoryName)
            }
            if ($classifiedEntry.Categories -ccontains 'Unknown') {$unknownSeen++}
        }
        if ($unknownSeen -ne $Classification.UnknownCount) { return [pscustomobject]$summary }
        [string[]]$observedCategories=@($categorySet)
        [Array]::Sort($observedCategories,[StringComparer]::Ordinal)
        $summary.Version=$Classification.Version
        $summary.ClassificationSource=[pscustomobject]@{ReleaseUrl=$Classification.ReleaseSource;ReleaseBodySha256=$Classification.ReleaseBodySha256;ChangelogUrl=$Classification.ChangelogSource;AdvisoryUrl=$Classification.AdvisorySource;EntryCount=$Classification.Entries.Count;UnknownCount=$Classification.UnknownCount;ObservedCategories=$observedCategories}
        $summary.Reason='UnverifiedIssueWatch'
        if ($null -eq $IssueWatch -or $IssueWatch.source -cne 'https://api.github.com/search/issues' -or $IssueWatch.repository -cne 'rclone/rclone' -or
            $IssueWatch.items -isnot [array] -or $IssueWatch.items.Count -gt 400 -or $IssueWatch.queries -isnot [array] -or $IssueWatch.queries.Count -lt 1 -or
            $IssueWatch.bounded_or_incomplete -isnot [bool]) { return [pscustomobject]$summary }
        $summary.IssueWatchSource=[pscustomobject]@{Source=$IssueWatch.source;ObservedAt=(Convert-Upd08Date -Date $IssueWatch.checked_at);Bounded=$IssueWatch.bounded_or_incomplete;LeadCount=$IssueWatch.items.Count}
        $definitions=@(Get-Upd08Definitions)
        $known=[Collections.Generic.HashSet[long]]::new()
        foreach ($definition in $definitions) { [void]$known.Add([long]$definition.Number) }
        $seenLeads=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $review=[Collections.Generic.List[object]]::new()
        foreach ($lead in $IssueWatch.items) {
            if ($null -eq $lead -or ($lead.number -isnot [int] -and $lead.number -isnot [long]) -or $lead.number -lt 1 -or
                $lead.kind -cnotin @('issue','pull_request') -or $lead.state -cnotin @('open','closed') -or
                $lead.verification -cne 'not-verified' -or $lead.patch_release_status -cne 'not-verified') { return [pscustomobject]$summary }
            $leadPath=if ($lead.kind -ceq 'pull_request') {'pull'} else {'issues'}
            $leadUrl="https://github.com/rclone/rclone/$leadPath/$($lead.number)"
            if ($lead.url -cne $leadUrl -or -not $seenLeads.Add($leadUrl)) { return [pscustomobject]$summary }
            if (-not $known.Contains([long]$lead.number)) {
                $review.Add([pscustomobject]@{Number=$lead.number;Kind=$lead.kind;Source=$leadUrl;ObservedState=$lead.state;ObservedAt=$summary.IssueWatchSource.ObservedAt;
                    RequirementStatus='REVIEW_REQUIRED';ReproductionStatus='UNKNOWN';ReleasedFixVerified=$false;Reason='Unverified search lead; triage before authoring an additional regression case.'})
            }
        }
        $summary.AdditionalReviewLeads=$review.ToArray()
        $planned=[Collections.Generic.List[object]]::new()
        foreach ($definition in $definitions) {
            $planned.Add([pscustomobject]@{
                Number=$definition.Number;Category=$definition.Category;Kind=$definition.Kind
                Source=if ($definition.Kind -ceq 'pull_request') {"https://github.com/rclone/rclone/pull/$($definition.Number)"} else {"https://github.com/rclone/rclone/issues/$($definition.Number)"}
                Observation=$null;TestId=$definition.TestId;TestIssue="https://github.com/hvduong2k5/GGDrivePartition/issues/$($definition.TestIssue)";ExpectedEvidencePath=$definition.Evidence;
                CandidateCategorySignals=[string[]]@(($definition.Category -split '/') | Where-Object {$categorySet.Contains($_)})
                ClassificationInterpretation='Candidate category signals guide review only; absence does not remove a required historical regression.'
                Scenario=$definition.Scenario;Expected=$definition.Expected;RequiredLab=$definition.RequiredLab;MaxAttempts=$definition.MaxAttempts;TimeoutSeconds=$definition.TimeoutSeconds;Notes=$definition.Notes;
                Profiles=@(New-Upd08ProfileRequirements -Definition $definition -Manifests $Manifest)
            })
        }
        $summary.Requirements=$planned.ToArray()
        # Before any public GET, reject unsafe/unapproved report roots; this is
        # a private directory owned by the caller (no concurrent renames).
        $summary.Reason='InvalidReportPath'
        $target=Resolve-Upd08ReportTarget -Path $ReportPath -ApprovedRoot $ApprovedReportRoot
        $timer=[Diagnostics.Stopwatch]::StartNew()
        for ($index=0;$index -lt $definitions.Count;$index++) {
            $summary.Reason='IssueStatusUnavailable'
            $remaining=[int][Math]::Floor($StatusBudgetSeconds-$timer.Elapsed.TotalSeconds)
            if ($remaining -lt 5) { $summary.Reason='IssueStatusDeadline';return [pscustomobject]$summary }
            try { $raw=Invoke-Upd08IssueObservation -Number $definitions[$index].Number -TimeoutSeconds ([Math]::Min($TimeoutSeconds,$remaining)) }
            catch {
                if ($_.Exception.Data.Contains('HttpStatus')) { $summary.HttpStatus=$_.Exception.Data['HttpStatus'] }
                return [pscustomobject]$summary # no retry, no cached-status substitution
            }
            $summary.Reason='IssueIdentityMismatch'
            $planned[$index].Observation=Convert-Upd08PublicObservation -Response $raw -Definition $definitions[$index]
            $summary.ObservedStatusCount++
        }
        $summary.Requirements=$planned.ToArray()
        $summary.Reason='ReportWriteBlocked'
        $checked=Resolve-Upd08ReportTarget -Path $target.Target -ApprovedRoot $target.Root
        if ($checked.Target -cne $target.Target -or $checked.Root -cne $target.Root) { return [pscustomobject]$summary }
        $summary.Status='PASS';$summary.MappingStatus='PASS';$summary.Reason='CurrentStatusMappedNoRuntimeCertification'
        $temp=[IO.Path]::Combine($checked.Parent,('.regressions-'+[Guid]::NewGuid().ToString('n')+'.tmp'))
        $stream=$null;$owned=$false
        try {
            if (-not (Test-PathWithinWorkspace -Path $temp -WorkspaceRoot $checked.Root)) { throw 'Unsafe report stage.' }
            $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject ([pscustomobject]$summary) -Depth 12 -ErrorAction Stop -WarningAction Stop)+[Environment]::NewLine)
            if ($bytes.Length -gt 4MB) { throw 'Report exceeds bound.' }
            $stream=[IO.File]::Open($temp,'CreateNew','Write','None');$owned=$true
            $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true);$stream.Dispose();$stream=$null
            $finalTarget=Resolve-Upd08ReportTarget -Path $checked.Target -ApprovedRoot $checked.Root
            if ($finalTarget.Target -cne $checked.Target -or $finalTarget.Root -cne $checked.Root -or
                -not (Test-PathWithinWorkspace -Path $temp -WorkspaceRoot $checked.Root) -or -not [IO.File]::Exists($temp)) { throw 'Report path changed.' }
            [IO.File]::Move($temp,$finalTarget.Target,$true);$owned=$false
        } catch {$summary.Status='BLOCKED';$summary.MappingStatus='BLOCKED';$summary.Reason='ReportWriteBlocked'}
        finally {
            if ($null -ne $stream) {$stream.Dispose()}
            if ($owned) {
                try {
                    $cleanup=Resolve-Upd08ReportTarget -Path $target.Target -ApprovedRoot $target.Root
                    if ($cleanup.Target -cne $target.Target -or [IO.Path]::GetDirectoryName($temp) -cne $cleanup.Parent -or
                        -not (Test-PathWithinWorkspace -Path $temp -WorkspaceRoot $target.Root)) { throw 'Unsafe stage cleanup.' }
                    if ([IO.File]::Exists($temp)) {[IO.File]::Delete($temp)}
                } catch {$summary.Status='BLOCKED';$summary.MappingStatus='BLOCKED';$summary.Reason='StageCleanupBlocked'}
            }
        }
    } catch {$summary.Status='BLOCKED';$summary.MappingStatus='BLOCKED'}
    return [pscustomobject]$summary
}
