#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$facade = Join-Path $PSScriptRoot '../../scripts/fetch.ps1'
. $facade # Reconciled branch must load the accepted facade; no fallback.
if (!(Get-Command Get-ReleaseChecksums -CommandType Function -ErrorAction SilentlyContinue)) { throw 'Checksum function not loaded.' }
function Assert-Throws([scriptblock]$Action) {
    $thrown=$false; try {$null=& $Action} catch {$thrown=$true}
    if (!$thrown) { throw 'Expected failure.' }
}
Assert-Throws { Get-Src06ReleaseTag 'v1.76.1-beta' }
Assert-Throws { Get-Src06ReleaseTag '../v1.76.1' }
if ((Get-Src06ReleaseTag '1.76.1') -cne 'v1.76.1') { throw 'Tag normalization failed.' }
$hash='a'*64; $nl=[char]10
$filename='rclone-v1.76.1.tar.gz'; $fixture="$hash  $filename"
$checks=Convert-Src06SignedChecksums -VerifiedPlaintext $fixture -Tag 'v1.76.1'
if ($checks[$filename] -cne $hash) { throw 'Parser failed.' }
Assert-Throws { Convert-Src06SignedChecksums ($fixture+$nl+"$hash  rclone-v1.76.1-X.zip"+$nl+"$hash  rclone-v1.76.1-x.zip") 'v1.76.1' }
Assert-Throws { Convert-Src06SignedChecksums ($fixture+$nl+$fixture) 'v1.76.1' }
Assert-Throws { Convert-Src06SignedChecksums "$hash  ../$filename" 'v1.76.1' }
Assert-Throws { Convert-Src06SignedChecksums "$hash  rclone-v1.76.10.tar.gz" 'v1.76.1' }
Assert-Throws { Convert-Src06SignedChecksums "$hash  rclone-v1.76.1-windows-amd64.zip" 'v1.76.1' }
$armor=(@('-----BEGIN PGP SIGNED MESSAGE-----','Hash: SHA256','',$fixture,'-----BEGIN PGP SIGNATURE-----','fake','-----END PGP SIGNATURE-----','') -join $nl)
Assert-Src06SingleClearSigned $armor
Assert-Throws { Assert-Src06SingleClearSigned ($fixture+$nl+$armor) }
Assert-Throws { Assert-Src06SingleClearSigned ($armor+$fixture) }
Assert-Throws { Assert-Src06SingleClearSigned ($armor+$armor) }
$pin=(Get-Src06TrustedFingerprints)[0]
$status="[GNUPG:] VALIDSIG $pin 2026-12-09 1796840000 0 4 0 1 8 01 $pin"
$verified=Read-Src06SignatureStatus -ExitCode 0 -Status $status
if ($verified.PrimaryFingerprint -cne $pin) { throw 'Signature status parser failed.' }
Assert-Throws { Read-Src06SignatureStatus -ExitCode 2 -Status $status }
Assert-Throws { Read-Src06SignatureStatus -ExitCode 0 -Status ($status+$nl+'[GNUPG:] BADSIG 00000000 forged') }
Assert-Throws { Read-Src06SignatureStatus -ExitCode 0 -Status ($status.Replace($pin,'A'*40)) }
Assert-Throws { Read-Src06SignatureStatus -ExitCode 0 -Status ($status.Replace(' 8 01 ',' 2 01 ')) }
Assert-Throws { Read-Src06SignatureStatus -ExitCode 0 -Status ($status+$nl+$status) }


# Native and MSYS path semantics; never run an arbitrary executable or escape an owned temp root.
$probePath='C:\Owned Lab\keys.gpg'
$native=Convert-Src06NativePath $probePath
if ($IsWindows -and $native -cne 'C:/Owned Lab/keys.gpg') { throw 'Native path conversion failed.' }
foreach ($badPath in @('C:\OWNED~1\key.gpg','C:\safe\CON.txt','C:\safe\LPT1','C:\safe\NUL.dat','C:\safe\name.','C:\safe\name ','C:\safe\ name','C:\safe\..\key.gpg','C:\safe\x:stream','\\server\share\key.gpg')) {
    if (Test-Src06WindowsSegments $badPath) { throw 'Reserved or ambiguous path segment accepted.' }
}
if (!(Test-Src06WindowsSegments 'C:\Owned Lab\keys.gpg')) { throw 'Ordinary Windows path rejected.' }
if ((Assert-Src06CygpathOutput $probePath ('/c/Owned Lab/keys.gpg'+$nl)) -cne '/c/Owned Lab/keys.gpg') { throw 'MSYS conversion output not recognized.' }
if ((Assert-Src06CygpathOutput $probePath ('/cygdrive/c/Owned Lab/keys.gpg'+$nl)) -cne '/cygdrive/c/Owned Lab/keys.gpg') { throw 'Cygwin-style conversion output not recognized.' }
Assert-Throws { Assert-Src06CygpathOutput $probePath '/d/Owned Lab/keys.gpg' }
Assert-Throws { Assert-Src06CygpathOutput $probePath '/c/Owned Lab/../keys.gpg' }
Assert-Throws { Assert-Src06CygpathOutput $probePath ('/c/Owned Lab/keys.gpg'+$nl+'/unsafe') }
$topOwner=New-Src06OwnedTemp -Parent ([IO.Path]::GetTempPath())
$top=[IO.DirectoryInfo]::new((Assert-Src06Ownership $topOwner))
try {
    $owned=[IO.Directory]::CreateDirectory((Get-Src06OwnedPath ([IO.Path]::Combine($top.FullName,'owned')) $top.FullName))
    $outside=[IO.Directory]::CreateDirectory((Get-Src06OwnedPath ([IO.Path]::Combine($top.FullName,'outside')) $top.FullName))
    $homeRoot=[IO.Directory]::CreateDirectory((Get-Src06OwnedPath ([IO.Path]::Combine($owned.FullName,'home')) $top.FullName))
    $insideKey=[IO.Path]::Combine($owned.FullName,'public keys.gpg')
    $insideSum=[IO.Path]::Combine($owned.FullName,'SHA256SUMS')
    $insideRing=[IO.Path]::Combine($homeRoot.FullName,'release.gpg')
    Assert-Throws { Get-Src06OwnedPath ([IO.Path]::Combine($outside.FullName,'key.gpg')) $owned.FullName }
    Assert-Throws { Get-Src06OwnedPath ([IO.Path]::Combine($owned.FullName,'..','outside','key.gpg')) $owned.FullName }
    if ($IsWindows) {
        Assert-Throws { Get-Src06OwnedPath '\\server\share\key.gpg' $owned.FullName }
        Assert-Throws { Get-Src06OwnedPath ($insideKey+':alternate-stream') $owned.FullName }
    }
    # Exercise whichever verified GPG distribution is actually installed. For MSYS
    # this invokes only its validated sibling cygpath for all four local pathname arguments.
    $actualGpg=Get-Src06GpgTool
    foreach ($local in @($homeRoot.FullName,$insideKey,$insideSum,$insideRing)) {
        $converted=Convert-Src06GpgPath $local $owned.FullName $actualGpg 12
        if (!$converted) { throw 'Missing converted pathname.' }
        if ($actualGpg.Mode -eq 'MSYS' -and $converted -notmatch '\A/(?:cygdrive/)?[a-z]/') { throw 'MSYS pathname not absolute POSIX.' }
        if ($actualGpg.Mode -eq 'Native' -and $converted -cnotmatch '\A[A-Za-z]:/') { throw 'Native pathname not absolute drive-qualified.' }
    }
    if ([IO.File]::Exists($insideKey) -or [IO.File]::Exists($insideSum) -or [IO.File]::Exists($insideRing)) { throw 'Path probes mutated fixture data.' }
    # Tamper an owned marker: cleanup must fail closed without deleting anything.
    $testOwner=New-Src06OwnedTemp -Parent $top.FullName
    $testMarker=Get-Src06OwnedPath ([IO.Path]::Combine($testOwner.Root,'.ggdp-owner')) $testOwner.Root
    [IO.File]::WriteAllText($testMarker,'synthetic mismatch')
    Assert-Throws { Remove-Src06OwnedTemp $testOwner }
    if (![IO.Directory]::Exists($testOwner.Root)) { throw 'Tampered ownership marker permitted deletion.' }
    [IO.File]::WriteAllText($testMarker,$testOwner.Marker)
    Remove-Src06OwnedTemp $testOwner
    if ([IO.Directory]::Exists($testOwner.Root)) { throw 'Valid owned cleanup failed.' }
    # A preflight failure on missing parent must never create it.
    $absentParent=[IO.Path]::Combine($top.FullName,'not-created')
    Assert-Throws { New-Src06OwnedTemp -Parent $absentParent }
    if ([IO.Directory]::Exists($absentParent)) { throw 'Preflight unexpectedly created parent.' }
    if ($IsWindows) {
        $beforeCount=@([IO.Directory]::EnumerateFileSystemEntries($top.FullName)).Count
        & {
            function Assert-Src06PhysicalVolume { param([string]$Path) throw 'Synthetic denied physical volume.' }
            Assert-Throws { New-Src06OwnedTemp -Parent $top.FullName }
        }
        if (@([IO.Directory]::EnumerateFileSystemEntries($top.FullName)).Count -ne $beforeCount) { throw 'Denied physical preflight created a fixture.' }
    }
    "SRC-06 GPG path and ownership fixtures PASS; distribution=$($actualGpg.Mode)"
} finally { Remove-Src06OwnedTemp $topOwner }

# Real official release metadata; no source/archive execution or install.
$r=Get-ReleaseChecksums -Version 'v1.76.1'
$artifactHash=if ($r.Checksums) { $r.Checksums[$filename] } else {$null}
[pscustomobject]@{Id='SRC-06';Status=$r.Status;GpgPathMode=$r.GpgPathMode;Source=$r.SourceUrl;KeySource=$r.KeySource;SignatureHashAlgorithm=$r.SignatureHashAlgorithm;PrimaryFingerprint=$r.PrimaryFingerprint;SignerFingerprint=$r.SignerFingerprint;ExpectedArtifact=$filename;SHA256=$artifactHash;ChecksumCount=if ($r.Checksums) {$r.Checksums.Count} else {0};Reason=$r.Reason} | ConvertTo-Json -Compress
if ($r.Status -ne 'PASS' -or $artifactHash -cnotmatch '\A[0-9a-f]{64}\z') { throw 'BLOCKED: actual source artifact needs verified official signature and digest.' }
