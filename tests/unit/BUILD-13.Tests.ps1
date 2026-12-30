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
function Assert-Build13Test([bool]$Condition,[string]$Label) {if (!$Condition) {throw "BUILD-13 failed: $Label"}}
function Assert-Build13Reject([scriptblock]$Action,[string]$Label) {$rejected=$false;try {$null=& $Action} catch {$rejected=$true};Assert-Build13Test $rejected $Label}
function New-Build13Fixture {
    # Synthetic schema test values only; this cannot be a live accepted build.
    $rows=[Collections.Generic.List[object]]::new()
    foreach ($name in @('stock','core','plus')) {
        $file=Get-Build12ArtifactName -Profile $name
        $suffix=switch -CaseSensitive ($name) {'stock' {''} 'core' {'-lite-core'} 'plus' {'-lite-plus'}}
        $rows.Add([ordered]@{profile=$name;artifact=('dist/'+$file);version=('rclone v0.0.0'+$suffix);bytes=1048577L;miB=1048577.0/1048576.0;sha256=('a'*64);format='PE32+';architecture='amd64'
            flags=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags',('-s -X github.com/rclone/rclone/fs.Version=v0.0.0'+$suffix),'-o',('dist/'+$file),'.')
            goDependencies=[ordered]@{relativePath=('reports/deps/'+$name+'.txt');bytes=32L;sha256=('b'*64);packageCount=2L}
            buildEvidence=[ordered]@{runId='1';testedHead=('c'*40);dispatchHead=('d'*40);reportGitBlob=('e'*40);artifactId='2';archiveBytes=7L;archiveSha256=('f'*64)}})
    }
    $evidence=@(9..12 | ForEach-Object {[ordered]@{id=('BUILD-{0:D2}' -f $_);gitBlob=('a'*40);sha256=('b'*64);testedHead=('c'*40);runId='3';manualRunId=$(if ($_ -eq 11) {$null} else {'4'});sourceBlob=('d'*40);testBlob=('e'*40);finalAcceptance=[ordered]@{testedHead=('f'*40);mergeHead=('1'*40);rawClosedCompleted=$true;ordinary=[ordered]@{runId='5';jobId='6';artifactId='7';artifactSha256=('2'*64)};manual=$(if ($_ -eq 11) {$null} else {[ordered]@{runId='8';jobId='9';artifactId='10';artifactSha256=('3'*64)}});trackedChecksumReplayVerified=$(if ($_ -eq 12) {$true} else {$null});sourceResultStable=$true}}})
    return [ordered]@{schemaVersion=1;source=[ordered]@{repository='https://github.com/rclone/rclone';tag='v0.0.0';commit=('1'*40);archiveSha256=('2'*64);vendorSha256=('3'*64);lockGitBlob=('4'*40);lockSha256=('5'*64)}
        toolchain=[ordered]@{goVersion='1.2.3';requiredGoVersion='1.2.0';archiveSha256=('6'*64);exeSha256=('7'*64);goToolchain='local'};target='windows/amd64';profiles=$rows.ToArray()
        checksumManifest=[ordered]@{relativePath='dist/SHA256SUMS.txt';bytes=250L;sha256=('8'*64)};dependencyEvidence=$evidence;runtimeMountVerified=$false;binaryExecutedByManifest=$false}
}
$utf8=[Text.UTF8Encoding]::new($false,$true)
$doc=New-Build13Fixture
$bytes=ConvertTo-Build13ManifestBytes -Document $doc
$repeat=ConvertTo-Build13ManifestBytes -Document (New-Build13Fixture)
Assert-Build13Test ($bytes -is [byte[]] -and [Convert]::ToBase64String($bytes) -ceq [Convert]::ToBase64String($repeat) -and $bytes[$bytes.Length-1] -eq 10 -and $bytes[0] -eq 123 -and !($bytes -contains 13)) 'deterministic UTF8 LF no BOM schema bytes'
Assert-Build13ManifestBytes -Actual $bytes -Expected $repeat
foreach ($case in @(
    {$d=New-Build13Fixture;$d.source.Remove('commit');$d},
    {$d=New-Build13Fixture;$d.toolchain.goVersion='1.0.0';$d},
    {$d=New-Build13Fixture;$d.toolchain.goToolchain='auto';$d},
    {$d=New-Build13Fixture;$d.profiles[0].flags[2]='-mod=mod';$d},
    {$d=New-Build13Fixture;$d.profiles[0].flags[9]='C:\Users\secret\output.exe';$d},
    {$d=New-Build13Fixture;$d.profiles[2].profile='core';$d},
    {$d=New-Build13Fixture;$d.profiles[1].sha256=('G'*64);$d},
    {$d=New-Build13Fixture;$d.profiles[1].architecture='arm64';$d},
    {$d=New-Build13Fixture;$d.profiles[1].bytes='1048577';$d},
    {$d=New-Build13Fixture;$d.profiles[1].miB=1.0;$d},
    {$d=New-Build13Fixture;$d.profiles[2].goDependencies.relativePath='../secret';$d},
    {$d=New-Build13Fixture;$d.profiles[2].buildEvidence.Remove('artifactId');$d},
    {$d=New-Build13Fixture;$d.runtimeMountVerified=$true;$d},
    {$d=New-Build13Fixture;$d.dependencyEvidence[3].finalAcceptance.trackedChecksumReplayVerified=$false;$d},
    {$d=New-Build13Fixture;$d.dependencyEvidence[0].finalAcceptance.ordinary.runId=$d.dependencyEvidence[0].runId;$d},
    {$d=New-Build13Fixture;$d.dependencyEvidence[3].id='BUILD-11';$d}
)) {
    Assert-Build13Reject {ConvertTo-Build13ManifestBytes -Document (& $case)} 'invalid field/profile/target/provenance refused'
}
$text=$utf8.GetString($bytes)
foreach ($bad in @($text.Replace('"schemaVersion": 1,','"schemaVersion": 1, "schemaVersion": 1,'),$text.Replace('"schemaVersion"','"SchemaVersion"'),$text.Replace([string][char]10,([string][char]13+[char]10)),($text+[char]10),($text.TrimEnd([char]10)))) {
    Assert-Build13Reject {Assert-Build13ManifestBytes -Actual $utf8.GetBytes($bad) -Expected $bytes} 'duplicate, alias, or noncanonical JSON bytes refused'
}
Assert-Build13Reject {Assert-Build13ManifestBytes -Actual ([byte[]]@(0xff,0xfe)) -Expected $bytes} 'malformed UTF8 refused'
$pair=$utf8.GetBytes($text.Replace('"schemaVersion": 1,','"schemaVersion": 1, "schemaVersion": 1,'))
Assert-Build13Reject {Assert-Build13ManifestBytes -Actual $pair -Expected $pair} 'intrinsic duplicate-key rejection even if byte comparison matches'
# Independent known fixture pin; raw LF and complete Windows CRLF accepted,
# mutated content or mixed newline refused.
$pinBytes=$utf8.GetBytes('alpha'+[char]10+'beta'+[char]10)
$pinBlob=Get-Patch10GitBlobIdentity -Bytes $pinBytes;$pinSha=Get-Build13SHA -Bytes $pinBytes
$converted=ConvertFrom-Build13PinnedBytes -Bytes $pinBytes -CanonicalBytes 11 -Newlines 2 -GitBlob $pinBlob -SHA256 $pinSha
$crlf=$utf8.GetBytes($utf8.GetString($pinBytes).Replace([string][char]10,([string][char]13+[char]10)))
$convertedCR=ConvertFrom-Build13PinnedBytes -Bytes $crlf -CanonicalBytes 11 -Newlines 2 -GitBlob $pinBlob -SHA256 $pinSha
Assert-Build13Test ([Convert]::ToBase64String($converted) -ceq [Convert]::ToBase64String($convertedCR)) 'exact LF/CRLF canonical proof'
Assert-Build13Reject {ConvertFrom-Build13PinnedBytes -Bytes ($utf8.GetBytes('alpha'+[char]13+[char]10+'beta'+[char]10)) -CanonicalBytes 11 -Newlines 2 -GitBlob $pinBlob -SHA256 $pinSha} 'mixed newline refused'
Assert-Build13Reject {ConvertFrom-Build13PinnedBytes -Bytes ($utf8.GetBytes('alphz'+[char]10+'beta'+[char]10)) -CanonicalBytes 11 -Newlines 2 -GitBlob $pinBlob -SHA256 $pinSha} 'wrong content refused'
if (!$IsWindows) {throw 'BLOCKED: native Windows manifest guard required.'}
$realLock=Read-Build13SourceLock
Assert-Build13Test ($realLock.tag -ceq 'v1.76.1' -and $realLock.toolchain.goVersion -ceq '1.27.5') 'actual exact accepted source lock'
$actualProof=Get-Build13AcceptedDependencyProof
Assert-Build13Test ($actualProof.Reports.Count -eq 4 -and $actualProof.Lists.Count -eq 3 -and $actualProof.Checksum.GitBlob -ceq '1f53051bdd0d21f8788c9dc63c25b5b0604b5221') 'actual accepted report pin, real dependency lists, retained checksum output verified without new execution'
$parent=Resolve-Build01Root -Root ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()))
$base=Join-Path $parent ('ggdp-build13-fixture-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($base)
$fixtureLab=Join-Path $base 'private-lab';[void][IO.Directory]::CreateDirectory($fixtureLab)
$protected=Join-Path $base 'protected-fixture';[void][IO.Directory]::CreateDirectory($protected)
$sentinel=Join-Path $protected 'keep.txt';[IO.File]::WriteAllText($sentinel,'untouched fixture')
$fixture=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
$null=Resolve-Build08Scope -WorkspaceRoot $fixture -LabRoot $fixtureLab -ProtectedRoots @($protected)
$target=Join-Path $fixture 'dist/BUILD-MANIFEST.json'
Assert-Build13Reject {Write-BuildManifest -WorkspaceRoot $fixture -LabRoot $fixtureLab -ProtectedRoots @($protected)} 'public writer refuses missing/forged actual artifacts'
Assert-Build13Test (!(Test-Path -LiteralPath $target)) 'no output for unverified public request'
$created=Write-Build13AtomicManifest -WorkspaceRoot $fixture -Bytes $bytes
$again=Write-Build13AtomicManifest -WorkspaceRoot $fixture -Bytes $repeat
Assert-Build13Test ($created.Disposition -ceq 'created' -and $again.Disposition -ceq 'unchanged' -and $created.Sha256 -ceq $again.Sha256) 'synthetic private atomic create and idempotence'
$d=New-Build13Fixture;$d.profiles[0].sha256=('9'*64)
$different=ConvertTo-Build13ManifestBytes -Document $d
Assert-Build13Reject {Write-Build13AtomicManifest -WorkspaceRoot $fixture -Bytes $different} 'differing existing manifest preserved'
Assert-Build13Test ((Get-Build13SHA -Bytes (Get-Build13LockedBytes -Path $target)) -ceq $created.Sha256) 'original bytes unchanged'
[IO.File]::WriteAllBytes($target,[byte[]]@(0xff,0xfe))
Assert-Build13Reject {Write-Build13AtomicManifest -WorkspaceRoot $fixture -Bytes $bytes} 'malformed existing manifest preserved'
Assert-Build13Test ([IO.File]::ReadAllBytes($target).Length -eq 2) 'malformed bytes unchanged'
[IO.File]::Delete($target)
$null=New-Item -ItemType HardLink -Path $target -Target $sentinel -ErrorAction Stop
Assert-Build13Reject {Write-Build13AtomicManifest -WorkspaceRoot $fixture -Bytes $bytes} 'hardlink target refused'
Assert-Build13Test ([IO.File]::ReadAllText($sentinel) -ceq 'untouched fixture') 'protected sentinel unchanged'
'FIXTURE BUILD-13 PASS: schema, exact lock, canonical LF/CRLF pins, duplicate/tamper/type/flags/target/path negatives, guarded atomic create/idempotence and no overwrite. Synthetic files are not actual build evidence.'
if ($Live) {
    if ($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or ($env:RUNNER_ENVIRONMENT -cne 'github-hosted' -and $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted') -or
        !$ArtifactWorkspaceRoot -or !$LabRoot -or !$ProtectedRoots) {throw 'BLOCKED: explicit shared hosted artifact verification lab required.'}
    $liveRoot=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    # Prepare exact accepted checksum through BUILD-12, then BUILD-13 only
    # reads and verifies it. The shared lab materializes actual binaries.
    $sum=Write-ArtifactChecksums -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    Assert-Build13Test ($sum.Status -ceq 'PASS') 'actual accepted checksum prepared'
    $actual=Write-BuildManifest -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $verify=Test-BuildManifest -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $idempotent=Write-BuildManifest -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    Assert-Build13Test ($actual.Status -ceq 'PASS' -and $verify.Status -ceq 'PASS' -and $idempotent.Manifest.Disposition -ceq 'unchanged' -and $verify.Manifest.Sha256 -ceq $actual.Manifest.Sha256 -and $idempotent.Manifest.Sha256 -ceq $actual.Manifest.Sha256 -and $actual.FreshArtifactsVerified -and $actual.NoBuild -and $actual.NoNetwork -and $actual.NoExecutableRun -and !$actual.RuntimeVerified) 'actual full proof/verify/idempotence'
    $manifest=Get-Build13LockedBytes -Path (Resolve-Build13DistManifest -WorkspaceRoot $liveRoot -Name 'BUILD-MANIFEST.json')
    Assert-Build13Test ((Get-Build13SHA -Bytes $manifest) -ceq $actual.Manifest.Sha256 -and $manifest.Length -eq $actual.Manifest.Bytes) 'actual exact manifest readback'
    $manifestBlob=Get-Patch10GitBlobIdentity -Bytes $manifest
    $lineCount=@($manifest | Where-Object {$_ -eq 10}).Count
    $trackedVerified=$false;$trackedRoot=Resolve-Build01Root -Root $repo
    $trackedDist=Resolve-Patch02ExactChild -Parent $trackedRoot -Name 'dist' -Directory $true
    if (Test-Path -LiteralPath (Join-Path $trackedDist 'BUILD-MANIFEST.json')) {
        $trackedPath=Resolve-Patch02ExactChild -Parent $trackedDist -Name 'BUILD-MANIFEST.json' -Directory $false
        $trackedRaw=Get-Build13LockedBytes -Path $trackedPath -Cap 1MB
        $tracked=ConvertFrom-Build13PinnedBytes -Bytes $trackedRaw -CanonicalBytes $manifest.Length -Newlines $lineCount -GitBlob $manifestBlob -SHA256 $actual.Manifest.Sha256
        Assert-Build13ManifestBytes -Actual $tracked -Expected $manifest
        $trackedVerified=$true
    }
    # Main may retain only the real source-run log reconstructed canonical
    # manifest. Initial run reports absent, final acceptance requires true.
    # Public data only; bounded chunks ensure log can reconstruct exact file
    # bytes without downloading binaries or exposing private runner paths.
    [pscustomobject]@{Id='BUILD-13';Status='PASS';Stage='complete';Manifest=$actual.Manifest;ManifestGitBlob=$manifestBlob;TrackedManifestVerified=$trackedVerified;Document=$actual.Document;FreshArtifactsVerified=$true;Idempotent=$true;SchemaVerified=$true;NoExecutableRun=$true;NoBuild=$true;NoNetwork=$true;RuntimeVerified=$false} | ConvertTo-Json -Depth 16 -Compress
    $chunkSize=6144;$chunks=[int][Math]::Ceiling($manifest.Length/[double]$chunkSize)
    "BUILD-13 MANIFEST BEGIN bytes=$($manifest.Length) sha256=$($actual.Manifest.Sha256) gitBlob=$manifestBlob chunks=$chunks"
    for ($j=0;$j -lt $chunks;$j++) {
        $offset=$j*$chunkSize;$size=[Math]::Min($chunkSize,$manifest.Length-$offset)
        $encoded=[Convert]::ToBase64String($manifest,$offset,$size)
        "BUILD-13 MANIFEST DATA $j $encoded"
    }
    'BUILD-13 MANIFEST END'
    'ACTUAL BUILD-13 PASS: exact verified Stock/Core/Plus artifacts, source/toolchain/flags, PE, size, SHA, real dependency list proof, canonical JSON readback and no execution.'
} else {'LIVE SKIP BUILD-13: actual hosted artifact materialization required; fixture pass is not acceptance.'}
