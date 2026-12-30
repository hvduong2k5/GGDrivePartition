#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($functionName in @('Test-CoreSourceUnchanged','Test-AllowedChangedPaths','Get-SourceDiff','Test-OriginalSourceUnchanged','Get-Patch09NativeType')) {
    if (-not (Get-Command -Name $functionName -CommandType Function -ErrorAction SilentlyContinue)) { throw "Facade missing $functionName." }
}
function Assert-Patch12([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "PATCH-12 assertion failed: $Label" } }
function Expect-Patch12Refusal([scriptblock]$Action) {
    $failed=$false;try {$null=& $Action} catch {$failed=$true}
    Assert-Patch12 $failed 'unsafe fixture refused'
}
function Copy-Patch12Fixture([object]$Record) { ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Record -Depth 30) -Depth 30 }
function New-Patch12FixtureDiff([object]$Manifest) {
    # Deterministic synthetic pure receipt for adversarial comparison only;
    # never claim actual signed source or fresh full-tree evidence from it.
    $plan=@(New-Patch10Plan -Manifest $Manifest)
    $records=@(foreach ($entry in $plan) { New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Modified.Text })
    $text=($records | ForEach-Object {$_.UnifiedDiff}) -join ''
    $ref=$plan[0].Generated
    return [pscustomobject]@{Id='PATCH-10';Status='PASS';Stage='complete';Profile=$ref.Profile;Version=$ref.Version;SourceCommit=$ref.SourceCommit;AuthenticatedDigest=$ref.AuthenticatedDigest
        ChangedPaths=@('backend/all/all.go','cmd/all/all.go');Files=$records;UnifiedDiff=$text;DiffSha256=(Get-Patch10Hash -Text $text)
        ChangedCount=2;RemovedLines=($records | Measure-Object -Property RemovedLines -Sum).Sum;AddedLines=0;MetadataOnlyPaths=@('backend/all','cmd/all')
        OriginalUnchanged=$true;OnlyImportBlocksChanged=$true;SourceScopeRechecked=$true;FormatterRerun=$false;FormatEvidenceMode='PreviouslyVerifiedIdenticalBytes'
        WorkContentHash=('a'*64);WorkMetadataHash=('b'*64);NoPatch=$true;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
}
$core=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$fixtureDiff=New-Patch12FixtureDiff -Manifest $core
$allowed=Test-AllowedChangedPaths -Diff $fixtureDiff -Manifest $core
Assert-Patch12 ($allowed.Status -ceq 'PASS' -and $allowed.Valid) 'synthetic exact pure allowed diff'
Assert-Patch12AllowedReceipt -Allowed $allowed -Fresh $allowed
$badAllowed=Copy-Patch12Fixture -Record $allowed
$badAllowed.WorkContentHash='f'*64
Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
$badAllowed=Copy-Patch12Fixture -Record $allowed
$badAllowed.Files[0].AfterSHA256='e'*64
Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
$badAllowed=Copy-Patch12Fixture -Record $allowed
$badAllowed.ChangedPaths[0]='vfs/vfs.go'
Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
$badAllowed=Copy-Patch12Fixture -Record $allowed
$badAllowed.ActualTreeRechecked=$true
Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
# Culture-sensitive PowerShell equality can ignore embedded NUL. The exact
# ordinal validator must refuse all such aliases even if ordinary -ceq agrees.
$nul=[string][char]0
foreach ($fieldName in @('Id','Status','Stage','Profile','Version','SourceCommit','AuthenticatedDigest','DiffSha256','WorkContentHash','WorkMetadataHash')) {
    $badAllowed=Copy-Patch12Fixture -Record $allowed
    $badAllowed.$fieldName=([string]$badAllowed.$fieldName)+$nul
    Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
}
$badAllowed=Copy-Patch12Fixture -Record $allowed
$badAllowed.ChangedPaths[0]='backend/all/all.go'+$nul
Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
$badAllowed=Copy-Patch12Fixture -Record $allowed
$badAllowed.MetadataOnlyPaths[0]='backend/all'+$nul
Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
$badAllowed=Copy-Patch12Fixture -Record $allowed
$badAllowed.Files[0].RelativePath='backend/all/all.go'+$nul
Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
$badAllowed=Copy-Patch12Fixture -Record $allowed
$badAllowed.Files[0].AfterSHA256+= $nul
Expect-Patch12Refusal { Assert-Patch12AllowedReceipt -Allowed $badAllowed -Fresh $allowed }
$badManifest=Copy-Patch12Fixture -Record $core
$badManifest.backends[0]='drive'+$nul
Assert-Patch12 ((Test-AllowedChangedPaths -Diff $fixtureDiff -Manifest $badManifest).Status -ceq 'BLOCKED') 'NUL module alias refusal before plan'
Expect-Patch12Refusal { ConvertTo-Patch12ExactLocalRoot -Root ('C:\fixture'+$nul) }
$rootHash='4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f'
$fixtureCopy=[pscustomobject]@{Files=2850;Directories=562;Bytes=41878722;ReferenceContentHash=$rootHash;SourceBeforeContentHash=$rootHash;SourceBeforeMetadataHash=('c'*64)}
$fixtureScope=[pscustomobject]@{Id='SRC-13';Status='PASS';Stage='complete';Reason=$null;Profile=$allowed.Profile;Version=$allowed.Version;Commit=$allowed.SourceCommit;AuthenticatedDigest=$allowed.AuthenticatedDigest
    OriginalUnchanged=$true;ChangesTruncated=$false;Files=$fixtureCopy.Files;Directories=$fixtureCopy.Directories;Bytes=$fixtureCopy.Bytes;ReferenceContentHash=$rootHash
    SourceBeforeContentHash=$rootHash;SourceAfterContentHash=$rootHash;SourceBeforeMetadataHash=$fixtureCopy.SourceBeforeMetadataHash;SourceAfterMetadataHash=$fixtureCopy.SourceBeforeMetadataHash
    WorkContentHash=$allowed.WorkContentHash;WorkMetadataHash=$allowed.WorkMetadataHash;WorkAdded=0;WorkRemoved=0;WorkTypeChanged=0;WorkContentChanged=2;WorkMetadataOnly=2
    Changes=@([pscustomobject]@{Path='backend/all';Kind='metadata'},[pscustomobject]@{Path='backend/all/all.go';Kind='content'},[pscustomobject]@{Path='cmd/all';Kind='metadata'},[pscustomobject]@{Path='cmd/all/all.go';Kind='content'})}
Assert-Patch12Scope -Scope $fixtureScope -Copy $fixtureCopy -Allowed $allowed
$fixtureDiagnostics=Get-Patch12ScopeDiagnostic -Scope $fixtureScope -Copy $fixtureCopy -Allowed $allowed -HelperBudget 10 -ElapsedMs 1
Assert-Patch12 ($fixtureDiagnostics.Status -ceq 'PASS' -and $fixtureDiagnostics.ReasonCode -ceq 'NONE' -and $fixtureDiagnostics.ContentPathListMatch -and $fixtureDiagnostics.MetadataPathListMatch -and $fixtureDiagnostics.WorkContentMatch -and $fixtureDiagnostics.WorkMetadataMatch -and $fixtureDiagnostics.SourceCountsMatch) 'bounded safe scope diagnostics exact fixture'
$budgetTimer=[Diagnostics.Stopwatch]::StartNew()
Start-Sleep -Milliseconds 10
Expect-Patch12Refusal { Get-Patch08Budget -Timer $budgetTimer -Total 40 -Max 45 -Min 10 -Reserve 20 -Divisor 2 }
$boundedBudget=Get-Patch08Budget -Timer $budgetTimer -Total 55 -Max 45 -Min 10 -Reserve 20 -Divisor 2
Assert-Patch12 ($boundedBudget -ge 10 -and $boundedBudget -le 17) 'nonzero preflight needs a feasible total helper budget'
foreach ($kind in @('content','metadata')) {
    $badScope=Copy-Patch12Fixture -Record $fixtureScope
    $at=if ($kind -ceq 'content') {1} else {0}
    $badScope.Changes[$at].Path+=$nul
    Expect-Patch12Refusal { Assert-Patch12Scope -Scope $badScope -Copy $fixtureCopy -Allowed $allowed }
    $badScope=Copy-Patch12Fixture -Record $fixtureScope
    $badScope.Changes[$at].Kind+=$nul
    Expect-Patch12Refusal { Assert-Patch12Scope -Scope $badScope -Copy $fixtureCopy -Allowed $allowed }
}
foreach ($fieldName in @('Status','Profile','Version','Commit','AuthenticatedDigest','WorkMetadataHash')) {
    $badScope=Copy-Patch12Fixture -Record $fixtureScope
    $badScope.$fieldName+=$nul
    Expect-Patch12Refusal { Assert-Patch12Scope -Scope $badScope -Copy $fixtureCopy -Allowed $allowed }
}
$copyRef=Generate-BackendImportBlock -Manifest $core
$copyOriginal='C:\fixture\upstream\v1.76.1';$copyWork='C:\fixture\work\core\v1.76.1'
$copyIdentity=[pscustomobject]@{Id='SRC-12';Status='PASS';Stage='complete';Profile='core';Version='v1.76.1';Archive='rclone-v1.76.1.tar.gz'
    Commit=$copyRef.SourceCommit;AuthenticatedDigest=$copyRef.AuthenticatedDigest;Source=$copyOriginal;Destination=$copyWork;Reason=$null;Files=2850;Directories=562;Bytes=41878722
    ReferenceContentHash=$rootHash;SourceBeforeContentHash=$rootHash;SourceAfterContentHash=$rootHash;DestinationContentHash=$rootHash
    SourceBeforeMetadataHash=('c'*64);SourceAfterMetadataHash=('c'*64);DestinationMetadataHash=('c'*64)}
Assert-Patch12CopyIdentity -Copy $copyIdentity -Reference $copyRef -Original $copyOriginal -Work $copyWork
foreach ($fieldName in @('Profile','Commit','AuthenticatedDigest','Source','Destination','Archive','ReferenceContentHash')) {
    $badCopy=Copy-Patch12Fixture -Record $copyIdentity
    $badCopy.$fieldName+=$nul
    Expect-Patch12Refusal { Assert-Patch12CopyIdentity -Copy $badCopy -Reference $copyRef -Original $copyOriginal -Work $copyWork }
}
$pins=@(Get-Patch12ProtectedPins)
Assert-Patch12 ($pins.Count -eq 11 -and @($pins | Where-Object {$_.GitBlobSHA1 -cnotmatch '\A[0-9a-f]{40}\z'}).Count -eq 0) 'explicit official pin list shape'
foreach ($pin in $pins) {
    # Distinct unauthorized content substitutions are independently refused,
    # even if the incoming total count remains exactly two files.
    $badScope=Copy-Patch12Fixture -Record $fixtureScope
    $badScope.Changes[1].Path=$pin.RelativePath
    Expect-Patch12Refusal { Assert-Patch12Scope -Scope $badScope -Copy $fixtureCopy -Allowed $allowed }
}
foreach ($fieldName in @('SourceAfterContentHash','SourceAfterMetadataHash','ReferenceContentHash','WorkContentHash','WorkMetadataHash')) {
    $badScope=Copy-Patch12Fixture -Record $fixtureScope
    $badScope.$fieldName='0'*64
    Expect-Patch12Refusal { Assert-Patch12Scope -Scope $badScope -Copy $fixtureCopy -Allowed $allowed }
}
$badScope=Copy-Patch12Fixture -Record $fixtureScope
$badScope.WorkAdded=1
Expect-Patch12Refusal { Assert-Patch12Scope -Scope $badScope -Copy $fixtureCopy -Allowed $allowed }
$badScope=Copy-Patch12Fixture -Record $fixtureScope
$badScope.ChangesTruncated=$true
Expect-Patch12Refusal { Assert-Patch12Scope -Scope $badScope -Copy $fixtureCopy -Allowed $allowed }
$badScope=Copy-Patch12Fixture -Record $fixtureScope
$badScope.Changes[0].Path='lib/oauthutil'
Expect-Patch12Refusal { Assert-Patch12Scope -Scope $badScope -Copy $fixtureCopy -Allowed $allowed }
if ($IsWindows) {
    $base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH12-fixture-'+[guid]::NewGuid().ToString('N')))).FullName
    try {
        $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
        $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
        $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
        $canonical=$null;$isolationStatus=$null
        Assert-Patch12 (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $lab -ProtectedRoots @($protected) -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) 'fixed local fixture'
        $root=[IO.Directory]::CreateDirectory((Join-Path $workspace 'work/core/v1.76.1')).FullName
        $dir=[IO.Directory]::CreateDirectory((Join-Path $root 'vfs')).FullName
        $file=Join-Path $dir 'vfs.go'
        [IO.File]::WriteAllBytes($file,[Text.Encoding]::ASCII.GetBytes('abc'))
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $proof=Get-Patch12ProtectedFileHash -Root $root -RelativePath 'vfs/vfs.go' -Timer $timer -TimeoutSeconds 20
        Assert-Patch12 ($proof.Bytes -eq 3 -and $proof.SHA256 -ceq 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' -and $proof.GitBlobSHA1 -ceq 'f2ba8f84ab5c1bce84a7b441cb1959cfc7093b7f') 'native digest includes exact Git blob header'
        [IO.File]::WriteAllBytes($file,[Text.Encoding]::ASCII.GetBytes('abcd'))
        $changed=Get-Patch12ProtectedFileHash -Root $root -RelativePath 'vfs/vfs.go' -Timer $timer -TimeoutSeconds 20
        Assert-Patch12 ($changed.SHA256 -cne $proof.SHA256 -and $changed.GitBlobSHA1 -cne $proof.GitBlobSHA1) 'native file tamper digest changes'
        Expect-Patch12Refusal { Get-Patch12ProtectedFileHash -Root $root -RelativePath '../outside.go' -Timer $timer -TimeoutSeconds 20 }
        Expect-Patch12Refusal { Get-Patch12ProtectedFileHash -Root $root -RelativePath ('vfs/vfs.go'+$nul) -Timer $timer -TimeoutSeconds 20 }
        $outside=Join-Path $protected 'vfs.go';[IO.File]::WriteAllBytes($outside,[Text.Encoding]::ASCII.GetBytes('abc'))
        [IO.File]::Delete($file)
        $null=New-Item -ItemType HardLink -Path $file -Target $outside -ErrorAction Stop
        try { Expect-Patch12Refusal { Get-Patch12ProtectedFileHash -Root $root -RelativePath 'vfs/vfs.go' -Timer $timer -TimeoutSeconds 20 } }
        finally { [IO.File]::Delete($file) }
        [IO.Directory]::Delete($dir,$false)
        $null=New-Item -ItemType Junction -Path $dir -Target $protected -ErrorAction Stop
        try { Expect-Patch12Refusal { Get-Patch12ProtectedFileHash -Root $root -RelativePath 'vfs/vfs.go' -Timer $timer -TimeoutSeconds 20 } }
        finally { [IO.Directory]::Delete($dir,$false) }
        Assert-Patch12 ([IO.File]::ReadAllText($outside) -ceq 'abc') 'protected fixture unchanged'
    } finally {[IO.Directory]::Delete($base,$true)}
}
Write-Output 'FIXTURE PATCH-12 PASS: exact allowed receipt/diff binding, each VFS/Drive/cache/mount/WinFsp/OAuth/config path tamper independently refused, source content/metadata and stale work digest refusal, native SHA256+Git blob digest, hardlink/junction, exact ordinal NUL-alias refusals across manifest, copy, diff and scope. Not actual signed tree evidence.'

$branch=$env:GITHUB_HEAD_REF
$batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-077(?:-|\z)'
if ($Live -or $batchLive) {
    if (-not $IsWindows) { throw 'ACTUAL PATCH-12 BLOCKED: Windows private lab required.' }
    # Accepted earlier actual gofmt exact selected bytes, no fresh formatter.
    $formatReport=Read-Patch10AcceptedFormatReport
    $formatProof=$formatReport.actualVerifiedMetadata
    $base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH12-live-'+[guid]::NewGuid().ToString('N')))).FullName
    try {
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
        $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
        $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
        $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        Assert-Patch12 ($saved.Status -ceq 'PASS') 'official accepted source lock'
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        Assert-Patch12 ($download.Status -ceq 'PASS' -and $download.Length -eq $locked['sourceArchiveBytes']) 'actual official locked download'
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        Assert-Patch12 ($expanded.Status -ceq 'PASS' -and $expanded.AuthenticatedDigest -ceq $locked['sha256']) 'actual signed source extraction'
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60
        Write-Output ("ACTUAL PATCH-12 COPY CHECKS: status={0}; stage={1}; elapsedMs={2}" -f $copied.Status,$copied.Stage,$timer.ElapsedMilliseconds)
        Assert-Patch12 ($copied.Status -ceq 'PASS') 'actual verified private copy'
        $workBackend=[IO.Path]::Combine($copied.Destination,'backend','all','all.go')
        $workCommand=[IO.Path]::Combine($copied.Destination,'cmd','all','all.go')
        $originalBackend=[IO.Path]::Combine($sourceRoot,'backend','all','all.go')
        $originalCommand=[IO.Path]::Combine($sourceRoot,'cmd','all','all.go')
        $backend=Generate-BackendImportBlock -Manifest $core;$command=Generate-CommandImportBlock -Manifest $core
        $patch=Replace-RegistryImportBlock -Path @($workBackend,$workCommand) -Block @($backend,$command) -Manifest $core -WorkspaceRoot $workspace -VerifiedCopy $copied -VerifiedExtraction $expanded -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60 -ParserTimeoutSeconds 25 -TotalTimeoutSeconds 100
        Write-Output ("ACTUAL PATCH-12 PATCH CHECKS: status={0}; stage={1}; published={2}; elapsedMs={3}" -f $patch.Status,$patch.Stage,$patch.PublishedCount,$timer.ElapsedMilliseconds)
        Assert-Patch12 ($patch.Status -ceq 'PASS' -and $patch.OriginalUnchanged -and $patch.OnlyImportBlocksChanged) 'actual accepted pair patch on work only'
        $diff=Get-SourceDiff -Original $sourceRoot -Modified $copied.Destination -Manifest $core -WorkspaceRoot $workspace -VerifiedCopy $copied -PatchEvidence $patch -FormatEvidence $formatProof -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 90 -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        Write-Output ("ACTUAL PATCH-12 DIFF CHECKS: status={0}; stage={1}; changedCount={2}; elapsedMs={3}" -f $diff.Status,$diff.Stage,$diff.ChangedCount,$timer.ElapsedMilliseconds)
        Assert-Patch12 ($diff.Status -ceq 'PASS' -and $diff.FormatEvidenceMode -ceq 'PreviouslyVerifiedIdenticalBytes' -and -not $diff.FormatterRerun) 'actual exact diff from fresh signed source'
        $allowedActual=Test-AllowedChangedPaths -Diff $diff -Manifest $core
        Assert-Patch12 ($allowedActual.Status -ceq 'PASS' -and $allowedActual.Valid -and $allowedActual.ChangedCount -eq 2 -and $allowedActual.RemovedLines -eq 118) 'actual accepted allowed diff'
        $paths=@($workBackend,$workCommand,$originalBackend,$originalCommand)
        $before=@(foreach ($registryPath in $paths) {Get-Sha256 -Path $registryPath})
        $common=@{WorkspaceRoot=$workspace;Manifest=$core;VerifiedCopy=$copied;Diff=$diff;AllowedEvidence=$allowedActual;LabRoot=$lab;ProtectedRoots=@($protected)}
        # The owning -077 Windows CI process alone has an explicitly
        # scoped 240s enclosing budget; ordinary fixture processes stay 120s.
        # Keep each public verifier bounded by its existing max90 here.
        # Absolute live checkpoints leave time for the second independent
        # signed tamper gate and cleanup; never skip either on deadline.
        $remaining=[int][Math]::Floor(210-$timer.Elapsed.TotalSeconds)
        if ($remaining -lt 45) { throw 'ACTUAL PATCH-12 BLOCKED: insufficient acceptance deadline for fresh signed scope.' }
        # Each call independently reserves verification time and both helper
        # legs. A total=40 would make its minimum helper budget impossible
        # after any elapsed preflight. Use the actual remaining harness time,
        # then independently recompute the remainder for the tamper gate.
        $proofBudget=[int][Math]::Min(90,$remaining)
        $actual=Test-CoreSourceUnchanged @common -TimeoutSeconds $proofBudget -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        Write-Output ("ACTUAL PATCH-12 CHECKS: status={0}; stage={1}; protectedCount={2}; elapsedMs={3}" -f $actual.Status,$actual.Stage,$actual.ProtectedCount,$timer.ElapsedMilliseconds)
        $scopeCheck=[ordered]@{FreshScopeCompleted=$actual.FreshScopeCompleted;HelperBudgetSeconds=$actual.ScopeHelperBudgetSeconds;Budget=$actual.ScopeBudgetInfo;Scope=$actual.ScopeDiagnostic;UnauthorizedProtectedChanges=$actual.UnauthorizedProtectedChanges}
        Write-Output ('ACTUAL PATCH-12 SCOPE CHECKS: '+(ConvertTo-Json -InputObject $scopeCheck -Depth 8 -Compress))
        Assert-Patch12 ($actual.Status -ceq 'PASS' -and $actual.Valid -and $actual.Stage -ceq 'complete' -and $actual.SourceScopeRechecked -and $actual.FreshScopeCompleted -and $actual.UnauthorizedProtectedChanges.Count -eq 0 -and
            $actual.OriginalUnchanged -and $actual.CoreSourceUnchanged -and $actual.OnlyImportBlocksChanged -and $actual.ProtectedCount -eq 11 -and $actual.RegistryChecks.Count -eq 2 -and
            $actual.SourceCommit -ceq $locked['commit'] -and $actual.AuthenticatedDigest -ceq $locked['sha256'] -and $actual.OriginalContentHash -ceq $copied.SourceBeforeContentHash -and
            $actual.OriginalMetadataHash -ceq $copied.SourceBeforeMetadataHash -and $actual.WorkContentHash -ceq $diff.WorkContentHash -and $actual.WorkMetadataHash -ceq $diff.WorkMetadataHash -and
            $actual.DiffSha256 -ceq $allowedActual.DiffSha256 -and $actual.NoPatch -and $actual.NoBuild -and -not $actual.FormatterRerun -and -not $actual.RuntimeVerified) 'actual complete authenticated original and protected source proof'
        foreach ($check in $actual.ProtectedChecks) { Assert-Patch12 ($check.Unchanged -and $check.OriginalSHA256 -ceq $check.WorkSHA256 -and $check.OriginalSHA256 -cmatch '\A[0-9a-f]{64}\z') 'actual representative file bytes identical' }
        $after=@(foreach ($registryPath in $paths) {Get-Sha256 -Path $registryPath})
        Assert-Patch12 (($before -join '|') -ceq ($after -join '|') -and [IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'read-only verification, original and protected sentinel unchanged'

        # Actual adversarial content tamper is ONLY an isolated work-copy fixture.
        # Touch distinct protected subsystems, never the immutable original.
        $tamperedPaths=[string[]]@('vfs/vfs.go','backend/drive/drive.go','lib/oauthutil/oauthutil.go')
        $remaining=[int][Math]::Floor(225-$timer.Elapsed.TotalSeconds)
        if ($remaining -lt 50) { throw 'ACTUAL PATCH-12 BLOCKED: insufficient remaining time for work-only tamper and fresh proof.' }
        # Native representative helper TimeoutSeconds max120 is unchanged.
        # Use a separate bounded phase stopwatch while preserving the
        # absolute live deadline and reserving at least45s for SRC-13.
        $tamperHashTimer=[Diagnostics.Stopwatch]::StartNew()
        $tamperHashBudget=[int][Math]::Min(20,$remaining-45)
        foreach ($relative in $tamperedPaths) {
            if ($timer.Elapsed.TotalSeconds -ge 180 -or $tamperHashTimer.Elapsed.TotalSeconds -ge $tamperHashBudget) { throw 'ACTUAL PATCH-12 BLOCKED: work tamper preparation deadline.' }
            $workFile=[IO.Path]::Combine($copied.Destination,$relative.Replace('/','\'))
            if (-not (Test-PathWithinWorkspace -Path $workFile -WorkspaceRoot $copied.Destination)) { throw 'Unsafe work tamper fixture.' }
            $sample=Get-Patch12ProtectedFileHash -Root $copied.Destination -RelativePath $relative -Timer $tamperHashTimer -TimeoutSeconds $tamperHashBudget
            $known=@($actual.ProtectedChecks | Where-Object RelativePath -CEQ $relative)
            Assert-Patch12 ($known.Count -eq 1 -and $sample.SHA256 -ceq $known[0].WorkSHA256) 'tamper fixture exact approved private work file before mutation'
            [IO.File]::AppendAllText($workFile,([string][char]10+'// PATCH-12 deliberate local tamper fixture'+[char]10),[Text.UTF8Encoding]::new($false,$true))
        }
        $remaining=[int][Math]::Floor(225-$timer.Elapsed.TotalSeconds)
        if ($remaining -lt 45) { throw 'ACTUAL PATCH-12 BLOCKED: insufficient deadline to prove tamper refusal.' }
        $blocked=Test-CoreSourceUnchanged @common -TimeoutSeconds ([Math]::Min(90,$remaining)) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 30
        $tamperCheck=[ordered]@{FreshScopeCompleted=$blocked.FreshScopeCompleted;HelperBudgetSeconds=$blocked.ScopeHelperBudgetSeconds;Budget=$blocked.ScopeBudgetInfo;Scope=$blocked.ScopeDiagnostic;UnauthorizedProtectedChanges=$blocked.UnauthorizedProtectedChanges}
        Write-Output ('ACTUAL PATCH-12 TAMPER CHECKS: '+(ConvertTo-Json -InputObject $tamperCheck -Depth 8 -Compress))
        Assert-Patch12 ($blocked.Status -ceq 'BLOCKED' -and -not $blocked.Valid -and $blocked.Stage -ceq 'signed-scope' -and $blocked.FreshScopeCompleted -and -not $blocked.CoreSourceUnchanged -and $blocked.ProtectedChecks.Count -eq 0 -and
            $blocked.UnauthorizedProtectedChanges.Count -eq $tamperedPaths.Count -and @($tamperedPaths | Where-Object {$blocked.UnauthorizedProtectedChanges -cnotcontains $_}).Count -eq 0) 'actual extra VFS/Drive/OAuth work content changes refused by fresh scope'
        $remaining=[int][Math]::Floor(230-$timer.Elapsed.TotalSeconds)
        if ($remaining -lt 1) { throw 'ACTUAL PATCH-12 BLOCKED: insufficient deadline for final immutable source checks.' }
        $finalHashTimer=[Diagnostics.Stopwatch]::StartNew()
        $finalHashBudget=[int][Math]::Min(15,$remaining)
        foreach ($relative in $tamperedPaths) {
            if ($timer.Elapsed.TotalSeconds -ge 230 -or $finalHashTimer.Elapsed.TotalSeconds -ge $finalHashBudget) { throw 'ACTUAL PATCH-12 BLOCKED: final immutable source hash deadline.' }
            $originalFile=Get-Patch12ProtectedFileHash -Root $sourceRoot -RelativePath $relative -Timer $finalHashTimer -TimeoutSeconds $finalHashBudget
            $known=@($actual.ProtectedChecks | Where-Object RelativePath -CEQ $relative)
            Assert-Patch12 ($originalFile.SHA256 -ceq $known[0].OriginalSHA256) 'immutable original unaffected by deliberate work tamper'
        }
        Assert-Patch12 ([IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'protected fixture remains untouched'
        if ($timer.Elapsed.TotalSeconds -ge 230) { throw 'ACTUAL PATCH-12 BLOCKED: final evidence deadline.' }
        $safe=[ordered]@{Id=$actual.Id;Status=$actual.Status;Stage=$actual.Stage;Valid=$actual.Valid;Profile=$actual.Profile;Version=$actual.Version;SourceCommit=$actual.SourceCommit;AuthenticatedDigest=$actual.AuthenticatedDigest
            DiffSHA256=$actual.DiffSha256;ChangedPaths=$actual.ChangedPaths;ChangedCount=$actual.ChangedCount;MetadataOnlyPaths=$actual.MetadataOnlyPaths
            SourceScopeRechecked=$true;OriginalUnchanged=$true;CoreSourceUnchanged=$true;OnlyImportBlocksChanged=$true
            ReferenceContentHash=$actual.ReferenceContentHash;OriginalContentHash=$actual.OriginalContentHash;OriginalMetadataHash=$actual.OriginalMetadataHash;WorkContentHash=$actual.WorkContentHash;WorkMetadataHash=$actual.WorkMetadataHash
            SourceFiles=$actual.SourceFiles;SourceDirectories=$actual.SourceDirectories;SourceBytes=$actual.SourceBytes;ProtectedChecks=$actual.ProtectedChecks;ProtectedCount=$actual.ProtectedCount;RegistryChecks=$actual.RegistryChecks
            DeliberateWorkTamperPaths=$tamperedPaths;ObservedUnauthorizedProtectedChanges=$blocked.UnauthorizedProtectedChanges;FreshTamperScopeCompleted=$true;ActualWorkTamperRefused=$true;OriginalUnaffectedByWorkTamper=$true;NoPatch=$true;NoBuild=$true;FormatterRerun=$false;RuntimeVerified=$false;ElapsedMs=$timer.ElapsedMilliseconds}
        Write-Output ('ACTUAL PATCH-12 PASS: '+(ConvertTo-Json -InputObject $safe -Depth 10 -Compress))
    } finally {[IO.Directory]::Delete($base,$true)}
} else { Write-Output 'LIVE SKIP: actual authenticated Core protected-source proof needs -Live or batch -077.' }
Write-Output 'PASS PATCH-12: independent Core source integrity and protected file hashes; actual proof separate as required.'
