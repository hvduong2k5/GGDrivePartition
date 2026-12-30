#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($command in @('Generate-CommandImportBlock','Get-Patch05PinnedLayout','Read-ModuleManifest','Test-ModulePathsExist','Test-RegistryStructure','Read-RegistryImports')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Rejected([scriptblock]$Action,[string]$Label) {
    $failed=$false
    try { $null=& $Action } catch {$failed=$true}
    Assert-Case $failed $Label
}
function Copy-FixtureObject([object]$Object) { ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Object -Depth 20) -Depth 20 }
function Assert-Patch07RegistryRecord {
    param([object]$Record,[object]$Layout)
    Assert-Patch07Fields -Record $Record -Required @('Package','ImportCount','ImportDeclCount','OtherDeclCount','CommentCount','BlankImportsOnly','BuildConstraints','ExactReviewedLayout',
        'RegistrySha256','Bytes','ImportListSha256','EnvelopeSha256','DeclStartOffset','DeclEndOffset')
    $lf=[string][char]10
    if ($Record.Package -cne 'all' -or $Record.ImportCount -ne $Layout.Imports.Count -or $Record.ImportDeclCount -ne 1 -or
        $Record.OtherDeclCount -ne 0 -or $Record.CommentCount -ne 2 -or
        $Record.BlankImportsOnly -isnot [bool] -or -not $Record.BlankImportsOnly -or
        $Record.BuildConstraints -isnot [bool] -or $Record.BuildConstraints -or
        $Record.ExactReviewedLayout -isnot [bool] -or -not $Record.ExactReviewedLayout -or
        $Record.RegistrySha256 -cne $Layout.SHA256 -or $Record.Bytes -ne $Layout.Bytes -or
        $Record.ImportListSha256 -cne (Get-Patch07Sha256 -Text (($Layout.Imports -join $lf)+$lf)) -or
        $Record.EnvelopeSha256 -cne (Get-Patch07Sha256 -Text ($Layout.Prefix+$Layout.Suffix)) -or
        $Record.DeclStartOffset -ne ([Text.Encoding]::UTF8.GetByteCount($Layout.Prefix)) -or
        $Record.DeclEndOffset -ne ([Text.Encoding]::UTF8.GetByteCount($Layout.Prefix+$Layout.Group))) { throw 'Pristine registry structural evidence disagrees with reviewed upstream bytes.' }
}
function Assert-Patch07ModuleMatches {
    param([object]$Manifest,[object]$Proof,[object]$BackendLayout,[object]$CommandLayout)
    Assert-Patch07Fields -Record $Proof -Required @('Id','Status','Valid','Reason','Version','AuthenticatedDigest','BackendRegistrySha256','CommandRegistrySha256',
        'Profiles','Checked','Matched','RuntimeVerified')
    if ($Proof.Id -cne 'MOD-08' -or $Proof.Status -cne 'PASS' -or $Proof.Valid -isnot [bool] -or -not $Proof.Valid -or
        $Proof.Reason -cne 'AllSelectedPathsExist' -or $Proof.Version -cne 'v1.76.1' -or
        $Proof.AuthenticatedDigest -cne '94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2' -or
        $Proof.BackendRegistrySha256 -cne $BackendLayout.SHA256 -or $Proof.CommandRegistrySha256 -cne $CommandLayout.SHA256 -or
        $Proof.RuntimeVerified -isnot [bool] -or $Proof.RuntimeVerified -or $Proof.Profiles -isnot [array] -or
        $Proof.Profiles.Count -lt 1 -or $Proof.Profiles.Count -gt 2 -or $Proof.Checked -lt 1 -or $Proof.Checked -gt 64 -or $Proof.Matched -ne $Proof.Checked) { throw 'Accepted MOD-08 exact matched source proof required.' }
    $seenProfiles=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $selectedProof=$null;$total=0
    foreach ($oneProof in $Proof.Profiles) {
        Assert-Patch07Fields -Record $oneProof -Required @('Profile','Status','Valid','Reason','Checked','Matched','Missing','Changed')
        if ($oneProof.Profile -isnot [string] -or $oneProof.Profile -cnotin @('core','plus') -or -not $seenProfiles.Add($oneProof.Profile) -or
            $oneProof.Status -cne 'PASS' -or $oneProof.Valid -isnot [bool] -or -not $oneProof.Valid -or
            $oneProof.Reason -cne 'AllSelectedPathsExist' -or
            $oneProof.Missing -isnot [array] -or $oneProof.Missing.Count -ne 0 -or
            $oneProof.Changed -isnot [array] -or $oneProof.Changed.Count -ne 0 -or
            $oneProof.Matched -isnot [array] -or $oneProof.Matched.Count -lt 1 -or $oneProof.Matched.Count -gt 33 -or
            $oneProof.Checked -ne $oneProof.Matched.Count) { throw 'Invalid MOD-08 profile proof.' }
        $total+=$oneProof.Checked
        if ($oneProof.Profile -ceq $Manifest.profile) { $selectedProof=$oneProof }
    }
    if ($total -ne $Proof.Checked -or $null -eq $selectedProof) { throw 'MOD-08 proof does not cover requested profile.' }
    $expected=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach ($kind in @('backend','cmd')) {
        $names=if ($kind -ceq 'backend') {$Manifest.backends} else {$Manifest.commands}
        $layout=if ($kind -ceq 'backend') {$BackendLayout} else {$CommandLayout}
        foreach ($name in $names) {
            $relative="$kind/$name";$path="github.com/rclone/rclone/$relative"
            if ($layout.Imports -cnotcontains $path) { throw 'Selected module not in exact reviewed upstream registry.' }
            $expected.Add($relative,$kind)
        }
    }
    $seenPaths=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($matchRecord in $selectedProof.Matched) {
        Assert-Patch07Fields -Record $matchRecord -Required @('Module','Kind','RelativePath','ImportPath','Reason')
        if ($matchRecord.RelativePath -isnot [string] -or -not $expected.ContainsKey($matchRecord.RelativePath) -or
            -not $seenPaths.Add($matchRecord.RelativePath) -or $matchRecord.Kind -cne $expected[$matchRecord.RelativePath] -or
            $matchRecord.Module -cne $matchRecord.RelativePath.Substring($matchRecord.Kind.Length+1) -or
            $matchRecord.ImportPath -cne ('github.com/rclone/rclone/'+$matchRecord.RelativePath) -or
            $matchRecord.Reason -cne 'ExactRegistryAndPackagePath') { throw 'Manifest and exact MOD-08 module proof differ.' }
    }
    if ($expected.Count -ne $seenPaths.Count -or $selectedProof.Checked -ne $expected.Count) { throw 'Incomplete or extra manifest module proof.' }
}
function Assert-Block([object]$Result,[object]$Manifest,[string]$Lab,[object]$Layout) {
    $expected=[Collections.Generic.List[string]]::new()
    $expected.Add('github.com/rclone/rclone/cmd')
    foreach ($name in $Manifest.commands) { $expected.Add('github.com/rclone/rclone/cmd/'+$name) }
    $expected.Sort([StringComparer]::Ordinal)
    Assert-Case ($Result.Id -ceq 'PATCH-07' -and $Result.Status -ceq 'PASS' -and $Result.Profile -ceq $Manifest.profile -and
        $Result.RelativePath -ceq 'cmd/all/all.go' -and $Result.SelectedCount -eq $Manifest.commands.Count -and $Result.ImportCount -eq ($Manifest.commands.Count+1) -and
        ($Result.ImportPaths -join '|') -ceq ($expected -join '|') -and $Result.BlockSha256 -ceq (Get-Patch07Sha256 -Text $Result.Block) -and
        $Result.RegistrySha256 -ceq $Layout.SHA256 -and $Result.NoPatch -and $Result.NoBuild -and -not $Result.SourceVerified -and -not $Result.RuntimeVerified) 'exact deterministic selected import metadata'
    Assert-Case ($Result.Block.StartsWith('import ('+[char]10+[char]9+'// Active commands'+[char]10,[StringComparison]::Ordinal) -and
        $Result.Block.EndsWith(([string][char]10+')'),[StringComparison]::Ordinal) -and $Result.Block.IndexOf([char]13) -lt 0) 'reviewed comment, LF/tab Go declaration and no final LF'
    foreach ($forbidden in @('sync','bisync','purge','selfupdate','serve','rcd')) {
        Assert-Case ($Result.ImportPaths -cnotcontains "github.com/rclone/rclone/cmd/$forbidden") 'forbidden command absent'
    }
    # Parse generated text only using accepted local stdlib AST helper in a
    # dedicated fixture file. No upstream modifications or Go build.
    $fixturePath=Join-Path $Lab ('generated-'+$Manifest.profile+'.go')
    [IO.File]::WriteAllText($fixturePath,($Layout.Prefix+$Result.Block+$Layout.Suffix),[Text.UTF8Encoding]::new($false))
    $ast=Read-RegistryImports -Path $fixturePath -TimeoutSeconds 15
    $actualPaths=@($ast.Imports | ForEach-Object {$_.Path})
    Assert-Case ($ast.Package -ceq 'all' -and $ast.ImportDeclCount -eq 1 -and $ast.OtherDeclCount -eq 0 -and
        @($ast.Imports | Where-Object {$_.Alias -cne '_'}).Count -eq 0 -and ($actualPaths -join '|') -ceq ($expected -join '|')) 'Go AST exact blank import paths'
}
$coreManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plusManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$backendLayout=Get-Patch05PinnedLayout -Kind backend
$commandLayout=Get-Patch05PinnedLayout -Kind cmd
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH07-'+[guid]::NewGuid().ToString('N')))).FullName
try {
    $fixtureDir=[IO.Directory]::CreateDirectory((Join-Path $base 'generated-fixtures')).FullName
    $coreResult=Generate-CommandImportBlock -Manifest $coreManifest
    $plusResult=Generate-CommandImportBlock -Manifest $plusManifest
    Assert-Block -Result $coreResult -Manifest $coreManifest -Lab $fixtureDir -Layout $commandLayout
    Assert-Block -Result $plusResult -Manifest $plusManifest -Lab $fixtureDir -Layout $commandLayout
    Assert-Case ($coreResult.ImportCount -eq 28 -and $plusResult.ImportCount -eq 30 -and $coreResult.ImportPaths -cnotcontains 'github.com/rclone/rclone/cmd/cryptcheck' -and
        $plusResult.ImportPaths -ccontains 'github.com/rclone/rclone/cmd/cryptcheck' -and $plusResult.ImportPaths -ccontains 'github.com/rclone/rclone/cmd/dedupe') 'Core 27 selected+root, Plus 29 selected+root'
    $reordered=Copy-FixtureObject -Object $plusManifest
    [array]::Reverse($reordered.commands)
    $repeat=Generate-CommandImportBlock -Manifest $reordered
    Assert-Case ($repeat.Block -ceq $plusResult.Block -and $repeat.BlockSha256 -ceq $plusResult.BlockSha256) 'selection order independent'
    foreach ($bad in @('sync','bisync','purge','selfupdate','serve','rcd','Mount','../mount','mount','mount"','')) {
        $badManifest=Copy-FixtureObject -Object $coreManifest
        $badManifest.commands+=@($bad)
        Assert-Rejected { Generate-CommandImportBlock -Manifest $badManifest } 'forbidden, case alias, duplicate, unknown, malformed'
    }
    foreach ($required in @('mount','cmount','config')) {
        $badManifest=Copy-FixtureObject -Object $coreManifest
        $badManifest.commands=@($badManifest.commands | Where-Object {$_ -cne $required})
        Assert-Rejected { Generate-CommandImportBlock -Manifest $badManifest } 'missing required mount/config'
    }
    $alternate=Copy-FixtureObject -Object $coreManifest
    $alternate.commands=@($alternate.commands | Where-Object {$_ -cne 'cat'})
    $alternateResult=Generate-CommandImportBlock -Manifest $alternate
    Assert-Case ($alternateResult.ImportPaths -cnotcontains 'github.com/rclone/rclone/cmd/cat' -and $alternateResult.ImportCount -eq 27) 'valid optional selection not silently restored'
    Write-Output 'PATCH-07 FIXTURES PASS: pure deterministic Core/Plus blank imports with root/mount/cmount/config, Go AST; forbidden/duplicate/alias/missing refusals; optional-selection semantics.'

    $branch=$env:GITHUB_HEAD_REF
    $batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-072(?:-|\z)'
    if ($Live -or $batchLive) {
        if (-not $IsWindows) { throw 'ACTUAL PATCH-07 BLOCKED: Windows fixed-local lab required.' }
        $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
        $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
        $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
        $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        if ($saved.Status -cne 'PASS') { throw 'ACTUAL PATCH-07 BLOCKED: accepted lock failed.' }
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.Length -ne $locked['sourceArchiveBytes']) { throw 'ACTUAL PATCH-07 BLOCKED: locked download failed.' }
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $locked['sha256']) { throw 'ACTUAL PATCH-07 BLOCKED: signed extraction failed.' }
        $modProof=Test-ModulePathsExist -Manifest @($coreManifest,$plusManifest) -Source $sourceRoot -WorkspaceRoot $workspace -VerifiedExtraction $expanded -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 60
        if ($modProof.Status -cne 'PASS' -or $modProof.Checked -ne 62 -or $modProof.Matched -ne 62) { throw 'ACTUAL PATCH-07 BLOCKED: actual selected path validation failed.' }
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 40
        if ($copied.Status -cne 'PASS') { throw 'ACTUAL PATCH-07 BLOCKED: fresh verified copy failed.' }
        $workBackend=[IO.Path]::Combine($copied.Destination,'backend','all','all.go')
        $workCommand=[IO.Path]::Combine($copied.Destination,'cmd','all','all.go')
        $originalBackend=[IO.Path]::Combine($sourceRoot,'backend','all','all.go')
        $originalCommand=[IO.Path]::Combine($sourceRoot,'cmd','all','all.go')
        $paths=@($workBackend,$workCommand,$originalBackend,$originalCommand)
        $before=@(foreach ($registryPath in $paths) {Get-Sha256 -Path $registryPath})
        $structure=Test-RegistryStructure -Path $workCommand -WorkspaceRoot $workspace -VerifiedCopy $copied -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 25
        Assert-Patch07Fields -Record $structure -Required @('Id','Status','Stage','Version','SourceCommit','AuthenticatedDigest','Backend','Command','BothReviewed','NoPatch','NoBuild','Reason')
        Assert-Case ($structure.Id -ceq 'PATCH-05' -and $structure.Status -ceq 'PASS' -and $structure.Stage -ceq 'complete' -and
            $structure.Version -ceq $tag -and $structure.SourceCommit -ceq $locked['commit'] -and $structure.AuthenticatedDigest -ceq $locked['sha256'] -and
            $structure.BothReviewed -and $structure.NoPatch -and $structure.NoBuild -and $null -eq $structure.Reason) 'actual successful pristine registry structure'
        Assert-Patch07RegistryRecord -Record $structure.Backend -Layout $backendLayout
        Assert-Patch07RegistryRecord -Record $structure.Command -Layout $commandLayout
        Assert-Patch07ModuleMatches -Manifest $coreManifest -Proof $modProof -BackendLayout $backendLayout -CommandLayout $commandLayout
        Assert-Patch07ModuleMatches -Manifest $plusManifest -Proof $modProof -BackendLayout $backendLayout -CommandLayout $commandLayout
        $actualCore=Generate-CommandImportBlock -Manifest $coreManifest
        $actualPlus=Generate-CommandImportBlock -Manifest $plusManifest
        Assert-Block -Result $actualCore -Manifest $coreManifest -Lab $fixtureDir -Layout $commandLayout
        Assert-Block -Result $actualPlus -Manifest $plusManifest -Lab $fixtureDir -Layout $commandLayout
        $after=@(foreach ($registryPath in $paths) {Get-Sha256 -Path $registryPath})
        Assert-Case (($before -join '|') -ceq ($after -join '|') -and [IO.File]::ReadAllText($sentinel) -ceq 'unchanged' -and
            $actualCore.BlockSha256 -ceq $coreResult.BlockSha256 -and $actualPlus.BlockSha256 -ceq $plusResult.BlockSha256 -and
            $actualCore.AuthenticatedDigest -ceq $locked['sha256'] -and $actualPlus.SourceCommit -ceq $locked['commit']) 'actual validated source, profile and original/work unchanged'
        $public=[ordered]@{Id='PATCH-07';Status='PASS';Version=$tag;Commit=$locked['commit'];AuthenticatedDigest=$locked['sha256']
            RegistrySha256=$actualCore.RegistrySha256;CoreSelected=$actualCore.SelectedCount;CoreImports=$actualCore.ImportCount;CoreBlockSHA256=$actualCore.BlockSha256
            PlusSelected=$actualPlus.SelectedCount;PlusImports=$actualPlus.ImportCount;PlusBlockSHA256=$actualPlus.BlockSha256
            RootImport=$true;MountCmountConfig=$true;ForbiddenAbsent=$true;Mod08Matches=$modProof.Matched;Patch05BothReviewed=$structure.BothReviewed
            OriginalAndWorkUnchanged=$true;NoPatch=$true;NoBuild=$true;RuntimeVerified=$false}
        Write-Output ('ACTUAL PATCH-07 PASS: '+(ConvertTo-Json -InputObject $public -Compress))
    } else { Write-Output 'LIVE SKIP: actual signed-source inputs require -Live or batch -072.' }
} finally {
    [IO.Directory]::Delete($base,$true)
}
Write-Output 'PASS PATCH-07: deterministic Go import text only; actual proof separate as required.'
