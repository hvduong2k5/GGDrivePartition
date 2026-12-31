#requires -Version 7.2
# PKG-12: actual local harmless ZIP portability fixture only.
# Existing package facade loads exact PKG08/09/10; no registry reset.
$script:Pkg12RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
$script:Pkg12OwnedCases=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
function Get-Pkg12HistoricalPins {
    return @(
        @{Path='scripts/components/pkg/PKG-08.ps1';Blob='b5215b1a45341a568fa660a16074149bb0ef5fda';SHA='c73a29791b2705c4abe2fe8e18053eee3aa3673d3b9f4ca3d0edfee3a9097112';Bytes=11240;LF=147}
        @{Path='scripts/components/pkg/PKG-09.ps1';Blob='083a7a00bade1a01d077b61d763e4fc6cd9e07d3';SHA='376f75bfd07e7cb85bec21da3f061e607b18ec140f16994bc3c133a77a2dc6f6';Bytes=5570;LF=77}
        @{Path='scripts/components/pkg/PKG-10.ps1';Blob='fb4ed2c04669084f8d2bdf103c5e17368e3a51d0';SHA='a7608625d47534ffa518a0ffa396c6966de5eed808ed7d5b5967befc08eb7342';Bytes=13900;LF=208}
        @{Path='reports/pkg/PKG-10.json';Blob='b2fdcdf75fe82decec32610d0b7a99d0885d4e4f';SHA='4df08a7f8feef9cdac399adf454b9ef96f27dbab97ba62d0e84f8fd67b70ae4c';Bytes=3928;LF=71}
        @{Path='tests/unit/PKG-10.Tests.ps1';Blob='b9ec5401aac864c176e223c84728076b43d545cb';SHA='03ad0520bdf2ff5a9bc087356b955e0154a5fa0d22c09462198fe60b743c0940';Bytes=9539;LF=106}
        @{Path='scripts/components/pkg/PKG-01.ps1';Blob='edf3683e68ef0f9ae83797246b440849880e52d5';SHA='a164c770da9bcc0190ca3561d4b1637f37714e4bbd1fcde2dc600d994500b685';Bytes=13115;LF=184}
        @{Path='scripts/components/patch/PATCH-02.ps1';Blob='898a6c45cc29e4219eea20480517c54550f061d1';SHA='e5a2112cc9f2742c87e5097c7eef2f5aad2ae8fb0e2343b5d2b3b0f45b4fdd63';Bytes=13685;LF=192}
        @{Path='scripts/package.ps1';Blob='12128ae8b99e45edc849ff73663103899d78b578';SHA='4e6efa4f4b06ad73471a48a416359bcfa084d5b57a95b7a2842bbab027427bc8';Bytes=639;LF=10}
    )
}
function Assert-Pkg12HistoricalFixture {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $repo=ConvertTo-Pkg01CanonicalRoot -Root $script:Pkg12RepositoryRoot
    Assert-Pkg01ExistingRoot -Root $repo -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $sourceMap=[ordered]@{
        'Get-Pkg08StageSnapshot'='scripts/components/pkg/PKG-08.ps1'
        'Get-Pkg10FixtureMembers'='scripts/components/pkg/PKG-10.ps1'
        'New-ReleaseZip'='scripts/components/pkg/PKG-10.ps1'
        'Read-Pkg10OwnZipMembers'='scripts/components/pkg/PKG-10.ps1'
        'Get-Pkg09ChecksumBytes'='scripts/components/pkg/PKG-09.ps1'
    }
    foreach($key in $sourceMap.Keys){
        $fn=Get-Command $key -CommandType Function -ErrorAction Stop
        $expected=[IO.Path]::GetFullPath((Join-Path $repo $sourceMap[$key]))
        if($null -eq $fn.ScriptBlock -or -not [string]::Equals($fn.ScriptBlock.File,$expected,[StringComparison]::Ordinal)){throw 'Reviewed fixture helper origin mismatch.'}
    }
    $report=$null
    foreach($pin in (Get-Pkg12HistoricalPins)){
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        $path=$repo;$parts=$pin.Path.Split('/')
        for($i=0;$i -lt $parts.Length;$i++){
            $path=Resolve-Patch02ExactChild -Parent $path -Name $parts[$i] -Directory ($i -lt ($parts.Length-1))
        }
        if(-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)){throw 'Historical evidence escaped checkout.'}
        $reader=Get-Patch02ReaderType
        $raw=$reader::ReadBounded($path,65536,5000)
        $bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.LF -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.SHA -Kind 'PKG-12 historical fixture prerequisite'
        if([string]::Equals($pin.Path,'reports/pkg/PKG-10.json',[StringComparison]::Ordinal)){
            $report=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($bytes)) -AsHashtable -Depth 30
        }
    }
    $actual=$report.actualFixtureEvidence
    if($report.id -cne 'PKG-10' -or $report.status -cne 'BLOCKED' -or $report.fixture_status -cne 'PASS' -or
        $actual.Status -cne 'BLOCKED' -or $actual.FixtureGateTestStatus -cne 'PASS' -or $actual.PackageAcceptance -cne 'BLOCKED' -or
        $actual.OwnZipBytes -ne 546 -or $actual.OwnZipSha256 -cne '94e6dbdf1cbe091c862a0a0417b9e5d9d35d1587a0a8433a72db3200bea7e13c' -or
        $actual.MemberCount -ne 3 -or $actual.RealPackageCreated -isnot [bool] -or $actual.RealPackageCreated -or
        @($actual.observedMarkers).Count -ne 1 -or -not $actual.observedMarkers[0].StartsWith('PKG-10 ACTUAL BLOCKED FIXTURE GATE ',[StringComparison]::Ordinal)){throw 'Historical synthetic ZIP proof mismatch.'}
    foreach($flag in @('syntheticOnly','ExactMemberList','AllMemberHashesVerified','ExtractedToFreshFixture','SourceUnchanged','Deterministic','NoOverwrite','NonOwnZipRefused','ProtectedSentinelUnchanged','NoExecutableRun','NoRelease')){
        if($actual[$flag] -isnot [bool] -or -not $actual[$flag]){throw 'Historical fixture safety proof missing.'}
    }
}
function Test-Pkg12ExactLeafName {
    param([object]$Name)
    return ($Name -is [string] -and ([string]::Equals($Name,'Thử nghiệm có dấu',[StringComparison]::Ordinal) -or
        [string]::Equals($Name,'working fixture',[StringComparison]::Ordinal)))
}
function Get-Pkg12VerifiedCase {
    param([string]$CaseId,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if($CaseId -cnotmatch '\A[0-9a-f]{32}\z' -or -not $script:Pkg12OwnedCases.ContainsKey($CaseId)){throw 'Owned synthetic portability case required.'}
    $record=$script:Pkg12OwnedCases[$CaseId]
    if(-not $script:Pkg08FixtureStages.ContainsKey($record.FixtureId)){throw 'Owned source fixture missing.'}
    $stage=$script:Pkg08FixtureStages[$record.FixtureId]
    $root=Get-Pkg08FixtureScope -WorkspaceRoot $stage.WorkspaceRoot -LabRoot $stage.LabRoot -ProtectedRoots $stage.ProtectedRoots -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if(-not [string]::Equals(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))).DriveFormat,'NTFS',[StringComparison]::Ordinal)){throw 'Fixed local NTFS fixture required.'}
    $case=Find-Pkg01ExactChildDirectory -Parent $root -Name $CaseId -WorkspaceRoot $root -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if(-not [string]::Equals($case,$record.Path,[StringComparison]::Ordinal)){throw 'Portability case identity changed.'}
    [pscustomobject]@{Root=$root;Case=$case}
}
function New-Pkg12ExactFixtureLeaf {
    param([string]$CaseId,[object]$Name,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # No arbitrary parent or folder input. Case itself was exclusively
    # created under registered PKG08 workspace. Check exact known label before I/O.
    if(-not (Test-Pkg12ExactLeafName -Name $Name)){throw 'Exact NFC synthetic leaf name required.'}
    $scope=Get-Pkg12VerifiedCase -CaseId $CaseId -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $target=[IO.Path]::Combine($scope.Case,$Name)
    if($target.Length -gt 220 -or -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $scope.Case)){throw 'Synthetic leaf escaped.'}
    $count=0
    foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($scope.Case)){
        Assert-Pkg08Time $Clock $TimeoutSeconds;$count++;if($count -gt 8){throw 'Synthetic case entry bound.'}
        $leaf=[IO.Path]::GetFileName($entry)
        if([string]::Equals($leaf.Normalize([Text.NormalizationForm]::FormC),$Name,[StringComparison]::OrdinalIgnoreCase)){
            throw 'Occupied or normalized alias synthetic leaf refused.'
        }
    }
    $native=Get-Pkg01NativeDirectoryType
    $native::CreateNew($target)
    $actual=Resolve-Patch02ExactChild -Parent $scope.Case -Name $Name -Directory $true
    if(-not [string]::Equals($actual,$target,[StringComparison]::Ordinal) -or
        -not ([IO.Path]::GetFileName($actual)).IsNormalized([Text.NormalizationForm]::FormC)){throw 'Exact NFC leaf identity mismatch.'}
    if(@([IO.Directory]::EnumerateFileSystemEntries($actual)|Select-Object -First 1).Count -ne 0){throw 'Fresh leaf not empty.'}
    return $actual
}
function Test-Pkg12ExactMemberReadback {
    param([string]$CaseId,[object]$Members,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # Re-resolve only owned case and exact known NFC leaf, not arbitrary path.
    $scope=Get-Pkg12VerifiedCase -CaseId $CaseId -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $Root=Resolve-Patch02ExactChild -Parent $scope.Case -Name 'Thử nghiệm có dấu' -Directory $true
    if(-not [string]::Equals($Root,[IO.Path]::Combine($scope.Case,'Thử nghiệm có dấu'),[StringComparison]::Ordinal)){throw 'Portable leaf identity changed.'}
    # Accepted PKG10 validates and copies only exact builtin known fixture map.
    $validated=Assert-Pkg10ExactFixtureMap -Files $Members;$Members=$validated.Files
    $names=@('SHA256SUMS.txt','a-readme.txt','z-notice.txt')
    $entries=@([IO.Directory]::EnumerateFileSystemEntries($Root)|Select-Object -First 4)
    if($entries.Count -ne 3){throw 'Unexpected portable member shape.'}
    foreach($name in $names){
        Assert-Pkg08Time $Clock $TimeoutSeconds
        $relative=[IO.Path]::GetFullPath($name,$Root)
        $native=Resolve-Patch02ExactChild -Parent $Root -Name $name -Directory $false
        if(-not [string]::Equals($relative,$native,[StringComparison]::Ordinal)){throw 'Explicit relative base mismatch.'}
        $read=Read-Pkg08BoundedFile -Path $native -Root $Root -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        if(-not (Test-Pkg08BytesEqual $read $Members[$name])){throw 'Portable member bytes mismatch.'}
    }
}
function Test-PortableUsage {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$FixtureId,[object]$FolderName='Thử nghiệm có dấu',[switch]$SyntheticFixture,[ValidateRange(20,90)][int]$TimeoutSeconds=70)
    $r=[ordered]@{Id='PKG-12';Status='BLOCKED';ActualAcceptance='BLOCKED';FixturePortabilityStatus='BLOCKED';Reason='SyntheticScopeOrNameRefused'
        SyntheticOnly=$true;CaseFixtureId=$null;ArchiveFixtureId=$null;HistoricalFixturePinsVerified=$false;ActualLocalUnicodeSpacePathVerified=$false
        OwnZipBytesVerified=$false;RelativeManifestVerified=$false;SeparateBaseReadbackVerified=$false;CurrentDirectoryUnchanged=$false
        AllMemberHashesVerified=$false;SourceUnchanged=$false;ArchiveUnchanged=$false;MemberCount=0
        ActualRuntimeScriptsVerified=$false;ActualPortablePackageVerified=$false;NoAbsolutePathInResult=$true
        NoExecutableRun=$true;NoRuntimeScriptInvocation=$true;NoUntrustedArchiveExtraction=$true;NoInstall=$true;NoNetwork=$true;NoRelease=$true;NoOverwrite=$true;NoDelete=$true}
    if(-not $SyntheticFixture -or $FixtureId -isnot [string] -or $FixtureId -cnotmatch '\A[0-9a-f]{32}\z' -or
        $FolderName -isnot [string] -or -not [string]::Equals($FolderName,'Thử nghiệm có dấu',[StringComparison]::Ordinal)){
        return [pscustomobject]$r
    }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    try{
        if(-not $script:Pkg08FixtureStages.ContainsKey($FixtureId) -or $script:Pkg12OwnedCases.Count -ge 16){throw 'Owned synthetic source or case bound refused.'}
        Assert-Pkg12HistoricalFixture -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.HistoricalFixturePinsVerified=$true
        $stage=$script:Pkg08FixtureStages[$FixtureId]
        $root=Get-Pkg08FixtureScope -WorkspaceRoot $stage.WorkspaceRoot -LabRoot $stage.LabRoot -ProtectedRoots $stage.ProtectedRoots -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not [string]::Equals(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))).DriveFormat,'NTFS',[StringComparison]::Ordinal)){throw 'Fixed local NTFS fixture required.'}
        $cwd=[Environment]::CurrentDirectory;$psLocation=(Get-Location).Path
        $before=Get-Pkg10FixtureMembers -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $zipReceipt=New-ReleaseZip -FixtureId $FixtureId -TimeoutSeconds ([Math]::Min(60,$TimeoutSeconds))
        Assert-Pkg08Time $clock $TimeoutSeconds
        if($zipReceipt.FixtureZipStatus -cne 'PASS' -or $zipReceipt.RealPackageCreated -or $zipReceipt.ArchiveFixtureId -cnotmatch '\A[0-9a-f]{32}\z' -or
            $zipReceipt.ArchiveBytes -ne 546 -or $zipReceipt.ArchiveSha256 -cne '94e6dbdf1cbe091c862a0a0417b9e5d9d35d1587a0a8433a72db3200bea7e13c'){throw 'Own ZIP receipt differs from reviewed fixture.'}
        $dist=Find-Pkg01ExactChildDirectory -Parent $root -Name 'dist' -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $archiveDir=Find-Pkg01ExactChildDirectory -Parent $dist -Name $zipReceipt.ArchiveFixtureId -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $zip=Resolve-Patch02ExactChild -Parent $archiveDir -Name 'ggdp-synthetic-v0.0.0-win64.zip' -Directory $false
        $raw=Read-Pkg08BoundedFile -Path $zip -Root $archiveDir -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if($raw.Length -ne 546 -or (Get-Pkg08Digest $raw) -cne '94e6dbdf1cbe091c862a0a0417b9e5d9d35d1587a0a8433a72db3200bea7e13c'){throw 'Exact own ZIP bytes refused.'}
        $members=Read-Pkg10OwnZipMembers -Bytes $raw -Expected $before.Files -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.OwnZipBytesVerified=$true;$r.ArchiveFixtureId=$zipReceipt.ArchiveFixtureId
        if((Get-Pkg08Digest $members['SHA256SUMS.txt']) -cne '5bf6d605679f7c6120589907572545b7771cf76585b311695d61e92eda60a724'){throw 'Relative manifest differs from reviewed fixture.'}
        $caseId=[Guid]::NewGuid().ToString('N')
        $case=New-Pkg01ExclusiveChild -Parent $root -Name $caseId -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $script:Pkg12OwnedCases.Add($caseId,[pscustomobject]@{FixtureId=$FixtureId;Path=$case})
        $r.CaseFixtureId=$caseId
        $portable=New-Pkg12ExactFixtureLeaf -CaseId $caseId -Name $FolderName -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $working=New-Pkg12ExactFixtureLeaf -CaseId $caseId -Name 'working fixture' -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.ActualLocalUnicodeSpacePathVerified=$true
        foreach($name in @('SHA256SUMS.txt','a-readme.txt','z-notice.txt')){
            Assert-Pkg08Time $clock $TimeoutSeconds
            $target=[IO.Path]::GetFullPath($name,$portable)
            if(-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $portable)){throw 'Portable member escaped.'}
            Write-Pkg08NewFixtureFile -Path $target -Bytes $members[$name]
        }
        # Separate explicit relative-resolution base with a safely distinct
        # decoy of the same relative name. No Set-Location or script invocation.
        $decoy=[IO.Path]::GetFullPath('a-readme.txt',$working)
        if(-not (Test-PathWithinWorkspace -Path $decoy -WorkspaceRoot $working)){throw 'Synthetic working base escaped.'}
        $decoyBytes=[Text.Encoding]::ASCII.GetBytes('Synthetic working context only.')
        Write-Pkg08NewFixtureFile -Path $decoy -Bytes $decoyBytes
        $decoyPath=Resolve-Patch02ExactChild -Parent $working -Name 'a-readme.txt' -Directory $false
        $seenDecoy=Read-Pkg08BoundedFile -Path $decoyPath -Root $working -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not (Test-Pkg08BytesEqual $seenDecoy $decoyBytes) -or (Test-Pkg08BytesEqual $seenDecoy $members['a-readme.txt'])){throw 'Synthetic independent base not distinct.'}
        Test-Pkg12ExactMemberReadback -CaseId $caseId -Members $members -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.SeparateBaseReadbackVerified=$true;$r.RelativeManifestVerified=$true
        $after=Get-Pkg10FixtureMembers -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not [string]::Equals($after.Payload,$before.Payload,[StringComparison]::Ordinal)){throw 'Source identity changed.'}
        foreach($name in @('SHA256SUMS.txt','a-readme.txt','z-notice.txt')){
            if(-not (Test-Pkg08BytesEqual $before.Files[$name] $after.Files[$name])){throw 'Source member changed.'}
        }
        $repeat=Read-Pkg08BoundedFile -Path $zip -Root $archiveDir -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not (Test-Pkg08BytesEqual $repeat $raw)){throw 'Own archive changed.'}
        Test-Pkg12ExactMemberReadback -CaseId $caseId -Members $members -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not [string]::Equals($cwd,[Environment]::CurrentDirectory,[StringComparison]::Ordinal) -or
            -not [string]::Equals($psLocation,(Get-Location).Path,[StringComparison]::Ordinal)){throw 'Current directory changed.'}
        Assert-Pkg08Time $clock $TimeoutSeconds
        $r.CurrentDirectoryUnchanged=$true;$r.SourceUnchanged=$true;$r.ArchiveUnchanged=$true;$r.AllMemberHashesVerified=$true
        $r.MemberCount=3;$r.FixturePortabilityStatus='PASS';$r.Reason='ExactOwnSyntheticPortableFilesOnly'
    }catch{
        $r.FixturePortabilityStatus='BLOCKED';$r.Reason='SyntheticPortabilityScopePinOrReadRefused'
        $r.AllMemberHashesVerified=$false;$r.SourceUnchanged=$false;$r.ArchiveUnchanged=$false
    }
    return [pscustomobject]$r
}
