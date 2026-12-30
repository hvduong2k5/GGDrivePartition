#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($command in @('Get-SourceDiff','New-Patch10Plan','New-Patch10UnifiedFile','Read-ModuleManifest','Replace-RegistryImportBlock','Test-OriginalSourceUnchanged')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Rejected([scriptblock]$Action,[string]$Label) {
    $failed=$false
    try { $null=& $Action } catch {$failed=$true}
    Assert-Case $failed $Label
}
function Assert-RoundTrip([object]$Entry,[string]$Before,[string]$After) {
    $diff=$Entry.UnifiedDiff
    $lines=$diff.Substring(0,$diff.Length-1).Split([char]10)
    Assert-Case ($lines[0] -ceq ('diff --git a/'+$Entry.RelativePath+' b/'+$Entry.RelativePath) -and
        $lines[1] -ceq ('--- a/'+$Entry.RelativePath) -and $lines[2] -ceq ('+++ b/'+$Entry.RelativePath) -and
        $lines[3] -ceq ('@@ -1,'+$Entry.OldLines+' +1,'+$Entry.NewLines+' @@') -and
        $diff.IndexOf([char]13) -lt 0 -and $diff.IndexOf([char]92) -lt 0 -and $diff -cnotmatch '[A-Za-z]:[\\/]' -and
        $Entry.DiffSHA256 -ceq (Get-Patch10Hash -Text $diff)) 'valid canonical unified headers/hunk and no absolute paths'
    $old=[Collections.Generic.List[string]]::new()
    $new=[Collections.Generic.List[string]]::new()
    $deleted=0;$added=0
    foreach ($line in $lines[4..($lines.Count-1)]) {
        if ($line.Length -lt 1) { throw 'Malformed unified hunk.' }
        switch ($line[0]) {
            ' ' {$old.Add($line.Substring(1));$new.Add($line.Substring(1))}
            '-' {$old.Add($line.Substring(1));$deleted++}
            '+' {$new.Add($line.Substring(1));$added++}
            default {throw 'Malformed unified hunk line.'}
        }
    }
    Assert-Case ((($old -join [char]10)+[char]10) -ceq $Before -and (($new -join [char]10)+[char]10) -ceq $After -and
        $old.Count -eq $Entry.OldLines -and $new.Count -eq $Entry.NewLines -and $deleted -eq $Entry.RemovedLines -and $added -eq $Entry.AddedLines) 'hunk reconstructs both complete exact file contents'
}
# Git blob identity and checkout byte conversion fixtures: pin both
# algorithms against independently known ASCII "abc" and two line text.
$abc=[Text.Encoding]::ASCII.GetBytes('abc')
Assert-Case ((Get-Patch10GitBlobIdentity -Bytes $abc) -ceq 'f2ba8f84ab5c1bce84a7b441cb1959cfc7093b7f') 'known Git blob header/NUL identity'
$lfBytes=[byte[]]@(97,10,98,10)
$crlfBytes=[byte[]]@(97,13,10,98,13,10)
$fixtureBlob=Get-Patch10GitBlobIdentity -Bytes $lfBytes
$fixtureSha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($lfBytes)).ToLowerInvariant()
foreach ($checkoutVariant in @([pscustomobject]@{Bytes=$lfBytes},[pscustomobject]@{Bytes=$crlfBytes})) {
    $normalized=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $checkoutVariant.Bytes -ExpectedBytes 4 -Newlines 2 -ExpectedBlob $fixtureBlob -ExpectedSHA256 $fixtureSha -Kind 'fixture'
    Assert-Case (($normalized -join ',') -ceq '97,10,98,10') 'LF and complete CRLF exact byte conversion'
}
foreach ($invalidVariant in @([pscustomobject]@{Bytes=[byte[]]@(97,13,10,98,10)},[pscustomobject]@{Bytes=[byte[]]@(97,13,13,98,13,10)},[pscustomobject]@{Bytes=[byte[]]@(97,13,10,99,13,10)},[pscustomobject]@{Bytes=[byte[]]@(97,10,99,10)})) {
    Assert-Rejected { ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $invalidVariant.Bytes -ExpectedBytes 4 -Newlines 2 -ExpectedBlob $fixtureBlob -ExpectedSHA256 $fixtureSha -Kind 'fixture' } 'mixed/isolated CR or content changes rejected'
}
# Validate both exact tracked formatter blobs and full actual manual receipt
# even on ordinary Windows fixture CI. This is a read of existing accepted
# proof, not new gofmt execution, and catches checkout byte issues before live.
if ($IsWindows) {
    $trackedFormatReport=Read-Patch10AcceptedFormatReport
    Assert-Case ($trackedFormatReport.manualLab.run_url -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52779417694' -and
        $trackedFormatReport.manualLab.job_url -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52779417694/job/163364207532') 'accepted manual report/source canonical pins'
    Write-Output 'PATCH-10 TRACKED PROVENANCE PASS: exact canonical LF/CRLF report/source Git blob and SHA256 pins; accepted actual manual run 52779417694; no fresh gofmt.'
}
$coreManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plusManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
foreach ($manifestEntry in @($coreManifest,$plusManifest)) {
    $plan=@(New-Patch10Plan -Manifest $manifestEntry)
    Assert-Case ($plan.Count -eq 2 -and $plan[0].RelativePath -ceq 'backend/all/all.go' -and $plan[1].RelativePath -ceq 'cmd/all/all.go') 'exact ordered pair'
    foreach ($entry in $plan) {
        $diff=New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Modified.Text
        $repeat=New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Modified.Text
        Assert-Case ($diff.UnifiedDiff -ceq $repeat.UnifiedDiff -and $diff.RemovedLines -eq ($entry.Stock.Imports.Count-$entry.Generated.ImportCount) -and $diff.AddedLines -eq 0) 'deterministic all removed imports'
        Assert-RoundTrip -Entry $diff -Before $entry.Stock.Text -After $entry.Modified.Text
        Assert-Rejected { New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText ($entry.Modified.Text+'// extra') } 'out-of-block change'
        Assert-Rejected { New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Stock.Text } 'unchanged/no patch'
        Assert-Rejected { New-Patch10UnifiedFile -Plan $entry -BeforeText ($entry.Stock.Text.Replace('package all','package different')) -AfterText $entry.Modified.Text } 'wrong pristine source'
        Assert-Rejected { New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText ($entry.Modified.Text.Replace([string][char]10,([string][char]13+[char]10))) } 'changed line endings'
    }
}
# Test full-tree gate failures without reading untrusted bytes or touching a
# real source tree. These synthetic scope records are not actual evidence.
$fixtureScope=[pscustomobject]@{Id='SRC-13';Status='PASS';Stage='complete';OriginalUnchanged=$true;ChangesTruncated=$false
    WorkAdded=0;WorkRemoved=0;WorkTypeChanged=0;WorkContentChanged=2;WorkMetadataOnly=0
    Changes=@([pscustomobject]@{Path='backend/all/all.go';Kind='content'},[pscustomobject]@{Path='cmd/all/all.go';Kind='content'})}
Assert-Patch08Scope -Comparison $fixtureScope -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go')
foreach ($unauthorized in @('vfs/vfs.go','fs/rc/rc.go','lib/oauthutil/oauthutil.go','cmd/all/ALL.go','config/secret.txt')) {
    $fixtureScope.Changes[1].Path=$unauthorized
    Assert-Rejected { Assert-Patch08Scope -Comparison $fixtureScope -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go') } 'unexpected path refused'
}
$fixtureScope.Changes[1].Path='cmd/all/all.go';$fixtureScope.WorkAdded=1
Assert-Rejected { Assert-Patch08Scope -Comparison $fixtureScope -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go') } 'added file refused'
$fixtureScope.WorkAdded=0;$fixtureScope.OriginalUnchanged=$false
Assert-Rejected { Assert-Patch08Scope -Comparison $fixtureScope -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go') } 'changed immutable source refused'
$fake=[pscustomobject]@{Id='invalid';Status='BLOCKED'}
$blocked=Get-SourceDiff -Original '\\example.invalid\share' -Modified 'C:\invalid' -Manifest $coreManifest -WorkspaceRoot 'C:\invalid' -VerifiedCopy $fake -PatchEvidence $fake -FormatEvidence $fake -LabRoot 'C:\invalid' -ProtectedRoots @('C:\invalid-protected')
Assert-Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'input' -and $null -eq $blocked.UnifiedDiff -and $blocked.Files.Count -eq 0) 'invalid receipt and UNC fail before I/O'
Write-Output 'PATCH-10 FIXTURES PASS: deterministic Core/Plus unified hunks reproduce both complete files, exact removed imports, reject wrong byte pins/envelope/CRLF/zero changes, unrelated path and invalid receipt.'

$branch=$env:GITHUB_HEAD_REF
$batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-075(?:-|\z)'
if ($Live -or $batchLive) {
    if (-not $IsWindows) { throw 'ACTUAL PATCH-10 BLOCKED: Windows private lab required.' }
    # The accepted actual PATCH-09 report proves gofmt emitted identical
    # bytes from exact Core registry SHA256s. Reuse that byte-linked
    # result only; this new test does not provision/emulate/rerun gofmt.
    $formatReport=Read-Patch10AcceptedFormatReport
    $formatProof=$formatReport.actualVerifiedMetadata
    $actualManualRun=$formatReport.manualLab.run_url
    $actualManualJob=$formatReport.manualLab.job_url
    $base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH10-'+[guid]::NewGuid().ToString('N')))).FullName
    try {
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
        $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
        $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
        $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        if ($saved.Status -cne 'PASS') { throw 'ACTUAL PATCH-10 BLOCKED: accepted lock failed.' }
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.Length -ne $locked['sourceArchiveBytes']) { throw 'ACTUAL PATCH-10 BLOCKED: locked download failed.' }
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $locked['sha256']) { throw 'ACTUAL PATCH-10 BLOCKED: signed extraction failed.' }
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60
        if ($copied.Status -cne 'PASS') { throw 'ACTUAL PATCH-10 BLOCKED: verified private copy failed.' }
        $workBackend=[IO.Path]::Combine($copied.Destination,'backend','all','all.go')
        $workCommand=[IO.Path]::Combine($copied.Destination,'cmd','all','all.go')
        $originalBackend=[IO.Path]::Combine($sourceRoot,'backend','all','all.go')
        $originalCommand=[IO.Path]::Combine($sourceRoot,'cmd','all','all.go')
        $backend=Generate-BackendImportBlock -Manifest $coreManifest
        $command=Generate-CommandImportBlock -Manifest $coreManifest
        # Existing accepted PATCH-08 is used only as setup of a fresh
        # private fixture. Get-SourceDiff itself makes no patch.
        $patched=Replace-RegistryImportBlock -Path @($workBackend,$workCommand) -Block @($backend,$command) -Manifest $coreManifest -WorkspaceRoot $workspace -VerifiedCopy $copied -VerifiedExtraction $expanded -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60 -ParserTimeoutSeconds 25 -TotalTimeoutSeconds 100
        if ($patched.Status -cne 'PASS') { throw 'ACTUAL PATCH-10 BLOCKED: accepted paired patch fixture setup failed.' }
        $fourPaths=@($workBackend,$workCommand,$originalBackend,$originalCommand)
        $before=@(foreach ($registryPath in $fourPaths) {Get-Sha256 -Path $registryPath})
        $common=@{Original=$sourceRoot;Modified=$copied.Destination;Manifest=$coreManifest;WorkspaceRoot=$workspace;VerifiedCopy=$copied;PatchEvidence=$patched;FormatEvidence=$formatProof;LabRoot=$lab;ProtectedRoots=@($protected)}
        $deniedArgs=$common.Clone();$deniedArgs.Original=$copied.Destination
        $denied=Get-SourceDiff @deniedArgs
        Assert-Case ($denied.Status -ceq 'BLOCKED' -and $null -eq $denied.UnifiedDiff) 'swapped source scope refused'
        $entryPlan=@(New-Patch10Plan -Manifest $coreManifest)
        $diffResult=Get-SourceDiff @common -TimeoutSeconds 90 -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        $after=@(foreach ($registryPath in $fourPaths) {Get-Sha256 -Path $registryPath})
        Assert-Case ($diffResult.Status -ceq 'PASS' -and $diffResult.Stage -ceq 'complete' -and $diffResult.SourceScopeRechecked -and $diffResult.OriginalUnchanged -and
            $diffResult.OnlyImportBlocksChanged -and $diffResult.ChangedCount -eq 2 -and ($diffResult.ChangedPaths -join '|') -ceq 'backend/all/all.go|cmd/all/all.go' -and
            $diffResult.RemovedLines -eq 118 -and $diffResult.AddedLines -eq 0 -and $diffResult.DiffSha256 -ceq (Get-Patch10Hash -Text $diffResult.UnifiedDiff) -and
            $diffResult.NoPatch -and $diffResult.NoBuild -and $diffResult.FormatEvidenceMode -ceq 'PreviouslyVerifiedIdenticalBytes' -and -not $diffResult.FormatterRerun -and -not $diffResult.RuntimeVerified -and
            ($before -join '|') -ceq ($after -join '|') -and [IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'actual exact unified diff and source/work unchanged'
        for ($i=0;$i -lt 2;$i++) { Assert-RoundTrip -Entry $diffResult.Files[$i] -Before $entryPlan[$i].Stock.Text -After $entryPlan[$i].Modified.Text }
        # Print complete reviewed relative-path diff into existing CI log;
        # no absolute paths, arbitrary changed bytes, secrets or user data.
        Write-Output 'ACTUAL PATCH-10 UNIFIED DIFF BEGIN'
        Write-Output $diffResult.UnifiedDiff
        Write-Output 'ACTUAL PATCH-10 UNIFIED DIFF END'
        $safe=[ordered]@{Id=$diffResult.Id;Status=$diffResult.Status;Version=$tag;Profile=$diffResult.Profile;SourceCommit=$diffResult.SourceCommit;AuthenticatedDigest=$diffResult.AuthenticatedDigest
            ChangedPaths=$diffResult.ChangedPaths;ChangedCount=$diffResult.ChangedCount;RemovedLines=$diffResult.RemovedLines;AddedLines=$diffResult.AddedLines;DiffSHA256=$diffResult.DiffSha256
            Files=@($diffResult.Files | ForEach-Object {[ordered]@{RelativePath=$_.RelativePath;BeforeSHA256=$_.BeforeSHA256;AfterSHA256=$_.AfterSHA256;RemovedLines=$_.RemovedLines;DiffSHA256=$_.DiffSHA256}})
            FormatEvidenceRun=$actualManualRun;FormatEvidenceJob=$actualManualJob;FormatterRerun=$false;SourceScopeRechecked=$true;OriginalUnchanged=$true;OnlyImportBlocksChanged=$true;NoPatch=$true;NoBuild=$true;RuntimeVerified=$false;ElapsedMs=$timer.ElapsedMilliseconds}
        Write-Output ('ACTUAL PATCH-10 PASS: '+(ConvertTo-Json -InputObject $safe -Depth 10 -Compress))
    } finally { [IO.Directory]::Delete($base,$true) }
} else { Write-Output 'LIVE SKIP: actual signed source diff requires -Live or batch -075.' }
Write-Output 'PASS PATCH-10: deterministic scoped unified diff; actual proof separate as required.'
