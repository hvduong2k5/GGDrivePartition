#requires -Version 7.2
# PKG-07: preserve exact signed upstream license/notice bytes; no release.
. (Join-Path $PSScriptRoot '../src/SRC-08.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-03.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-05.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-08.ps1')
. (Join-Path $PSScriptRoot 'PKG-07.Supplement.ps1')
function Test-Pkg07NoticeName {
    param([string]$Name)
    if($Name -match '\.(?:go|c|cpp|h|hpp|cc|rs|py|js|ts|ps1|bat|cmd|sh|exe|dll|lib|so|zip|gz|tar|png|jpg|jpeg|gif|bin|class|jar|o)$'){return $false}
    return ($Name -match '\A(?:licen[cs]e[s]?|licensing|copying|copyright[s]?|notice[s]?|patents?|authors?|contributors?|acknowledg(?:e)?ments?|unlicense|legal|third[-_ .]party(?:[-_ .](?:notices?|licen[cs]es?))?)(?:[._ -][A-Za-z0-9][A-Za-z0-9._ -]{0,100})?\z')
}
function Assert-Pkg07TreeEntry {
    param([string]$Path,[string]$Root,[bool]$Directory)
    if([IO.Path]::GetFullPath($Path) -cne $Path -or
       ($Path -cne $Root -and -not $Path.StartsWith($Root+'\',[StringComparison]::Ordinal)) -or
       $Path.Substring(2) -match '[:<>"|?*\p{Cc}]|(^|\\)\.\.?(\\|$)'){throw 'Unsafe signed notice tree entry.'}
    $attributes=[IO.File]::GetAttributes($Path)
    if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or ([bool]($attributes -band [IO.FileAttributes]::Directory) -ne $Directory)){throw 'Unsafe notice entry kind.'}
}
function Get-Pkg07NoticeInventory {
    param([string]$Root,[ValidateSet('source','vendor')][string]$Tree,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    Assert-Pkg07TreeEntry -Path $Root -Root $Root -Directory $true
    $queue=[Collections.Generic.Queue[string]]::new();$queue.Enqueue($Root)
    $items=[Collections.Generic.List[object]]::new()
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $entries=0
    while($queue.Count -gt 0){
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        $parent=$queue.Dequeue()
        Assert-Pkg07TreeEntry -Path $parent -Root $Root -Directory $true
        foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($parent)){
            $entries++
            if($entries -gt 20000){throw 'Signed notice catalog entry bound exceeded.'}
            Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
            if([IO.Path]::GetDirectoryName($entry) -cne $parent){throw 'Unexpected notice tree parent.'}
            $relative=[IO.Path]::GetRelativePath($Root,$entry).Replace('\','/')
            if(-not $seen.Add($relative.Normalize([Text.NormalizationForm]::FormC)) -or
               $relative -match '[\p{Cc}:<>\"|?*]|(^|/)\.\.?(/|$)'){throw 'Ambiguous or unsafe signed tree name.'}
            $attr=[IO.File]::GetAttributes($entry)
            $isDirectory=[bool]($attr -band [IO.FileAttributes]::Directory)
            Assert-Pkg07TreeEntry -Path $entry -Root $Root -Directory $isDirectory
            if($isDirectory){
                if($Tree -ceq 'source' -and $relative -ceq 'vendor'){continue}
                $queue.Enqueue($entry);continue
            }
            $leaf=[IO.Path]::GetFileName($entry)
            $licenseDir=$relative -match '(^|/)(?:licenses?|licences?|notices?|legal|copying)/' -and $leaf -notmatch '\.(?:go|c|cpp|h|hpp|cc|rs|py|js|ts|ps1|bat|cmd|sh|exe|dll|so|zip|gz|tar|bin|class|jar|o)$'
            if((Test-Pkg07NoticeName -Name $leaf) -or $licenseDir){
                $target=if($Tree -ceq 'source' -and $relative -ceq 'COPYING'){'COPYING'}else{"$Tree/$relative"}
                $items.Add([pscustomobject]@{Tree=$Tree;RelativePath=$relative;Path=$entry;BundlePath=$target})
                if($items.Count -gt 3000){throw 'Notice count outside bound.'}
            }
        }
    }
    return $items.ToArray()
}
function Write-Pkg07ExactNotice {
    param([object]$Item,[string]$BundleRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $relative=[string]$Item.BundlePath
    if($relative -cnotmatch '\A(?:COPYING|(?:source|vendor)/.+)\z' -or $relative -match '\\|[<>:"|?*\p{Cc}]|(^|/)\.\.?(/|$)'){throw 'Unsafe bundle member path.'}
    $destination=[IO.Path]::GetFullPath((Join-Path $BundleRoot $relative))
    if(-not $destination.StartsWith($BundleRoot+'\',[StringComparison]::Ordinal)){throw 'Notice output escaped bundle.'}
    $reader=Get-Patch02ReaderType
    $sourceInfo=[IO.FileInfo]::new([string]$Item.Path)
    if($sourceInfo.Length -eq 0){
        $empty=[IO.File]::Open([string]$Item.Path,'Open','Read','Read')
        try{Assert-Build08SingleLinkHandle -Stream $empty;if($empty.Length -ne 0){throw 'Empty notice changed.'};$bytes=[byte[]]::new(0)}finally{$empty.Dispose()}
    }else{$bytes=$reader::ReadBounded([string]$Item.Path,2097152,5000)}
    if($relative -ceq 'COPYING' -and $Item.Tree -ceq 'source' -and $Item.RelativePath -ceq 'COPYING'){
        if((Get-Patch10GitBlobIdentity -Bytes $bytes) -cne '8c27c67fd0a12a1e18db983f19450abed435e689'){throw 'Upstream COPYING byte identity differs.'}
    }
    $targetParent=[IO.Path]::GetDirectoryName($destination)
    [void][IO.Directory]::CreateDirectory($targetParent)
    Assert-Pkg07TreeEntry -Path $targetParent -Root $BundleRoot -Directory $true
    $stream=[IO.File]::Open($destination,'CreateNew','Write','None')
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    if($bytes.Length -eq 0){
        $empty=[IO.File]::Open($destination,'Open','Read','Read')
        try{Assert-Build08SingleLinkHandle -Stream $empty;if($empty.Length -ne 0){throw 'Empty copied notice changed.'};$read=[byte[]]::new(0)}finally{$empty.Dispose()}
    }else{$read=$reader::ReadBounded($destination,2097152,5000)}
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    $copied=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($read)).ToLowerInvariant()
    if($read.Length -ne $bytes.Length -or $copied -cne $digest){throw 'Notice copy byte integrity failed.'}
    [pscustomobject]@{Tree=$Item.Tree;SourceRelativePath=$Item.RelativePath;BundlePath=$relative;Bytes=$read.Length;Sha256=$digest}
}
function Get-Pkg07ModuleNoticeCoverage {
    param([object]$Catalog,[object[]]$VendorNotices)
    $rows=[Collections.Generic.List[object]]::new()
    [string[]]$names=@($Catalog.Modules.Keys)
    [Array]::Sort($names,[StringComparer]::Ordinal)
    foreach($moduleName in $names){
        $direct=@($VendorNotices|Where-Object {$_.SourceRelativePath.StartsWith($moduleName+'/',[StringComparison]::Ordinal)})
        $ancestor=@()
        if($direct.Count -eq 0){
            $ancestor=@($VendorNotices|Where-Object {
                $dir=[string][IO.Path]::GetDirectoryName($_.SourceRelativePath.Replace('/','\'))
                $dir -and $moduleName.StartsWith($dir.Replace('\','/')+'/',[StringComparison]::Ordinal)
            })
        }
        $kind=if($direct.Count -gt 0){'ModuleTreeCandidate'}elseif($ancestor.Count -gt 0){'AncestorCandidate'}else{'MissingStandaloneCandidate'}
        $rows.Add([pscustomobject]@{Module=$moduleName;Version=$Catalog.Modules[$moduleName].Version;Coverage=$kind;Candidates=@(($direct+$ancestor)|ForEach-Object BundlePath)})
    }
    return $rows.ToArray()
}
function Resolve-Pkg07Staging {
    param([object]$Staging,[string]$WorkspaceRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if($null -eq $Staging -or $Staging.Id -cne 'PKG-01' -or $Staging.Status -cne 'PASS' -or $Staging.Tag -cne 'v1.76.1' -or
       $Staging.Profile -cnotin @('core','plus') -or $Staging.StagingId -cnotmatch '\A[0-9a-f]{32}\z' -or
       $Staging.WorkspaceRoot -cne $WorkspaceRoot -or $Staging.CreatedEmpty -ne $true -or $Staging.NoOverwrite -ne $true){throw 'Exact accepted private PKG-01 staging receipt required.'}
    $proof=Get-Pkg01AcceptedManifest -Version $Staging.Tag -Profile $Staging.Profile -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if($Staging.ManifestSha256 -cne $proof.ManifestSha256 -or $Staging.ManifestGitBlob -cne $proof.ManifestGitBlob -or
       $Staging.ArtifactSha256 -cne $proof.ArtifactSha256){throw 'Staging manifest/profile receipt mismatch.'}
    $p=$WorkspaceRoot
    foreach($name in @('dist','staging',$Staging.Tag,$Staging.Profile,$Staging.StagingId)){
        $p=Find-Pkg01ExactChildDirectory -Parent $p -Name $name -WorkspaceRoot $WorkspaceRoot -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        if($null -eq $p){throw 'Exact staging path missing.'}
    }
    if($p -cne $Staging.Path -or $p -cne $Staging.StagingPath -or $Staging.RelativePath -cne "dist/staging/$($Staging.Tag)/$($Staging.Profile)/$($Staging.StagingId)"){
        throw 'Staging receipt path differs from physical approved scope.'
    }
    $enumerator=[IO.Directory]::EnumerateFileSystemEntries($p).GetEnumerator()
    try {if($enumerator.MoveNext()){throw 'Fresh internal PKG-01 stage not empty; no append or overwrite.'}}finally{$enumerator.Dispose()}
    return $p
}
function Copy-LicenseNotices {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('core','plus',IgnoreCase=$false)][string]$Profile,[Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,[ValidateRange(60,300)][int]$TimeoutSeconds=240)
    $result=[ordered]@{Id='PKG-07';Status='BLOCKED';Stage='scope';Reason=$null;Tag='v1.76.1';Profile=$null;RelativeOutput=$null;SourceSha256=$null;VendorSha256=$null;SourceFiles=$null;VendorFiles=$null;
        NoticeCount=0;NoticeBytes=0;SignedArchiveNoticeCount=0;SignedArchiveNoticeBytes=0;SupplementalNoticeCount=0;SupplementalNotices=@();SupplementNetworkFetch=$false;OriginalMissingModuleNotices=@();NoticeManifestSHA256=$null;CopyingSHA256=$null;ModuleCount=0;MissingModuleNotices=@();AncestorCandidateCount=0;CopyBytesVerified=$false;
        SourceUnchanged=$false;ArchivesUnchanged=$false;LegalComplianceCertified=$false;WinFspBundled=$false;NoUpstreamExecutableRun=$true;TrustedArchiveParserOnly=$true;NoSourceBuild=$true;NoPackagePublished=$true;NoUserConfig=$true}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $ordinaryGuard=$null;$vendorGuard=$null
    try{
        $root=Resolve-Pkg01ApprovedScope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $result.Profile=$Profile
        $null=Get-Pkg01AcceptedManifest -Version 'v1.76.1' -Profile $Profile -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $result.Stage='signed-archives'
        $sourcePath=[IO.Path]::Combine($root,'upstream','downloads','rclone-v1.76.1.tar.gz')
        $vendorPath=[IO.Path]::Combine($root,'upstream','downloads','rclone-v1.76.1-vendor.tar.gz')
        $sourceDigest='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2'
        $vendorDigest='ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e'
        $signer='FBF737ECE9F8AB18604BD2AC93935E02FF3B54FA'
        $ordinary=Get-Src07CheckedArchive -Path $sourcePath
        $vendorAsset=Get-Src07CheckedArchive -Path $vendorPath
        if($ordinary.Path -cne $sourcePath -or $vendorAsset.Path -cne $vendorPath -or $ordinary.Length -ne 17326632 -or $vendorAsset.Length -ne 17562899){throw 'Exact signed published archive paths/lengths required.'}
        $ordinaryGuard=[IO.File]::Open($sourcePath,'Open','Read','Read')
        $vendorGuard=[IO.File]::Open($vendorPath,'Open','Read','Read')
        Assert-Build08SingleLinkHandle -Stream $ordinaryGuard;Assert-Build08SingleLinkHandle -Stream $vendorGuard
        $sourceProof=Verify-SourceArchive -Path $sourcePath -Hash $sourceDigest -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $sourceProof -Tag 'v1.76.1' -Asset 'rclone-v1.76.1.tar.gz' -Digest $sourceDigest -Primary $signer -Bytes $ordinaryGuard.Length
        $vendorProof=Verify-SourceArchive -Path $vendorPath -Hash $vendorDigest -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $vendorProof -Tag 'v1.76.1' -Asset 'rclone-v1.76.1-vendor.tar.gz' -Digest $vendorDigest -Primary $signer -Bytes $vendorGuard.Length
        $result.SourceSha256=$sourceDigest;$result.VendorSha256=$vendorDigest
        $result.Stage='fresh signed extraction'
        $work=[IO.Path]::Combine($root,'work',('pkg07-'+[guid]::NewGuid().ToString('N')))
        if(-not (Test-PathWithinWorkspace -Path $work -WorkspaceRoot $root) -or (Test-Path -LiteralPath $work)){throw 'Fresh private notice work path required.'}
        $native=Get-Pkg01NativeDirectoryType;$native::CreateNew($work)
        $source=[IO.Path]::Combine($work,'source');$native::CreateNew($source)
        $a=Invoke-Src08Extractor -Archive $sourcePath -Stage $source -Prefix 'rclone-v1.76.1' -TimeoutSeconds 60
        if($a.Prefix -cne 'rclone-v1.76.1' -or $a.Files -ne 2850 -or $a.Directories -ne 562 -or $a.Bytes -ne 41878722){throw 'Authenticated ordinary extraction differs.'}
        $vendorRoot=[IO.Path]::Combine($source,'vendor');$native::CreateNew($vendorRoot)
        $v=Invoke-Src08Extractor -Archive $vendorPath -Stage $vendorRoot -Prefix 'vendor' -TimeoutSeconds 60
        if($v.Prefix -cne 'vendor' -or $v.Files -ne 8611 -or $v.Directories -ne 1633 -or $v.Bytes -ne 85824103){throw 'Authenticated vendor extraction differs.'}
        $result.SourceFiles=$a.Files;$result.VendorFiles=$v.Files
        $result.Stage='dependency catalog'
        $catalogProof=Test-Build03VendorConsistency -Source $source -WorkspaceRoot $root -TimeoutSeconds 60
        if(-not $catalogProof.MetadataConsistent -or $catalogProof.RequiredModules -ne 270 -or $catalogProof.VendorModules -ne 270 -or $catalogProof.VendorPackages -ne 1187){throw 'Signed source/vendor dependency metadata differs.'}
        $catalog=Get-Build03VendorCatalog -Text (Read-Build03BoundedText -Path (Join-Path $vendorRoot 'modules.txt') -WorkspaceRoot $root -LimitBytes 4194304)
        $before=Get-Build05TreeDigest -Root $source -TimeoutSeconds 60
        $result.Stage='notice inventory'
        $sourceItems=@(Get-Pkg07NoticeInventory -Root $source -Tree source -Clock $clock -TimeoutSeconds $TimeoutSeconds)
        $vendorItems=@(Get-Pkg07NoticeInventory -Root $vendorRoot -Tree vendor -Clock $clock -TimeoutSeconds $TimeoutSeconds)
        if(@($sourceItems|Where-Object BundlePath -ceq 'COPYING').Count -ne 1 -or $vendorItems.Count -lt 1){throw 'Required source COPYING/vendor notice candidates missing.'}
        $bundle=[IO.Path]::Combine($work,'licenses');$native::CreateNew($bundle)
        $records=[Collections.Generic.List[object]]::new()
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($item in @($sourceItems+$vendorItems|Sort-Object -Property BundlePath -CaseSensitive)){
            if(-not $seen.Add($item.BundlePath)){throw 'Ambiguous notice bundle member.'}
            $entry=Write-Pkg07ExactNotice -Item $item -BundleRoot $bundle -Clock $clock -TimeoutSeconds $TimeoutSeconds
            $records.Add($entry);$result.NoticeBytes+=$entry.Bytes
            if($result.NoticeBytes -gt 32MB){throw 'Notice aggregate byte bound exceeded.'}
        }
        $modulesItem=[pscustomobject]@{Tree='vendor';RelativePath='modules.txt';Path=(Join-Path $vendorRoot 'modules.txt');BundlePath='vendor/modules.txt'}
        $moduleRecord=Write-Pkg07ExactNotice -Item $modulesItem -BundleRoot $bundle -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $result.NoticeCount=$records.Count
        $result.CopyingSHA256=(@($records|Where-Object BundlePath -ceq 'COPYING'))[0].Sha256
        $coverage=@(Get-Pkg07ModuleNoticeCoverage -Catalog $catalog -VendorNotices @($records|Where-Object {$_.Tree -ceq 'vendor' -and $_.Bytes -gt 0}))
        $result.ModuleCount=$coverage.Count
        $result.MissingModuleNotices=@($coverage|Where-Object Coverage -ceq 'MissingStandaloneCandidate'|ForEach-Object Module)
        $result.AncestorCandidateCount=@($coverage|Where-Object Coverage -ceq 'AncestorCandidate').Count
        $result.SignedArchiveNoticeCount=$result.NoticeCount;$result.SignedArchiveNoticeBytes=$result.NoticeBytes
        $result.OriginalMissingModuleNotices=@($result.MissingModuleNotices)
        # Preserve prior actual signed inventory without reclassifying it.
        if($result.SignedArchiveNoticeCount -ne 354 -or $result.SignedArchiveNoticeBytes -ne 1437492 -or $result.ModuleCount -ne 270){
            throw 'Signed archive notice inventory differs from prior actual Windows proof.'
        }
        if((Get-Sha256 -Path (Join-Path $source 'go.mod')) -cne '524c87dc5a14e9933c48e2aeac64397e15fd2023ef315a19e26190928fbc3e64'){
            throw 'Signed ordinary go.mod differs from accepted dependency evidence.'
        }
        $requirements=Get-Build03Requirements -Text (Read-Build03BoundedText -Path (Join-Path $source 'go.mod') -WorkspaceRoot $root -LimitBytes 262144)
        $rPlan=@(Get-Pkg07SupplementPlan -Catalog $catalog -Requirements $requirements.Requirements -Missing $result.OriginalMissingModuleNotices)
        $result.Stage='exact upstream notice supplements'
        $supplementRecords=[Collections.Generic.List[object]]::new()
        foreach($pin in $rPlan){
            $gap=@($coverage|Where-Object {$_.Module -ceq $pin.Module -and $_.Version -ceq $pin.Version -and $_.Coverage -ceq 'MissingStandaloneCandidate'})
            if($gap.Count -ne 1 -or -not $seen.Add($pin.Relative)){throw 'Exact reviewed supplement coverage gap is missing or ambiguous.'}
            $supplement=Write-Pkg07Supplement -Module $pin.Module -Version $pin.Version -BundleRoot $bundle -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
            $supplementRecords.Add($supplement);$records.Add($supplement);$result.NoticeBytes+=$supplement.Bytes
            $gap[0].Coverage='SupplementalExactUpstream';$gap[0].Candidates=@($supplement.BundlePath)
        }
        $result.SupplementalNotices=$supplementRecords.ToArray();$result.SupplementalNoticeCount=$supplementRecords.Count
        $result.NoticeCount=$records.Count;$result.MissingModuleNotices=@($coverage|Where-Object Coverage -ceq 'MissingStandaloneCandidate'|ForEach-Object Module)
        if($result.NoticeBytes -gt 32MB){throw 'Combined notice byte bound exceeded.'}
        $manifest=[ordered]@{Schema=1;Tag='v1.76.1';Commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b';OrdinaryArchiveSHA256=$sourceDigest;VendorArchiveSHA256=$vendorDigest
            Policy='All signed source/vendor standalone notices plus independently reviewed exact-version legal supplements; no legal certification.'
            WinFsp='Separate official installation, not distributed in this bundle.';Notices=$records.ToArray();DependencyCatalog=$moduleRecord;ModuleCoverage=$coverage;OriginalSignedArchiveMissing=$result.OriginalMissingModuleNotices;SupplementalNotices=$result.SupplementalNotices}
        $manifestPath=Join-Path $bundle 'THIRD-PARTY-NOTICES.json'
        Write-JsonFile -Path $manifestPath -Data $manifest
        $indexLines=[Collections.Generic.List[string]]::new()
        $indexLines.Add('Third-party notices for Rclone v1.76.1. Exact upstream license bytes are stored in the accompanying files.')
        $indexLines.Add('See THIRD-PARTY-NOTICES.json for paths, hashes, lengths and module coverage candidates.')
        $indexLines.Add('WinFsp is separate and is not bundled. Review applicable Go runtime/other distribution terms before release.')
        $indexLines.Add('')
        foreach($record in $records){$indexLines.Add(('{0}  {1} bytes  {2}' -f $record.Sha256,$record.Bytes,$record.BundlePath))}
        $indexLines.Add('');$indexLines.Add('Exact-version official upstream supplements (not contained in signed vendor archive; see JSON provenance):')
        foreach($supplement in $result.SupplementalNotices){$indexLines.Add(('{0} {1} {2} {3}' -f $supplement.Module,$supplement.Version,$supplement.OfficialCommitUrl,$supplement.BundlePath))}
        $indexLines.Add('');$indexLines.Add('Modules without standalone candidate (review before package release):')
        foreach($missing in $result.MissingModuleNotices){$indexLines.Add($missing)}
        $indexPath=Join-Path $bundle 'THIRD-PARTY-NOTICES.txt'
        $indexBytes=[Text.UTF8Encoding]::new($false,$true).GetBytes(($indexLines -join [char]10)+[char]10)
        $indexStream=[IO.File]::Open($indexPath,'CreateNew','Write','None')
        try{$indexStream.Write($indexBytes,0,$indexBytes.Length);$indexStream.Flush($true)}finally{$indexStream.Dispose()}
        $result.NoticeManifestSHA256=Get-Sha256 -Path $manifestPath
        $after=Get-Build05TreeDigest -Root $source -TimeoutSeconds 60
        $result.SourceUnchanged=($before.Sha256 -ceq $after.Sha256 -and $before.Files -eq $after.Files -and $before.Bytes -eq $after.Bytes)
        $ordinaryGuard.Position=0;$vendorGuard.Position=0
        $result.ArchivesUnchanged=([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($ordinaryGuard)).ToLowerInvariant() -ceq $sourceDigest -and
            [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($vendorGuard)).ToLowerInvariant() -ceq $vendorDigest)
        if(-not $result.SourceUnchanged -or -not $result.ArchivesUnchanged){throw 'Input archive/source changed.'}
        $result.CopyBytesVerified=$true
        $result.Stage='package output'
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        # Internally create fresh PKG-01; never accept caller UUID/old stage.
        $staging=New-PackageStagingDirectory -Version 'v1.76.1' -Profile $Profile -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $package=Resolve-Pkg07Staging -Staging $staging -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $final=[IO.Path]::Combine($package,'licenses')
        if(-not (Test-PathWithinWorkspace -Path $final -WorkspaceRoot $root)){throw 'Unsafe package notices target.'}
        [IO.Directory]::Move($bundle,$final)
        $result.RelativeOutput=$Staging.RelativePath+'/licenses'
        if($result.MissingModuleNotices.Count -gt 0){
            $result.Status='BLOCKED';$result.Reason='Missing standalone notice candidates; private inventory only pending review.'
        }else{$result.Status='PASS';$result.Stage='complete'}
    }catch{$result.Reason='Verified notice copy refused; no release.'}
    finally{if($null -ne $ordinaryGuard){$ordinaryGuard.Dispose()};if($null -ne $vendorGuard){$vendorGuard.Dispose()}}
    return [pscustomobject]$result
}
