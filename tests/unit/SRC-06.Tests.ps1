#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$facade = Join-Path $PSScriptRoot '../../scripts/fetch.ps1'
if (Test-Path -LiteralPath $facade -PathType Leaf) { . $facade }
else { . (Join-Path $PSScriptRoot '../../scripts/components/src/SRC-06.ps1') } # branch created before ENV-09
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

# Real official release metadata; no source/archive execution or install.
$r=Get-ReleaseChecksums -Version 'v1.76.1'
$artifactHash=if ($r.Checksums) { $r.Checksums[$filename] } else {$null}
[pscustomobject]@{Id='SRC-06';Status=$r.Status;Source=$r.SourceUrl;KeySource=$r.KeySource;SignatureHashAlgorithm=$r.SignatureHashAlgorithm;PrimaryFingerprint=$r.PrimaryFingerprint;SignerFingerprint=$r.SignerFingerprint;ExpectedArtifact=$filename;SHA256=$artifactHash;ChecksumCount=if ($r.Checksums) {$r.Checksums.Count} else {0};Reason=$r.Reason} | ConvertTo-Json -Compress
if ($r.Status -ne 'PASS' -or $artifactHash -cnotmatch '\A[0-9a-f]{64}\z') { throw 'BLOCKED: actual source artifact needs verified official signature and digest.' }
