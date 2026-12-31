#requires -Version 7.2
# Pure planning only. Never writes or registers a workflow.
function Set-UpstreamPollSchedule {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Cron,[Parameter(Mandatory)][object]$TimeZone,[Parameter(Mandatory)][byte[]]$InertWorkflowBytes)
    if ($Cron -isnot [string] -or -not [string]::Equals($Cron,'17 */6 * * *',[StringComparison]::Ordinal) -or
        $TimeZone -isnot [string] -or -not [string]::Equals($TimeZone,'UTC',[StringComparison]::Ordinal)) {
        throw 'Only the exact reviewed UTC schedule plan is permitted.'
    }
    $sha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($InertWorkflowBytes)).ToLowerInvariant()
    if($InertWorkflowBytes.Length -ne 584 -or -not [string]::Equals($sha,'89c8f196f5f44c4391d069943392f3ae59dc8a96ea6d3626b9eb788e151711e1',[StringComparison]::Ordinal)){
        throw 'Inert AUTO-01 workflow bytes do not match accepted pin.'
    }
    [pscustomobject][ordered]@{
        Id='AUTO-02'; Status='BLOCKED'; Reason='ActualScheduleNotActivated'; PlanValid=$true
        Cron='17 */6 * * *'; TimeZone='UTC'; PlannedTimesUtc=@('00:17','06:17','12:17','18:17')
        IntervalHours=6; DefaultBranchRequired=$true; LiveTriggerVerified=$false
        InertWorkflowGitBlob='420e7a4f6749a6c732bf9820e60649da68035a72'; InertWorkflowSHA256=$sha
        ConcurrencyGroup='rclone-upstream-evaluation'; CancelInProgress=$false; ContentsPermission='read'
        WorkflowRegistrationAuthorized=$false; ScheduleActivated=$false; NoWorkflowWrite=$true; NoNetwork=$true
        MayDelayOrDrop=$true; PublicInactivityDisableDays=60
    }
}
