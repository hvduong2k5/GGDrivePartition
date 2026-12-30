# Standalone. Fixtures run first with a controlled mock of SRC-06.
# Fresh signed verification and actual selected archive only on -Live or batch -051.
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/env.ps1')
. (Join-Path $root 'scripts/fetch.ps1')
function Assert-Src07Rejected([scriptblock]$Action) {
    $threw=$false
    try { $null=& $Action } catch { $threw=$true }
    if (-not $threw) { throw 'Invalid provenance was not rejected.' }
}
$lab=Join-Path ([IO.Path]::GetTempPath()) ('GGDP-SRC07-'+[guid]::NewGuid().ToString('N'))
$created=$false
try {
    $lab=New-Workspace -Root $lab
    $created=$true
    $dir=Join-Path $lab 'upstream/downloads'
    [void][IO.Directory]::CreateDirectory($dir)

    # Artificial fixture version/bytes and mocked signed result, not a claim
    # of genuine upstream provenance. Fixture digest comes from its local data.
    $fixtureTag='v9.9.9'
    $fixtureName="rclone-$fixtureTag.tar.gz"
    $fixturePath=Join-Path $dir $fixtureName
    [IO.File]::WriteAllBytes($fixturePath,[byte[]]@(1,3,5,7))
    $fixtureDigest=Get-Sha256 -Path $fixturePath
    $fixturePin=@(Get-Src06TrustedFingerprints)[0]
    function New-Src07MockResult {
        $map=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        $map.Add($fixtureName,$fixtureDigest)
        [pscustomobject]@{
            Id='SRC-06'; Status='PASS'; Version=$fixtureTag
            SourceUrl="https://downloads.rclone.org/$fixtureTag/SHA256SUMS"; KeySource='https://rclone.org/KEYS'
            SignerFingerprint=$fixturePin;PrimaryFingerprint=$fixturePin;SignatureHashAlgorithm='8'
            Checksums=$map
        }
    }
    if ((Get-Src07AuthenticatedDigest -Signed (New-Src07MockResult) -Tag $fixtureTag -AssetName $fixtureName) -cne $fixtureDigest) {
        throw 'Expected exact fixture digest.'
    }
    foreach ($variant in @('blocked','wrong-version','wrong-origin','wrong-key-source','wrong-primary','wrong-signer-shape','weak-hash','absent','wrong-case','duplicate-case','bad-digest')) {
        $bad=New-Src07MockResult
        switch ($variant) {
            'blocked' {$bad.Status='BLOCKED'}
            'wrong-version' {$bad.Version='v8.8.8'}
            'wrong-origin' {$bad.SourceUrl='https://example.invalid/SHA256SUMS'}
            'wrong-key-source' {$bad.KeySource='https://example.invalid/KEYS'}
            'wrong-primary' {$bad.PrimaryFingerprint='0'*40}
            'wrong-signer-shape' {$bad.SignerFingerprint='DEADBEEF'}
            'weak-hash' {$bad.SignatureHashAlgorithm='2'}
            'absent' {$bad.Checksums.Clear()}
            'wrong-case' {$bad.Checksums.Clear();$bad.Checksums.Add($fixtureName.ToUpperInvariant(),$fixtureDigest)}
            'duplicate-case' {$bad.Checksums.Add($fixtureName.ToUpperInvariant(),$fixtureDigest)}
            'bad-digest' {$bad.Checksums[$fixtureName]='not-a-digest'}
        }
        Assert-Src07Rejected { Get-Src07AuthenticatedDigest -Signed $bad -Tag $fixtureTag -AssetName $fixtureName }
    }
    # Public flow must call SRC-06 itself. A local mock verifies orchestration,
    # not cryptographic provenance; the mock is restored before the live case.
    $saved=(Get-Command Get-ReleaseChecksums -CommandType Function).ScriptBlock
    $script:src07MockResult=New-Src07MockResult
    $script:src07Calls=0
    Set-Item -Path function:Get-ReleaseChecksums -Value {
        param([string]$Version,[int]$TimeoutSeconds)
        $script:src07Calls++
        if ($Version -cne $fixtureTag) { throw 'Wrong release requested by verifier.' }
        return $script:src07MockResult
    }
    try {
        $res=Verify-SourceArchive -Path $fixturePath -Hash $fixtureDigest
        if ($res.Status -cne 'PASS' -or -not $res.HashVerified -or $res.ExpectedHash -cne $fixtureDigest -or $script:src07Calls -ne 1) {
            throw 'Fixture public verification failed.'
        }
        $res=Verify-SourceArchive -Path $fixturePath -Hash ('0'*64)
        if ($res.Status -cne 'FAIL' -or $res.HashVerified -or $script:src07Calls -ne 2) { throw 'Conflicting expected hash was accepted.' }
        [IO.File]::WriteAllBytes($fixturePath,[byte[]]@(2,4,6,8))
        $res=Verify-SourceArchive -Path $fixturePath
        if ($res.Status -cne 'FAIL' -or $res.HashVerified -or $script:src07Calls -ne 3) { throw 'Tampered fixture passed.' }
        $res=Verify-SourceArchive -Path $fixturePath -Hash ''
        if ($res.Status -cne 'BLOCKED' -or $res.HashVerified -or $script:src07Calls -ne 3) { throw 'Empty hash assertion reached network or passed.' }
        $res=Verify-SourceArchive -Path (Join-Path $lab $fixtureName)
        if ($res.Status -cne 'BLOCKED' -or $res.HashVerified -or $script:src07Calls -ne 3) { throw 'Outside downloads path reached network or passed.' }
        Write-Output 'FIXTURE SRC-07 PASS: exact hash, failed mismatch/tamper, invalid assertion/path and signed provenance controls (mock only).'
    } finally {
        Set-Item -Path function:Get-ReleaseChecksums -Value $saved
    }
    $isBatch=($env:GITHUB_HEAD_REF -cmatch '^batch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -match '-051(?:-|$)')
    if ($Live -or $isBatch) {
        # Retrieve the real selected source metadata; use only accepted SRC05
        # download and actual freshly authenticated SRC06 from public verifier.
        $tag='v1.76.1';$assetName="rclone-$tag.tar.gz"
        $snapshot=Join-Path $lab 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $asset=@($selected.assets | Where-Object name -ceq $assetName)
        if ($asset.Count -ne 1 -or $asset[0].size -ne 17326632) { throw 'Pinned official artifact metadata changed.' }
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $dir $assetName) -MetadataPath $snapshot -TimeoutSeconds 30 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.HashVerified -or $download.Length -ne $asset[0].size) { throw 'Actual archive was not downloaded completely.' }
        $verified=Verify-SourceArchive -Path $download.Path -TimeoutSeconds 10
        if ($verified.Status -cne 'PASS' -or -not $verified.HashVerified -or $verified.Artifact -cne $assetName -or
            $verified.Bytes -ne $download.Length -or $verified.ExpectedHash -cnotmatch '\A[0-9a-f]{64}\z' -or
            $verified.PrimaryFingerprint -cnotin @(Get-Src06TrustedFingerprints)) { throw 'ACTUAL SRC-07 BLOCKED: fresh signature and archive checksum verification did not PASS.' }
        Write-Output ("ACTUAL SRC-07 PASS: " + (ConvertTo-Json -InputObject $verified -Depth 5 -Compress))
    } else {
        Write-Output 'LIVE SKIP: actual archive/signed-digest verification needs -Live or the batch branch containing -051.'
    }
} finally {
    if ($created -and (Test-Path -LiteralPath $lab -PathType Container)) { [IO.Directory]::Delete($lab,$true) }
}
Write-Output 'PASS SRC-07: authenticated digest contract, fixture integrity and guarded verification'
