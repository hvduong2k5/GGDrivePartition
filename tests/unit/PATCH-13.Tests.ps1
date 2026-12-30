#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$overallTimer=[Diagnostics.Stopwatch]::StartNew()
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($commandName in @('Export-ThinPatch','Test-CoreSourceUnchanged','Test-AllowedChangedPaths','Get-SourceDiff','Get-Patch13ExactPatchDirectory','Assert-Patch13NewTarget')) {
    if (-not (Get-Command -Name $commandName -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted facade missing $commandName." }
}
function Assert-Patch13([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Expect-Patch13Refusal([scriptblock]$Action,[string]$Label) {
    $failed=$false
    try { $null=& $Action } catch {$failed=$true}
    Assert-Patch13 $failed $Label
}
function Copy-FixtureObject([object]$Object) { ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Object -Depth 30) -Depth 30 }
function New-Patch13FixtureDiff([object]$Manifest) {
    $plan=@(New-Patch10Plan -Manifest $Manifest)
    $records=@(foreach ($entry in $plan) {New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Modified.Text})
    $text=($records | ForEach-Object {$_.UnifiedDiff}) -join ''
    $ref=$plan[0].Generated
    return [pscustomobject]@{Id='PATCH-10';Status='PASS';Stage='complete';Profile=$ref.Profile;Version=$ref.Version;SourceCommit=$ref.SourceCommit;AuthenticatedDigest=$ref.AuthenticatedDigest
        ChangedPaths=@('backend/all/all.go','cmd/all/all.go');Files=$records;UnifiedDiff=$text;DiffSha256=(Get-Patch10Hash -Text $text);ChangedCount=2
        RemovedLines=($records | Measure-Object -Property RemovedLines -Sum).Sum;AddedLines=0;MetadataOnlyPaths=@('backend/all','cmd/all');OriginalUnchanged=$true;OnlyImportBlocksChanged=$true
        SourceScopeRechecked=$true;FormatterRerun=$false;FormatEvidenceMode='PreviouslyVerifiedIdenticalBytes';WorkContentHash=('a'*64);WorkMetadataHash=('b'*64)
        NoPatch=$true;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
}
$core=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plus=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$fixtureDiff=New-Patch13FixtureDiff -Manifest $core
$fixtureAllowed=Test-AllowedChangedPaths -Diff $fixtureDiff -Manifest $core
Assert-Patch13 ($fixtureAllowed.Valid -and $fixtureAllowed.RemovedLines -eq 118) 'deterministic synthetic allowed fixture'
$fake=[pscustomobject]@{Id='invalid';Status='BLOCKED'}
$fakeCommon=@{AllowedEvidence=$fixtureAllowed;CoreEvidence=$fake;WorkspaceRoot='C:\invalid';VerifiedCopy=$fake;CheckWorkspaceRoot='C:\invalid-check';CheckCopyEvidence=$fake;LabRoot='C:\invalid-lab';ProtectedRoots=@('C:\invalid-protected')}
foreach ($variant in @('wrong tag','wrong profile','extra path','non-import','NUL','missing Core proof')) {
    $bad=Copy-FixtureObject -Object $fixtureDiff;$manifestEntry=$core
    switch ($variant) {
        'wrong tag' {$bad.Version='v9.9.9'}
        'wrong profile' {$manifestEntry=$plus}
        'extra path' {$bad.UnifiedDiff=$bad.UnifiedDiff.Replace('cmd/all/all.go','vfs/vfs.go');$bad.DiffSha256=Get-Patch10Hash -Text $bad.UnifiedDiff}
        'non-import' {$bad.UnifiedDiff=$bad.UnifiedDiff.Replace(' package all',' package changed');$bad.DiffSha256=Get-Patch10Hash -Text $bad.UnifiedDiff}
        'NUL' {$bad.UnifiedDiff=[string]::Concat($bad.UnifiedDiff,[string][char]0);$bad.DiffSha256=Get-Patch10Hash -Text $bad.UnifiedDiff}
    }
    $blocked=Export-ThinPatch @fakeCommon -Diff $bad -Manifest $manifestEntry
    Assert-Patch13 ($blocked.Status -ceq 'BLOCKED' -and -not $blocked.Valid -and -not $blocked.Published -and -not $blocked.GitCheckPassed -and $null -eq $blocked.RelativePath) ('invalid export refused before IO '+$variant)
}
if (-not $IsWindows) { throw 'PATCH-13 Windows private lab fixture required.' }
$fixtureBase=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH13-fixture-'+[guid]::NewGuid().ToString('N')))).FullName
$fixtureLink=$null
try {
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $fixtureBase 'private-lab')).FullName
    $fixtureProtected=[IO.Directory]::CreateDirectory((Join-Path $fixtureBase 'protected-fixture')).FullName
    $fixtureSentinel=Join-Path $fixtureProtected 'sentinel.txt';[IO.File]::WriteAllText($fixtureSentinel,'unchanged')
    $fixtureWorkspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    Assert-Patch13Isolation -Workspace $fixtureWorkspace -LabRoot $fixtureLab -ProtectedRoots @($fixtureProtected)
    $fixtureLink=Join-Path $fixtureWorkspace 'patches'
    $null=New-Item -ItemType Junction -Path $fixtureLink -Target $fixtureProtected -ErrorAction Stop
    Expect-Patch13Refusal {Get-Patch13ExactPatchDirectory -Workspace $fixtureWorkspace -Create} 'export directory junction rejected'
    [IO.Directory]::Delete($fixtureLink);$fixtureLink=$null
    $aliasDir=[IO.Directory]::CreateDirectory((Join-Path $fixtureWorkspace 'PATCHES')).FullName
    Expect-Patch13Refusal {Get-Patch13ExactPatchDirectory -Workspace $fixtureWorkspace -Create} 'case-aliased directory rejected'
    [IO.Directory]::Delete($aliasDir)
    $patchDirectory=Get-Patch13ExactPatchDirectory -Workspace $fixtureWorkspace -Create
    Assert-Patch13NewTarget -Directory $patchDirectory -Name 'v1.76.1-core.patch'
    $occupied=Join-Path $patchDirectory 'V1.76.1-CORE.PATCH'
    [IO.File]::WriteAllText($occupied,'preserve existing artifact')
    Expect-Patch13Refusal {Assert-Patch13NewTarget -Directory $patchDirectory -Name 'v1.76.1-core.patch'} 'case alias occupied target rejected'
    Expect-Patch13Refusal {Assert-Patch13NewTarget -Directory $patchDirectory -Name '../escape.patch'} 'traversal rejected'
    Assert-Patch13 ([IO.File]::ReadAllText($occupied) -ceq 'preserve existing artifact' -and [IO.File]::ReadAllText($fixtureSentinel) -ceq 'unchanged') 'existing/protected fixture unchanged'
} finally {
    if ($null -ne $fixtureLink -and [IO.Directory]::Exists($fixtureLink)) {[IO.Directory]::Delete($fixtureLink)}
    [IO.Directory]::Delete($fixtureBase,$true)
}
Write-Output 'PATCH-13 FIXTURES PASS: invalid receipts/tag/profile/non-import/extra paths/NUL refused; exact marked local directory and occupied/case alias/junction/escape target controls. No Git apply, signed-source or real export claim from fixtures.'

$branch=$env:GITHUB_HEAD_REF
$batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-079(?:-|\z)'
if ($Live -or $batchLive) {
    if (-not $IsWindows) { throw 'ACTUAL PATCH-13 BLOCKED: Windows private lab required.' }
    # Accepted earlier actual gofmt exact selected bytes, no fresh formatter.
    $formatReport=Read-Patch10AcceptedFormatReport
    $formatProof=$formatReport.actualVerifiedMetadata
    $base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH13-live-'+[guid]::NewGuid().ToString('N')))).FullName
    try {
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
        $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
        $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
        $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        Assert-Patch13 ($saved.Status -ceq 'PASS') 'official accepted source lock'
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        Assert-Patch13 ($download.Status -ceq 'PASS' -and $download.Length -eq $locked['sourceArchiveBytes']) 'actual official locked download'
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        Assert-Patch13 ($expanded.Status -ceq 'PASS' -and $expanded.AuthenticatedDigest -ceq $locked['sha256']) 'actual signed source extraction'
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60
        Write-Output ("ACTUAL PATCH-13 COPY CHECKS: status={0}; stage={1}; elapsedMs={2}" -f $copied.Status,$copied.Stage,$timer.ElapsedMilliseconds)
        Assert-Patch13 ($copied.Status -ceq 'PASS') 'actual verified private copy'
        $workBackend=[IO.Path]::Combine($copied.Destination,'backend','all','all.go')
        $workCommand=[IO.Path]::Combine($copied.Destination,'cmd','all','all.go')
        $originalBackend=[IO.Path]::Combine($sourceRoot,'backend','all','all.go')
        $originalCommand=[IO.Path]::Combine($sourceRoot,'cmd','all','all.go')
        $backend=Generate-BackendImportBlock -Manifest $core;$command=Generate-CommandImportBlock -Manifest $core
        $patch=Replace-RegistryImportBlock -Path @($workBackend,$workCommand) -Block @($backend,$command) -Manifest $core -WorkspaceRoot $workspace -VerifiedCopy $copied -VerifiedExtraction $expanded -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60 -ParserTimeoutSeconds 25 -TotalTimeoutSeconds 100
        Assert-Patch13 ($patch.Status -ceq 'PASS' -and $patch.OriginalUnchanged -and $patch.OnlyImportBlocksChanged) 'actual accepted pair patch on work only'
        $diff=Get-SourceDiff -Original $sourceRoot -Modified $copied.Destination -Manifest $core -WorkspaceRoot $workspace -VerifiedCopy $copied -PatchEvidence $patch -FormatEvidence $formatProof -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 90 -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        Assert-Patch13 ($diff.Status -ceq 'PASS' -and $diff.FormatEvidenceMode -ceq 'PreviouslyVerifiedIdenticalBytes' -and -not $diff.FormatterRerun) 'actual exact diff from fresh signed source'
        $allowedActual=Test-AllowedChangedPaths -Diff $diff -Manifest $core
        Assert-Patch13 ($allowedActual.Status -ceq 'PASS' -and $allowedActual.Valid -and $allowedActual.ChangedCount -eq 2 -and $allowedActual.RemovedLines -eq 118) 'actual accepted allowed diff'
        $paths=@($workBackend,$workCommand,$originalBackend,$originalCommand)
        $before=@(foreach ($registryPath in $paths) {Get-Sha256 -Path $registryPath})
        $common=@{WorkspaceRoot=$workspace;Manifest=$core;VerifiedCopy=$copied;Diff=$diff;AllowedEvidence=$allowedActual;LabRoot=$lab;ProtectedRoots=@($protected)}
        # Independently authenticated clean check workspace, using only the
        # already downloaded official exact local fixture archive. No external
        # second download or copying any unrelated/user data.
        $checkWorkspace=New-Workspace -Root (Join-Path $lab 'check-workspace')
        $checkSaved=Save-UpstreamLockFile -WorkspaceRoot $checkWorkspace
        Assert-Patch13 ($checkSaved.Status -ceq 'PASS' -and $checkSaved.Lock['sha256'] -ceq $locked['sha256']) 'same accepted check source lock'
        # ENV-09 creates upstream/ but not its downloads/ child. Establish
        # both marked local workspaces, then create ONLY this exact missing
        # directory. Never follow an alias or overwrite an existing file.
        Assert-Patch13Isolation -Workspace $workspace -LabRoot $lab -ProtectedRoots @($protected)
        Assert-Patch13Isolation -Workspace $checkWorkspace -LabRoot $lab -ProtectedRoots @($protected)
        $checkUpstream=Resolve-Patch02ExactChild -Parent $checkWorkspace -Name 'upstream' -Directory $true
        $checkDownloads=[IO.Path]::Combine($checkUpstream,'downloads')
        if (-not (Test-Patch11ExactString -Actual $checkUpstream -Expected ([IO.Path]::Combine($checkWorkspace,'upstream'))) -or
            -not (Test-PathWithinWorkspace -Path $checkDownloads -WorkspaceRoot $checkWorkspace)) { throw 'ACTUAL PATCH-13 BLOCKED: unsafe check downloads parent.' }
        $entryCount=0
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($checkUpstream)) {
            $entryCount++;if ($entryCount -gt 4096) { throw 'ACTUAL PATCH-13 BLOCKED: check upstream entries exceeded bound.' }
            if ([string]::Equals([IO.Path]::GetFileName($entry),'downloads',[StringComparison]::OrdinalIgnoreCase)) { throw 'ACTUAL PATCH-13 BLOCKED: check downloads path unexpectedly occupied or aliased.' }
        }
        [void][IO.Directory]::CreateDirectory($checkDownloads)
        $actualDownloads=Resolve-Patch02ExactChild -Parent $checkUpstream -Name 'downloads' -Directory $true
        if (-not (Test-Patch11ExactString -Actual $actualDownloads -Expected $checkDownloads) -or
            -not (Test-PathWithinWorkspace -Path $actualDownloads -WorkspaceRoot $checkWorkspace)) { throw 'ACTUAL PATCH-13 BLOCKED: created check downloads is not exact ordinary directory.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($actualDownloads))
        $archiveTarget=[IO.Path]::Combine($actualDownloads,$assetName)
        if (-not (Test-PathWithinWorkspace -Path $archiveTarget -WorkspaceRoot $checkWorkspace)) { throw 'ACTUAL PATCH-13 BLOCKED: unsafe archive target.' }
        $entryCount=0
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($actualDownloads)) {
            $entryCount++;if ($entryCount -gt 4096) { throw 'ACTUAL PATCH-13 BLOCKED: downloads entries exceeded bound.' }
            if ([string]::Equals([IO.Path]::GetFileName($entry),$assetName,[StringComparison]::OrdinalIgnoreCase)) { throw 'ACTUAL PATCH-13 BLOCKED: check archive target unexpectedly occupied.' }
        }
        $sourceUpstream=Resolve-Patch02ExactChild -Parent $workspace -Name 'upstream' -Directory $true
        $sourceDownloads=Resolve-Patch02ExactChild -Parent $sourceUpstream -Name 'downloads' -Directory $true
        $sourceArchive=Resolve-Patch02ExactChild -Parent $sourceDownloads -Name $assetName -Directory $false
        $checkedArchive=Get-Src07CheckedArchive -Path $sourceArchive
        if (-not (Test-Patch11ExactString -Actual $sourceArchive -Expected $download.Path) -or
            -not (Test-PathWithinWorkspace -Path $sourceArchive -WorkspaceRoot $workspace) -or
            -not (Test-Patch11ExactString -Actual $checkedArchive.Version -Expected $tag) -or
            -not (Test-Patch11ExactString -Actual $checkedArchive.AssetName -Expected $assetName) -or
            $checkedArchive.Length -ne $locked['sourceArchiveBytes'] -or
            -not (Test-Patch11ExactString -Actual (Get-Sha256 -Path $sourceArchive) -Expected $locked['sha256'])) { throw 'ACTUAL PATCH-13 BLOCKED: original signed archive fixture changed.' }
        [IO.File]::Copy($sourceArchive,$archiveTarget,$false)
        $copiedArchive=Resolve-Patch02ExactChild -Parent $actualDownloads -Name $assetName -Directory $false
        $copiedArchiveCheck=Get-Src07CheckedArchive -Path $copiedArchive
        Assert-Patch13 ((Test-Patch11ExactString -Actual $copiedArchive -Expected $archiveTarget) -and
            $copiedArchiveCheck.Length -eq $locked['sourceArchiveBytes'] -and
            (Test-Patch11ExactString -Actual (Get-Sha256 -Path $copiedArchive) -Expected $locked['sha256'])) 'pristine check archive bytes match separately verified source'
        Write-Output ("ACTUAL PATCH-13 CHECK ARCHIVE COPY: exact downloads directory; bytes={0}; SHA256 verified; elapsedMs={1}" -f $copiedArchiveCheck.Length,$timer.ElapsedMilliseconds)
        $checkOriginal=[IO.Path]::Combine($checkWorkspace,'upstream',$tag)
        $checkExpanded=Expand-SourceArchive -Path $archiveTarget -Destination $checkOriginal -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        Assert-Patch13 ($checkExpanded.Status -ceq 'PASS' -and $checkExpanded.AuthenticatedDigest -ceq $locked['sha256']) 'actual check signed extraction'
        $checkCopy=Copy-SourceToWorkDirectory -WorkspaceRoot $checkWorkspace -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        Assert-Patch13 ($checkCopy.Status -ceq 'PASS' -and $checkCopy.ReferenceContentHash -ceq $copied.ReferenceContentHash -and
            $checkCopy.DestinationContentHash -ceq $checkCopy.SourceBeforeContentHash) 'actual independent pristine work copy'
        Write-Output ("ACTUAL PATCH-13 CLEAN COPY CHECKS: status={0}; elapsedMs={1}" -f $checkCopy.Status,$timer.ElapsedMilliseconds)
        # Owning PATCH-13 actual CI has an explicit 300s test-process
        # exception. Keep independent per-operation caps and reserve time for
        # final checked export and cleanup; the default workflow stays 120s.
        $remaining=[int][Math]::Floor(270-$overallTimer.Elapsed.TotalSeconds)
        Write-Output ("ACTUAL PATCH-13 CORE GATE DEADLINE: remainingBefore270s={0}; overallElapsedMs={1}" -f $remaining,$overallTimer.ElapsedMilliseconds)
        if ($remaining -lt 45) { throw 'ACTUAL PATCH-13 BLOCKED: insufficient acceptance deadline for fresh Core/export gates.' }
        $proofBudget=[int][Math]::Min(90,[Math]::Max(30,$remaining-30))
        $actual=Test-CoreSourceUnchanged @common -TimeoutSeconds $proofBudget -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 35
        Write-Output ("ACTUAL PATCH-13 CORE GATE CHECKS: status={0}; stage={1}; protectedCount={2}; overallElapsedMs={3}" -f $actual.Status,$actual.Stage,$actual.ProtectedCount,$overallTimer.ElapsedMilliseconds)
        Assert-Patch13 ($actual.Status -ceq 'PASS' -and $actual.Valid -and $actual.OriginalUnchanged -and $actual.CoreSourceUnchanged -and
            $actual.OnlyImportBlocksChanged -and $actual.SourceScopeRechecked -and $actual.ProtectedCount -eq 11 -and
            $actual.DiffSha256 -ceq $allowedActual.DiffSha256) 'actual fresh Core protected source proof'
        $checkPaths=@([IO.Path]::Combine($checkCopy.Destination,'backend','all','all.go'),[IO.Path]::Combine($checkCopy.Destination,'cmd','all','all.go'),
            [IO.Path]::Combine($checkOriginal,'backend','all','all.go'),[IO.Path]::Combine($checkOriginal,'cmd','all','all.go'))
        $allPaths=@($paths)+$checkPaths
        $beforeAll=@(foreach ($registryPath in $allPaths) {Get-Sha256 -Path $registryPath})
        $exportArgs=@{Diff=$diff;Manifest=$core;AllowedEvidence=$allowedActual;CoreEvidence=$actual;WorkspaceRoot=$workspace;VerifiedCopy=$copied;CheckWorkspaceRoot=$checkWorkspace;CheckCopyEvidence=$checkCopy;LabRoot=$lab;ProtectedRoots=@($protected)}
        $remaining=[int][Math]::Floor(285-$overallTimer.Elapsed.TotalSeconds)
        Write-Output ("ACTUAL PATCH-13 EXPORT DEADLINE: remainingBefore285s={0}; overallElapsedMs={1}" -f $remaining,$overallTimer.ElapsedMilliseconds)
        if ($remaining -lt 30) { throw 'ACTUAL PATCH-13 BLOCKED: insufficient acceptance deadline for real Git and fresh signed scope gates.' }
        $result=Export-ThinPatch @exportArgs -TimeoutSeconds ([Math]::Min(120,$remaining)) -GitTimeoutSeconds 10 -HelperTimeoutSeconds 35
        Write-Output ("ACTUAL PATCH-13 EXPORT CHECKS: status={0}; stage={1}; gitExit={2}; published={3}; elapsedMs={4}" -f $result.Status,$result.Stage,$result.GitCheckExitCode,$result.Published,$timer.ElapsedMilliseconds)
        Assert-Patch13 ($result.Status -ceq 'PASS' -and $result.Valid -and $result.Stage -ceq 'complete' -and $result.Published -and
            $result.RelativePath -ceq 'patches/v1.76.1-core.patch' -and $result.PatchSHA256 -ceq $diff.DiffSha256 -and $result.Bytes -eq [Text.Encoding]::UTF8.GetByteCount($diff.UnifiedDiff) -and
            $result.GitCheckPassed -and $result.GitCheckExitCode -eq 0 -and $result.GitCommand -ceq 'git apply --check' -and
            $result.ChangedPaths.Count -eq 2 -and $result.RemovedLines -eq 118 -and $result.AddedLines -eq 0 -and
            $result.SourceUnchanged -and $result.CleanWorkUnchanged -and $result.PatchedWorkUnchanged -and
            $result.NoApply -and $result.NoBuild -and -not $result.RuntimeVerified -and
            $result.CleanContentHashBefore -ceq $result.CleanContentHashAfter -and $result.CleanMetadataHashBefore -ceq $result.CleanMetadataHashAfter -and
            $result.OriginalContentHash -ceq $copied.SourceBeforeContentHash -and $result.PatchedWorkContentHash -ceq $actual.WorkContentHash) 'actual exported canonical patch, Git apply check exit0 and fresh complete source/work scope unchanged'
        $patchPath=[IO.Path]::Combine($workspace,'patches','v1.76.1-core.patch')
        $read=Read-Patch02ExactFile -Path $patchPath -ExpectedSHA256 $diff.DiffSha256 -ExpectedBytes $result.Bytes -TimeoutSeconds 5
        Assert-Patch13 ([string]::Equals($read.Text,$diff.UnifiedDiff,[StringComparison]::Ordinal) -and $read.Bytes -eq 7066 -and
            $read.SHA256 -ceq '97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa' -and
            [Text.UTF8Encoding]::new($false,$true).GetByteCount($read.Text) -eq $read.Bytes) 'actual exported byte-identical full diff and accepted prior content SHA/byte count'
        # Exact fully verified public registry diff only. The bounded marker
        # plus SHA/byte count lets Main reconstruct the actual artifact from
        # this run; no user data, paths, synthetic generation or BOM.
        Write-Output 'ACTUAL PATCH-13 EXPORTED PATCH BEGIN'
        Write-Output $read.Text
        Write-Output 'ACTUAL PATCH-13 EXPORTED PATCH END'
        $afterAll=@(foreach ($registryPath in $allPaths) {Get-Sha256 -Path $registryPath})
        Assert-Patch13 (($beforeAll -join '|') -ceq ($afterAll -join '|') -and [IO.File]::ReadAllText($sentinel) -ceq 'unchanged' -and
            @([IO.Directory]::EnumerateFileSystemEntries([IO.Path]::GetDirectoryName($patchPath))).Count -eq 1) 'actual source/clean/patched registry files and protected sentinel unchanged; only final artifact'
        # Exact no-overwrite guard tested at helper level against actual final
        # artifact, avoiding another expensive full signed-source chain.
        Expect-Patch13Refusal {Assert-Patch13NewTarget -Directory ([IO.Path]::GetDirectoryName($patchPath)) -Name 'v1.76.1-core.patch'} 'actual output already exists refusal'
        Assert-Patch13 ((Get-Sha256 -Path $patchPath) -ceq $result.PatchSHA256) 'existing actual artifact still exact'
        $safe=[ordered]@{Id=$result.Id;Status=$result.Status;Valid=$result.Valid;Stage=$result.Stage;Profile=$result.Profile;Version=$result.Version;SourceCommit=$result.SourceCommit;AuthenticatedDigest=$result.AuthenticatedDigest
            RelativePath=$result.RelativePath;PatchSHA256=$result.PatchSHA256;Bytes=$result.Bytes;ArtifactEncoding='UTF-8';Bom=$false;ChangedPaths=$result.ChangedPaths;RemovedLines=$result.RemovedLines;AddedLines=$result.AddedLines
            GitCommand=$result.GitCommand;GitSHA256=$result.GitSHA256;GitCheckExitCode=$result.GitCheckExitCode;GitCheckPassed=$true;Published=$true;NoApply=$true;NoBuild=$true;RuntimeVerified=$false
            OriginalContentHash=$result.OriginalContentHash;PatchedWorkContentHash=$result.PatchedWorkContentHash;CleanContentHashBefore=$result.CleanContentHashBefore;CleanContentHashAfter=$result.CleanContentHashAfter
            CleanMetadataHashBefore=$result.CleanMetadataHashBefore;CleanMetadataHashAfter=$result.CleanMetadataHashAfter;SourceUnchanged=$true;CleanWorkUnchanged=$true;PatchedWorkUnchanged=$true
            OccupiedArtifactRefused=$true;ElapsedMs=$timer.ElapsedMilliseconds;OverallElapsedMs=$overallTimer.ElapsedMilliseconds}
        if ($overallTimer.Elapsed.TotalSeconds -ge 290) { throw 'ACTUAL PATCH-13 BLOCKED: complete acceptance exceeded reserved cleanup deadline.' }
        Write-Output ('ACTUAL PATCH-13 PASS: '+(ConvertTo-Json -InputObject $safe -Depth 10 -Compress))
    } finally { [IO.Directory]::Delete($base,$true) }
} else { Write-Output 'LIVE SKIP: actual signed thin patch export and Git check need -Live or batch -079.' }
Write-Output 'PASS PATCH-13: exact local patch export and applicability checks; actual proof separate as required.'
