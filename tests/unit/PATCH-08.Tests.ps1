#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($functionName in @('Replace-RegistryImportBlock','Generate-BackendImportBlock','Generate-CommandImportBlock','Test-OriginalSourceUnchanged','Test-RegistryStructure','Test-ModulePathsExist')) {
    if (-not (Get-Command -Name $functionName -CommandType Function -ErrorAction SilentlyContinue)) { throw "Facade missing $functionName." }
}
function Assert-Patch08([bool]$Passed,[string]$Label) {
    if (-not $Passed) { throw "PATCH-08 assertion failed: $Label" }
}
function Expect-Patch08Refusal([scriptblock]$Action) {
    $refused=$false
    try { $null=& $Action } catch {$refused=$true}
    Assert-Patch08 $refused 'unsafe fixture refused'
}
$profileManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$otherManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$backend=Generate-BackendImportBlock -Manifest $profileManifest
$command=Generate-CommandImportBlock -Manifest $profileManifest
$otherBackend=Generate-BackendImportBlock -Manifest $otherManifest
$otherCommand=Generate-CommandImportBlock -Manifest $otherManifest
$stockBackend=Get-Patch05PinnedLayout -Kind backend
$stockCommand=Get-Patch05PinnedLayout -Kind cmd
$base=Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH08-'+[guid]::NewGuid().ToString('N'))
$created=$false
try {
    [void][IO.Directory]::CreateDirectory($base);$created=$true
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'must remain unchanged')
    $fixtureWorkspace=New-Workspace -Root (Join-Path $lab 'fixture-workspace')
    $fixtureWork=[IO.Path]::Combine($fixtureWorkspace,'work','core','v1.76.1')
    $fixtureBackendDir=[IO.Directory]::CreateDirectory((Join-Path $fixtureWork 'backend/all')).FullName
    $fixtureCommandDir=[IO.Directory]::CreateDirectory((Join-Path $fixtureWork 'cmd/all')).FullName
    $fixtureBackend=Join-Path $fixtureBackendDir 'all.go';$fixtureCommand=Join-Path $fixtureCommandDir 'all.go'
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    [IO.File]::WriteAllText($fixtureBackend,$stockBackend.Text,$encoding)
    [IO.File]::WriteAllText($fixtureCommand,$stockCommand.Text,$encoding)
    $fixtureCanonical=$null;$fixtureStatus=$null
    Assert-Patch08 (Test-WorkspaceIsolation -Workspace $fixtureWorkspace -LabRoot $lab -ProtectedRoots @($protected) -CanonicalPath ([ref]$fixtureCanonical) -Status ([ref]$fixtureStatus)) 'fixture fixed local private workspace'
    $backendShape=Assert-Patch05RegistryShape -Path $fixtureBackend -Layout $stockBackend -FileDigest $stockBackend.SHA256 -FileBytes $stockBackend.Bytes -TimeoutSeconds 25
    $commandShape=Assert-Patch05RegistryShape -Path $fixtureCommand -Layout $stockCommand -FileDigest $stockCommand.SHA256 -FileBytes $stockCommand.Bytes -TimeoutSeconds 25
    foreach ($caseSpec in @(
        @{Kind='backend';Generated=$backend;Pristine=$stockBackend;Shape=$backendShape},
        @{Kind='cmd';Generated=$command;Pristine=$stockCommand;Shape=$commandShape},
        @{Kind='backend';Generated=$otherBackend;Pristine=$stockBackend;Shape=$backendShape},
        @{Kind='cmd';Generated=$otherCommand;Pristine=$stockCommand;Shape=$commandShape}
    )) {
        $replacement=New-Patch08ReplacementLayout -Kind $caseSpec.Kind -Generated $caseSpec.Generated -PristineProof $caseSpec.Shape -PristineText $caseSpec.Pristine.Text
        Assert-Patch08 ($replacement.Prefix -ceq $caseSpec.Pristine.Prefix -and $replacement.Suffix -ceq $caseSpec.Pristine.Suffix -and
            $replacement.Group -ceq $caseSpec.Generated.Block -and $replacement.Text -ceq ($replacement.Prefix+$caseSpec.Generated.Block+$replacement.Suffix)) 'exact byte range only; both Core/Plus generated layouts'
        Assert-Patch08GeneratedInput -Requested $caseSpec.Generated -Expected $caseSpec.Generated
        Assert-Patch08GeneratedInput -Requested $caseSpec.Generated.Block -Expected $caseSpec.Generated
    }
    Expect-Patch08Refusal { Assert-Patch08GeneratedInput -Requested ($backend.Block+[char]10) -Expected $backend }
    Expect-Patch08Refusal { Assert-Patch08GeneratedInput -Requested $otherBackend -Expected $backend }
    Expect-Patch08Refusal { Assert-Patch08GeneratedInput -Requested ($backend.Block.Replace('backend/local','backend/s3')) -Expected $backend }
    Expect-Patch08Refusal { New-Patch08ReplacementLayout -Kind backend -Generated $backend -PristineProof $backendShape -PristineText ($stockBackend.Text.Replace([string][char]10,[string]([char]13)+[char]10)) }
    Expect-Patch08Refusal { New-Patch08ReplacementLayout -Kind backend -Generated $backend -PristineProof $backendShape -PristineText ('//go:build linux'+[char]10+$stockBackend.Text) }
    Expect-Patch08Refusal { New-Patch08ReplacementLayout -Kind backend -Generated $backend -PristineProof $backendShape -PristineText ($stockBackend.Text.Replace('package all','package alien')) }
    $badShape=ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $backendShape -Depth 10)
    $badShape.DeclStartOffset++
    Expect-Patch08Refusal { New-Patch08ReplacementLayout -Kind backend -Generated $backend -PristineProof $badShape -PristineText $stockBackend.Text }
    Assert-Patch08 ((Get-Patch08RegistryTarget -WorkspaceRoot $fixtureWorkspace -ProfileName core -Kind backend) -ceq $fixtureBackend) 'exact target path'
    $extra=Join-Path $fixtureBackendDir 'extra.go';[IO.File]::WriteAllText($extra,'package all')
    try { Expect-Patch08Refusal { Get-Patch08RegistryTarget -WorkspaceRoot $fixtureWorkspace -ProfileName core -Kind backend } }
    finally { [IO.File]::Delete($extra) }
    # Hardlink and junction in an isolated fixture, never user data.
    $hardTarget=Join-Path $protected 'hardlink-target.go'
    [IO.File]::WriteAllText($hardTarget,$stockBackend.Text,$encoding)
    [IO.File]::Delete($fixtureBackend)
    $null=New-Item -ItemType HardLink -Path $fixtureBackend -Target $hardTarget -ErrorAction Stop
    try {
        $resolved=Get-Patch08RegistryTarget -WorkspaceRoot $fixtureWorkspace -ProfileName core -Kind backend
        Expect-Patch08Refusal { Read-Patch02ExactFile -Path $resolved -ExpectedSHA256 $stockBackend.SHA256 -ExpectedBytes $stockBackend.Bytes }
    } finally { [IO.File]::Delete($fixtureBackend) }
    Assert-Patch08 ((Get-Sha256 -Path $hardTarget) -ceq $stockBackend.SHA256) 'hardlink protected target unchanged'
    [IO.Directory]::Delete($fixtureBackendDir,$false)
    $null=New-Item -ItemType Junction -Path $fixtureBackendDir -Target $protected -ErrorAction Stop
    try { Expect-Patch08Refusal { Get-Patch08RegistryTarget -WorkspaceRoot $fixtureWorkspace -ProfileName core -Kind backend } }
    finally { [IO.Directory]::Delete($fixtureBackendDir,$false) }
    # Low-level primitive fixture: same-dir exclusive flushed temporary file
    # and actual Windows File.Replace; no production auth bypass.
    $fixtureLayout=New-Patch08ReplacementLayout -Kind cmd -Generated $command -PristineProof $commandShape -PristineText $stockCommand.Text
    $fixtureTemp=Join-Path $fixtureCommandDir ('.ggdp-patch08-'+[guid]::NewGuid().ToString('N')+'.partial')
    $fileStream=[IO.File]::Open($fixtureTemp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $candidateBytes=$encoding.GetBytes($fixtureLayout.Text)
        $fileStream.Write($candidateBytes,0,$candidateBytes.Length);$fileStream.Flush($true)
    } finally { $fileStream.Dispose() }
    $null=Assert-Patch05RegistryShape -Path $fixtureTemp -Layout $fixtureLayout -FileDigest $fixtureLayout.SHA256 -FileBytes $fixtureLayout.Bytes -TimeoutSeconds 20
    [IO.File]::Replace($fixtureTemp,$fixtureCommand,[NullString]::Value)
    $null=Assert-Patch05RegistryShape -Path $fixtureCommand -Layout $fixtureLayout -FileDigest $fixtureLayout.SHA256 -FileBytes $fixtureLayout.Bytes -TimeoutSeconds 20
    Assert-Patch08 (-not [IO.File]::Exists($fixtureTemp) -and (Get-Sha256 -Path $fixtureCommand) -ceq $fixtureLayout.SHA256) 'actual per-file atomic replacement primitive'
    # Scope comparator permits only exact content paths and their parent
    # directory metadata; unrelated modifications and added files must fail.
    $allowedDiff=[pscustomobject]@{Id='SRC-13';Status='PASS';Stage='complete';OriginalUnchanged=$true;ChangesTruncated=$false
        WorkAdded=0;WorkRemoved=0;WorkTypeChanged=0;WorkContentChanged=2;WorkMetadataOnly=2
        Changes=@([pscustomobject]@{Path='backend/all/all.go';Kind='content'},[pscustomobject]@{Path='cmd/all/all.go';Kind='content'},[pscustomobject]@{Path='backend/all';Kind='metadata'},[pscustomobject]@{Path='cmd/all';Kind='metadata'})}
    Assert-Patch08Scope -Comparison $allowedDiff -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go')
    $allowedDiff.Changes[0].Path='fs/cache/cache.go'
    Expect-Patch08Refusal { Assert-Patch08Scope -Comparison $allowedDiff -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go') }
    $allowedDiff.Changes[0].Path='backend/all/all.go';$allowedDiff.WorkAdded=1
    Expect-Patch08Refusal { Assert-Patch08Scope -Comparison $allowedDiff -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go') }
    # Public refuses missing source/copy and single path before mutation.
    $fake=[pscustomobject]@{Id='forged';Status='BLOCKED'}
    $blocked=Replace-RegistryImportBlock -Path @($fixtureCommand) -Block @($command) -Manifest $profileManifest -WorkspaceRoot $fixtureWorkspace -VerifiedCopy $fake -VerifiedExtraction $fake -LabRoot $lab -ProtectedRoots @($protected)
    Assert-Patch08 ($blocked.Status -ceq 'BLOCKED' -and $blocked.CommitAttempts -eq 0 -and (Get-Sha256 -Path $fixtureCommand) -ceq $fixtureLayout.SHA256) 'single/forged operation refused before writing'
    Assert-Patch08 ([IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged') 'protected fixture untouched'
    Write-Output 'FIXTURE PATCH-08 PASS: Core/Plus exact replacement range/envelope, invalid shape/range/CRLF/buildtag/package, wrong block/profile, actual Windows atomic primitive, hardlink/junction/alternate entry and diff scope refusal; not signed source proof.'

    $isBatch=($env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-073(?:-|\z)')
    if ($Live -or $isBatch) {
        $liveTimer=[Diagnostics.Stopwatch]::StartNew()
        $workspace=New-Workspace -Root (Join-Path $lab 'actual-workspace')
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        Assert-Patch08 ($saved.Status -ceq 'PASS') 'actual locked source'
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        Assert-Patch08 ($download.Status -ceq 'PASS' -and $download.Length -eq $locked['sourceArchiveBytes']) 'actual official source download'
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        Assert-Patch08 ($expanded.Status -ceq 'PASS' -and $expanded.AuthenticatedDigest -ceq $locked['sha256']) 'actual signed extraction'
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60
        Write-Output ("ACTUAL PATCH-08 COPY CHECKS: stage={0}; status={1}; elapsedMs={2}" -f $copied.Stage,$copied.Status,$liveTimer.ElapsedMilliseconds)
        Assert-Patch08 ($copied.Status -ceq 'PASS') 'actual pristine copied work'
        $workBackend=[IO.Path]::Combine($copied.Destination,'backend','all','all.go')
        $workCommand=[IO.Path]::Combine($copied.Destination,'cmd','all','all.go')
        $srcBackend=[IO.Path]::Combine($sourceRoot,'backend','all','all.go')
        $srcCommand=[IO.Path]::Combine($sourceRoot,'cmd','all','all.go')
        $before=@(foreach ($registryPath in @($workBackend,$workCommand,$srcBackend,$srcCommand)) { Get-Sha256 -Path $registryPath })
        $common=@{Manifest=$profileManifest;WorkspaceRoot=$workspace;VerifiedCopy=$copied;VerifiedExtraction=$expanded;LabRoot=$lab;ProtectedRoots=@($protected)}
        foreach ($badRequest in @(
            @{Path=@($srcBackend,$workCommand);Block=@($backend,$command)},
            @{Path=@($sentinel,$workCommand);Block=@($backend,$command)},
            @{Path=@($workBackend,$workBackend);Block=@($backend,$backend)},
            @{Path=@($workBackend,$workCommand);Block=@($otherBackend,$command)},
            @{Path=@($workBackend,$workCommand);Block=@($backend,($command.Block+[char]10))},
            @{Path=@($workBackend);Block=@($backend)}
        )) {
            $denied=Replace-RegistryImportBlock @common @badRequest
            Assert-Patch08 ($denied.Status -ceq 'BLOCKED' -and $denied.Stage -ceq 'input' -and $denied.CommitAttempts -eq 0 -and $denied.PublishedCount -eq 0) 'actual preflight refusal before any write'
        }
        $undone=@(foreach ($registryPath in @($workBackend,$workCommand,$srcBackend,$srcCommand)) { Get-Sha256 -Path $registryPath })
        Assert-Patch08 (($before -join '|') -ceq ($undone -join '|')) 'rejected work untouched'
        # Shared CI runs individual scripts with a 120s bounded process.
        # Reserve time for post assertions; never begin a patch with a
        # depleted deadline. An ordinary invocation has its own bounded gate.
        $remaining=[int][Math]::Floor(105-$liveTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 60) { throw 'ACTUAL PATCH-08 BLOCKED: insufficient remaining acceptance deadline.' }
        $patched=Replace-RegistryImportBlock @common -Path @($workBackend,$workCommand) -Block @($backend,$command) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60 -ParserTimeoutSeconds 25 -TotalTimeoutSeconds $remaining
        $safe=[ordered]@{Status=$patched.Status;Stage=$patched.Stage;RequestedCount=$patched.RequestedCount;PublishedCount=$patched.PublishedCount;CommitAttempts=$patched.CommitAttempts;PartialOrUnknown=$patched.PartialOrUnknown;ElapsedMs=$liveTimer.ElapsedMilliseconds}
        Write-Output ('ACTUAL PATCH-08 OPERATION CHECKS: '+(ConvertTo-Json -InputObject $safe -Compress))
        Assert-Patch08 ($patched.Status -ceq 'PASS' -and $patched.Stage -ceq 'complete' -and $patched.PublishedCount -eq 2 -and $patched.CommitAttempts -eq 2 -and $patched.OnlyImportBlocksChanged -and $patched.OriginalUnchanged -and $patched.AtomicPerFile -and -not $patched.MultiFileTransaction -and -not $patched.PartialOrUnknown -and $patched.NoBuild -and $patched.DoNotBuild) 'actual exact pair scoped atomic replacement'
        $actualBackend=Read-Patch02ExactFile -Path $workBackend -ExpectedSHA256 $patched.Files[0].AfterSHA256 -ExpectedBytes $patched.Files[0].Bytes
        $actualCommand=Read-Patch02ExactFile -Path $workCommand -ExpectedSHA256 $patched.Files[1].AfterSHA256 -ExpectedBytes $patched.Files[1].Bytes
        Assert-Patch08 ($actualBackend.Text -ceq ($stockBackend.Prefix+$backend.Block+$stockBackend.Suffix) -and $actualCommand.Text -ceq ($stockCommand.Prefix+$command.Block+$stockCommand.Suffix) -and
            (Get-Sha256 -Path $srcBackend) -ceq $stockBackend.SHA256 -and (Get-Sha256 -Path $srcCommand) -ceq $stockCommand.SHA256 -and [IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged') 'actual byte-identical envelope and originals'
        Assert-Patch08 ($patched.Files[0].RelativePath -ceq 'backend/all/all.go' -and $patched.Files[0].ImportCount -eq 2 -and $patched.Files[0].Verified -and
            $patched.Files[1].RelativePath -ceq 'cmd/all/all.go' -and $patched.Files[1].ImportCount -eq 28 -and $patched.Files[1].Verified) 'actual Core registry AST verified'
        $repeated=Replace-RegistryImportBlock @common -Path @($workBackend,$workCommand) -Block @($backend,$command)
        Assert-Patch08 ($repeated.Status -ceq 'BLOCKED' -and $repeated.CommitAttempts -eq 0) 'already modified work cannot be repatched'
        $public=[ordered]@{Id=$patched.Id;Status=$patched.Status;Stage=$patched.Stage;Profile=$patched.Profile;Version=$patched.Version;SourceCommit=$patched.SourceCommit;AuthenticatedDigest=$patched.AuthenticatedDigest
            Files=$patched.Files;WorkDiff=$patched.WorkDiff;OnlyImportBlocksChanged=$true;OriginalUnchanged=$true;AtomicPerFile=$true;MultiFileTransaction=$false;NoBuild=$true;RuntimeVerified=$false}
        Write-Output ('ACTUAL PATCH-08 PASS: '+(ConvertTo-Json -InputObject $public -Depth 8 -Compress))
    } else { Write-Output 'LIVE SKIP: actual signed work replacement requires -Live or exact batch -073.' }
} finally {
    if ($created -and (Test-Path -LiteralPath $base -PathType Container)) { [IO.Directory]::Delete($base,$true) }
}
'PASS PATCH-08: thin atomic work registry replacement; actual proof separate as required.'
