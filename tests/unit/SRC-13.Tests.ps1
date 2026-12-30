#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/env.ps1')
. (Join-Path $root 'scripts/fetch.ps1')
function New-Src13FixtureTree([string]$Directory) {
    [void][IO.Directory]::CreateDirectory($Directory)
    [void][IO.Directory]::CreateDirectory((Join-Path $Directory 'sub/測試'))
    [void][IO.Directory]::CreateDirectory((Join-Path $Directory 'empty'))
    [IO.File]::WriteAllText((Join-Path $Directory 'a.txt'),'fixture-a')
    [IO.File]::WriteAllText((Join-Path $Directory 'sub/測試/Русский.txt'),'fixture-b')
}
function Expect-Src13Refusal([scriptblock]$Action,[string]$Code) {
    $matched=$false
    try { $null=& $Action } catch { $matched=($_.Exception.Message -ceq $Code) }
    if (-not $matched) { throw 'Expected specific source verification refusal did not happen.' }
}
$base=Join-Path ([IO.Path]::GetTempPath()) ('GGDP-SRC13-'+[guid]::NewGuid().ToString('N'))
$created=$false
try {
    [void][IO.Directory]::CreateDirectory($base);$created=$true
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'fixture-a')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $fixture=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/src13')).FullName
    $reference=Join-Path $fixture 'reference';New-Src13FixtureTree -Directory $reference
    $source=Join-Path $fixture 'source';New-Src13FixtureTree -Directory $source
    $work=[IO.Directory]::CreateDirectory((Join-Path $fixture 'work')).FullName
    $initial=Invoke-Src12CopyHelper -Source $source -Reference $reference -Candidate $work -TimeoutSeconds 45
    $baseline=@{Source=$source;Reference=$reference;Work=$work;BaselineContent=$initial.SourceBeforeContentHash;BaselineMetadata=$initial.SourceBeforeMetadataHash;TimeoutSeconds=35}
    $sourceFile=Join-Path $source 'a.txt';$sourceHash=Get-Sha256 -Path $sourceFile
    [IO.File]::WriteAllText((Join-Path $work 'a.txt'),'fixture-x')
    [IO.File]::Delete((Join-Path $work 'sub/測試/Русский.txt'))
    [IO.File]::WriteAllText((Join-Path $work 'new.txt'),'added')
    $checked=Invoke-Src13CompareHelper @baseline
    if ($checked.ReferenceContentHash -cne $initial.SourceBeforeContentHash -or $checked.SourceAfterContentHash -cne $initial.SourceBeforeContentHash -or
        $checked.SourceAfterMetadataHash -cne $initial.SourceBeforeMetadataHash -or $checked.WorkContentChanged -ne 1 -or
        $checked.WorkRemoved -ne 1 -or $checked.WorkAdded -ne 1 -or
        @($checked.Changes | Where-Object { $_.Path -ceq 'a.txt' -and $_.Kind -ceq 'content' }).Count -ne 1 -or
        (Get-Sha256 -Path $sourceFile) -cne $sourceHash) { throw 'Work-only relative diff or baseline proof failed.' }

    # Each mutation is of explicitly owned synthetic fixture source, never
    # official upstream data. Restore the fixture after every failure case.
    $oldTime=[IO.File]::GetLastWriteTimeUtc($sourceFile)
    [IO.File]::WriteAllText($sourceFile,'fixture-x')
    Expect-Src13Refusal { Invoke-Src13CompareHelper @baseline } 'SRC13_ORIGINAL_CHANGED'
    [IO.File]::WriteAllText($sourceFile,'fixture-a');[IO.File]::SetLastWriteTimeUtc($sourceFile,$oldTime)
    [IO.File]::SetLastWriteTimeUtc($sourceFile,$oldTime.AddSeconds(-10))
    Expect-Src13Refusal { Invoke-Src13CompareHelper @baseline } 'SRC13_ORIGINAL_CHANGED'
    [IO.File]::SetLastWriteTimeUtc($sourceFile,$oldTime)
    $dir=Join-Path $source 'empty';$dirTime=[IO.Directory]::GetLastWriteTimeUtc($dir)
    [IO.Directory]::SetLastWriteTimeUtc($dir,$dirTime.AddSeconds(-10))
    Expect-Src13Refusal { Invoke-Src13CompareHelper @baseline } 'SRC13_ORIGINAL_CHANGED'
    [IO.Directory]::SetLastWriteTimeUtc($dir,$dirTime)
    $rootTime=[IO.Directory]::GetLastWriteTimeUtc($source)
    $extra=Join-Path $source 'extra.txt';[IO.File]::WriteAllText($extra,'unexpected')
    Expect-Src13Refusal { Invoke-Src13CompareHelper @baseline } 'SRC13_ORIGINAL_CHANGED'
    [IO.File]::Delete($extra);[IO.Directory]::SetLastWriteTimeUtc($source,$rootTime)
    # Confirm the baseline is restored before unsafe-work negatives.
    $restored=Invoke-Src13CompareHelper @baseline
    if ($restored.SourceAfterMetadataHash -cne $initial.SourceBeforeMetadataHash) { throw 'Fixture source restoration failed.' }

    $link=Join-Path $work 'hardlink.txt'
    $null=New-Item -ItemType HardLink -Path $link -Target $sentinel -ErrorAction Stop
    try { Expect-Src13Refusal { Invoke-Src13CompareHelper @baseline } 'SRC13_VERIFY_REFUSED' }
    finally { [IO.File]::Delete($link) }
    $junction=Join-Path $work 'junction'
    $null=New-Item -ItemType Junction -Path $junction -Target $protected -ErrorAction Stop
    try { Expect-Src13Refusal { Invoke-Src13CompareHelper @baseline } 'SRC13_VERIFY_REFUSED' }
    finally { [IO.Directory]::Delete($junction,$false) }
    $composed=Join-Path $work 'café.txt';$decomposed=Join-Path $work ('cafe'+[char]0x0301+'.txt')
    [IO.File]::WriteAllText($composed,'one')
    $aliasStream=$null;$osRefused=$false
    try {
        $aliasStream=[IO.File]::Open($decomposed,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    } catch [IO.IOException] {$osRefused=$true}
    finally { if ($null -ne $aliasStream) { $aliasStream.Dispose() } }
    if (-not $osRefused) {
        try { Expect-Src13Refusal { Invoke-Src13CompareHelper @baseline } 'SRC13_VERIFY_REFUSED' }
        finally { [IO.File]::Delete($decomposed) }
    }
    [IO.File]::Delete($composed)
    if ([IO.File]::ReadAllText($sentinel) -cne 'fixture-a') { throw 'Protected fixture modified.' }
    $blocked=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -Profile core -LabRoot $lab -ProtectedRoots @($protected) -CopyEvidence ([pscustomobject]@{Id='untrusted'})
    if ($blocked.Status -cne 'BLOCKED' -or $blocked.Stage -cne 'lock' -or (Test-Path -LiteralPath (Join-Path $workspace 'work/core'))) { throw 'Missing lock accepted or verifier mutated work.' }
    Write-Output 'FIXTURE SRC-13 PASS: relative work-only diff, independent source content/file+directory mtime, extra source, hardlink/junction/NFC alias and missing-lock rejection.'

    $isBatch=($env:GITHUB_HEAD_REF -cmatch '^batch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -match '-057(?:-|$)')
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
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -Profile core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 40
        if ($copied.Status -cne 'PASS') { throw 'Accepted source copy did not pass.' }
        # Change only the isolated working copy's registry, not the original.
        $registryRel='backend/all/all.go'
        $sourceRegistry=Join-Path $sourceRoot $registryRel
        $workRegistry=Join-Path $copied.Destination $registryRel
        $registryBefore=Get-Sha256 -Path $sourceRegistry
        [IO.File]::AppendAllText($workRegistry,[Environment]::NewLine)
        $verified=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -Profile core -LabRoot $lab -ProtectedRoots @($protected) -CopyEvidence $copied -IncludeRelativeChanges -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 40
        Write-Output "ACTUAL SRC-13 CHECKS: status=$($verified.Status); stage=$($verified.Stage); files=$($verified.Files); dirs=$($verified.Directories); bytes=$($verified.Bytes)"
        if ($verified.Status -cne 'PASS' -or $verified.Stage -cne 'complete' -or -not $verified.OriginalUnchanged -or
            $verified.AuthenticatedDigest -cne $locked['sha256'] -or $verified.SourceAfterContentHash -cne $copied.SourceBeforeContentHash -or
            $verified.SourceAfterMetadataHash -cne $copied.SourceBeforeMetadataHash -or $verified.Files -ne $copied.Files -or
            $verified.Directories -ne $copied.Directories -or $verified.Bytes -ne $copied.Bytes -or
            $verified.WorkContentChanged -ne 1 -or $verified.WorkAdded -ne 0 -or $verified.WorkRemoved -ne 0 -or $verified.WorkTypeChanged -ne 0 -or
            @($verified.Changes | Where-Object { $_.Path -ceq $registryRel -and $_.Kind -ceq 'content' }).Count -ne 1 -or
            (Get-Sha256 -Path $sourceRegistry) -cne $registryBefore -or (Get-Sha256 -Path $workRegistry) -ceq $registryBefore -or
            @(Get-ChildItem -LiteralPath (Join-Path $workspace 'work/core') -Force -Filter '.verify-*.partial').Count -ne 0 -or
            [IO.File]::ReadAllText($sentinel) -cne 'fixture-a') { throw 'ACTUAL SRC-13 BLOCKED: independent source verification or work-only diff failed.' }
        $public=[ordered]@{Id=$verified.Id;Status=$verified.Status;Stage=$verified.Stage;Version=$verified.Version;Archive=$verified.Archive;Commit=$verified.Commit;AuthenticatedDigest=$verified.AuthenticatedDigest
            Files=$verified.Files;Directories=$verified.Directories;Bytes=$verified.Bytes;OriginalUnchanged=$true;ReferenceContentHash=$verified.ReferenceContentHash
            SourceBeforeContentHash=$verified.SourceBeforeContentHash;SourceAfterContentHash=$verified.SourceAfterContentHash;SourceBeforeMetadataHash=$verified.SourceBeforeMetadataHash;SourceAfterMetadataHash=$verified.SourceAfterMetadataHash
            WorkContentHash=$verified.WorkContentHash;WorkMetadataHash=$verified.WorkMetadataHash;WorkContentChanged=$verified.WorkContentChanged;WorkAdded=$verified.WorkAdded;WorkRemoved=$verified.WorkRemoved
            WorkTypeChanged=$verified.WorkTypeChanged;WorkMetadataOnly=$verified.WorkMetadataOnly;ChangedOfficialRegistry=$registryRel;SourceRegistryUnchanged=$true;NoBuild=$true}
        Write-Output ('ACTUAL SRC-13 PASS: '+(ConvertTo-Json -InputObject $public -Compress))
    } else { Write-Output 'LIVE SKIP: actual signed source and work-only diff require -Live or batch -057.' }
} finally {
    if ($created -and (Test-Path -LiteralPath $base -PathType Container)) { [IO.Directory]::Delete($base,$true) }
}
Write-Output 'PASS SRC-13: independently verified original source and relative work-only diff'
