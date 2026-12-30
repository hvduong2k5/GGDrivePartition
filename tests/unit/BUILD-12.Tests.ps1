#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live,[string]$ArtifactWorkspaceRoot,[string]$LabRoot,[string[]]$ProtectedRoots)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
function Assert-Build12Case([bool]$Condition,[string]$Label) { if (!$Condition) { throw "BUILD-12 failed: $Label" } }
function Assert-Build12Reject([scriptblock]$Action,[string]$Label) { $threw=$false;try {$null=& $Action} catch {$threw=$true};Assert-Build12Case $threw $Label }
if (!(Get-Command Get-ArtifactChecksum -CommandType Function -ErrorAction SilentlyContinue) -or !(Get-Command Write-ArtifactChecksums -CommandType Function -ErrorAction SilentlyContinue) -or !(Get-Command Test-ArtifactChecksums -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-12 build facade missing.' }
# Synthetic manifest fixture -- never actual accepted artifact proof.
$synthetic=@(
    [pscustomobject]@{Profile='stock';FileName='rclone-stock.exe';Sha256=('a'*64)}
    [pscustomobject]@{Profile='core';FileName='rclone-lite-core.exe';Sha256=('b'*64)}
    [pscustomobject]@{Profile='plus';FileName='rclone-lite-plus.exe';Sha256=('c'*64)}
)
$bytes=New-Build12ManifestBytes -Records $synthetic
$text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
$expected=('a'*64)+'  rclone-stock.exe'+[char]10+('b'*64)+'  rclone-lite-core.exe'+[char]10+('c'*64)+'  rclone-lite-plus.exe'+[char]10
Assert-Build12Case ($bytes -is [byte[]] -and $text -ceq $expected) 'canonical UTF8 LF relative names and deterministic order'
$parsed=ConvertFrom-Build12ManifestBytes -Bytes $bytes
Assert-Build12Case ($parsed.Count -eq 3 -and $parsed[0].Sha256 -ceq ('a'*64)) 'strict read-back'
$utf8=[Text.UTF8Encoding]::new($false)
foreach ($bad in @($text.Replace('rclone-lite-core.exe','rclone-stock.exe'),$text.Replace('rclone-lite-core.exe','../rclone-lite-core.exe'),$text.Replace('rclone-lite-core.exe','RCLONE-LITE-CORE.EXE'),$text.Replace('  ',' '),$text.Replace([string][char]10,([string][char]13+[char]10)),($text.TrimEnd([char]10)),('x'+$text),($text+[char]10))) {
    Assert-Build12Reject { ConvertFrom-Build12ManifestBytes -Bytes $utf8.GetBytes($bad) } 'malformed/missing/duplicate/noncanonical manifest refused'
}
Assert-Build12Reject { ConvertFrom-Build12ManifestBytes -Bytes ([byte[]]@(0xff,0xfe,0x00)) } 'invalid UTF8 refused'
Assert-Build12Reject { ConvertFrom-Build12ManifestBytes -Bytes ([byte[]](@(0xef,0xbb,0xbf)+$bytes)) } 'BOM refused'
Assert-Build12Reject { New-Build12ManifestBytes -Records @($synthetic[0],$synthetic[0],$synthetic[2]) } 'duplicate fixture record refused'
if (!$IsWindows) { throw 'BLOCKED: native Windows file guard tests required.' }
$parent=Resolve-Build01Root -Root ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()))
$base=Join-Path $parent ('ggdp-build12-fixture-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($base)
$lab=Join-Path $base 'private-lab';[void][IO.Directory]::CreateDirectory($lab)
$protected=Join-Path $base 'protected-fixture';[void][IO.Directory]::CreateDirectory($protected)
$sentinel=Join-Path $protected 'keep.txt';[IO.File]::WriteAllText($sentinel,'unchanged fixture')
$fixture=New-Workspace -Root (Join-Path $lab 'workspace')
$scope=Resolve-Build08Scope -WorkspaceRoot $fixture -LabRoot $lab -ProtectedRoots @($protected)
Assert-Build12Case ($scope -ceq $fixture) 'approved fixed-local marked isolated fixture'
Assert-Build12Com09
$history=Assert-Build12Build08Evidence
Assert-Build12Case ($history.Id -ceq 'BUILD-08' -and $history.SourceCandidateVerified -and $history.AllHistoricalTransfersMatch -and $history.ReportGitBlob -ceq 'c25cccb49fa0c0a8bfacab911a6742e1ec4e5416') 'exact actual accepted historical report and all transfer pins'
# Synthetic ordinary file -- not an EXE, not the actual artifact. Native
# guard and COM09 reference agree on actual local fixture bytes.
$fake=Join-Path $fixture 'dist/rclone-stock.exe'
[IO.File]::WriteAllBytes($fake,[Text.Encoding]::ASCII.GetBytes('abc'))
$guard=Open-Build12ReadGuard -Path $fake -Cap 1024
try {
    $digest=Get-Build12LockedHash -Stream $guard -ExpectedBytes 3
    Assert-Build12Case ($digest -ceq 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' -and $digest -ceq (Get-Sha256 -Path $fake)) 'known actual fixture digest equals COM09'
    Assert-Build12Reject { Get-Build12LockedHash -Stream $guard -ExpectedBytes 4 } 'wrong expected size refused'
} finally {$guard.Dispose()}
Assert-Build12Reject { Get-ArtifactChecksum -Path $fake -WorkspaceRoot $fixture -LabRoot $lab -ProtectedRoots @($protected) } 'synthetic file cannot impersonate actual stock artifact'
Assert-Build12Reject { Write-ArtifactChecksums -WorkspaceRoot $fixture -LabRoot $lab -ProtectedRoots @($protected) } 'public writer refuses missing/forged stock Core Plus'
Assert-Build12Case (!(Test-Path -LiteralPath (Join-Path $fixture 'dist/SHA256SUMS.txt'))) 'no public output on fake artifact rejection'
# Test atomic helper only on fixture bytes and private fixture; not actual PASS.
$fixtureWrite=Write-Build12AtomicManifest -WorkspaceRoot $fixture -Bytes $bytes
Assert-Build12Case ($fixtureWrite.Disposition -ceq 'created' -and $fixtureWrite.RelativePath -ceq 'dist/SHA256SUMS.txt') 'fixture atomic creation'
$again=Write-Build12AtomicManifest -WorkspaceRoot $fixture -Bytes $bytes
Assert-Build12Case ($again.Disposition -ceq 'unchanged' -and $again.Sha256 -ceq $fixtureWrite.Sha256) 'fixture idempotence'
$changed=@(
    [pscustomobject]@{Profile='stock';FileName='rclone-stock.exe';Sha256=('d'*64)}
    $synthetic[1];$synthetic[2]
)
$checksumPath=Join-Path $fixture 'dist/SHA256SUMS.txt'
Assert-Build12Reject { Write-Build12AtomicManifest -WorkspaceRoot $fixture -Bytes (New-Build12ManifestBytes -Records $changed) } 'existing differing checksum file preserved'
Assert-Build12Case ((Get-Sha256 -Path $checksumPath) -ceq $fixtureWrite.Sha256) 'existing exact bytes unchanged'
# Deliberate malformed local fixture only; writer must not silently repair.
[IO.File]::WriteAllBytes($checksumPath,[byte[]]@(0xff,0xfe,0))
$badDigest=Get-Sha256 -Path $checksumPath
Assert-Build12Reject { Write-Build12AtomicManifest -WorkspaceRoot $fixture -Bytes $bytes } 'invalid UTF8 existing manifest refused'
Assert-Build12Case ((Get-Sha256 -Path $checksumPath) -ceq $badDigest) 'invalid file left untouched'
# Native guard refuses external inode aliases in private synthetic fixture.
[IO.File]::Delete($fake)
$null=New-Item -ItemType HardLink -Path $fake -Target $sentinel -ErrorAction Stop
Assert-Build12Reject { Open-Build12ReadGuard -Path $fake -Cap 1024 } 'hardlink rejected'
Assert-Build12Case ([IO.File]::ReadAllText($sentinel) -ceq 'unchanged fixture') 'protected target untouched'
# No recursive deletion. Disposable fixture runner owns these paths.
'FIXTURE BUILD-12 PASS: safe native guard, bounded COM09-equivalent actual fixture hash, canonical UTF8 LF checksum format/duplicates/missing/paths, exact idempotence/no overwrite, synthetic artifact refusal. Not actual three-artifact acceptance.'

if ($Live) {
    if ($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or ($env:RUNNER_ENVIRONMENT -cne 'github-hosted' -and $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted') -or
        !$ArtifactWorkspaceRoot -or !$LabRoot -or !$ProtectedRoots) { throw 'BLOCKED: explicit shared hosted artifact-materialization lab required.' }
    # This task materializes/downloads nothing: caller supplies actual three
    # verified BUILD-08 artifacts from approved shared workflow.
    $liveRoot=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $prereq=Assert-Build12Build08Evidence
    Assert-Build12Case ($prereq.AllHistoricalTransfersMatch -and $prereq.RunId -ceq '52808477082') 'exact actual historical retained-artifact receipt required'
    $actual=Write-ArtifactChecksums -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    Assert-Build12Case ($actual.Id -ceq 'BUILD-12' -and $actual.Status -ceq 'PASS' -and $actual.Artifacts.Count -eq 3 -and $actual.NoExecution -and !$actual.RuntimeVerified) 'actual checksums generated from real artifacts'
    $recheck=Test-ArtifactChecksums -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    Assert-Build12Case ($recheck.Status -ceq 'PASS' -and $recheck.FreshRehashVerified -and $recheck.Manifest.Sha256 -ceq $actual.Manifest.Sha256) 'actual fresh reverify before use'
    $idempotent=Write-ArtifactChecksums -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    Assert-Build12Case ($idempotent.Manifest.Disposition -ceq 'unchanged' -and $idempotent.Manifest.Sha256 -ceq $actual.Manifest.Sha256) 'actual idempotent exact bytes'
    foreach ($record in $actual.Artifacts) {
        $artifactPath=Join-Path $liveRoot $record.Artifact
        $singular=Get-ArtifactChecksum -Path $artifactPath -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        Assert-Build12Case ($singular -ceq $record.Sha256) 'actual public singular fresh checksum agrees'
    }
    $manifestPath=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $liveRoot -FileName 'SHA256SUMS.txt'
    $manifest=Read-Build12SmallGuardedBytes -Path $manifestPath
    Assert-Build12Case ($manifest.SHA256 -ceq $actual.Manifest.Sha256 -and $manifest.Bytes.Length -eq $actual.Manifest.Bytes) 'actual manifest readback exact'
    # Candidate expected checksum derived from the exact reviewed actual
    # BUILD-08 pin, NOT a pre-generated accepted artifact. Actual rehash and
    # private workspace output above must independently match.
    Assert-Build12Case ($manifest.Bytes.Length -eq 257 -and $manifest.SHA256 -ceq '346c0cd0ab653a5169ab930f0e13f8c2958551a85e164824c3b2fbb62ee04aea') 'real result independently matches exact accepted profile pins'
    $manifestBlob=Get-Patch10GitBlobIdentity -Bytes $manifest.Bytes
    # Main may retain actual log-reconstructed output at the exact requested
    # dist/SHA256SUMS.txt only AFTER the first real source run. Initial live
    # absence is reported; final acceptance MUST show tracked exact replay.
    $trackedVerified=$false;$trackedRoot=Resolve-Build01Root -Root $repo
    $trackedDist=Join-Path $trackedRoot 'dist'
    if (Test-Path -LiteralPath $trackedDist) {
        $trackedDist=Resolve-Patch02ExactChild -Parent $trackedRoot -Name 'dist' -Directory $true
        $trackedPath=Join-Path $trackedDist 'SHA256SUMS.txt'
        if (Test-Path -LiteralPath $trackedPath) {
            $trackedPath=Resolve-Patch02ExactChild -Parent $trackedDist -Name 'SHA256SUMS.txt' -Directory $false
            $trackedRaw=Read-Build12SmallGuardedBytes -Path $trackedPath
            $trackedCanonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $trackedRaw.Bytes -ExpectedBytes $manifest.Bytes.Length -Newlines 3 -ExpectedBlob $manifestBlob -ExpectedSHA256 $manifest.SHA256 -Kind 'BUILD-12'
            Assert-Build12Case ([Convert]::ToBase64String($trackedCanonical) -ceq [Convert]::ToBase64String($manifest.Bytes)) 'tracked actual canonical checksum output matches real recomputation'
            $trackedVerified=$true
        }
    }
    # Exact bounded public relative checksum manifest bytes; no artifact
    # binary or absolute paths in logs. Reviewer can reconstruct if artifact
    # ZIP inspection unavailable.
    [pscustomobject]@{Id='BUILD-12';Status='PASS';Stage='complete';Manifest=$actual.Manifest;ManifestBase64=[Convert]::ToBase64String($manifest.Bytes);ManifestGitBlob=$manifestBlob;TrackedManifestVerified=$trackedVerified;HistoricalEvidence=$actual.HistoricalEvidence;Artifacts=$actual.Artifacts;FreshRehashVerified=$true;SingularAllVerified=$true;Idempotent=$true;NoExecution=$true;RuntimeVerified=$false} | ConvertTo-Json -Depth 10 -Compress
    'ACTUAL BUILD-12 PASS: SHA256SUMS generated and reread from all actual verified Stock/Core/Plus binary bytes; exact relative canonical manifest, fresh rehash and no execution.'
} else {'LIVE SKIP BUILD-12: actual accepted artifacts in explicit shared hosted materialization workflow required; fixture PASS is not actual artifact proof.'}
