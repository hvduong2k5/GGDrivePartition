#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert-Mnt18([bool]$Condition,[string]$Label){if(-not $Condition){throw ('MNT-18 synthetic decision assertion failed: '+$Label)}}
function New-Mnt18Sample([int]$Ms,[int]$Queued=0,[int]$Uploading=0,[int]$Errored=0,[int]$Handles=0,[bool]$Excluded=$true,[bool]$Durable=$true,[bool]$Success=$true,[bool]$Full=$false) {
    $items=[Collections.Generic.List[object]]::new()
    for($i=0;$i -lt ($Queued+$Uploading);$i++){
        $items.Add([ordered]@{name=('fixture/file-'+$i);id=$i+1;size=79;expiry=-0.5;tries=1;delay=5.0;uploading=($i -lt $Uploading)})
    }
    $stats=[ordered]@{diskCache=[ordered]@{bytesUsed=79;erroredFiles=$Errored;files=2;hashType=1;outOfSpace=$Full;path='C:\synthetic\cache';pathMeta='C:\synthetic\meta';uploadsInProgress=$Uploading;uploadsQueued=$Queued};fs='ggdp_fixture:';inUse=1;metadataCache=@{dirs=1;files=2};opt=@{}}
    return @{ElapsedMilliseconds=$Ms;QueueJson=(ConvertTo-Json -InputObject @{queue=$items.ToArray()} -Depth 8 -Compress);StatsJson=(ConvertTo-Json -InputObject $stats -Depth 8 -Compress);QueueQuerySucceeded=$Success;StatsQuerySucceeded=$true;SameSyntheticVfsConfirmed=$true;SyntheticNewWritesBlocked=$Excluded;SyntheticOpenWriteHandleCount=$Handles;SyntheticDurableProofConfirmed=$Durable}
}
function Assert-Mnt18NoRuntime($r){
    Assert-Mnt18 ($r.ActualAcceptance -ceq 'BLOCKED' -and -not $r.SafeToStop -and -not $r.RealRCQueried -and -not $r.ActualMountVerified -and -not $r.ActualNewWritesBlocked -and -not $r.ActualOpenWriteHandlesVerified -and -not $r.ActualDurabilityVerified -and -not $r.ActualUnmountPerformed -and -not $r.ProcessStopped -and -not $r.CacheTouched -and $r.NoExecutableRun -and $r.NoNetwork -and $r.NoWrites -and $r.NoContentReturned) 'never actual stop, poll or durability'
}
$default=Wait-UploadsComplete
Assert-Mnt18 ($default.Status -ceq 'Unknown' -and -not $default.SyntheticWouldBeReady) 'default unknown'
Assert-Mnt18NoRuntime $default
$timeline=@((New-Mnt18Sample 0 -Queued 1),(New-Mnt18Sample 1000 -Uploading 1),(New-Mnt18Sample 2000),(New-Mnt18Sample 3000))
$r=Wait-UploadsComplete -Timeout 10 -Observations $timeline -ConfirmSyntheticClockAndObservations
Assert-Mnt18 ($r.Status -ceq 'SyntheticReady' -and $r.SyntheticWouldBeReady -and $r.SamplesExamined -eq 4 -and $r.ConsecutiveSyntheticReady -eq 2 -and $r.ElapsedMilliseconds -eq 3000) 'synthetic stable zero with separate proof'
Assert-Mnt18NoRuntime $r
foreach($case in @(
    @{Samples=@((New-Mnt18Sample 0),(New-Mnt18Sample 1000 -Handles 1));Expected='Pending'}
    @{Samples=@((New-Mnt18Sample 0 -Durable $false),(New-Mnt18Sample 1000 -Durable $false));Expected='Pending'}
    @{Samples=@((New-Mnt18Sample 0));Expected='Pending'}
    @{Samples=@((New-Mnt18Sample 0 -Excluded $false));Expected='Unknown'}
    @{Samples=@((New-Mnt18Sample 0 -Success $false));Expected='Unknown'}
    @{Samples=@((New-Mnt18Sample 0 -Errored 1));Expected='Error'}
    @{Samples=@((New-Mnt18Sample 0 -Full $true));Expected='Error'}
    @{Samples=@((New-Mnt18Sample 0),(New-Mnt18Sample 10000));Expected='Timeout'}
    @{Samples=@((New-Mnt18Sample 0),(New-Mnt18Sample 0));Expected='Unknown'}
    @{Samples=@((New-Mnt18Sample 1000));Expected='Unknown'}
    @{Samples=@((New-Mnt18Sample 0),(New-Mnt18Sample 1000),(New-Mnt18Sample 2000 -Queued 1));Expected='Pending'}
    @{Samples=@((New-Mnt18Sample 0),(New-Mnt18Sample 1000),(New-Mnt18Sample 2000 -Success $false));Expected='Unknown'}
    @{Samples=@((New-Mnt18Sample 0),(New-Mnt18Sample 1000),(New-Mnt18Sample 10000));Expected='Timeout'}
)){
    $r=Wait-UploadsComplete -Timeout 10 -Observations $case.Samples -ConfirmSyntheticClockAndObservations
    Assert-Mnt18 ($r.Status -ceq $case.Expected -and -not $r.SyntheticWouldBeReady) ('synthetic refusal: '+$case.Expected)
    Assert-Mnt18NoRuntime $r
}
$bad=New-Mnt18Sample 0;$bad.SyntheticOpenWriteHandleCount='0'
$r=Wait-UploadsComplete -Observations @($bad) -ConfirmSyntheticClockAndObservations
Assert-Mnt18 ($r.Status -ceq 'Unknown') 'unknown handle type refuses'
$bad=New-Mnt18Sample 0;$bad.SyntheticDurableProofConfirmed='true'
$r=Wait-UploadsComplete -Observations @($bad) -ConfirmSyntheticClockAndObservations
Assert-Mnt18 ($r.Status -ceq 'Unknown') 'string durability witness refuses'
$bad=New-Mnt18Sample 0;$bad.StatsJson='{}'
$r=Wait-UploadsComplete -Observations @($bad) -ConfirmSyntheticClockAndObservations
Assert-Mnt18 ($r.Status -ceq 'Unknown') 'raw malformed stats reparsed rather than trusting receipt'
$bad=New-Mnt18Sample 0;$bad['UnexpectedProof']=$true
$r=Wait-UploadsComplete -Observations @($bad) -ConfirmSyntheticClockAndObservations
Assert-Mnt18 ($r.Status -ceq 'Unknown') 'unknown sample property refuses'
# Valid exact OrderedDictionary; same typed sample values.
$ordered=[ordered]@{}
$sample=New-Mnt18Sample 0
foreach($k in $sample.Keys){$ordered.Add($k,$sample[$k])}
$r=Wait-UploadsComplete -Observations @($ordered,(New-Mnt18Sample 1000)) -ConfirmSyntheticClockAndObservations
Assert-Mnt18 ($r.Status -ceq 'SyntheticReady' -and $r.SyntheticWouldBeReady) 'builtin OrderedDictionary accepted'
$generic=[Collections.Generic.Dictionary[string,object]]::new()
foreach($k in $sample.Keys){$generic.Add($k,$sample[$k])}
$r=Wait-UploadsComplete -Observations (, $generic) -ConfirmSyntheticClockAndObservations
Assert-Mnt18 ($r.Status -ceq 'Unknown' -and $r.ConsecutiveSyntheticReady -eq 0) 'non-builtin dictionary refused'
$script:AuthMnt18GetterCalled=$false
$forged=[pscustomobject]@{}
$forged | Add-Member -MemberType ScriptProperty -Name Count -Value {$script:AuthMnt18GetterCalled=$true; throw 'Getter must not run.'}
$r=Wait-UploadsComplete -Observations (, $forged) -ConfirmSyntheticClockAndObservations
Assert-Mnt18 ($r.Status -ceq 'Unknown' -and -not $script:AuthMnt18GetterCalled) 'arbitrary ScriptProperty not invoked'
foreach($alias in @('elapsedMilliseconds',('Elapsed'+[char]0+'Milliseconds'),('Elapsed'+[char]0x200b+'Milliseconds'))){
    $bad=New-Mnt18Sample 0;$saved=$bad['ElapsedMilliseconds'];$bad.Remove('ElapsedMilliseconds');$bad[$alias]=$saved
    $r=Wait-UploadsComplete -Observations @($bad) -ConfirmSyntheticClockAndObservations
    Assert-Mnt18 ($r.Status -ceq 'Unknown' -and $r.ConsecutiveSyntheticReady -eq 0 -and -not $r.SyntheticWouldBeReady) 'ordinal/control/format alias refused'
}
$bad=New-Mnt18Sample 2000;$bad.SyntheticDurableProofConfirmed='true'
foreach($late in @($bad,(New-Mnt18Sample 2000 -Errored 1),(New-Mnt18Sample 2000 -Excluded $false),(New-Mnt18Sample 2000 -Success $false),(New-Mnt18Sample 10000))){
    $r=Wait-UploadsComplete -Timeout 10 -Observations @((New-Mnt18Sample 0),(New-Mnt18Sample 1000),$late) -ConfirmSyntheticClockAndObservations
    Assert-Mnt18 ($r.Status -cin @('Unknown','Error','Timeout') -and $r.ConsecutiveSyntheticReady -eq 0 -and -not $r.SyntheticWouldBeReady) 'late failure clears consecutive and readiness'
    Assert-Mnt18NoRuntime $r
}
Write-Output 'PASS MNT-18 SYNTHETIC FIXTURE ONLY: bounded clock, queue/stat reparse, write-exclusion/handle-zero/durability gates, timeout/unknown/error and later state reversal refused. Actual safe stop remains BLOCKED.'
if($Live){throw 'BLOCKED MNT-18: approved Windows runtime evidence and real writer exclusion required; synthetic decision is not permission to stop.'}
