#requires -Version 7.2
$ErrorActionPreference='Stop'; Set-StrictMode -Version 3
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
function Must([bool]$Ok){if(!$Ok){throw 'AUTO-08 assertion failed.'}}
function Reject([scriptblock]$Action){try{$null=& $Action}catch{return};throw 'Expected manual preflight rejection.'}
function New-Metadata { [pscustomobject][ordered]@{tag_name='v0.0.1';html_url='https://github.com/rclone/rclone/releases/tag/v0.0.1';prerelease=$false;draft=$false;published_at='2026-01-01T00:00:00Z';checked_at='2026-01-02T00:00:00Z'} }
function Assert-Hold($r){ Must ($r.InputValid -and $r.Status -ceq 'BLOCKED' -and !$r.MetadataProvenanceVerified -and !$r.FreshObservationVerified -and $r.GateRequired -and $r.LeaseRequired -and !$r.RetryAuthorized -and !$r.CandidateAuthorized -and !$r.WorkflowActivationAuthorized -and !$r.WorkflowDispatched -and $r.NoWorkflowWrite -and $r.NoBuild -and $r.NoNetwork -and $r.NoRelease) }
$r=Add-ManualWorkflowDispatch
Assert-Hold $r; Must ($r.SelectLatestRequested -and !$r.RetryRequested -and !$r.StableMetadataShapeValid)
$r=Add-ManualWorkflowDispatch -StableMetadata (New-Metadata)
Assert-Hold $r; Must ($r.SelectLatestRequested -and $r.StableMetadataShapeValid -and $r.CandidateTagPlan -ceq 'v0.0.1')
$r=Add-ManualWorkflowDispatch -UpstreamTag v0.0.1 -RetryCandidate $true -StableMetadata (New-Metadata)
Assert-Hold $r; Must ($r.RetryRequested -and $r.StableMetadataShapeValid -and $r.CandidateTagPlan -ceq 'v0.0.1')
foreach($bad in @('v0.0.01','1.2.3','v1.2.3-rc.1','v1.2.3+build','v0.0.1 ',('v0.0.1'+[char]0),42,$null)){
    Reject {Add-ManualWorkflowDispatch -UpstreamTag $bad}
}
foreach($bad in @('true','false',0,1,$null)){Reject {Add-ManualWorkflowDispatch -RetryCandidate $bad}}
Reject {Add-ManualWorkflowDispatch -RetryCandidate $true}
Reject {Add-ManualWorkflowDispatch -UpstreamTag v0.0.2 -StableMetadata (New-Metadata)}
foreach($field in @('draft','prerelease')){
    $m=New-Metadata;$m.PSObject.Properties[$field].Value=$true;Reject {Add-ManualWorkflowDispatch -StableMetadata $m}
    $m=New-Metadata;$m.PSObject.Properties[$field].Value='false';Reject {Add-ManualWorkflowDispatch -StableMetadata $m}
}
$m=New-Metadata;$m.html_url+='?x=1';Reject {Add-ManualWorkflowDispatch -StableMetadata $m}
$m=New-Metadata;$m.checked_at='2025-01-01T00:00:00Z';Reject {Add-ManualWorkflowDispatch -StableMetadata $m}
$m=New-Metadata;$m | Add-Member -NotePropertyName gatePassed -NotePropertyValue $true;Reject {Add-ManualWorkflowDispatch -StableMetadata $m}
$m=New-Metadata;$m.PSObject.Properties.Remove('tag_name');$m | Add-Member -NotePropertyName Tag_name -NotePropertyValue 'v0.0.1';Reject {Add-ManualWorkflowDispatch -StableMetadata $m}
$m=New-Metadata;$m.tag_name+=''+[char]0;Reject {Add-ManualWorkflowDispatch -StableMetadata $m}
$script:auto08GetterInvoked=$false
$m=New-Metadata
$m.PSObject.Properties.Remove('tag_name')
$m | Add-Member -MemberType ScriptProperty -Name tag_name -Value { $script:auto08GetterInvoked=$true; 'v0.0.1' }
Reject {Add-ManualWorkflowDispatch -StableMetadata $m}
Must (!$script:auto08GetterInvoked)
Reject {Add-ManualWorkflowDispatch -StableMetadata ([ordered]@{tag_name='v0.0.1';html_url='https://github.com/rclone/rclone/releases/tag/v0.0.1';prerelease=$false;draft=$false;published_at='2026-01-01T00:00:00Z';checked_at='2026-01-02T00:00:00Z'})}
Write-Output 'ACTUAL AUTO-08 OFFLINE PLAN: stable tag/metadata shape, typed retry request, negative inputs, executable getter rejected without invocation, and fail-closed gate/lease hold validated; no workflow dispatch or candidate authorization, actual manual retry BLOCKED.'
