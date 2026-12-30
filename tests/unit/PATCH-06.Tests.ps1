#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($functionName in @('Generate-BackendImportBlock','Read-ModuleManifest','Test-ModulePathsExist','Test-RegistryStructure','Read-RegistryImports')) {
    if (-not (Get-Command -Name $functionName -CommandType Function -ErrorAction SilentlyContinue)) { throw "Facade missing $functionName." }
}
function Assert-Patch06([bool]$Passed,[string]$Label) {
    if (-not $Passed) { throw "PATCH-06 assertion failed: $Label" }
}
function Expect-Patch06Refusal([object]$BadManifest) {
    $refused=$false
    $output=[Collections.Generic.List[object]]::new()
    try { Generate-BackendImportBlock -Manifest $BadManifest -WarningAction SilentlyContinue | ForEach-Object { $output.Add($_) } }
    catch { $refused=$true }
    Assert-Patch06 ($refused -and $output.Count -eq 0) 'invalid manifest must not return any partial code'
}
function Test-Patch06GeneratedAst([string]$Block,[string[]]$Expected,[string]$Path) {
    # This is a test-only fixture, not an edit to either original or work.
    $lf=[string][char]10
    $fixtureText='// Package all imports all the backends'+$lf+'package all'+$lf+$lf+$Block+$lf
    [IO.File]::WriteAllText($Path,$fixtureText,[Text.UTF8Encoding]::new($false,$true))
    $ast=Read-RegistryImports -Path $Path -TimeoutSeconds 25
    Assert-Patch06 ($ast.Package -ceq 'all' -and $ast.ImportDeclCount -eq 1 -and $ast.OtherDeclCount -eq 0 -and $ast.Imports.Count -eq $Expected.Count) 'generated Go declaration exact package/count'
    Assert-Patch06 ($ast.Comments.Count -eq 2 -and $ast.Comments[0].Text -ceq '// Package all imports all the backends' -and $ast.Comments[1].Text -ceq '// Active file systems') 'reviewed comments retained'
    for ($i=0;$i -lt $Expected.Count;$i++) {
        Assert-Patch06 ($ast.Imports[$i].Alias -ceq '_' -and $ast.Imports[$i].Path -ceq $Expected[$i]) 'generated Go exact sorted blank import'
    }
}
function Get-Patch06BlockHash([string]$Block) {
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.UTF8Encoding]::new($false,$true).GetBytes($Block))).ToLowerInvariant()
}
$core=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plus=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$lf=[string][char]10;$tab=[string][char]9
$corePaths=[string[]]@('github.com/rclone/rclone/backend/drive','github.com/rclone/rclone/backend/local')
$plusPaths=[string[]]@('github.com/rclone/rclone/backend/crypt','github.com/rclone/rclone/backend/drive','github.com/rclone/rclone/backend/local','github.com/rclone/rclone/backend/union')
$coreExpected='import ('+$lf+$tab+'// Active file systems'+$lf+$tab+'_ "github.com/rclone/rclone/backend/drive"'+$lf+$tab+'_ "github.com/rclone/rclone/backend/local"'+$lf+')'
$plusExpected='import ('+$lf+$tab+'// Active file systems'+$lf+$tab+'_ "github.com/rclone/rclone/backend/crypt"'+$lf+$tab+'_ "github.com/rclone/rclone/backend/drive"'+$lf+$tab+'_ "github.com/rclone/rclone/backend/local"'+$lf+$tab+'_ "github.com/rclone/rclone/backend/union"'+$lf+')'
$coreResult=Generate-BackendImportBlock -Manifest $core
$plusResult=Generate-BackendImportBlock -Manifest $plus
$coreBlock=$coreResult.Block;$plusBlock=$plusResult.Block
Assert-Patch06 ($coreBlock -is [string] -and $coreBlock -ceq $coreExpected -and $plusBlock -is [string] -and $plusBlock -ceq $plusExpected) 'exact text, profile selection, tab/LF/no trailing newline'
foreach ($result in @($coreResult,$plusResult)) {
    Assert-Patch06 ($result.Id -ceq 'PATCH-06' -and $result.Status -ceq 'PASS' -and $result.Stage -ceq 'complete' -and $result.Version -ceq 'v1.76.1' -and $result.RelativePath -ceq 'backend/all/all.go' -and
        $result.RegistrySha256 -ceq 'e059ee8a99fb77e9a7f8dfbe48a3baf8e2f183c7c81df53877179193a93dfd35' -and
        $result.BlockSha256 -ceq (Get-Patch06BlockHash -Block $result.Block) -and $result.SelectedCount -eq $result.ImportPaths.Count -and $result.ImportCount -eq $result.SelectedCount -and $result.ImportListSha256 -ceq (Get-Patch06BlockHash -Block (($result.ImportPaths -join [char]10)+[char]10)) -and $result.NoPatch -and $result.NoBuild -and -not $result.SourceVerified -and -not $result.RuntimeVerified) 'generation-only reference record'
}
Assert-Patch06 ($coreResult.Profile -ceq 'core' -and $coreResult.SelectedCount -eq 2 -and ($coreResult.ImportPaths -join '|') -ceq ($corePaths -join '|') -and $plusResult.Profile -ceq 'plus' -and $plusResult.SelectedCount -eq 4 -and ($plusResult.ImportPaths -join '|') -ceq ($plusPaths -join '|')) 'record exposes exact import lists and profile'
$reordered=[pscustomobject]@{profile='plus';backends=[string[]]@('union','local','drive','crypt');commands=[string[]]$plus.commands.Clone()}
Assert-Patch06 ((Generate-BackendImportBlock -Manifest $reordered).Block -ceq $plusBlock) 'deterministic ordinal sorting of unsorted input'
Assert-Patch06 (($reordered.backends -join ',') -ceq 'union,local,drive,crypt') 'renderer does not mutate caller manifest'
$optional=[ordered]@{profile='plus';backends=[string[]]@('local','drive');commands=[string[]]@('config','mount')}
Assert-Patch06 ((Generate-BackendImportBlock -Manifest $optional).Block -ceq $coreBlock) 'optional Plus crypt/union may both be omitted when cryptcheck not selected'
$layout=Get-Patch05PinnedLayout -Kind backend
Assert-Patch06 ($layout.Imports.Count -eq 70 -and $layout.SHA256 -ceq 'e059ee8a99fb77e9a7f8dfbe48a3baf8e2f183c7c81df53877179193a93dfd35' -and $coreBlock -cne $layout.Group -and $plusBlock -cne $layout.Group) 'stock is the 70-import pinned reference, never implicitly emitted'
foreach ($badManifest in @(
    $null,
    [pscustomobject]@{profile='stock';backends=[string[]]@('drive','local','s3');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local','drive');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local','Drive');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local',' drive ');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local','s3');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local','crypt');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='plus';backends=[string[]]@('drive','local','server');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='plus';backends=[string[]]@('drive','local','../cmd/serve');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='plus';backends=[string[]]@('drive','local','github.com/rclone/rclone/backend/crypt');commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='plus';backends=[string[]]@('drive','local',('crypt"'+[char]10+'_ "evil'));commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='plus';backends=[string[]]@('drive','local');commands=[string[]]@('config','mount','cryptcheck')},
    [pscustomobject]@{profile='plus';backends=[string[]]@('drive','local');commands=[string[]]@('config','mount','serve')},
    [pscustomobject]@{profile='core';backends='drive';commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='core';backends=[object[]]@('drive','local',123);commands=[string[]]@('config','mount')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local');commands=[string[]]@('config','mount');unexpected=$true}
)) { Expect-Patch06Refusal -BadManifest $badManifest }

$base=Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH06-'+[guid]::NewGuid().ToString('N'))
$created=$false
try {
    [void][IO.Directory]::CreateDirectory($base);$created=$true
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'must remain unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $fixtureDir=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/patch06')).FullName
    Test-Patch06GeneratedAst -Block $coreBlock -Expected $corePaths -Path (Join-Path $fixtureDir 'core.go')
    Test-Patch06GeneratedAst -Block $plusBlock -Expected $plusPaths -Path (Join-Path $fixtureDir 'plus.go')
    Write-Output 'FIXTURE PATCH-06 PASS: exact Core/Plus Go declaration, sorted blank imports, comments/format, optional policy, stock distinct, invalid/missing/duplicates/aliases/server/path/injection rejection, independent Go AST. No source proof from fixtures.'
    $isBatch=($env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-071(?:-|\z)')
    if ($Live -or $isBatch) {
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        Assert-Patch06 ($saved.Status -ceq 'PASS') 'accepted SRC-11 lock'
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        Assert-Patch06 ($download.Status -ceq 'PASS' -and $download.Length -eq $locked['sourceArchiveBytes']) 'exact official locked source download'
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        Assert-Patch06 ($expanded.Status -ceq 'PASS' -and $expanded.AuthenticatedDigest -ceq $locked['sha256']) 'actual signed source extraction'
        $modProof=Test-ModulePathsExist -Manifest @($core,$plus) -Source $sourceRoot -WorkspaceRoot $workspace -VerifiedExtraction $expanded -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 80
        Assert-Patch06 ($modProof.Status -ceq 'PASS' -and $modProof.Valid -and $modProof.Version -ceq $tag -and $modProof.AuthenticatedDigest -ceq $locked['sha256'] -and $modProof.Checked -eq 62 -and $modProof.Matched -eq 62 -and $modProof.BackendRegistrySha256 -ceq $layout.SHA256) 'actual MOD-08 both exact manifests'
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -Profile core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 40
        Assert-Patch06 ($copied.Status -ceq 'PASS') 'verified pristine work copy'
        $backendPath=Join-Path $copied.Destination 'backend/all/all.go';$cmdPath=Join-Path $copied.Destination 'cmd/all/all.go'
        $originalBackend=Join-Path $sourceRoot 'backend/all/all.go';$originalCmd=Join-Path $sourceRoot 'cmd/all/all.go'
        $before=@(foreach ($registryPath in @($backendPath,$cmdPath,$originalBackend,$originalCmd)) { Get-Sha256 -Path $registryPath })
        $structure=Test-RegistryStructure -Path $backendPath -WorkspaceRoot $workspace -VerifiedCopy $copied -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 35
        Assert-Patch06 ($structure.Status -ceq 'PASS' -and $structure.BothReviewed -and $structure.NoPatch -and $structure.NoBuild -and $structure.AuthenticatedDigest -ceq $locked['sha256'] -and $structure.SourceCommit -ceq $locked['commit'] -and $structure.Backend.RegistrySha256 -ceq $layout.SHA256 -and $structure.Backend.ImportCount -eq 70 -and $structure.Backend.ExactReviewedLayout) 'fresh actual PATCH-05 registry structure gate'
        $actualCoreResult=Generate-BackendImportBlock -Manifest $core
        $actualPlusResult=Generate-BackendImportBlock -Manifest $plus
        $actualCore=$actualCoreResult.Block;$actualPlus=$actualPlusResult.Block
        Assert-Patch06 ($actualCore -ceq $coreExpected -and $actualPlus -ceq $plusExpected) 'real verified source/profile generation'
        foreach ($record in @($actualCoreResult,$actualPlusResult)) {
            Assert-Patch06 ($record.SourceCommit -ceq $locked['commit'] -and $record.AuthenticatedDigest -ceq $locked['sha256'] -and
                $record.RegistrySha256 -ceq $structure.Backend.RegistrySha256 -and $record.EnvelopeSha256 -ceq $structure.Backend.EnvelopeSha256 -and $record.BlockSha256 -ceq (Get-Patch06BlockHash -Block $record.Block) -and
                $record.NoPatch -and $record.NoBuild -and -not $record.SourceVerified) 'generated record reference matches actual independent verification, no self-attestation'
        }
        Test-Patch06GeneratedAst -Block $actualCore -Expected $corePaths -Path (Join-Path $fixtureDir 'actual-core.go')
        Test-Patch06GeneratedAst -Block $actualPlus -Expected $plusPaths -Path (Join-Path $fixtureDir 'actual-plus.go')
        $after=@(foreach ($registryPath in @($backendPath,$cmdPath,$originalBackend,$originalCmd)) { Get-Sha256 -Path $registryPath })
        Assert-Patch06 (($before -join '|') -ceq ($after -join '|') -and [IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged') 'original/work registries and protected fixture unchanged'
        $record=[ordered]@{Version=$tag;SourceCommit=$locked['commit'];AuthenticatedDigest=$locked['sha256'];StockRegistrySHA256=$layout.SHA256;StockImportCount=70
            CoreImports=$corePaths;CoreBlockSHA256=Get-Patch06BlockHash -Block $actualCore
            PlusImports=$plusPaths;PlusBlockSHA256=Get-Patch06BlockHash -Block $actualPlus
            ModulePathChecks=$modProof.Matched;BothRegistriesReviewed=$true;SourceAndWorkUnchanged=$true;NoPatch=$true;NoBuild=$true}
        Write-Output ('ACTUAL PATCH-06 PASS: '+(ConvertTo-Json -InputObject $record -Depth 8 -Compress))
    } else { Write-Output 'LIVE SKIP: actual source/profile acceptance requires -Live or exact batch -071.' }
} finally {
    if ($created -and (Test-Path -LiteralPath $base -PathType Container)) { [IO.Directory]::Delete($base,$true) }
}
'PASS PATCH-06: deterministic backend import renderer; actual proof separate as required.'
