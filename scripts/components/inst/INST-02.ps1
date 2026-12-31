#requires -Version 7.2
# INST-02: bounded local private synthetic fixture verification only. No
# approved real release/download or signature verification. Source package
# facade must already be explicitly loaded in the same trusted process;
# never load/reset its fixture registry here.
$script:Inst02RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Inst02HistoricalPins {
    return @(
        @{Path='scripts/components/pkg/PKG-08.ps1';Blob='b5215b1a45341a568fa660a16074149bb0ef5fda';SHA='c73a29791b2705c4abe2fe8e18053eee3aa3673d3b9f4ca3d0edfee3a9097112';Bytes=11240;LF=147}
        @{Path='scripts/components/pkg/PKG-09.ps1';Blob='083a7a00bade1a01d077b61d763e4fc6cd9e07d3';SHA='376f75bfd07e7cb85bec21da3f061e607b18ec140f16994bc3c133a77a2dc6f6';Bytes=5570;LF=77}
        @{Path='reports/pkg/PKG-08.json';Blob='f019423d857eb957352f10e0d134a9f8db83e479';SHA='b783bbb206459d1be3a130cde3a859dcd9f35a66fa349285e6a73e7876b5f267';Bytes=5374;LF=105}
        @{Path='reports/pkg/PKG-09.json';Blob='c3ea11ee3722c277424c4bfb002df66d84960d4f';SHA='d49d46a9637210a6e41cc43133a4d19e94da2decb461e2c9e920ab718183514c';Bytes=3651;LF=67}
        @{Path='tests/unit/PKG-08.Tests.ps1';Blob='db3d3063bf3767b9d121dc2d2a5d52c7789ad331';SHA='ceffd4d3c3bf0ecc47b1eafa648271c25243d3dbf6d59949c70459a66f551ae7';Bytes=6856;LF=94}
        @{Path='tests/unit/PKG-09.Tests.ps1';Blob='2071e9e5eac4c8ff156de68402cc38444d52e4b7';SHA='6e605be0c30f1d860ad726579ef8c36842b0c1de9abbf93030bbde452e434a5e';Bytes=6687;LF=82}
        @{Path='scripts/components/com/COM-10.ps1';Blob='e42794bc7f06d90c650acba5fcb5c6b834f3b912';SHA='1c418a4249f7bb43d105089f3706136681023795db035eb64a45a0ef9d8700cb';Bytes=670;LF=15}
        @{Path='reports/com/COM-10.json';Blob='d4a0fbed55ede0a354e4273bd1ebb610f2e693c6';SHA='64c193a131b19f665c17c5d260119199a2335ba889ebb0f31edba41a72ae09a9';Bytes=1292;LF=30}
    )
}
function Assert-Inst02TrustedFixtureHelpers {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # The fixture package loader is explicit in the unit entrypoint. Check
    # exact reviewed function origins before use; no caller path/source load.
    $origins=[ordered]@{
        'Get-Pkg08StageSnapshot'='scripts/components/pkg/PKG-08.ps1'
        'Read-Pkg08BoundedFile'='scripts/components/pkg/PKG-08.ps1'
        'Get-Pkg08Digest'='scripts/components/pkg/PKG-08.ps1'
        'Get-Pkg09ChecksumBytes'='scripts/components/pkg/PKG-09.ps1'
        'Test-FileChecksum'='scripts/components/com/COM-10.ps1'
    }
    foreach($name in $origins.Keys){
        $fn=Get-Command $name -CommandType Function -ErrorAction Stop
        $expected=[IO.Path]::GetFullPath((Join-Path $script:Inst02RepositoryRoot $origins[$name]))
        if($null -eq $fn.ScriptBlock -or -not [string]::Equals($fn.ScriptBlock.File,$expected,[StringComparison]::Ordinal)){throw 'Reviewed helper origin mismatch.'}
    }
    $repo=ConvertTo-Pkg01CanonicalRoot -Root $script:Inst02RepositoryRoot
    Assert-Pkg01ExistingRoot -Root $repo -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $records=@{}
    foreach($pin in (Get-Inst02HistoricalPins)){
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        $path=$repo;$parts=$pin.Path.Split('/')
        for($i=0;$i -lt $parts.Length;$i++){
            $path=Resolve-Patch02ExactChild -Parent $path -Name $parts[$i] -Directory ($i -lt ($parts.Length-1))
        }
        if(-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)){throw 'Historical proof path escaped.'}
        $reader=Get-Patch02ReaderType
        $raw=$reader::ReadBounded($path,65536,5000)
        $bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.LF -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.SHA -Kind 'INST-02 historical fixture prerequisite'
        if($pin.Path.EndsWith('.json',[StringComparison]::Ordinal)){
            $records[$pin.Path]=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($bytes)) -AsHashtable -Depth 30
        }
    }
    foreach($id in @('PKG-08','PKG-09')){
        $proof=$records[('reports/pkg/'+$id+'.json')]
        $actual=$proof.actualFixtureEvidence
        if($proof.id -cne $id -or $proof.status -cne 'BLOCKED' -or $proof.fixture_status -cne 'PASS' -or
            $actual.FixtureGateTestStatus -cne 'PASS' -or $actual.Status -cne 'BLOCKED' -or $actual.PackageAcceptance -cne 'BLOCKED' -or
            $actual.syntheticOnly -isnot [bool] -or -not $actual.syntheticOnly -or
            $actual.RealPackageScanned -isnot [bool] -or $actual.RealPackageScanned -or
            $actual.NoExecutableRun -isnot [bool] -or -not $actual.NoExecutableRun -or
            $actual.ProtectedSentinelUnchanged -isnot [bool] -or -not $actual.ProtectedSentinelUnchanged -or
            @($actual.observedMarkers).Count -ne 1 -or -not $actual.observedMarkers[0].StartsWith(($id+' ACTUAL BLOCKED FIXTURE GATE '),[StringComparison]::Ordinal)){
            throw 'Historical fixture gate proof refused.'
        }
    }
    $checks=$records['reports/pkg/PKG-09.json'].actualFixtureEvidence
    if($checks.FileCount -ne 2 -or $checks.ManifestSha256 -cne '5bf6d605679f7c6120589907572545b7771cf76585b311695d61e92eda60a724' -or
        $checks.CanonicalLF -isnot [bool] -or -not $checks.CanonicalLF -or $checks.PerFileCOM09Verified -isnot [bool] -or -not $checks.PerFileCOM09Verified -or
        $records['reports/com/COM-10.json'].status -cne 'PASS'){throw 'Historical checksum identity refused.'}
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
}
function Get-Inst02ExpectedFixtureIdentity {
    # Independent reviewed identities: exact benign fixture bytes and
    # canonical manifest hash previously actually observed in PKG-09.
    # A caller's own recalculated checksum can never authorize new bytes.
    $rows=[ordered]@{
        'a-readme.txt'='9c1d4c2acd2ec835895e25b1ef108c920e121eef0f4d8881759e3708eea8cf98'
        'z-notice.txt'='0ca2bf723682e19951682006c8b88895cbb167816734a5bde6abc80f490a2f27'
    }
    $raw=$rows['a-readme.txt']+'  a-readme.txt'+[char]10+$rows['z-notice.txt']+'  z-notice.txt'+[char]10
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($raw)
    $sha='5bf6d605679f7c6120589907572545b7771cf76585b311695d61e92eda60a724'
    if(-not [string]::Equals((Get-Pkg08Digest $bytes),$sha,[StringComparison]::Ordinal)){throw 'Internal reviewed checksum identity mismatch.'}
    [pscustomobject]@{Rows=$rows;Bytes=$bytes;ManifestSha256=$sha}
}
function Test-Inst02ExactBytes {
    param([byte[]]$Actual,[byte[]]$Expected)
    if($Actual.Length -ne $Expected.Length){return $false}
    for($i=0;$i -lt $Expected.Length;$i++){if($Actual[$i] -ne $Expected[$i]){return $false}}
    return $true
}
function Verify-UpdateChecksum {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$FixtureId,[Parameter(Mandatory)][object]$ExpectedManifestSha256,[switch]$SyntheticFixture,[ValidateRange(10,90)][int]$TimeoutSeconds=60)
    $r=[ordered]@{
        Id='INST-02';Status='BLOCKED';ActualAcceptance='BLOCKED';FixtureChecksumStatus='BLOCKED';Reason='SyntheticScopeOrExpectedPinRefused'
        HistoricalFixturePinsVerified=$false;LocalFixtureChecksumVerified=$false;CanonicalManifestVerified=$false;AllKnownFilesVerified=$false;FixtureUnchangedAcrossReads=$false
        VerifiedFileCount=0;VerifiedManifestSha256=$null;SignatureStatus='NotVerified';ActualReleaseApproved=$false;RealPackageVerified=$false
        UpdateAuthorized=$false;UpdateExecuted=$false;NoWrite=$true;NoDelete=$true;NoQuarantineMove=$true;NoNetwork=$true;NoExecutableRun=$true;NoRealCredentialAccess=$true;NoRelease=$true
    }
    if(-not $SyntheticFixture -or $FixtureId -isnot [string] -or $FixtureId -cnotmatch '\A[0-9a-f]{32}\z' -or
        $ExpectedManifestSha256 -isnot [string] -or -not [string]::Equals($ExpectedManifestSha256,'5bf6d605679f7c6120589907572545b7771cf76585b311695d61e92eda60a724',[StringComparison]::Ordinal)){
        return [pscustomobject]$r
    }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    try{
        Assert-Inst02TrustedFixtureHelpers -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.HistoricalFixturePinsVerified=$true
        $expected=Get-Inst02ExpectedFixtureIdentity
        $before=Get-Pkg08StageSnapshot -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds -PermitChecksum
        if($before.Result -cne 'PASS'){
            $r.Reason='SyntheticPayloadRefused'
            if($before.Reason -cin @('UnrecognizedSyntheticContent','SyntheticCanaryDetected')){$r.FixtureChecksumStatus='FAIL';$r.Reason='KnownFixtureContentMismatch'}
            return [pscustomobject]$r
        }
        # The accepted snapshot first checks the exact marker/scope/names
        # and hashes the two currently held/read single-link known files.
        # Read exact manifest bytes separately; no generic checksum parser.
        foreach($name in @('a-readme.txt','z-notice.txt')){
            if(-not [string]::Equals($before.Digests[$name],$expected.Rows[$name],[StringComparison]::Ordinal)){
                $r.FixtureChecksumStatus='FAIL';$r.Reason='KnownFixtureContentMismatch';return [pscustomobject]$r
            }
        }
        $manifest=Resolve-Patch02ExactChild -Parent $before.Payload -Name 'SHA256SUMS.txt' -Directory $false
        $bytes=Read-Pkg08BoundedFile -Path $manifest -Root $before.Payload -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not (Test-Inst02ExactBytes -Actual $bytes -Expected $expected.Bytes) -or
            -not [string]::Equals((Get-Pkg08Digest $bytes),$expected.ManifestSha256,[StringComparison]::Ordinal)){
            $r.FixtureChecksumStatus='FAIL';$r.Reason='CanonicalManifestMismatch';return [pscustomobject]$r
        }
        $r.CanonicalManifestVerified=$true
        # Fresh snapshot and held-handle bounded read of each known file,
        # compare actual bytes and hashes again, then exact manifest readback.
        $after=Get-Pkg08StageSnapshot -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds -PermitChecksum
        if($after.Result -cne 'PASS' -or -not [string]::Equals($after.Payload,$before.Payload,[StringComparison]::Ordinal)){throw 'Synthetic scope changed during verification.'}
        foreach($name in @('a-readme.txt','z-notice.txt')){
            Assert-Pkg08Time $clock $TimeoutSeconds
            $file=Resolve-Patch02ExactChild -Parent $after.Payload -Name $name -Directory $false
            $current=Read-Pkg08BoundedFile -Path $file -Root $after.Payload -Clock $clock -TimeoutSeconds $TimeoutSeconds
            $known=Get-Pkg08KnownBytes -Name $name -Mode clean
            if(-not (Test-Inst02ExactBytes -Actual $current -Expected $known) -or
                -not [string]::Equals((Get-Pkg08Digest $current),$expected.Rows[$name],[StringComparison]::Ordinal) -or
                -not [string]::Equals($after.Digests[$name],$expected.Rows[$name],[StringComparison]::Ordinal)){
                $r.FixtureChecksumStatus='FAIL';$r.Reason='KnownFixtureContentMismatch';return [pscustomobject]$r
            }
        }
        $again=Resolve-Patch02ExactChild -Parent $after.Payload -Name 'SHA256SUMS.txt' -Directory $false
        $repeat=Read-Pkg08BoundedFile -Path $again -Root $after.Payload -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not (Test-Inst02ExactBytes -Actual $repeat -Expected $bytes)){throw 'Synthetic manifest changed.'}
        Assert-Pkg08Time $clock $TimeoutSeconds
        $r.AllKnownFilesVerified=$true;$r.FixtureUnchangedAcrossReads=$true;$r.LocalFixtureChecksumVerified=$true
        $r.VerifiedFileCount=2;$r.VerifiedManifestSha256=$expected.ManifestSha256
        $r.FixtureChecksumStatus='PASS';$r.Reason='ExactOwnedSyntheticFixtureOnly'
    }catch{
        $r.FixtureChecksumStatus='BLOCKED';$r.Reason='SyntheticScopePinOrReadRefused'
        $r.LocalFixtureChecksumVerified=$false;$r.AllKnownFilesVerified=$false;$r.FixtureUnchangedAcrossReads=$false
    }
    return [pscustomobject]$r
}
