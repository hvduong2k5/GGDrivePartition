#requires -Version 7.2
# Pure preflight input validation only. No dispatch, retry, candidate or release authorization.
function Add-ManualWorkflowDispatch {
    [CmdletBinding()]
    param([AllowNull()][object]$UpstreamTag='',[AllowNull()][object]$RetryCandidate=$false,[AllowNull()][object]$StableMetadata=$null)
    if ($UpstreamTag -isnot [string] -or $UpstreamTag.Length -gt 40 -or
        ($UpstreamTag.Length -ne 0 -and $UpstreamTag -cnotmatch '\Av(?:0|[1-9][0-9]{0,9})\.(?:0|[1-9][0-9]{0,9})\.(?:0|[1-9][0-9]{0,9})\z') -or $RetryCandidate -isnot [bool]) {
        throw 'Strict stable tag string and boolean retry input required.'
    }
    if($RetryCandidate -and $UpstreamTag.Length -eq 0){throw 'Explicit stable tag required for retry request.'}
    $selected=$null;$reason='IndependentStableMetadataRequired'
    $metadataShapeValid=$false
    if($null -ne $StableMetadata){
        # Accepted UPD-02 returns a PSCustomObject with only NoteProperty
        # fields. Refuse dictionaries (including custom comparers), adapted
        # objects and executable property getters before reading any values.
        if($StableMetadata -isnot [pscustomobject] -or $StableMetadata -is [Collections.IDictionary] -or
            $StableMetadata.PSObject.BaseObject -isnot [System.Management.Automation.PSCustomObject]){
            throw 'Exact plain UPD-02 NoteProperty record required.'
        }
        $properties=@($StableMetadata.PSObject.Properties)
        $required=@('tag_name','html_url','prerelease','draft','published_at','checked_at')
        $set=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        if($properties.Count -ne $required.Count){throw 'Invalid exact metadata field count.'}
        foreach($prop in $properties){
            if($prop -isnot [System.Management.Automation.PSNoteProperty] -or
                $prop.Name -cnotmatch '\A[a-z_]+\z' -or -not $set.Add($prop.Name)){throw 'Invalid exact inert NoteProperty metadata fields.'}
        }
        foreach($k in $required){if(-not $set.Contains($k)){throw 'Invalid exact metadata fields.'}}
        # All metadata members are exact inert stored values before copying.
        # Subsequent member checks use only a locally created plain map.
        $safe=[ordered]@{}
        foreach($prop in $properties){$safe.Add($prop.Name,$prop.Value)}
        $StableMetadata=$safe
        if($StableMetadata.tag_name -isnot [string] -or $StableMetadata.tag_name.Length -gt 40 -or
            $StableMetadata.tag_name -cnotmatch '\Av(?:0|[1-9][0-9]{0,9})\.(?:0|[1-9][0-9]{0,9})\.(?:0|[1-9][0-9]{0,9})\z' -or
            $StableMetadata.html_url -isnot [string] -or -not [string]::Equals($StableMetadata.html_url,('https://github.com/rclone/rclone/releases/tag/'+$StableMetadata.tag_name),[StringComparison]::Ordinal) -or
            $StableMetadata.draft -isnot [bool] -or $StableMetadata.prerelease -isnot [bool] -or $StableMetadata.draft -or $StableMetadata.prerelease){throw 'Stable official release metadata shape invalid.'}
        $dates=@()
        foreach($value in @($StableMetadata.published_at,$StableMetadata.checked_at)){
            [datetimeoffset]$parsed=[datetimeoffset]::MinValue
            if($value -isnot [string] -or $value.Length -gt 40 -or $value -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,7})?(?:Z|\+00:00)\z' -or
              -not [datetimeoffset]::TryParse($value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$parsed) -or $parsed.Offset -ne [timespan]::Zero){throw 'Invalid exact UTC metadata times.'}
            $dates+=,$parsed
        }
        if($dates[0] -gt $dates[1]){throw 'Release metadata timestamp order invalid.'}
        if($UpstreamTag.Length -ne 0 -and -not [string]::Equals($UpstreamTag,$StableMetadata.tag_name,[StringComparison]::Ordinal)){throw 'Requested tag conflicts with supplied stable metadata.'}
        $selected=$StableMetadata.tag_name;$metadataShapeValid=$true
        $reason=if($RetryCandidate){'RetryPolicyGateLeaseAndIndependentMetadataRequired'}else{'CandidateGateLeaseAndIndependentMetadataRequired'}
    }
    # Caller-supplied metadata is shape-checked, never trusted as authoritative.
    # No PASS gate booleans, lease receipts or retry flags may grant execution.
    [pscustomobject][ordered]@{
        Id='AUTO-08'; Status='BLOCKED'; Reason=$reason; InputValid=$true
        RequestedTag=$UpstreamTag; SelectLatestRequested=($UpstreamTag.Length -eq 0); CandidateTagPlan=$selected
        RetryRequested=$RetryCandidate; StableMetadataShapeValid=$metadataShapeValid
        MetadataProvenanceVerified=$false; FreshObservationVerified=$false; GateRequired=$true; LeaseRequired=$true
        ExplicitRetryPolicyAndAuthorizationRequired=$true; RetryAuthorized=$false; CandidateAuthorized=$false
        DefaultBranchManualDispatchRequired=$true; ContentsPermission='read'; WorkflowActivationAuthorized=$false
        WorkflowDispatched=$false; NoWorkflowWrite=$true; NoBuild=$true; NoNetwork=$true; NoRelease=$true
    }
}
