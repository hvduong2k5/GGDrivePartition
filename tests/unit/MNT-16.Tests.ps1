#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert-Mnt16([bool]$Condition,[string]$Label){if(-not $Condition){throw ('MNT-16 synthetic assertion failed: '+$Label)}}
function Invoke-Mnt16Fixture([string]$Process,[string]$Identity,[string]$Letter,[string]$Probe){
    $j=ConvertTo-Json -InputObject @{source='ggdp_fixture:';pid=4242;remote='ggdp_fixture:';cache='cache/fixture';timestamp='2026-12-31T00:00:00Z';process=$Process;identity=$Identity;letter=$Letter;readProbe=$Probe} -Compress
    Get-MountStatus -SyntheticFixture -SyntheticObservationJson $j
}
foreach($case in @(
    @('Running','Matches','Visible','Readable','Mounted'),
    @('Running','Matches','Absent','NotAttempted','Offline'),
    @('Running','Matches','Visible','Unavailable','Offline'),
    @('Exited','Matches','Absent','NotAttempted','Stopped'),
    @('Running','Matches','Visible','Error','Error'),
    @('Unknown','Unknown','Unknown','Unknown','Error'),
    @('Running','Wrong','Visible','Readable','Error'),
    @('Exited','Matches','Visible','Readable','Error'),
    @('Running','Matches','Absent','Readable','Error'),
    @('Running','Matches','Visible','Unknown','Error'))) {
    $r=Invoke-Mnt16Fixture $case[0] $case[1] $case[2] $case[3]
    Assert-Mnt16 ($r.Status -ceq $case[4] -and $r.PID -eq 4242 -and $r.Remote -ceq 'ggdp_fixture:' -and $r.Cache -ceq 'cache/fixture' -and $r.Timestamp -ceq '2026-12-31T00:00:00Z') $case[4]
    Assert-Mnt16 (-not $r.ActualMountStatusVerified -and $r.ActualAcceptance -ceq 'BLOCKED' -and $r.NoRuntimeProbe -and $r.NoExecution -and $r.NoMutation) 'Blocked'
}
$good='{"source":"ggdp_fixture:","pid":4242,"remote":"ggdp_fixture:","cache":"cache/fixture","timestamp":"2026-12-31T00:00:00Z","process":"Running","identity":"Matches","letter":"Visible","readProbe":"Readable"}'
foreach($bad in @(
    $good.Replace('"source"','"Source"'),$good.Replace('"source"','"sou\u0000rce"'),
    $good.Replace('"pid"','"p\u200bid"'),$good.Replace('"pid":4242','"pid":4242,"pid":4242'),
    $good.Replace('ggdp_fixture:','ggdp_fixture:\u0000'),$good.Replace('cache/fixture','C:\\Users\\Secret'),
    $good.Replace('4242','9999'),$good.Replace('4242','4242.0'),$good.Replace('2026-12-31','2026-02-30'),
    $good.Replace('Readable','Readable\u200b'),'null','[]','{')) {
    $r=Get-MountStatus -SyntheticFixture -SyntheticObservationJson $bad
    Assert-Mnt16 ($r.Status -ceq 'Error' -and $null -eq $r.PID -and $null -eq $r.Remote -and $null -eq $r.Cache -and $null -eq $r.Timestamp -and $r.ActualAcceptance -ceq 'BLOCKED') 'Malformed/unsafe'
}
$script:mnt16GetterInvoked=$false
$obj=[pscustomobject]@{}
$obj | Add-Member ScriptProperty Value { $script:mnt16GetterInvoked=$true; throw 'getter' }
$r=Get-MountStatus -SyntheticFixture -SyntheticObservationJson $obj
Assert-Mnt16 ($r.Status -ceq 'Error' -and -not $script:mnt16GetterInvoked) 'No getter'
$r=Get-MountStatus -SyntheticObservationJson $good
Assert-Mnt16 ($r.Status -ceq 'Error' -and -not $r.ActualMountStatusVerified) 'Explicit opt-in required'
Write-Host 'MNT-16 PASS SYNTHETIC FIXTURE ONLY'
Write-Host 'MNT-16 ACTUAL ACCEPTANCE BLOCKED: No live process, drive or read probe'
