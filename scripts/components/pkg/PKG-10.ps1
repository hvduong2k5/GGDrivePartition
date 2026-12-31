#requires -Version 7.2
# PKG-10 synthetic-only ZIP preparation. PKG-09 must be genuinely accepted
# before any real packaging implementation. No acquisition or execution of EXE.
# Existing package facade loads PKG-08/09 first; do not reset fixture registry.
function Get-Pkg10FixtureMembers {
    param([string]$FixtureId,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $snapshot=Get-Pkg08StageSnapshot -FixtureId $FixtureId -Clock $Clock -TimeoutSeconds $TimeoutSeconds -PermitChecksum
    if($snapshot.Result -cne 'PASS'){throw 'Clean synthetic stage required.'}
    $expectedManifest=Get-Pkg09ChecksumBytes -Digests $snapshot.Digests
    $files=[ordered]@{}
    foreach($name in @('SHA256SUMS.txt','a-readme.txt','z-notice.txt')){
        Assert-Pkg08Time $Clock $TimeoutSeconds
        $path=Resolve-Patch02ExactChild -Parent $snapshot.Payload -Name $name -Directory $false
        $actual=Read-Pkg08BoundedFile -Path $path -Root $snapshot.Payload -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        if([string]::Equals($name,'SHA256SUMS.txt',[StringComparison]::Ordinal)){
            if(-not (Test-Pkg08BytesEqual $actual $expectedManifest)){throw 'Synthetic manifest not exact.'}
        }else{
            if(-not (Test-Pkg08BytesEqual $actual (Get-Pkg08KnownBytes -Name $name -Mode clean)) -or
                -not [string]::Equals((Get-Pkg08Digest $actual),$snapshot.Digests[$name],[StringComparison]::Ordinal)){throw 'Synthetic payload changed.'}
        }
        $files[$name]=$actual
    }
    if($files.Count -ne 3){throw 'Unexpected synthetic member count.'}
    [pscustomobject]@{Payload=$snapshot.Payload;Files=$files}
}
function Assert-Pkg10ExactFixtureMap {
    param([object]$Files)
    if($null -eq $Files){throw 'Exact builtin three-member synthetic map required.'}
    # Use nonvirtual reflected Object.GetType and exact OrderedDictionary
    # GetEnumerator, never caller ETS Count/GetType/GetEnumerator/indexers.
    $baseMap=$Files.PSObject.BaseObject
    $typeMethod=[object].GetMethod('GetType',[type[]]@())
    if($typeMethod.Invoke($baseMap,[object[]]@()) -ne [Collections.Specialized.OrderedDictionary]){
        throw 'Exact builtin three-member synthetic map required.'
    }
    $enumeratorMethod=[Collections.Specialized.OrderedDictionary].GetMethod('GetEnumerator',[type[]]@())
    $enumerator=$enumeratorMethod.Invoke($baseMap,[object[]]@())
    $safe=[Collections.Generic.Dictionary[string,byte[]]]::new([StringComparer]::Ordinal)
    $arrayLength=[array].GetProperty('Length')
    while($enumerator.MoveNext()){
        if($safe.Count -ge 3){throw 'Unexpected synthetic member count.'}
        $pair=$enumerator.Entry
        if($pair.Key -isnot [string] -or -not (Test-Pkg08AllowedName -Name $pair.Key -PermitChecksum) -or
            $pair.Value -isnot [byte[]]){throw 'Unsafe synthetic member map.'}
        $bytesValue=$pair.Value.PSObject.BaseObject
        if($typeMethod.Invoke($bytesValue,[object[]]@()) -ne [byte[]]){throw 'Unsafe synthetic member bytes type.'}
        $length=[int]$arrayLength.GetValue($bytesValue)
        if($length -lt 1 -or $length -gt 4096){throw 'Unsafe synthetic member byte bound.'}
        $copy=[byte[]]::new($length)
        [Buffer]::BlockCopy($bytesValue,0,$copy,0,$length)
        if(-not $safe.TryAdd($pair.Key,$copy)){throw 'Duplicate synthetic member map.'}
    }
    if($safe.Count -ne 3){throw 'Unexpected synthetic member count.'}
    $names=[string[]]@($safe.Keys);[Array]::Sort($names,[StringComparer]::Ordinal)
    $expected=@('SHA256SUMS.txt','a-readme.txt','z-notice.txt')
    for($i=0;$i -lt $expected.Length;$i++){
        if(-not [string]::Equals($names[$i],$expected[$i],[StringComparison]::Ordinal)){throw 'Unexpected synthetic member key.'}
    }
    $digests=[ordered]@{}
    foreach($name in @('a-readme.txt','z-notice.txt')){
        if(-not (Test-Pkg08BytesEqual $safe[$name] (Get-Pkg08KnownBytes -Name $name -Mode clean))){throw 'Unknown synthetic member bytes.'}
        $digests[$name]=Get-Pkg08Digest $safe[$name]
    }
    if(-not (Test-Pkg08BytesEqual $safe['SHA256SUMS.txt'] (Get-Pkg09ChecksumBytes -Digests $digests))){throw 'Synthetic checksum content mismatch.'}
    $snapshot=[ordered]@{}
    foreach($name in $names){$snapshot[$name]=$safe[$name]}
    return [pscustomobject]@{Names=$names;Files=$snapshot}
}
function New-Pkg10OwnZipBytes {
    param([object]$Files,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $validated=Assert-Pkg10ExactFixtureMap -Files $Files
    $names=$validated.Names;$Files=$validated.Files
    $ms=[IO.MemoryStream]::new()
    try{
        $archive=[IO.Compression.ZipArchive]::new($ms,[IO.Compression.ZipArchiveMode]::Create,$true,[Text.Encoding]::UTF8)
        try{
            foreach($name in $names){
                Assert-Pkg08Time $Clock $TimeoutSeconds
                $entry=$archive.CreateEntry($name,[IO.Compression.CompressionLevel]::NoCompression)
                $entry.LastWriteTime=[DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
                $entry.ExternalAttributes=0
                $output=$entry.Open()
                try{$data=$Files[$name];$output.Write($data,0,$data.Length)}finally{$output.Dispose()}
            }
        }finally{$archive.Dispose()}
        if($ms.Length -lt 1 -or $ms.Length -gt 4096){throw 'Synthetic ZIP byte limit.'}
        return ,($ms.ToArray())
    }finally{$ms.Dispose()}
}
function Read-Pkg10OwnZipMembers {
    # Only read back bytes of the exact deterministic archive generated from
    # the reviewed known fixture map. No public arbitrary ZIP extraction API.
    param([byte[]]$Bytes,[object]$Expected,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $validated=Assert-Pkg10ExactFixtureMap -Files $Expected
    $names=$validated.Names;$Expected=$validated.Files
    if($Bytes.Length -lt 1 -or $Bytes.Length -gt 4096){throw 'Synthetic ZIP byte bound.'}
    $canonical=New-Pkg10OwnZipBytes -Files $Expected -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if(-not (Test-Pkg08BytesEqual $Bytes $canonical)){throw 'ZIP not exact own deterministic fixture bytes.'}
    $ms=[IO.MemoryStream]::new($Bytes,$false)
    try{
        $zip=[IO.Compression.ZipArchive]::new($ms,[IO.Compression.ZipArchiveMode]::Read,$true,[Text.Encoding]::UTF8)
        try{
            if($zip.Entries.Count -ne 3){throw 'Unexpected own ZIP member count.'}
            $out=[ordered]@{};$total=0
            # Reject name/order/type/size mismatch before any entry bytes are read.
            for($i=0;$i -lt $names.Length;$i++){
                Assert-Pkg08Time $Clock $TimeoutSeconds
                $entry=$zip.Entries[$i];$name=$names[$i]
                if(-not [string]::Equals($entry.FullName,$name,[StringComparison]::Ordinal) -or
                    -not [string]::Equals($entry.Name,$name,[StringComparison]::Ordinal) -or
                    $entry.ExternalAttributes -ne 0 -or $entry.Length -ne $Expected[$name].Length -or
                    $entry.Length -lt 1 -or $entry.Length -gt 4096 -or $entry.CompressedLength -gt 4096){throw 'Unsafe own ZIP member metadata.'}
                $total+=$entry.Length
                if($total -gt 4096){throw 'Synthetic ZIP aggregate expansion bound.'}
            }
            for($i=0;$i -lt $names.Length;$i++){
                Assert-Pkg08Time $Clock $TimeoutSeconds
                $entry=$zip.Entries[$i];$name=$names[$i];$stream=$entry.Open()
                try{
                    $result=[byte[]]::new([int]$entry.Length);$pos=0
                    while($pos -lt $result.Length){
                        Assert-Pkg08Time $Clock $TimeoutSeconds
                        $n=$stream.Read($result,$pos,$result.Length-$pos)
                        if($n -le 0){throw 'Own ZIP member truncated.'}
                        $pos+=$n
                    }
                    if($stream.ReadByte() -ne -1 -or -not (Test-Pkg08BytesEqual $result $Expected[$name])){throw 'Own ZIP member bytes mismatch.'}
                    $out[$name]=$result
                }finally{$stream.Dispose()}
            }
            return $out
        }finally{$zip.Dispose()}
    }finally{$ms.Dispose()}
}
function New-ReleaseZip {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$FixtureId,[ValidateRange(10,60)][int]$TimeoutSeconds=30)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $r=[ordered]@{Id='PKG-10';Status='BLOCKED';FixtureZipStatus='BLOCKED';PackageAcceptance='BLOCKED';ReasonCode='SyntheticInputOrBoundRefused'
        SyntheticOnly=$true;ArchiveFixtureId=$null;ArchiveCreated=$false;ArchiveReadbackVerified=$false;ArchiveBytes=0;ArchiveSha256=$null
        MemberCount=0;ExactMemberList=$false;AllMemberHashesVerified=$false;ExtractedToFreshFixture=$false;SourceUnchanged=$false
        NoOverwrite=$true;NoDelete=$true;NoUntrustedArchiveExtraction=$true;RealPackageCreated=$false;NoExecutableRun=$true;NoRelease=$true}
    try{
        if(-not (Get-Command Get-Pkg08StageSnapshot -CommandType Function -ErrorAction SilentlyContinue) -or -not (Get-Command Get-Pkg09ChecksumBytes -CommandType Function -ErrorAction SilentlyContinue)){
            return [pscustomobject]$r
        }
        $sourceFixture=Get-Pkg10FixtureMembers -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $zipBytes=New-Pkg10OwnZipBytes -Files $sourceFixture.Files -Clock $clock -TimeoutSeconds $TimeoutSeconds
        # Verify the actual source fixture again before creating output; no
        # regenerated fixture, old archive, arbitrary destination or caller path.
        $check=Get-Pkg10FixtureMembers -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not [string]::Equals($check.Payload,$sourceFixture.Payload,[StringComparison]::Ordinal)){throw 'Source identity changed.'}
        foreach($name in $sourceFixture.Files.Keys){
            if(-not (Test-Pkg08BytesEqual $sourceFixture.Files[$name] $check.Files[$name])){throw 'Source bytes changed.'}
        }
        $stage=$script:Pkg08FixtureStages[$FixtureId]
        $root=Get-Pkg08FixtureScope -WorkspaceRoot $stage.WorkspaceRoot -LabRoot $stage.LabRoot -ProtectedRoots $stage.ProtectedRoots -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $dist=Find-Pkg01ExactChildDirectory -Parent $root -Name 'dist' -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if($null -eq $dist){throw 'Existing private fixture dist expected.'}
        $outId=[Guid]::NewGuid().ToString('N')
        $out=New-Pkg01ExclusiveChild -Parent $dist -Name $outId -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.ArchiveFixtureId=$outId
        $zipName='ggdp-synthetic-v0.0.0-win64.zip'
        $zipPath=[IO.Path]::Combine($out,$zipName)
        if(-not (Test-PathWithinWorkspace -Path $zipPath -WorkspaceRoot $out)){throw 'Synthetic output escaped.'}
        # CreateNew prevents overwrite; leave any incomplete private fixture
        # output untouched on failure.
        Write-Pkg08NewFixtureFile -Path $zipPath -Bytes $zipBytes
        $r.ArchiveCreated=$true
        $zipTarget=Resolve-Patch02ExactChild -Parent $out -Name $zipName -Directory $false
        $actual=Read-Pkg08BoundedFile -Path $zipTarget -Root $out -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not (Test-Pkg08BytesEqual $actual $zipBytes)){throw 'ZIP readback mismatch.'}
        $r.ArchiveReadbackVerified=$true
        $r.ArchiveBytes=$actual.Length;$r.ArchiveSha256=Get-Pkg08Digest $actual
        $members=Read-Pkg10OwnZipMembers -Bytes $actual -Expected $sourceFixture.Files -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.ExactMemberList=$true
        # Only after exact own ZIP byte/name/hash verification, write the
        # validated in-memory members by fixed names into fresh private temp.
        $roundId=[Guid]::NewGuid().ToString('N')
        $round=New-Pkg01ExclusiveChild -Parent $root -Name $roundId -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
        # Archive extraction target is a fresh private root outside the payload
        # and dist; creation and all member paths are checked before writes.
        foreach($n in $members.Keys){
            Assert-Pkg08Time $clock $TimeoutSeconds
            $target=[IO.Path]::Combine($round,$n)
            if(-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $round)){throw 'Roundtrip member escaped.'}
            Write-Pkg08NewFixtureFile -Path $target -Bytes $members[$n]
        }
        $found=@([IO.Directory]::EnumerateFileSystemEntries($round) | Select-Object -First 4)
        if($found.Count -ne 3){throw 'Unexpected roundtrip shape.'}
        foreach($n in $members.Keys){
            $p=Resolve-Patch02ExactChild -Parent $round -Name $n -Directory $false
            $readback=Read-Pkg08BoundedFile -Path $p -Root $round -Clock $clock -TimeoutSeconds $TimeoutSeconds
            if(-not (Test-Pkg08BytesEqual $readback $sourceFixture.Files[$n])){throw 'Extracted synthetic member hash mismatch.'}
        }
        $r.ExtractedToFreshFixture=$true;$r.AllMemberHashesVerified=$true;$r.MemberCount=3
        $last=Get-Pkg10FixtureMembers -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not [string]::Equals($last.Payload,$sourceFixture.Payload,[StringComparison]::Ordinal)){throw 'Source identity changed after roundtrip.'}
        foreach($n in $sourceFixture.Files.Keys){
            if(-not (Test-Pkg08BytesEqual $last.Files[$n] $sourceFixture.Files[$n])){throw 'Source bytes changed after roundtrip.'}
        }
        Assert-Pkg08Time $clock $TimeoutSeconds
        $r.SourceUnchanged=$true;$r.FixtureZipStatus='PASS';$r.ReasonCode='ExactOwnSyntheticZipRoundtrip'
    }catch{
        $r.FixtureZipStatus='BLOCKED';$r.ReasonCode='SyntheticZipOrBoundRefused';$r.AllMemberHashesVerified=$false;$r.SourceUnchanged=$false
    }
    return [pscustomobject]$r
}
