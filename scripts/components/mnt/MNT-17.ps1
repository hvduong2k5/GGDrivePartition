#requires -Version 7.2
# MNT-17: inert, bounded parser for synthetic pinned v1.76.1 observations.
# No HTTP, auth, process, mount, user path or real log access.
function Get-Mnt17JsonFields {
    param([Text.Json.JsonElement]$Object,[string[]]$ExactKeys)
    if ($Object.ValueKind -ne [Text.Json.JsonValueKind]::Object) {throw 'Invalid observation object.'}
    $map=[Collections.Generic.Dictionary[string,Text.Json.JsonElement]]::new([StringComparer]::Ordinal)
    $folded=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $expected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($key in $ExactKeys){if(-not $expected.Add($key)){throw 'Invalid expected key schema.'}}
    foreach($property in $Object.EnumerateObject()) {
        if ($property.Name -cmatch '[\p{Cc}\p{Cf}]' -or -not $folded.Add($property.Name) -or -not $expected.Contains($property.Name)) {throw 'Invalid observation keys.'}
        $map.Add($property.Name,$property.Value)
    }
    if($map.Count -ne $ExactKeys.Count) {throw 'Missing observation fields.'}
    return ,$map
}
function Assert-Mnt17NestedShape {
    param([Text.Json.JsonElement]$Node,[ref]$Count)
    $Count.Value++
    if ($Count.Value -gt 10000) {throw 'Observation node limit.'}
    if ($Node.ValueKind -eq [Text.Json.JsonValueKind]::Object) {
        $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($p in $Node.EnumerateObject()) {
            if ($p.Name.Length -gt 128 -or $p.Name -cmatch '[\p{Cc}\p{Cf}]' -or -not $names.Add($p.Name)) {throw 'Invalid observation keys.'}
            Assert-Mnt17NestedShape $p.Value $Count
        }
    } elseif ($Node.ValueKind -eq [Text.Json.JsonValueKind]::Array) {
        foreach($item in $Node.EnumerateArray()){Assert-Mnt17NestedShape $item $Count}
    } elseif ($Node.ValueKind -eq [Text.Json.JsonValueKind]::String) {
        $value=$Node.GetString()
        if ($value.Length -gt 1024 -or $value -cmatch '[\p{Cc}\p{Cf}]') {throw 'Invalid observation string.'}
    }
}
function Get-Mnt17Count([Text.Json.JsonElement]$Value) {
    [long]$n=0
    if ($Value.ValueKind -ne [Text.Json.JsonValueKind]::Number -or $Value.GetRawText() -cnotmatch '\A(?:0|[1-9][0-9]*)\z' -or
        -not $Value.TryGetInt64([ref]$n) -or $n -lt 0){throw 'Nonnegative exact integer required.'}
    return $n
}
function Get-Mnt17Handle([Text.Json.JsonElement]$Value) {
    [uint64]$n=0
    if ($Value.ValueKind -ne [Text.Json.JsonValueKind]::Number -or $Value.GetRawText() -cnotmatch '\A(?:0|[1-9][0-9]*)\z' -or
        -not $Value.TryGetUInt64([ref]$n)){throw 'Exact writeback handle required.'}
    return $n
}
function Get-Mnt17Bool([Text.Json.JsonElement]$Value) {
    if ($Value.ValueKind -ne [Text.Json.JsonValueKind]::True -and $Value.ValueKind -ne [Text.Json.JsonValueKind]::False) {throw 'Boolean required.'}
    return $Value.GetBoolean()
}
function Get-Mnt17Finite([Text.Json.JsonElement]$Value) {
    [double]$x=0
    if($Value.ValueKind -ne [Text.Json.JsonValueKind]::Number -or -not $Value.TryGetDouble([ref]$x) -or -not [double]::IsFinite($x)) {throw 'Finite number required.'}
    return $x
}
function Get-Mnt17SafeString([Text.Json.JsonElement]$Value) {
    if($Value.ValueKind -ne [Text.Json.JsonValueKind]::String) {throw 'String observation required.'}
    $s=$Value.GetString()
    if([string]::IsNullOrWhiteSpace($s) -or $s.Length -gt 1024 -or $s -cmatch '[\p{Cc}\p{Cf}]'){throw 'Invalid observation string.'}
    return $s
}
function Get-PendingUploadState {
    [CmdletBinding()]
    param([string]$QueueJson,[string]$StatsJson,[switch]$ConfirmSyntheticObservation,
        [switch]$QueueQuerySucceeded,[switch]$StatsQuerySucceeded,[switch]$SameSyntheticVfsConfirmed)
    $r=[ordered]@{Id='MNT-17';Status='Unknown';Reason='UnverifiedObservation';ActualAcceptance='BLOCKED'
        SyntheticFixtureOnly=$true;ObservationParsed=$false;CountAgreement=$false;UploadsQueued=$null
        UploadsInProgress=$null;ErroredFiles=$null;OutOfSpace=$null;QueueEntries=$null
        VfsInUse=$null;QueueEmpty=$null;QueueEmptyIsDurableProof=$false;DurableUploadVerified=$false
        RealRCQueried=$false;AuthenticatedRCVerified=$false;ActualMountVerified=$false;OpenWriteHandlesVerified=$false
        NoExecutableRun=$true;NoNetwork=$true;NoWrites=$true;NoContentReturned=$true}
    if(-not $ConfirmSyntheticObservation -or -not $QueueQuerySucceeded -or -not $StatsQuerySucceeded -or -not $SameSyntheticVfsConfirmed){return [pscustomobject]$r}
    if([string]::IsNullOrWhiteSpace($QueueJson) -or [string]::IsNullOrWhiteSpace($StatsJson) -or $QueueJson.Length -gt 131072 -or $StatsJson.Length -gt 131072){$r.Reason='MissingOrOversizedObservation';return [pscustomobject]$r}
    $qdoc=$null;$sdoc=$null
    try{
        $options=[Text.Json.JsonDocumentOptions]::new();$options.MaxDepth=16
        $qdoc=[Text.Json.JsonDocument]::Parse($QueueJson,$options);$sdoc=[Text.Json.JsonDocument]::Parse($StatsJson,$options)
        $nodes=0;Assert-Mnt17NestedShape $qdoc.RootElement ([ref]$nodes);Assert-Mnt17NestedShape $sdoc.RootElement ([ref]$nodes)
        $q=Get-Mnt17JsonFields $qdoc.RootElement @('queue')
        $stats=Get-Mnt17JsonFields $sdoc.RootElement @('diskCache','fs','inUse','metadataCache','opt')
        if (-not [string]::Equals((Get-Mnt17SafeString $stats['fs']),'ggdp_fixture:',[StringComparison]::Ordinal)) {throw 'Exact synthetic source required.'}
        if ($stats['opt'].ValueKind -ne [Text.Json.JsonValueKind]::Object){throw 'Invalid opt object.'}
        $meta=Get-Mnt17JsonFields $stats['metadataCache'] @('dirs','files')
        $null=Get-Mnt17Count $meta['dirs'];$null=Get-Mnt17Count $meta['files']
        $disk=Get-Mnt17JsonFields $stats['diskCache'] @('bytesUsed','erroredFiles','files','hashType','outOfSpace','path','pathMeta','uploadsInProgress','uploadsQueued')
        foreach($field in @('bytesUsed','files','hashType')){$null=Get-Mnt17Count $disk[$field]}
        $null=Get-Mnt17SafeString $disk['path'];$null=Get-Mnt17SafeString $disk['pathMeta']
        $queued=Get-Mnt17Count $disk['uploadsQueued'];$uploading=Get-Mnt17Count $disk['uploadsInProgress'];$errored=Get-Mnt17Count $disk['erroredFiles']
        $outOfSpace=Get-Mnt17Bool $disk['outOfSpace'];$inUse=Get-Mnt17Count $stats['inUse']
        if ($q['queue'].ValueKind -ne [Text.Json.JsonValueKind]::Array -or $q['queue'].GetArrayLength() -gt 1024) {throw 'Queue array unavailable or bounded limit exceeded.'}
        $ids=[Collections.Generic.HashSet[uint64]]::new();$names=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        [long]$actualQueued=0;[long]$actualUploading=0
        foreach($item in $q['queue'].EnumerateArray()){
            $row=Get-Mnt17JsonFields $item @('name','id','size','expiry','tries','delay','uploading')
            $id=Get-Mnt17Handle $row['id'];$name=Get-Mnt17SafeString $row['name']
            if(-not $ids.Add($id) -or -not $names.Add($name)){throw 'Duplicate queue identity.'}
            $null=Get-Mnt17Count $row['size'];$null=Get-Mnt17Count $row['tries']
            # Upstream expiry may be negative. Tries are retries, NOT erroredFiles.
            $null=Get-Mnt17Finite $row['expiry'];if((Get-Mnt17Finite $row['delay']) -lt 0){throw 'Invalid delay.'}
            if(Get-Mnt17Bool $row['uploading']){$actualUploading++}else{$actualQueued++}
        }
        # Upstream Stats counts heap items (not uploading) and active transfers;
        # Queue enumerates lookup including both. Separate calls can race.
        if ($queued -ne $actualQueued -or $uploading -ne $actualUploading) {$r.Reason='NonAtomicCountDisagreement';return [pscustomobject]$r}
        $r.ObservationParsed=$true;$r.CountAgreement=$true;$r.UploadsQueued=$queued;$r.UploadsInProgress=$uploading;$r.ErroredFiles=$errored
        $r.OutOfSpace=$outOfSpace;$r.QueueEntries=$q['queue'].GetArrayLength();$r.VfsInUse=$inUse
        $r.QueueEmpty=($queued -eq 0 -and $uploading -eq 0)
        if($errored -gt 0 -or $outOfSpace){$r.Status='Error';$r.Reason='CacheErrorsOrOutOfSpace'}
        elseif(-not $r.QueueEmpty){$r.Status='Pending';$r.Reason='QueuedOrUploading'}
        else{$r.Status='EmptyObserved';$r.Reason='ZeroCountsOnlyNotDurability'}
    }catch{
        $r.Status='Unknown';$r.Reason='MalformedOrUnsupportedObservation';$r.ObservationParsed=$false;$r.CountAgreement=$false
        $r.UploadsQueued=$null;$r.UploadsInProgress=$null;$r.ErroredFiles=$null;$r.OutOfSpace=$null;$r.QueueEntries=$null;$r.VfsInUse=$null;$r.QueueEmpty=$null
    }
    finally{if($null -ne $qdoc){$qdoc.Dispose()};if($null -ne $sdoc){$sdoc.Dispose()}}
    return [pscustomobject]$r
}
