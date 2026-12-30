#requires -Version 7.2
# Conservative review-only classification. Consumes accepted UPD-04/05 public
# records, never fetches a speculative issue/PR, executes notes, applies a
# patch, infers a CVE or severity, or authorizes a release.
# Trusted local report-scope dependencies, never caller-provided scripts.
. (Join-Path $PSScriptRoot '../com/COM-13.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
function Resolve-Upd06ReportTarget {
    param([string]$Path,[string]$ApprovedRoot)
    if (-not $IsWindows) { throw [IO.IOException]::new('A verified local Windows report directory is required.') }
    foreach ($raw in @($Path,$ApprovedRoot)) {
        if ($raw -cnotmatch '\A[A-Za-z]:[\\/]' -or $raw.Substring(2) -match '[:<>"|?*\p{Cc}]|(^|[\\/])\.\.?([\\/]|$)|~[0-9]+') {
            throw [IO.IOException]::new('Expected ordinary absolute local report paths.')
        }
        foreach ($part in ($raw.Substring(2) -split '[\\/]')) {
            if ($part -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') { throw [IO.IOException]::new('Unsafe report path component.') }
        }
    }
    try {
        # Caller must control concurrent renames inside its independently
        # approved private report root; these checks are not an atomic lock.
        # Pure scope/filename check first. Verify the physical local volume
        # before any directory/file metadata or reparse path investigation.
        $root=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($ApprovedRoot))
        $targetFull=[IO.Path]::GetFullPath($Path)
        if ($root -ceq [IO.Path]::GetPathRoot($root) -or
            [IO.Path]::GetFileName($targetFull) -cne 'classified-changes.json' -or
            -not $targetFull.StartsWith($root+'\',[StringComparison]::Ordinal) -or
            -not (Test-GgdpWorkspaceLocalVolume -Letter $targetFull.Substring(0,2).ToUpperInvariant())) { throw 'Report scope or volume rejected.' }
        $targetProvider=$null;$targetDrive=$null
        $target=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path,[ref]$targetProvider,[ref]$targetDrive)
        $rootProvider=$null;$rootDrive=$null
        $rootResolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ApprovedRoot,[ref]$rootProvider,[ref]$rootDrive)
        if ($null -eq $targetProvider -or $targetProvider.Name -cne 'FileSystem' -or $target -cne $targetFull -or
            $null -eq $rootProvider -or $rootProvider.Name -cne 'FileSystem' -or
            ([IO.Path]::TrimEndingDirectorySeparator($rootResolved)) -cne $root -or
            -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $root) -or
            -not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($target)) -or
            [IO.Directory]::Exists($target)) { throw 'Report parent or target is unsafe.' }
        return [pscustomobject]@{Target=$target;Root=$root;Parent=[IO.Path]::GetDirectoryName($target)}
    } catch {
        throw [IO.IOException]::new('Report target outside approved existing local non-reparse directory or cannot be verified.')
    }
}

function Get-Upd06Categories {
    param([AllowEmptyString()][string]$Component,[AllowEmptyString()][string]$Section,[AllowEmptyString()][string]$Text)
    $signal=($Component+' '+$Section+' '+$Text)
    $contextLabels=@($Component -split ' > ')+@($Section)
    $categories=[Collections.Generic.List[string]]::new()
    # Strip URL-only tokens for text signals; source links remain separate
    # provenance. Explicit component paths and headings are useful signals.
    $words=[regex]::Replace($signal,'https?://[^\s<>()]+',' ')
    if ($contextLabels -match '\A(?:google[ -]?drive|drive|backend/drive)\z' -or
        $words -match '\bgoogle[ -]?drive\b|\bbackend/drive\b|(?m)^\s*drive\s*:') { $categories.Add('Drive') }
    if ($words -match '\bvfs\b|\bvfs[-_ ](?:cache|write|read|mount)\b|\bvfs/cache\b') { $categories.Add('VFS') }
    if ($words -match '\bwinfsp\b|\bcgofuse\b|\bcmount\b|\bwindows\s+(?:mount(?:ing)?|drive\s+letter|filesystem|file\s+system)\b|\bmountlib\b') { $categories.Add('WinFspGlue') }
    if ($words -match '\boauth(?:2)?\b|\boauthutil\b|\brefresh[ -]token\b|\baccess[ -]token\b|\btoken\s+refresh\b') { $categories.Add('OAuth') }
    if ($contextLabels -match '\A(?:crypt|backend/crypt)\z' -or
        $words -match '\bbackend/crypt\b|\bcrypt(?:check|decode)?\b') { $categories.Add('Crypt') }
    if ($contextLabels -match '\A(?:union|backend/union)\z' -or
        $words -match '\bbackend/union\b|\bunion\s+(?:backend|policy|upstreams?)\b|\bunion:') { $categories.Add('Union') }
    # RemovedModules refers to explicit excluded public modules in the Lite
    # plan, not a claim that upstream removed those modules or their shared code.
    if ($contextLabels -match '\A(?:(?:cmd|backend)/)?(?:sync|bisync|purge|selfupdate|serve|server|chunker|compress|archive|s3|onedrive|dropbox|ftp|sftp|webdav)\z' -or
        $words -match '(?:\bcmd/|\bbackend/)(?:sync|bisync|purge|selfupdate|serve|server|chunker|compress|archive|s3|onedrive|dropbox|ftp|sftp|webdav)\b|\brclone\s+(?:sync|bisync|purge|selfupdate|serve|server|archive)\b|\b(?:bisync|selfupdate|chunker|purge)\b') { $categories.Add('RemovedModules') }
    # Plain "sync", "drive letter", "encryption", or "union" without context
    # does not establish a particular backend or removed module.
    if ($categories.Count -eq 0) { $categories.Add('Unknown') }
    return ,$categories.ToArray()
}
function Get-Upd06Relevance {
    param([string[]]$Categories,[object]$Manifest)
    $backends=if ($Manifest -is [Collections.IDictionary]) {$Manifest['backends']} else {$Manifest.backends}
    $commands=if ($Manifest -is [Collections.IDictionary]) {$Manifest['commands']} else {$Manifest.commands}
    $profileName=if ($Manifest -is [Collections.IDictionary]) {$Manifest['profile']} else {$Manifest.profile}
    $detail=[Collections.Generic.List[object]]::new()
    foreach ($category in $Categories) {
        $relevance=switch ($category) {
            'Drive' { if ($backends -ccontains 'drive') {'SelectedComponent'} else {'ReviewSharedOrUnselected'} }
            'VFS' { if ($commands -ccontains 'mount' -or $commands -ccontains 'cmount') {'CoreSharedReview'} else {'ReviewSharedOrUnselected'} }
            'WinFspGlue' { if ($commands -ccontains 'mount' -or $commands -ccontains 'cmount') {'CoreSharedReview'} else {'ReviewSharedOrUnselected'} }
            'OAuth' { if ($backends -ccontains 'drive' -or $commands -ccontains 'authorize' -or $commands -ccontains 'config') {'CoreSharedReview'} else {'ReviewSharedOrUnselected'} }
            'Crypt' { if ($backends -ccontains 'crypt') {'SelectedComponent'} else {'OptionalNotSelectedReview'} }
            'Union' { if ($backends -ccontains 'union') {'SelectedComponent'} else {'OptionalNotSelectedReview'} }
            'RemovedModules' {'ExcludedPublicModuleReviewSharedRisk'}
            'Unknown' {'UnknownRequiresReview'}
            default {'UnknownRequiresReview'}
        }
        $detail.Add([pscustomobject]@{Category=$category;Relevance=$relevance})
    }
    return [pscustomobject]@{Profile=$profileName;Categories=$detail.ToArray();RequiresReview=$true}
}
function New-Upd06ClassifiedRecord {
    param(
        [string]$Kind,[string]$Release,[string]$Source,[string]$Location,
        [AllowEmptyString()][string]$Component,[AllowEmptyString()][string]$Section,[AllowEmptyString()][string]$Text,
        [object[]]$Manifests,[AllowNull()][object]$PublishedSecurity
    )
    $categories=Get-Upd06Categories -Component $Component -Section $Section -Text $Text
    $relevance=@(foreach ($oneManifest in $Manifests) { Get-Upd06Relevance -Categories $categories -Manifest $oneManifest })
    # Preserve exact evidence identity/locator and digest rather than emitting
    # arbitrary upstream Markdown. Reviewers can open the official source.
    return [pscustomobject]@{
        Kind=$Kind;Release=$Release;Source=$Source;Location=$Location;
        TextSha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLowerInvariant();
        Categories=[string[]]$categories;Relevance=$relevance;RequiresReview=$true;
        Unknown=($categories -ccontains 'Unknown');PublishedSecurity=$PublishedSecurity
    }
}
function Classify-UpstreamChanges {
    <#
    .SYNOPSIS
    Classify official UPD-04 release body and UPD-05 security/changelog records.
    PASS means classification completed, never that the release is approved.
    Unknown and excluded modules require review (shared dependencies may apply).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowNull()][object]$Changelog,
        [Parameter(Mandatory)][AllowNull()][object]$SecurityReport,
        [Parameter(Mandatory)][AllowNull()][AllowEmptyCollection()][object[]]$Manifest,
        [ValidateNotNullOrEmpty()][string]$ReportPath=([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../reports/upstream/classified-changes.json'))),
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$ApprovedReportRoot
    )
    $result=[ordered]@{Id='UPD-06';Status='BLOCKED';Reason='ManifestPolicy';Version=$null;PublishedAt=$null;ReleaseBodySha256=$null;ReleaseSource=$null;AdvisorySource=$null;ChangelogSource=$null;Entries=@();UnknownCount=0;NeedsReview=$true;ReleaseCandidateApproved=$false;AppliedPatch=$false}
    if ($null -eq $Manifest -or $Manifest.Count -lt 1 -or $Manifest.Count -gt 2) { return [pscustomobject]$result }
    $seenProfiles=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    try {
        foreach ($oneManifest in $Manifest) {
            if ($null -eq $oneManifest -or -not (Test-NoDuplicateModules -Manifest $oneManifest) -or -not (Test-RequiredModules -Manifest $oneManifest)) { return [pscustomobject]$result }
            $profileName=if ($oneManifest -is [Collections.IDictionary]) {$oneManifest['profile']} else {$oneManifest.profile}
            if (-not $seenProfiles.Add($profileName)) { return [pscustomobject]$result }
        }
        $result.Reason='UnverifiedChangelog'
        if ($null -eq $Changelog -or $Changelog.status -cne 'PASS' -or
            $Changelog.tag_name -isnot [string] -or $Changelog.tag_name -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z' -or
            $Changelog.release_url -cne "https://github.com/rclone/rclone/releases/tag/$($Changelog.tag_name)" -or
            $Changelog.api_url -cne "https://api.github.com/repos/rclone/rclone/releases/tags/$($Changelog.tag_name)" -or
            $Changelog.changelog_url -cne 'https://rclone.org/changelog/' -or
            $null -eq $Changelog.published_at -or $Changelog.body -isnot [string] -or [string]::IsNullOrWhiteSpace($Changelog.body) -or
            $Changelog.body.Length -gt 2MB -or $Changelog.body_length -ne $Changelog.body.Length -or
            $Changelog.body_sha256 -cne [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Changelog.body))).ToLowerInvariant()) { return [pscustomobject]$result }
        $tag=$Changelog.tag_name
        $published=([DateTimeOffset]$Changelog.published_at).ToUniversalTime().ToString('o')
        $result.Reason='UnverifiedSecurityReport'
        if ($null -eq $SecurityReport -or $SecurityReport.Id -cne 'UPD-05' -or $SecurityReport.Status -cne 'PASS' -or
            $SecurityReport.Version -cne $tag -or $SecurityReport.AdvisoryStatus -cne 'Retrieved' -or $SecurityReport.ChangelogStatus -cne 'Retrieved' -or
            $SecurityReport.AdvisorySource -cne 'https://api.github.com/repos/rclone/rclone/security-advisories' -or
            $SecurityReport.ChangelogSource -cne "https://raw.githubusercontent.com/rclone/rclone/$tag/docs/content/changelog.md" -or
            $SecurityReport.Advisories -isnot [array] -or $SecurityReport.ChangelogFindings -isnot [array] -or
            $SecurityReport.Advisories.Count -gt 500 -or $SecurityReport.ChangelogFindings.Count -gt 5000) { return [pscustomobject]$result }
        if ($SecurityReport.Baseline -isnot [string] -or $SecurityReport.Baseline -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z' -or
            [version]$SecurityReport.Baseline.Substring(1) -gt [version]$tag.Substring(1)) { return [pscustomobject]$result }
        $baselineVersion=[version]$SecurityReport.Baseline.Substring(1)
        $candidateVersion=[version]$tag.Substring(1)
        $result.Version=$tag;$result.PublishedAt=$published;$result.ReleaseBodySha256=$Changelog.body_sha256;$result.ReleaseSource=$Changelog.release_url
        $result.AdvisorySource=$SecurityReport.AdvisorySource;$result.ChangelogSource=$SecurityReport.ChangelogSource
        $result.Reason='InvalidReportPath'
        $approvedTarget=Resolve-Upd06ReportTarget -Path $ReportPath -ApprovedRoot $ApprovedReportRoot
        $result.Reason='InvalidPublishedEvidence'
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $entries=[Collections.Generic.List[object]]::new()
        $lines=@($Changelog.body -split '\r?\n')
        if ($lines.Count -gt 20000) { return [pscustomobject]$result }
        $section='';$stack=[Collections.Generic.List[object]]::new()
        $fence=$false
        for ($lineIndex=0;$lineIndex -lt $lines.Count;$lineIndex++) {
            if ($timer.Elapsed.TotalSeconds -gt 45 -or $entries.Count -ge 30000) { $result.Reason='ClassificationBoundExceeded';return [pscustomobject]$result }
            $lineText=$lines[$lineIndex]
            if ([string]::IsNullOrWhiteSpace($lineText)) { continue }
            # Fenced text is opaque, never treated as a fix. Preserve unknown
            # review record for the start of a code fence.
            if ($lineText -match '^\s*(?:\x60{3,}|~{3,})') {
                if (-not $fence) {
                    $entries.Add((New-Upd06ClassifiedRecord -Kind 'ReleaseNotesUnparsed' -Release $tag -Source $Changelog.release_url -Location "line:$($lineIndex+1)" -Component '' -Section '' -Text 'Fenced content requires review' -Manifests $Manifest -PublishedSecurity $null))
                }
                $fence=-not $fence;continue
            }
            if ($fence) { continue }
            if ($lineText -match '^\s*#{1,6}\s+(.+)$') {
                $section=$Matches[1];$stack.Clear();continue
            }
            $text=$lineText.Trim();$component=''
            if ($lineText -match '^(\s*)[-*+]\s+(.+)$') {
                $indent=$Matches[1].Length;$text=$Matches[2].Trim()
                while ($stack.Count -gt 0 -and $stack[$stack.Count-1].Indent -ge $indent) { $stack.RemoveAt($stack.Count-1) }
                $next=$lineIndex+1
                while ($next -lt $lines.Count -and [string]::IsNullOrWhiteSpace($lines[$next])) {$next++}
                if ($text -match '\A[A-Za-z0-9 _/-]{1,64}:?\z' -and $next -lt $lines.Count -and
                    $lines[$next] -match '^(\s*)[-*+]\s+' -and $Matches[1].Length -gt $indent) {
                    # The label is a heading only when a nested bullet exists.
                    $stack.Add([pscustomobject]@{Indent=$indent;Text=$text.TrimEnd(':')});continue
                }
                if ($stack.Count -gt 0) { $component=($stack | ForEach-Object Text) -join ' > ' }
            } else { $stack.Clear() }
            $entries.Add((New-Upd06ClassifiedRecord -Kind 'ReleaseNotes' -Release $tag -Source $Changelog.release_url -Location "line:$($lineIndex+1)" -Component $component -Section $section -Text $text -Manifests $Manifest -PublishedSecurity $null))
        }
        # Changelog entries from UPD-05 are separate official evidence (not
        # merged by fuzzy matching or treated as new CVEs/fixed vulnerabilities).
        for ($findingIndex=0;$findingIndex -lt $SecurityReport.ChangelogFindings.Count;$findingIndex++) {
            if ($timer.Elapsed.TotalSeconds -gt 45 -or $entries.Count -ge 30000) { $result.Reason='ClassificationBoundExceeded';return [pscustomobject]$result }
            $finding=$SecurityReport.ChangelogFindings[$findingIndex]
            if ($null -eq $finding -or $finding.Release -isnot [string] -or $finding.Release -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z' -or
                ([version]$finding.Release.Substring(1) -lt $baselineVersion) -or ([version]$finding.Release.Substring(1) -gt $candidateVersion) -or
                $finding.PublishedNote -isnot [string] -or $finding.PublishedNote.Length -gt 65536 -or $finding.SecurityExplicit -isnot [bool]) { return [pscustomobject]$result }
            $security=[pscustomobject]@{SecurityExplicit=$finding.SecurityExplicit;GHSA=$finding.GHSA;CVE=$finding.CVE;Severity=$finding.Severity;FixConfirmed=$false}
            $entries.Add((New-Upd06ClassifiedRecord -Kind 'PublishedChangelogFinding' -Release $finding.Release -Source $SecurityReport.ChangelogSource -Location "finding:$findingIndex" -Component ([string]$finding.Component) -Section ([string]$finding.Section) -Text $finding.PublishedNote -Manifests $Manifest -PublishedSecurity $security))
        }
        foreach ($advisory in $SecurityReport.Advisories) {
            if ($null -eq $advisory -or $advisory.GHSA -isnot [string] -or $advisory.GHSA -cnotmatch '\AGHSA-[23456789cfghjmpqrvwx]{4}-[23456789cfghjmpqrvwx]{4}-[23456789cfghjmpqrvwx]{4}\z' -or
                $advisory.Source -cne "https://github.com/rclone/rclone/security/advisories/$($advisory.GHSA)" -or $advisory.Vulnerabilities -isnot [array] -or $advisory.Vulnerabilities.Count -gt 500) { return [pscustomobject]$result }
            $security=[pscustomobject]@{GHSA=$advisory.GHSA;CVE=$advisory.CVE;Severity=$advisory.Severity;Published=$advisory.Published;Updated=$advisory.Updated;FixConfirmed=$false}
            if ($advisory.Vulnerabilities.Count -eq 0) {
                $entries.Add((New-Upd06ClassifiedRecord -Kind 'PublishedAdvisory' -Release $tag -Source $advisory.Source -Location $advisory.GHSA -Component '' -Section '' -Text ([string]$advisory.Summary) -Manifests $Manifest -PublishedSecurity $security))
            }
            for ($vulnIndex=0;$vulnIndex -lt $advisory.Vulnerabilities.Count;$vulnIndex++) {
                if ($timer.Elapsed.TotalSeconds -gt 45 -or $entries.Count -ge 30000) { $result.Reason='ClassificationBoundExceeded';return [pscustomobject]$result }
                $vulnerability=$advisory.Vulnerabilities[$vulnIndex]
                if ($null -eq $vulnerability -or $vulnerability.Package -isnot [string] -or
                    $vulnerability.Baseline -cnotin @('Affected','OutsidePublishedRange','Unknown') -or
                    $vulnerability.Candidate -cnotin @('Affected','OutsidePublishedRange','Unknown')) { return [pscustomobject]$result }
                $published=[pscustomobject]@{
                    GHSA=$security.GHSA;CVE=$security.CVE;Severity=$security.Severity;Published=$security.Published;Updated=$security.Updated;
                    Package=$vulnerability.Package;Ecosystem=$vulnerability.Ecosystem;AffectedRange=$vulnerability.AffectedRange;
                    PublishedPatchedVersions=$vulnerability.PublishedPatchedVersions;Baseline=$vulnerability.Baseline;Candidate=$vulnerability.Candidate;FixConfirmed=$false
                }
                $entries.Add((New-Upd06ClassifiedRecord -Kind 'PublishedAdvisory' -Release $tag -Source $advisory.Source -Location "$($advisory.GHSA):vulnerability:$vulnIndex" -Component $vulnerability.Package -Section '' -Text ([string]$advisory.Summary) -Manifests $Manifest -PublishedSecurity $published))
            }
            if ($entries.Count -gt 30000) { return [pscustomobject]$result }
        }
        if ($entries.Count -eq 0) {
            $entries.Add((New-Upd06ClassifiedRecord -Kind 'ReleaseNotesUnparsed' -Release $tag -Source $Changelog.release_url -Location 'body' -Component '' -Section '' -Text 'No parseable change entries; review full official source' -Manifests $Manifest -PublishedSecurity $null))
        }
        $result.Entries=$entries.ToArray()
        $result.UnknownCount=@($result.Entries | Where-Object Unknown).Count
        $result.Reason='ClassificationCompleteReviewRequired'
        $stream=$null;$owned=$false;$temp=$null
        try {
            # Re-verify the exact approved target and existing directory before
            # staging, then recheck again immediately before the atomic move.
            # No creation of report roots or parent directories is permitted.
            $result.Reason='ReportWriteBlocked'
            $checked=Resolve-Upd06ReportTarget -Path $approvedTarget.Target -ApprovedRoot $approvedTarget.Root
            if ($checked.Target -cne $approvedTarget.Target -or $checked.Root -cne $approvedTarget.Root) { throw 'Report target changed.' }
            $result.Reason='ClassificationCompleteReviewRequired'
            $result.Status='PASS'
            $payload=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject ([pscustomobject]$result) -Depth 12 -ErrorAction Stop -WarningAction Stop)+[Environment]::NewLine)
            if ($payload.Length -gt 32MB) { throw 'Classification report bound exceeded.' }
            $temp=[IO.Path]::Combine($checked.Parent,('.classified-'+[Guid]::NewGuid().ToString('n')+'.tmp'))
            if (-not (Test-PathWithinWorkspace -Path $temp -WorkspaceRoot $checked.Root)) { throw 'Unsafe temporary report path.' }
            $stream=[IO.File]::Open($temp,'CreateNew','Write','None');$owned=$true
            $stream.Write($payload,0,$payload.Length);$stream.Flush($true);$stream.Dispose();$stream=$null
            $finalTarget=Resolve-Upd06ReportTarget -Path $checked.Target -ApprovedRoot $checked.Root
            if ($finalTarget.Target -cne $checked.Target -or $finalTarget.Root -cne $checked.Root -or
                -not (Test-PathWithinWorkspace -Path $temp -WorkspaceRoot $checked.Root) -or -not [IO.File]::Exists($temp)) { throw 'Report target or staged file changed.' }
            [IO.File]::Move($temp,$finalTarget.Target,$true);$owned=$false
        } catch {
            $result.Status='BLOCKED';$result.Reason='ReportWriteBlocked'
        } finally {
            if ($null -ne $stream) {$stream.Dispose()}
            if ($owned -and $null -ne $temp) {
                # Remove only our own stage after re-establishing scope; if
                # scope cannot be verified, leave it for isolated lab review.
                try {
                    $cleanupTarget=Resolve-Upd06ReportTarget -Path $approvedTarget.Target -ApprovedRoot $approvedTarget.Root
                    if ($cleanupTarget.Target -cne $approvedTarget.Target -or
                        [IO.Path]::GetDirectoryName($temp) -cne $cleanupTarget.Parent -or
                        -not (Test-PathWithinWorkspace -Path $temp -WorkspaceRoot $approvedTarget.Root)) { throw 'Unsafe staged report cleanup.' }
                    if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
                } catch { $result.Status='BLOCKED';$result.Reason='ReportStageCleanupBlocked' }
            }
        }
    } catch { $result.Status='BLOCKED' }
    return [pscustomobject]$result
}
