#requires -Version 7.2
# PKG-09 fixture-only checksum writer. No real package acceptance or release.
# PKG-08 and COM-09 acceptance/mapping are separately required for real package.
# Existing package facade loads PKG-08 before this component. Avoid resetting
# its same-process fixture registry by dot sourcing it again.
function Get-Pkg09ChecksumBytes {
    param([object]$Digests)
    if($null -eq $Digests){throw 'Exact builtin synthetic file-map required.'}
    # Intrinsic PSObject.BaseObject unwraps ETS decorations; reflection on
    # nonvirtual Object.GetType and the exact builtin enumerator bypasses
    # an instance ScriptMethod/GetType, ScriptProperty/Count, or indexer.
    $baseMap=$Digests.PSObject.BaseObject
    $typeMethod=[object].GetMethod('GetType',[type[]]@())
    if($typeMethod.Invoke($baseMap,[object[]]@()) -ne [Collections.Specialized.OrderedDictionary]){
        throw 'Exact builtin synthetic file-map required.'
    }
    $enumeratorMethod=[Collections.Specialized.OrderedDictionary].GetMethod('GetEnumerator',[type[]]@())
    $enumerator=$enumeratorMethod.Invoke($baseMap,[object[]]@())
    $clean=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    while($enumerator.MoveNext()){
        if($clean.Count -ge 2){throw 'Unexpected synthetic checksum entry count.'}
        $pair=$enumerator.Entry
        if($pair.Key -isnot [string] -or -not (Test-Pkg08AllowedName -Name $pair.Key) -or
            $pair.Value -isnot [string] -or $pair.Value -cnotmatch '\A[0-9a-f]{64}\z' -or
            -not $clean.TryAdd($pair.Key,$pair.Value)){throw 'Unsafe synthetic relative checksum entry.'}
    }
    if($clean.Count -ne 2){throw 'Unexpected synthetic checksum entry count.'}
    $names=[string[]]@($clean.Keys);[Array]::Sort($names,[StringComparer]::Ordinal)
    $expected=@('a-readme.txt','z-notice.txt')
    $lines=[Collections.Generic.List[string]]::new()
    for($i=0;$i -lt $names.Length;$i++){
        if(-not [string]::Equals($names[$i],$expected[$i],[StringComparison]::Ordinal)){throw 'Unexpected synthetic checksum key.'}
        $lines.Add($clean[$names[$i]]+'  '+$names[$i])
    }
    return ,([Text.UTF8Encoding]::new($false,$true).GetBytes(($lines.ToArray() -join [char]10)+[char]10))
}
function Write-PackageChecksums {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$FixtureId,[ValidateRange(10,60)][int]$TimeoutSeconds=30)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $r=[ordered]@{Id='PKG-09';Status='BLOCKED';FixtureChecksumStatus='BLOCKED';PackageAcceptance='BLOCKED';ReasonCode='SyntheticStageOrBoundRefused'
        SyntheticOnly=$true;ManifestCreated=$false;ManifestReadbackVerified=$false;PerFileVerified=$false;FileCount=0;ManifestSha256=$null
        RealPackageScanned=$false;NoExecutableRun=$true;NoRelease=$true;NoDelete=$true;NoOverwrite=$true}
    try{
        if(-not (Get-Command Get-Pkg08StageSnapshot -CommandType Function -ErrorAction SilentlyContinue)){return [pscustomobject]$r}
        $before=Get-Pkg08StageSnapshot -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if($before.Result -cne 'PASS'){$r.ReasonCode='SyntheticScanNotClean';return [pscustomobject]$r}
        $manifestBytes=Get-Pkg09ChecksumBytes -Digests $before.Digests
        $file=[IO.Path]::Combine($before.Payload,'SHA256SUMS.txt')
        if(-not (Test-PathWithinWorkspace -Path $file -WorkspaceRoot $before.Payload)){throw 'Unsafe checksum path.'}
        # Every name is relative, ordinal sorted, and exact allowed harmless
        # fixture bytes. No arbitrary file input or production staging.
        $recheck=Get-Pkg08StageSnapshot -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if($recheck.Result -cne 'PASS' -or -not [string]::Equals($recheck.Payload,$before.Payload,[StringComparison]::Ordinal) -or
            -not (Test-Pkg08BytesEqual $manifestBytes (Get-Pkg09ChecksumBytes -Digests $recheck.Digests))){throw 'Synthetic payload changed before checksum.'}
        Assert-Pkg08Time $clock $TimeoutSeconds
        Write-Pkg08NewFixtureFile -Path $file -Bytes $manifestBytes
        $r.ManifestCreated=$true
        $target=Resolve-Patch02ExactChild -Parent $before.Payload -Name 'SHA256SUMS.txt' -Directory $false
        $observed=Read-Pkg08BoundedFile -Path $target -Root $before.Payload -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not (Test-Pkg08BytesEqual $observed $manifestBytes)){throw 'Checksum manifest readback mismatch.'}
        $r.ManifestReadbackVerified=$true
        $after=Get-Pkg08StageSnapshot -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds -PermitChecksum
        if($after.Result -cne 'PASS' -or -not [string]::Equals($after.Payload,$before.Payload,[StringComparison]::Ordinal) -or
            -not (Test-Pkg08BytesEqual $observed (Get-Pkg09ChecksumBytes -Digests $after.Digests))){throw 'Synthetic checksum per-file verification failed.'}
        $r.PerFileVerified=$true;$r.FileCount=$after.Digests.Count
        $r.ManifestSha256=Get-Pkg08Digest $observed
        $r.FixtureChecksumStatus='PASS';$r.ReasonCode='ExactSyntheticChecksumsVerified'
        Assert-Pkg08Time $clock $TimeoutSeconds
    }catch{
        $r.FixtureChecksumStatus='BLOCKED';$r.ReasonCode='SyntheticManifestOrBoundRefused'
        $r.PerFileVerified=$false;$r.FileCount=0;$r.ManifestSha256=$null
    }
    # A failure never deletes or replaces a possibly partial fixture manifest.
    # Scope deliberately excludes real artifacts or publication approval.
    return [pscustomobject]$r
}
