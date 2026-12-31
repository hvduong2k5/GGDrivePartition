#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert-Mnt17([bool]$Condition,[string]$Label){if(-not $Condition){throw ('MNT-17 synthetic parser assertion failed: '+$Label)}}
function New-Mnt17Fixture([int]$Queued=0,[int]$Uploading=0,[int]$Errored=0,[bool]$Full=$false) {
    $items=[Collections.Generic.List[object]]::new()
    for($i=0;$i -lt ($Queued+$Uploading);$i++){
        $items.Add([ordered]@{name=('fixture/file-'+$i+'.txt');id=$i+1;size=79;expiry=-1.5;tries=1;delay=5.0;uploading=($i -lt $Uploading)})
    }
    $stats=[ordered]@{diskCache=[ordered]@{bytesUsed=158;erroredFiles=$Errored;files=2;hashType=1;outOfSpace=$Full;path='C:\synthetic\cache';pathMeta='C:\synthetic\meta';uploadsInProgress=$Uploading;uploadsQueued=$Queued};fs='ggdp_fixture:';inUse=1;metadataCache=@{dirs=1;files=2};opt=@{WriteWait=1000000000}}
    return @{QueueJson=(ConvertTo-Json -InputObject @{queue=$items.ToArray()} -Depth 6 -Compress);StatsJson=(ConvertTo-Json -InputObject $stats -Depth 6 -Compress);ConfirmSyntheticObservation=$true;QueueQuerySucceeded=$true;StatsQuerySucceeded=$true;SameSyntheticVfsConfirmed=$true}
}
function Assert-Mnt17NoRuntime($r){
    Assert-Mnt17 ($r.ActualAcceptance -ceq 'BLOCKED' -and -not $r.DurableUploadVerified -and -not $r.QueueEmptyIsDurableProof -and -not $r.RealRCQueried -and -not $r.AuthenticatedRCVerified -and -not $r.ActualMountVerified -and -not $r.OpenWriteHandlesVerified -and $r.NoExecutableRun -and $r.NoNetwork -and $r.NoWrites -and $r.NoContentReturned) 'no actual runtime or durability evidence'
}
function Assert-Mnt17Unknown($r){Assert-Mnt17 ($r.Status -ceq 'Unknown' -and $null -eq $r.UploadsQueued -and $null -eq $r.UploadsInProgress -and $null -eq $r.ErroredFiles -and $null -eq $r.QueueEmpty -and -not $r.ObservationParsed) 'unknown never conflated with zero';Assert-Mnt17NoRuntime $r}
Assert-Mnt17Unknown (Get-PendingUploadState)
$good=New-Mnt17Fixture 2 1 0
$p=Get-PendingUploadState @good
Assert-Mnt17 ($p.Status -ceq 'Pending' -and $p.UploadsQueued -eq 2 -and $p.UploadsInProgress -eq 1 -and $p.ErroredFiles -eq 0 -and $p.QueueEntries -eq 3 -and $p.CountAgreement -and -not $p.QueueEmpty) 'known active and queued counts'
Assert-Mnt17NoRuntime $p
$serialized=ConvertTo-Json $p -Compress
Assert-Mnt17 (-not $serialized.Contains('fixture/file-') -and -not $serialized.Contains('synthetic\cache')) 'no names or paths returned'
$zero=New-Mnt17Fixture
$z=Get-PendingUploadState @zero
Assert-Mnt17 ($z.Status -ceq 'EmptyObserved' -and $z.QueueEmpty -and $z.UploadsQueued -eq 0 -and $z.UploadsInProgress -eq 0 -and $z.ErroredFiles -eq 0 -and $z.VfsInUse -eq 1) 'empty observed only, inUse is not handle proof'
Assert-Mnt17NoRuntime $z
$err=New-Mnt17Fixture 0 0 2
$r=Get-PendingUploadState @err
Assert-Mnt17 ($r.Status -ceq 'Error' -and $r.ErroredFiles -eq 2 -and $r.QueueEmpty) 'erroredFiles independent of queue'
$space=New-Mnt17Fixture 0 0 0 $true
$r=Get-PendingUploadState @space
Assert-Mnt17 ($r.Status -ceq 'Error' -and $r.OutOfSpace) 'cache full is error even zero queue'
foreach($flag in @('ConfirmSyntheticObservation','QueueQuerySucceeded','StatsQuerySucceeded','SameSyntheticVfsConfirmed')){$bad=$good.Clone();$bad[$flag]=$false;Assert-Mnt17Unknown (Get-PendingUploadState @bad)}
foreach($badQueue in @('', '{}','{"queue":null}','{"queue":[],"Queue":[]}','{"error":"unavailable"}','{"queue":[{"name":"x","id":1}]}',('x'*131073))){
    $bad=$good.Clone();$bad.QueueJson=$badQueue;Assert-Mnt17Unknown (Get-PendingUploadState @bad)
}
foreach($badStats in @('', '{}','{"fs":"ggdp_fixture:"}', '{"error":"forbidden"}',($good.StatsJson.Replace('"uploadsQueued":2','"uploadsQueued":-1')),($good.StatsJson.Replace('"uploadsQueued":2','"uploadsQueued":2.0')),($good.StatsJson.Replace('"uploadsQueued":2','"uploadsQueued":"2"')),($good.StatsJson.Replace('"uploadsQueued":2','"uploadsQueued":3')),($good.StatsJson.Replace('"uploadsQueued":2','"uploadsQueued":2,"UploadsQueued":2')),($good.StatsJson.Replace('ggdp_fixture:','unexpected:')))){
    $bad=$good.Clone();$bad.StatsJson=$badStats;Assert-Mnt17Unknown (Get-PendingUploadState @bad)
}
foreach($badQueue in @($good.QueueJson.Replace('"uploading":true','"uploading":"true"'),$good.QueueJson.Replace('"id":2','"id":1'),$good.QueueJson.Replace('"delay":5.0','"delay":-5.0'),$good.QueueJson.Replace('"expiry":-1.5','"expiry":1e999'),$good.QueueJson.Replace('"tries":1','"tries":-1'))){
    # JSON serialization can spell integral-valued double delay as 5.0 or 5;
    # negative-delay case below uses exact explicit JSON independent of formatting.
    if($badQueue -cne $good.QueueJson){$bad=$good.Clone();$bad.QueueJson=$badQueue;Assert-Mnt17Unknown (Get-PendingUploadState @bad)}
}
$bad=$good.Clone();$bad.QueueJson='{"queue":[{"name":"x","id":1,"size":0,"expiry":-1,"tries":1,"delay":-1,"uploading":false}]}';Assert-Mnt17Unknown (Get-PendingUploadState @bad)
foreach($badQueue in @('{"que\u0000ue":[]}','{"queue\u200b":[]}','{"Queue":[]}','{"queue":[],"que\u0000ue":[]}')){
    $bad=$zero.Clone();$bad.QueueJson=$badQueue;Assert-Mnt17Unknown (Get-PendingUploadState @bad)
}
foreach($badStats in @($zero.StatsJson.Replace('"diskCache"','"disk\u0000Cache"'),$zero.StatsJson.Replace('"uploadsQueued"','"uploads\u200bQueued"'),$zero.StatsJson.Replace('ggdp_fixture:','ggdp_fixture:\u0000'),$zero.StatsJson.Replace('ggdp_fixture:','ggdp_fixture:\u200b'),$zero.StatsJson.Replace('ggdp_fixture:','GGDP_fixture:'))){
    $bad=$zero.Clone();$bad.StatsJson=$badStats;Assert-Mnt17Unknown (Get-PendingUploadState @bad)
}
Write-Output 'PASS MNT-17 SYNTHETIC FIXTURE ONLY: exact counts, negative expiry, independent error/full-cache, missing/RC error/malformed/type/duplicate/race/limit denials; durability and real RC BLOCKED.'
if($Live){throw 'BLOCKED MNT-17: actual approved Windows authenticated RC mount required; no runtime in this synthetic parser.'}
