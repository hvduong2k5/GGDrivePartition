#requires -Version 7.2
# AUTO-04: pure stable candidate identity/deduplication decision only.
# No GET, filesystem/state write, scheduling, retry, build, install, release
# or publication. Caller supplies freshly observed UPD-02 metadata and
# independently verified tag commit / reviewed patch digest for this profile.
# https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule
function ConvertTo-Auto04ExactRecord {
    param([AllowNull()][object]$Value,[string[]]$Keys)
    if ($null -eq $Value -or ($Value -isnot [Collections.IDictionary] -and $Value -isnot [pscustomobject])) {
        throw 'Missing or invalid record.'
    }
    $actual=if ($Value -is [Collections.IDictionary]) { @($Value.Keys) } else { @($Value.PSObject.Properties.Name) }
    if ($actual.Count -ne $Keys.Count) { throw 'Unexpected record fields.' }
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $record=[ordered]@{}
    foreach ($name in $actual) {
        if ($name -isnot [string] -or $Keys -cnotcontains $name -or -not $seen.Add($name)) { throw 'Unexpected, duplicate or case-aliased field.' }
        $record[$name]=if ($Value -is [Collections.IDictionary]) {$Value[$name]} else {$Value.PSObject.Properties[$name].Value}
    }
    foreach ($name in $Keys) { if (@($record.Keys) -cnotcontains $name) { throw 'Required field absent.' } }
    return $record
}
function Test-Auto04StableTag {
    param([AllowNull()][object]$Value)
    return ($Value -is [string] -and $Value.Length -le 192 -and $Value -cmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z')
}
function ConvertTo-Auto04UtcTime {
    param([AllowNull()][object]$Value)
    $parsed=[DateTimeOffset]::MinValue
    if ($Value -is [DateTimeOffset]) { $parsed=$Value }
    elseif ($Value -is [datetime] -and $Value.Kind -eq [DateTimeKind]::Utc) { $parsed=[DateTimeOffset]$Value }
    elseif ($Value -isnot [string] -or $Value.Length -gt 40 -or
        $Value -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,7})?(?:Z|\+00:00)\z' -or
        -not [DateTimeOffset]::TryParse($Value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$parsed)) { throw 'Invalid UTC timestamp.' }
    if ($parsed.Offset -ne [TimeSpan]::Zero) { throw 'Timestamp is not UTC.' }
    return $parsed
}
function Test-UnseenUpstreamRelease {
    <#
    .SYNOPSIS
    Classify a candidate from supplied release metadata, exact resolved commit,
    reviewed patch digest and accepted per-profile AUTO-03 state. No I/O.
    .OUTPUTS
    PASS/Evaluate => a new identity is eligible for further evaluation only,
    not authorization to build or retry. PASS/AlreadyEvaluated => exact tuple
    already has PASS/FAIL; no repeat. BLOCKED/Hold => unknown or incomplete.
    FAIL/Reject => draft/prerelease, version rollback or same-tag rewrite.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position=0)][AllowNull()][object]$Latest,
        [Parameter(Position=1)][AllowNull()][object]$State,
        [AllowNull()][object]$LatestCommit,
        [AllowNull()][object]$Profile,
        [AllowNull()][object]$PatchDigest
    )
    $r=[ordered]@{Id='AUTO-04';Status='BLOCKED';Stage='latest-input';Decision='Hold';Reason='UnknownLatestMetadata'
        LatestTag=$null;LatestCommit=$null;Profile=$null;PatchDigest=$null;PreviousTag=$null;PreviousCommit=$null;PreviousPatchDigest=$null;PreviousResult=$null
        Comparison=$null;Relation=$null;SameCandidate=$null;NeedsEvaluation=$false;AlreadyEvaluated=$false
        RetryAuthorized=$false;ProvenanceVerified=$false;FreshObservationVerified=$false
        NoNetwork=$true;NoStateWrite=$true;NoBuild=$true;NoInstall=$true;NoScheduling=$true;NoReleasePublication=$true}
    try {
        # Exact UPD-02 record shape. Explicit draft/prerelease not eligible;
        # malformed/unknown metadata instead holds, never a positive decision.
        $latestRecord=ConvertTo-Auto04ExactRecord -Value $Latest -Keys @('tag_name','html_url','prerelease','draft','published_at','checked_at')
        if ($latestRecord.draft -isnot [bool] -or $latestRecord.prerelease -isnot [bool]) { return [pscustomobject]$r }
        if ($latestRecord.draft -or $latestRecord.prerelease) {
            $r.Status='FAIL';$r.Decision='Reject';$r.Reason='DraftOrPrerelease';return [pscustomobject]$r
        }
        $tag=$latestRecord.tag_name
        if (-not (Test-Auto04StableTag -Value $tag)) {
            if ($tag -is [string] -and $tag.Length -le 192 -and $tag -cmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)[-+].+\z') {
                $r.Status='FAIL';$r.Decision='Reject';$r.Reason='NonStableUpstreamTag'
            }
            return [pscustomobject]$r
        }
        if ($latestRecord.html_url -isnot [string] -or $latestRecord.html_url -cne "https://github.com/rclone/rclone/releases/tag/$tag") { return [pscustomobject]$r }
        $publishedAt=ConvertTo-Auto04UtcTime -Value $latestRecord.published_at
        $checkedAt=ConvertTo-Auto04UtcTime -Value $latestRecord.checked_at
        if ($checkedAt -lt $publishedAt) { return [pscustomobject]$r }
        $r.Stage='candidate-identity';$r.Reason='UnknownCandidateIdentity'
        if ($LatestCommit -isnot [string] -or $LatestCommit -cnotmatch '\A[0-9a-f]{40}\z' -or $LatestCommit -ceq ('0'*40) -or
            $PatchDigest -isnot [string] -or $PatchDigest -cnotmatch '\A[0-9a-f]{64}\z' -or $PatchDigest -ceq ('0'*64) -or
            $Profile -isnot [string] -or $Profile -cnotin @('core','plus')) { return [pscustomobject]$r }
        $r.LatestTag=$tag;$r.LatestCommit=$LatestCommit;$r.Profile=$Profile;$r.PatchDigest=$PatchDigest

        # AUTO-03: missing or corrupt state is unknown, not "unseen".
        $r.Stage='state';$r.Reason='UnknownEvaluationState'
        $prior=ConvertTo-Auto04ExactRecord -Value $State -Keys @('schemaVersion','tag','commit','profile','patchDigest','result','evaluatedAtUtc')
        if (($prior.schemaVersion -isnot [int] -and $prior.schemaVersion -isnot [long]) -or $prior.schemaVersion -ne 1 -or
            -not (Test-Auto04StableTag -Value $prior.tag) -or $prior.commit -isnot [string] -or $prior.commit -cnotmatch '\A[0-9a-f]{40}\z' -or $prior.commit -ceq ('0'*40) -or
            $prior.patchDigest -isnot [string] -or $prior.patchDigest -cnotmatch '\A[0-9a-f]{64}\z' -or $prior.patchDigest -ceq ('0'*64) -or
            $prior.profile -isnot [string] -or $prior.profile -cnotin @('core','plus') -or
            $prior.result -isnot [string] -or $prior.result -cnotin @('PASS','FAIL','SKIP','BLOCKED')) { return [pscustomobject]$r }
        $evaluatedAt=ConvertTo-Auto04UtcTime -Value $prior.evaluatedAtUtc
        if ($prior.profile -cne $Profile) { $r.Reason='StateProfileMismatch';return [pscustomobject]$r }
        # A supplied observation older than persisted evaluation is stale.
        # This relative check is deterministic; no wall clock or GET here.
        if ($checkedAt -lt $evaluatedAt) { $r.Reason='LatestObservationOlderThanState';return [pscustomobject]$r }
        $r.PreviousTag=$prior.tag;$r.PreviousCommit=$prior.commit;$r.PreviousPatchDigest=$prior.patchDigest;$r.PreviousResult=$prior.result
        $r.Stage='version-compare';$r.Reason='VersionComparisonUnavailable'
        if (-not (Get-Command Compare-ReleaseVersions -CommandType Function -ErrorAction SilentlyContinue)) { return [pscustomobject]$r }
        # Accepted UPD-03 compares CURRENT versus LATEST. Exact stable tags
        # only: no lexical version sort, no custom suffix treated as tag.
        $cmp=Compare-ReleaseVersions -Current $prior.tag -Latest $tag
        if ($cmp.Id -cne 'UPD-03' -or $cmp.Status -cne 'PASS' -or $cmp.Stage -cne 'complete' -or
            $cmp.Comparison -isnot [int] -or $cmp.Comparison -notin @(-1,0,1) -or $cmp.LatestStable -isnot [bool] -or -not $cmp.LatestStable -or
            $cmp.Current.UpstreamVersion -cne $prior.tag -or $cmp.Latest.UpstreamVersion -cne $tag -or
            $cmp.Current.CustomSuffix -cne '' -or $cmp.Latest.CustomSuffix -cne '' -or
            $cmp.Current.IsPrerelease -ne $false -or $cmp.Latest.IsPrerelease -ne $false -or
            $cmp.UpdateAvailable -ne ($cmp.Comparison -eq -1) -or $cmp.StableUpdateEligible -ne ($cmp.Comparison -eq -1)) { return [pscustomobject]$r }
        foreach ($flag in @('NoNetwork','NoWrites','NoBuild','NoInstall','NoScheduling','NoReleasePublication')) {
            if ($cmp.$flag -isnot [bool] -or -not $cmp.$flag) { return [pscustomobject]$r }
        }
        $expectedRelation=if ($cmp.Comparison -lt 0) {'Older'} elseif ($cmp.Comparison -gt 0) {'Newer'} else {'Equal'}
        if ($cmp.Relation -cne $expectedRelation) { return [pscustomobject]$r }
        $r.Comparison=$cmp.Comparison;$r.Relation=$cmp.Relation
        $sameTag=$tag -ceq $prior.tag
        $sameCommit=$LatestCommit -ceq $prior.commit
        $samePatch=$PatchDigest -ceq $prior.patchDigest
        $r.SameCandidate=($sameTag -and $sameCommit -and $samePatch)

        $r.Stage='decision'
        if ($cmp.Comparison -gt 0) {
            $r.Status='FAIL';$r.Decision='Reject';$r.Reason='VersionRollback';return [pscustomobject]$r
        }
        # Stable upstream tags are immutable for this pipeline. A changed
        # commit under the same tag is a provenance conflict, not a candidate.
        if ($cmp.Comparison -eq 0 -and (-not $sameTag -or -not $sameCommit)) {
            $r.Status='FAIL';$r.Decision='Reject';$r.Reason='StableTagIdentityChanged';return [pscustomobject]$r
        }
        if ($prior.result -cnotin @('PASS','FAIL')) {
            # SKIP/BLOCKED is unresolved; hold even if tag or digest differs.
            # No retry, lock stealing, bootstrap or production policy here.
            $r.Reason='PreviousEvaluationUnresolved';return [pscustomobject]$r
        }
        if ($r.SameCandidate) {
            $r.Status='PASS';$r.Stage='complete';$r.Decision='AlreadyEvaluated';$r.Reason='ExactCandidateAlreadyTerminal';$r.AlreadyEvaluated=$true
            return [pscustomobject]$r
        }
        # Newer stable tag or same stable tag/commit with a different reviewed
        # patch digest => distinct identity, NOT retry of an existing candidate.
        $r.Status='PASS';$r.Stage='complete';$r.Decision='Evaluate';$r.NeedsEvaluation=$true
        $r.Reason=if ($cmp.Comparison -lt 0) {'NewerStableTag'} else {'DifferentReviewedPatchDigest'}
    } catch {
        # Never echo caller payload, URI, token, raw exception, or arbitrary
        # record fields. A malformed or inaccessible proof holds.
        $r.Status='BLOCKED';$r.Decision='Hold';$r.NeedsEvaluation=$false;$r.AlreadyEvaluated=$false
    }
    return [pscustomobject]$r
}
