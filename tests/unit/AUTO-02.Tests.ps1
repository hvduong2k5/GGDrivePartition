#requires -Version 7.2
$ErrorActionPreference='Stop'; Set-StrictMode -Version 3
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
. (Join-Path $repo 'scripts/components/patch/PATCH-02.ps1')
. (Join-Path $repo 'scripts/components/patch/PATCH-10.ps1')
function Must([bool]$Ok) { if(!$Ok){throw 'AUTO-02 assertion failed.'} }
function Reject([scriptblock]$Action){ try{$null=& $Action}catch{return};throw 'Expected exact schedule plan rejection.' }
# Read only accepted inert tracked bytes, normalize only exact checkout CRLF variant.
$workflow=Join-Path $repo '.github/workflows/upstream.yml'
$reader=Get-Patch02ReaderType
$raw=$reader::ReadBounded($workflow,4096,5000)
$bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes 584 -Newlines 26 -ExpectedBlob '420e7a4f6749a6c732bf9820e60649da68035a72' -ExpectedSHA256 '89c8f196f5f44c4391d069943392f3ae59dc8a96ea6d3626b9eb788e151711e1' -Kind 'AUTO-01-upstream'
$r=Set-UpstreamPollSchedule -Cron '17 */6 * * *' -TimeZone 'UTC' -InertWorkflowBytes $bytes
Must ($r.PlanValid -and $r.Status -ceq 'BLOCKED' -and !$r.ScheduleActivated -and !$r.LiveTriggerVerified -and !$r.WorkflowRegistrationAuthorized -and $r.NoWorkflowWrite -and $r.NoNetwork -and !$r.CancelInProgress -and $r.IntervalHours -eq 6)
Must ([string]::Equals(($r.PlannedTimesUtc -join ','),'00:17,06:17,12:17,18:17',[StringComparison]::Ordinal))
foreach($bad in @('0 */6 * * *','17 */5 * * *','17 0,6,12,18 * * *','17 */6 * * * ','@daily',('17 */6 * * *'+[char]0),42,$null)){
    Reject {Set-UpstreamPollSchedule -Cron $bad -TimeZone UTC -InertWorkflowBytes $bytes}
}
foreach($bad in @('utc','UTC ',('UTC'+[char]0),'Asia/Ho_Chi_Minh',42,$null)){
    Reject {Set-UpstreamPollSchedule -Cron '17 */6 * * *' -TimeZone $bad -InertWorkflowBytes $bytes}
}
$changed=[byte[]]$bytes.Clone();$changed[0]=0
Reject {Set-UpstreamPollSchedule -Cron '17 */6 * * *' -TimeZone UTC -InertWorkflowBytes $changed}
$after=$reader::ReadBounded($workflow,4096,5000)
Must ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($after)) -ceq [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($raw)))
Write-Output 'ACTUAL AUTO-02 OFFLINE PLAN: exact cron UTC and four non-overlapping times validated against unchanged accepted inert AUTO-01 workflow; no registration, no activation, live trigger BLOCKED.'
