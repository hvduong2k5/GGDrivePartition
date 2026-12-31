#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert-Mnt13([bool]$Condition,[string]$Label){if(-not $Condition){throw ('MNT-13 synthetic assertion failed: '+$Label)}}
function New-Mnt13Sample([int]$Ms,[string]$Process='Running',[string]$Identity='Matches',[string]$Letter='Absent'){
    return @{source='ggdp_fixture:';elapsedMs=$Ms;process=$Process;identity=$Identity;letter=$Letter}
}
function Invoke-Mnt13Fixture([object[]]$Samples,[int]$Limit=500) {
    Wait-MountAvailable -Drive 'X:' -Timeout $Limit -SyntheticObservationsJson (ConvertTo-Json -InputObject $Samples -Depth 4 -Compress) -SyntheticFixture
}
function Assert-Mnt13Blocked($r,[string]$Expected,[bool]$Ready=$false){
    Assert-Mnt13 ($r.Status -ceq $Expected -and $r.SyntheticWouldBeAvailable -eq $Ready -and -not $r.ActualMountAvailable -and -not $r.ExplorerVerified -and $r.ActualAcceptance -ceq 'BLOCKED' -and $r.NoExecution -and $r.NoMutation -and $r.NoRuntimeProbe) $Expected
}
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 0),(New-Mnt13Sample 100 -Letter Visible))) 'SyntheticAvailable' $true
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 0),(New-Mnt13Sample 500 -Letter Visible))) 'Timeout'
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 0),(New-Mnt13Sample 20 -Process Exited -Letter Visible))) 'Error'
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 0 -Identity Wrong -Letter Visible))) 'Error'
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 0 -Process Unknown -Letter Visible))) 'Unknown'
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 0))) 'Unknown'
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 1 -Letter Visible))) 'Unknown'
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 0),(New-Mnt13Sample 0 -Letter Visible))) 'Unknown'
Assert-Mnt13Blocked (Invoke-Mnt13Fixture @((New-Mnt13Sample 0 -Letter Visible),(New-Mnt13Sample 1 -Process Exited))) 'Unknown'
$good='[{"source":"ggdp_fixture:","elapsedMs":0,"process":"Running","identity":"Matches","letter":"Visible"}]'
foreach($bad in @(
    $good.Replace('"source"','"SOurce"'), $good.Replace('"source"','"sou\u0000rce"'),
    $good.Replace('"letter"','"let\u200bter"'), $good.Replace('ggdp_fixture:','ggdp_fixture:\u0000'),
    $good.Replace('"Running"','"Running\u200b"'),$good.Replace('"source":','"source":"ggdp_fixture:","source":'),
    $good.Replace('"elapsedMs":0','"elapsedMs":0.0'),$good.Replace('"elapsedMs":0','"elapsedMs":-0'),
    '{}','null','[')) {
    Assert-Mnt13Blocked (Wait-MountAvailable -Drive 'X:' -Timeout 500 -SyntheticFixture -SyntheticObservationsJson $bad) 'Unknown'
}
$script:mnt13GetterInvoked=$false
$obj=[pscustomobject]@{}
$obj | Add-Member ScriptProperty Value { $script:mnt13GetterInvoked=$true; throw 'getter' }
Assert-Mnt13Blocked (Wait-MountAvailable -Drive 'X:' -Timeout 500 -SyntheticFixture -SyntheticObservationsJson $obj) 'Unknown'
Assert-Mnt13 (-not $script:mnt13GetterInvoked) 'No getter'
Assert-Mnt13Blocked (Wait-MountAvailable -Drive 'Z:' -Timeout 500 -SyntheticFixture -SyntheticObservationsJson $good) 'Unknown'
Assert-Mnt13Blocked (Wait-MountAvailable -Drive 'X:' -Timeout 500 -SyntheticObservationsJson $good) 'Unknown'
Write-Host 'MNT-13 PASS SYNTHETIC FIXTURE ONLY'
Write-Host 'MNT-13 ACTUAL ACCEPTANCE BLOCKED: No live process, Explorer, or drive observation'
