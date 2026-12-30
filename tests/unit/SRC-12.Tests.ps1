#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/env.ps1')
. (Join-Path $root 'scripts/fetch.ps1')
function New-Src12FixtureTree([string]$Directory) {
    [void][IO.Directory]::CreateDirectory($Directory)
    [void][IO.Directory]::CreateDirectory((Join-Path $Directory 'sub/測試'))
    [void][IO.Directory]::CreateDirectory((Join-Path $Directory 'empty'))
    [IO.File]::WriteAllText((Join-Path $Directory 'a.txt'),'fixture-a')
    [IO.File]::WriteAllText((Join-Path $Directory 'sub/測試/Русский.txt'),'fixture-b')
}
function Assert-Src12FixtureManifest($Result) {
    $content=@($Result.ReferenceContentHash,$Result.SourceBeforeContentHash,$Result.SourceAfterContentHash,$Result.DestinationContentHash)
    $metadata=@($Result.SourceBeforeMetadataHash,$Result.SourceAfterMetadataHash,$Result.DestinationMetadataHash)
    foreach ($digest in ($content+$metadata)) { if ($digest -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid manifest digest.' } }
    if (@($content | Select-Object -Unique).Count -ne 1 -or @($metadata | Select-Object -Unique).Count -ne 1) { throw 'Manifest comparison failed.' }
}
function Expect-Src12Refusal([scriptblock]$Action) {
    $failed=$false
    try { $null=& $Action } catch {$failed=$true}
    if (-not $failed) { throw 'Unsafe source copy fixture was accepted.' }
}
$base=Join-Path ([IO.Path]::GetTempPath()) ('GGDP-SRC12-'+[guid]::NewGuid().ToString('N'))
$created=$false
try {
    [void][IO.Directory]::CreateDirectory($base);$created=$true
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt'
    [IO.File]::WriteAllText($sentinel,'fixture-a')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $fixture=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/src12')).FullName
    $reference=Join-Path $fixture 'reference'
    New-Src12FixtureTree -Directory $reference
    $source=Join-Path $fixture 'valid-source'
    New-Src12FixtureTree -Directory $source
    $mtime=[datetime]::new(2023,1,2,3,4,5,[DateTimeKind]::Utc)
    [IO.File]::SetLastWriteTimeUtc((Join-Path $source 'a.txt'),$mtime)
    $candidate=[IO.Directory]::CreateDirectory((Join-Path $fixture 'valid-candidate')).FullName
    $result=Invoke-Src12CopyHelper -Source $source -Reference $reference -Candidate $candidate -TimeoutSeconds 45
    Assert-Src12FixtureManifest $result
    if ($result.Files -ne 2 -or $result.Directories -ne 3 -or $result.Bytes -ne 18 -or
        [IO.File]::ReadAllText((Join-Path $candidate 'sub/測試/Русский.txt')) -cne 'fixture-b' -or
        [IO.File]::GetLastWriteTimeUtc((Join-Path $candidate 'a.txt')) -ne $mtime -or
        [IO.File]::GetLastWriteTimeUtc((Join-Path $source 'a.txt')) -ne $mtime) { throw 'Fixture structure/metadata not preserved.' }
    foreach ($variant in @('tampered','missing','extra','case','occupied','hardlink','junction')) {
        $badSource=Join-Path $fixture "$variant-source"
        New-Src12FixtureTree -Directory $badSource
        $badCandidate=[IO.Directory]::CreateDirectory((Join-Path $fixture "$variant-candidate")).FullName
        $junctionPath=$null
        try {
            switch ($variant) {
                'tampered' {[IO.File]::WriteAllText((Join-Path $badSource 'a.txt'),'fixture-x')}
                'missing' {[IO.File]::Delete((Join-Path $badSource 'a.txt'))}
                'extra' {[IO.File]::WriteAllText((Join-Path $badSource 'extra.txt'),'extra')}
                'case' {
                    [IO.File]::Move((Join-Path $badSource 'a.txt'),(Join-Path $badSource 'rename.tmp'))
                    [IO.File]::Move((Join-Path $badSource 'rename.tmp'),(Join-Path $badSource 'A.txt'))
                }
                'occupied' {[IO.File]::WriteAllText((Join-Path $badCandidate 'sentinel.txt'),'existing')}
                'hardlink' {
                    [IO.File]::Delete((Join-Path $badSource 'a.txt'))
                    $null=New-Item -ItemType HardLink -Path (Join-Path $badSource 'a.txt') -Target $sentinel -ErrorAction Stop
                }
                'junction' {
                    [IO.Directory]::Delete((Join-Path $badSource 'sub'),$true)
                    $junctionPath=Join-Path $badSource 'sub'
                    $null=New-Item -ItemType Junction -Path $junctionPath -Target $protected -ErrorAction Stop
                }
            }
            Expect-Src12Refusal { Invoke-Src12CopyHelper -Source $badSource -Reference $reference -Candidate $badCandidate -TimeoutSeconds 30 }
            if ($variant -eq 'occupied' -and [IO.File]::ReadAllText((Join-Path $badCandidate 'sentinel.txt')) -cne 'existing') { throw 'Occupied candidate modified.' }
            if ([IO.File]::ReadAllText($sentinel) -cne 'fixture-a') { throw 'Protected fixture modified.' }
        } finally {
            if ($null -ne $junctionPath -and (Test-Path -LiteralPath $junctionPath)) { [IO.Directory]::Delete($junctionPath,$false) }
        }
    }
    $blocked=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -Profile core -LabRoot $lab -ProtectedRoots @($protected)
    if ($blocked.Status -cne 'BLOCKED' -or $blocked.Stage -cne 'lock' -or (Test-Path -LiteralPath (Join-Path $workspace 'work/core'))) { throw 'Missing lock passed or changed work tree.' }
    Write-Output 'FIXTURE SRC-12 PASS: structure/Unicode/mtime/same content hashes, tamper/missing/extra/case/nonempty/hardlink/junction/lock controls.'
    $isBatch=($env:GITHUB_HEAD_REF -cmatch '^batch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -match '-056(?:-|$)')
    if ($Live -or $isBatch) {
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        if ($saved.Status -cne 'PASS') { throw 'Accepted SRC-11 lock creation failed.' }
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.Length -ne $locked['sourceArchiveBytes']) { throw 'Locked source download failed.' }
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $locked['sha256']) { throw 'Official locked source extraction failed.' }
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -Profile core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        Write-Output "ACTUAL SRC-12 CHECKS: status=$($copied.Status); stage=$($copied.Stage); files=$($copied.Files); dirs=$($copied.Directories); bytes=$($copied.Bytes)"
        if ($copied.Status -cne 'PASS' -or $copied.Stage -cne 'complete' -or $copied.Source -cne $sourceRoot -or
            $copied.Destination -cne (Join-Path $workspace "work/core/$tag") -or $copied.AuthenticatedDigest -cne $locked['sha256'] -or
            $copied.Files -ne $expanded.Files -or $copied.Directories -ne $expanded.Directories -or $copied.Bytes -ne $expanded.Bytes) { throw 'ACTUAL SRC-12 BLOCKED: authenticated source copy failed.' }
        Assert-Src12FixtureManifest $copied
        if (-not (Test-Path -LiteralPath (Join-Path $copied.Destination 'go.mod') -PathType Leaf) -or
            @(Get-ChildItem -LiteralPath (Join-Path $workspace 'work/core') -Force -Filter '.copy-*.partial').Count -ne 0 -or
            [IO.File]::ReadAllText($sentinel) -cne 'fixture-a') { throw 'Work source incomplete or isolation failed.' }
        # Modify only a work file after evidence to prove independent bytes;
        # ensure its original source counterpart does not change.
        $srcGoMod=Join-Path $sourceRoot 'go.mod';$workGoMod=Join-Path $copied.Destination 'go.mod'
        $sourceHash=Get-Sha256 -Path $srcGoMod
        [IO.File]::AppendAllText($workGoMod,[Environment]::NewLine)
        if ((Get-Sha256 -Path $srcGoMod) -cne $sourceHash -or (Get-Sha256 -Path $workGoMod) -ceq $sourceHash) { throw 'Work copy is not independent.' }
        $public=[ordered]@{Id=$copied.Id;Status=$copied.Status;Stage=$copied.Stage;Profile=$copied.Profile;Version=$copied.Version;Archive=$copied.Archive;Commit=$copied.Commit;AuthenticatedDigest=$copied.AuthenticatedDigest
            Files=$copied.Files;Directories=$copied.Directories;Bytes=$copied.Bytes;ReferenceContentHash=$copied.ReferenceContentHash;SourceBeforeContentHash=$copied.SourceBeforeContentHash;SourceAfterContentHash=$copied.SourceAfterContentHash
            DestinationContentHash=$copied.DestinationContentHash;SourceBeforeMetadataHash=$copied.SourceBeforeMetadataHash;SourceAfterMetadataHash=$copied.SourceAfterMetadataHash;DestinationMetadataHash=$copied.DestinationMetadataHash
            IndependentWork=$true;NoBuild=$true}
        Write-Output ('ACTUAL SRC-12 PASS: '+(ConvertTo-Json -InputObject $public -Compress))
    } else { Write-Output 'LIVE SKIP: actual authenticated source copy requires -Live or batch -056.' }
} finally {
    if ($created -and (Test-Path -LiteralPath $base -PathType Container)) { [IO.Directory]::Delete($base,$true) }
}
Write-Output 'PASS SRC-12: bounded guarded source copy and before/after manifest comparison'
