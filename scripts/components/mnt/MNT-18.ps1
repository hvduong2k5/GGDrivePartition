#requires -Version 7.2
# MNT-18 pure synthetic decision model. Nothing sleeps, polls RC, blocks
# writes, closes handles, flushes, stops or kills a process. No cache access.
function ConvertTo-Mnt18ExactBuiltinSample {
    param([AllowNull()][object]$Sample,[string[]]$ExactKeys)
    if ($null -eq $Sample) {throw 'Unknown sample shape.'}
    # Do not access ETS properties or ScriptProperty. The .NET binder
    # passes the underlying sample to reflection of nonvirtual Object.GetType.
    # Use that exact type's builtin
    # enumerator; do not invoke caller Count/Keys/indexer or custom comparer.
    $type=([object].GetMethod('GetType')).Invoke($Sample,[object[]]@())
    if ($type -ne [System.Collections.Hashtable] -and $type -ne [System.Collections.Specialized.OrderedDictionary]) {
        throw 'Only exact builtin dictionary samples permitted.'
    }
    $expected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($key in $ExactKeys){if(-not $expected.Add($key)){throw 'Invalid expected sample keys.'}}
    $map=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $folded=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $method=$type.GetMethod('GetEnumerator',[type[]]@())
    if($null -eq $method){throw 'Builtin dictionary enumeration unavailable.'}
    $enumerator=$method.Invoke($Sample,[object[]]@())
    while($enumerator.MoveNext()){
        $entry=[Collections.DictionaryEntry]$enumerator.Entry
        $key=$entry.Key
        if($key -isnot [string] -or $key -cmatch '[\p{Cc}\p{Cf}]' -or -not $expected.Contains($key) -or -not $folded.Add($key)){throw 'Unexpected sample key.'}
        $map.Add($key,$entry.Value)
        if($map.Count -gt $expected.Count){throw 'Unexpected sample key count.'}
    }
    if($map.Count -ne $expected.Count){throw 'Missing sample keys.'}
    return ,$map
}
function Wait-UploadsComplete {
    [CmdletBinding(DefaultParameterSetName='Synthetic')]
    param([ValidateRange(1,3600)][int]$Timeout=60,
        [AllowEmptyCollection()][object[]]$Observations=@(),[switch]$ConfirmSyntheticClockAndObservations)
    $result=[ordered]@{Id='MNT-18';Status='Unknown';Reason='SyntheticScopeUnverified';ActualAcceptance='BLOCKED'
        SyntheticFixtureOnly=$true;SamplesExamined=0;ConsecutiveSyntheticReady=0;SyntheticWouldBeReady=$false
        SafeToStop=$false;TimeoutReached=$false;ElapsedMilliseconds=$null
        RealRCQueried=$false;ActualMountVerified=$false;ActualNewWritesBlocked=$false;ActualOpenWriteHandlesVerified=$false
        ActualDurabilityVerified=$false;ActualUnmountPerformed=$false;ProcessStopped=$false;CacheTouched=$false
        NoExecutableRun=$true;NoNetwork=$true;NoWrites=$true;NoContentReturned=$true}
    if(-not $ConfirmSyntheticClockAndObservations -or $null -eq $Observations -or $Observations.Count -lt 1 -or $Observations.Count -gt 64){$result.ConsecutiveSyntheticReady=0;$result.SyntheticWouldBeReady=$false;return [pscustomobject]$result}
    $keys=@('ElapsedMilliseconds','QueueJson','StatsJson','QueueQuerySucceeded','StatsQuerySucceeded','SameSyntheticVfsConfirmed','SyntheticNewWritesBlocked','SyntheticOpenWriteHandleCount','SyntheticDurableProofConfirmed')
    [long]$deadline=[long]$Timeout*1000;[long]$previous=-1;[long]$readyCount=0
    try{
        foreach($sample in $Observations){
            $sample=ConvertTo-Mnt18ExactBuiltinSample -Sample $sample -ExactKeys $keys
            $elapsed=$sample['ElapsedMilliseconds'];$handles=$sample['SyntheticOpenWriteHandleCount']
            if (($elapsed -isnot [int] -and $elapsed -isnot [long]) -or $elapsed -lt 0 -or $elapsed -le $previous -or
                ($handles -isnot [int] -and $handles -isnot [long]) -or $handles -lt 0 -or
                $sample['QueueJson'] -isnot [string] -or $sample['StatsJson'] -isnot [string]) {throw 'Unknown clock, handle or response.'}
            if ($previous -eq -1 -and $elapsed -ne 0){throw 'Synthetic clock must start at zero.'}
            foreach($flag in @('QueueQuerySucceeded','StatsQuerySucceeded','SameSyntheticVfsConfirmed','SyntheticNewWritesBlocked','SyntheticDurableProofConfirmed')){
                if($sample[$flag] -isnot [bool]){throw 'Unknown proof flag.'}
            }
            $previous=$elapsed;$result.ElapsedMilliseconds=[long]$elapsed;$result.SamplesExamined++
            if($elapsed -ge $deadline){$result.Status='Timeout';$result.Reason='DeadlineExpired';$result.TimeoutReached=$true;$result.ConsecutiveSyntheticReady=0;$result.SyntheticWouldBeReady=$false;return [pscustomobject]$result}
            # Re-parse raw synthetic observations rather than trusting a supplied
            # forged receipt. Cross-call agreement is not atomic/durable proof.
            $state=Get-PendingUploadState -QueueJson $sample['QueueJson'] -StatsJson $sample['StatsJson'] -ConfirmSyntheticObservation -QueueQuerySucceeded:($sample['QueueQuerySucceeded']) -StatsQuerySucceeded:($sample['StatsQuerySucceeded']) -SameSyntheticVfsConfirmed:($sample['SameSyntheticVfsConfirmed'])
            if ($state.Status -ceq 'Unknown'){$result.Status='Unknown';$result.Reason='UploadStateUnknown';$result.ConsecutiveSyntheticReady=0;$result.SyntheticWouldBeReady=$false;return [pscustomobject]$result}
            if ($state.Status -ceq 'Error'){$result.Status='Error';$result.Reason='UploadOrCacheError';$result.ConsecutiveSyntheticReady=0;$result.SyntheticWouldBeReady=$false;return [pscustomobject]$result}
            if ($state.Status -cnotin @('EmptyObserved','Pending') -or -not $state.ObservationParsed -or -not $state.CountAgreement -or $state.ActualAcceptance -cne 'BLOCKED'){throw 'Invalid synthetic parser receipt.'}
            # Independently supplied synthetic witness booleans are ONLY model
            # inputs; never proof of actual exclusion, handles or durable data.
            if(-not $sample['SyntheticNewWritesBlocked']){$result.Status='Unknown';$result.Reason='WriteExclusionUnconfirmed';$result.ConsecutiveSyntheticReady=0;$result.SyntheticWouldBeReady=$false;return [pscustomobject]$result}
            $fullyReady=( $state.Status -ceq 'EmptyObserved' -and $state.QueueEmpty -and $state.UploadsQueued -eq 0 -and $state.UploadsInProgress -eq 0 -and $state.ErroredFiles -eq 0 -and -not $state.OutOfSpace -and $handles -eq 0 -and $sample['SyntheticDurableProofConfirmed'])
            if($fullyReady){$readyCount++}else{$readyCount=0}
            $result.ConsecutiveSyntheticReady=$readyCount
            if($readyCount -ge 2){$result.Status='SyntheticReady';$result.Reason='TwoSyntheticStableReadyObservations';continue}
            $result.Status='Pending';$result.Reason='RequiresAdditionalObservationOrProof'
        }
        # Last sample must still satisfy the model; a later error, unknown,
        # writer or timeout cannot be hidden by earlier successful samples.
        $result.SyntheticWouldBeReady=($result.Status -ceq 'SyntheticReady')
        # No real waiting or stopping.
    }catch{$result.Status='Unknown';$result.Reason='InvalidSyntheticObservation';$result.ConsecutiveSyntheticReady=0;$result.SyntheticWouldBeReady=$false}
    return [pscustomobject]$result
}
