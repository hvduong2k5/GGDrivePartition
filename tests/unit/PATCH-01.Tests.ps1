#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if (-not $IsWindows) { throw 'PATCH-01 requires Windows fixed-local lab.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($command in @('Locate-BackendRegistry','Get-Patch01RegistryObservation','Copy-SourceToWorkDirectory','Expand-SourceArchive','Get-Sha256')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Rejected([scriptblock]$Action,[string]$Label) {
    $failed=$false
    try { $null=& $Action } catch {$failed=$true}
    Assert-Case $failed $Label
}
function New-Patch01Fixture([string]$Root,[string]$Text) {
    $allDirectory=[IO.Directory]::CreateDirectory((Join-Path $Root 'backend/all')).FullName
    $filePath=Join-Path $allDirectory 'all.go'
    [IO.File]::WriteAllText($filePath,$Text,[Text.UTF8Encoding]::new($false))
    return $filePath
}
function Get-FixtureRegistry([string]$Root,[string]$Digest) {
    return Get-Patch01RegistryObservation -Root $Root -ExpectedDigest $Digest -Timer ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10
}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH01-'+[guid]::NewGuid().ToString('N')))).FullName
$linkPath=$null
try {
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $protectedRegistry=New-Patch01Fixture -Root $protected -Text "package all`n"
    $protectedDigest=Get-Sha256 -Path $protectedRegistry
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $fixtureRoot=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/patch01')).FullName
    $validRoot=Join-Path $fixtureRoot 'valid'
    $validPath=New-Patch01Fixture -Root $validRoot -Text "// fixture registry`npackage all`n"
    $fixtureDigest=Get-Sha256 -Path $validPath
    $result=Get-FixtureRegistry -Root $validRoot -Digest $fixtureDigest
    Assert-Case ($result.Path -ceq $validPath -and $result.RegistrySha256 -ceq $fixtureDigest -and $result.PackageName -ceq 'all') 'exact fixture registry'
    Assert-Case ((Get-Sha256 -Path $validPath) -ceq $fixtureDigest) 'read-only fixture'
    Assert-Rejected { Get-FixtureRegistry -Root $validRoot -Digest ('a'*64) } 'changed digest blocked'
    foreach ($variant in @('missing','renamed','case','extra','wrong-package','directory')) {
        $variantRoot=Join-Path $fixtureRoot $variant
        $variantPath=New-Patch01Fixture -Root $variantRoot -Text "// fixture registry`npackage all`n"
        $wanted=$fixtureDigest
        switch ($variant) {
            'missing' { [IO.File]::Delete($variantPath) }
            'renamed' { [IO.File]::Move($variantPath,(Join-Path (Split-Path $variantPath -Parent) 'registry.go')) }
            'case' {
                $temporaryName=Join-Path (Split-Path $variantPath -Parent) 'tmp.go'
                [IO.File]::Move($variantPath,$temporaryName)
                [IO.File]::Move($temporaryName,(Join-Path (Split-Path $variantPath -Parent) 'ALL.go'))
            }
            'extra' { [IO.File]::WriteAllText((Join-Path (Split-Path $variantPath -Parent) 'extra.go'),"package all`n") }
            'wrong-package' { [IO.File]::WriteAllText($variantPath,"package changed`n");$wanted=Get-Sha256 -Path $variantPath }
            'directory' { [IO.File]::Delete($variantPath);$null=[IO.Directory]::CreateDirectory($variantPath) }
        }
        Assert-Rejected { Get-FixtureRegistry -Root $variantRoot -Digest $wanted } "blocked registry variant $variant"
    }
    $junctionRoot=[IO.Directory]::CreateDirectory((Join-Path $fixtureRoot 'junction')).FullName
    $linkPath=Join-Path $junctionRoot 'backend'
    $null=New-Item -ItemType Junction -Path $linkPath -Target (Join-Path $protected 'backend') -ErrorAction Stop
    Assert-Rejected { Get-FixtureRegistry -Root $junctionRoot -Digest $protectedDigest } 'junction target outside root blocked'
    [IO.Directory]::Delete($linkPath);$linkPath=$null
    $hardRoot=Join-Path $fixtureRoot 'hardlink'
    $hardPath=New-Patch01Fixture -Root $hardRoot -Text 'temporary'
    [IO.File]::Delete($hardPath)
    $null=New-Item -ItemType HardLink -Path $hardPath -Target $protectedRegistry -ErrorAction Stop
    Assert-Rejected { Get-FixtureRegistry -Root $hardRoot -Digest $protectedDigest } 'hardlink rejected before potential downstream edit'
    [IO.File]::Delete($hardPath)
    Assert-Case ((Get-Sha256 -Path $protectedRegistry) -ceq $protectedDigest) 'protected fixture unchanged'
    Assert-Rejected { Locate-BackendRegistry -Source $validRoot -WorkspaceRoot $workspace -VerifiedCopy $null -LabRoot $lab -ProtectedRoots @($protected) } 'no authenticated receipt'
    $badReceipt=[pscustomobject]@{Id='SRC-12';Status='BLOCKED';Stage='copy'}
    Assert-Rejected { Locate-BackendRegistry -Source $validRoot -WorkspaceRoot $workspace -VerifiedCopy $badReceipt -LabRoot $lab -ProtectedRoots @($protected) } 'incomplete/blocked receipt'
    Write-Output 'PATCH-01 FIXTURES PASS: exact location; missing/renamed/case/extra/package/digest/directory/junction/hardlink/receipt rejected; protected data unchanged.'

    $branch=$env:GITHUB_HEAD_REF
    $batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-066(?:-|\z)'
    if ($Live -or $batchLive) {
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        if ($saved.Status -cne 'PASS') { throw 'ACTUAL PATCH-01 BLOCKED: accepted lock creation failed.' }
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.Length -ne $locked['sourceArchiveBytes']) { throw 'ACTUAL PATCH-01 BLOCKED: locked download failed.' }
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $locked['sha256']) { throw 'ACTUAL PATCH-01 BLOCKED: signed extraction failed.' }
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        if ($copied.Status -cne 'PASS' -or $copied.Stage -cne 'complete' -or $copied.AuthenticatedDigest -cne $locked['sha256'] -or
            $copied.Source -cne $sourceRoot -or $copied.Destination -cne (Join-Path $workspace "work/core/$tag")) { throw 'ACTUAL PATCH-01 BLOCKED: fresh verified private copy failed.' }
        $workRegistry=[IO.Path]::Combine($copied.Destination,'backend','all','all.go')
        $originalRegistry=[IO.Path]::Combine($sourceRoot,'backend','all','all.go')
        $workBefore=Get-Sha256 -Path $workRegistry
        $originalBefore=Get-Sha256 -Path $originalRegistry
        $located=Locate-BackendRegistry -Source $copied.Destination -WorkspaceRoot $workspace -VerifiedCopy $copied -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 30
        Assert-Case ($located.Id -ceq 'PATCH-01' -and $located.Status -ceq 'PASS' -and $located.Path -ceq $workRegistry -and
            $located.RelativePath -ceq 'backend/all/all.go' -and $located.RegistrySha256 -ceq 'e059ee8a99fb77e9a7f8dfbe48a3baf8e2f183c7c81df53877179193a93dfd35' -and
            $located.AuthenticatedDigest -ceq $locked['sha256'] -and $located.NoPatch -and $located.RegistrySha256 -ceq $workBefore -and
            $workBefore -ceq $originalBefore -and (Get-Sha256 -Path $workRegistry) -ceq $workBefore -and
            (Get-Sha256 -Path $originalRegistry) -ceq $originalBefore) 'actual exact registry, unchanged original and copy'
        Assert-Rejected { Locate-BackendRegistry -Source $sourceRoot -WorkspaceRoot $workspace -VerifiedCopy $copied -LabRoot $lab -ProtectedRoots @($protected) } 'immutable upstream is never editable source'
        Assert-Rejected { Locate-BackendRegistry -Source '\\example.invalid\share' -WorkspaceRoot $workspace -VerifiedCopy $copied -LabRoot $lab -ProtectedRoots @($protected) } 'UNC refusal before remote access'
        Assert-Case ((Get-Sha256 -Path $protectedRegistry) -ceq $protectedDigest) 'protected fixture unchanged after actual location'
        $public=[ordered]@{Id=$located.Id;Status=$located.Status;Profile=$located.Profile;Version=$located.Version;RelativePath=$located.RelativePath;SourceCommit=$located.SourceCommit
            AuthenticatedDigest=$located.AuthenticatedDigest;RegistrySha256=$located.RegistrySha256;Bytes=$located.Bytes;PackageName=$located.PackageName
            WorkContentHash=$copied.DestinationContentHash;OriginalEqualsWork=$true;BeforeAfterUnchanged=$true;NoPatch=$true;NoBuild=$true}
        Write-Output ('ACTUAL PATCH-01 PASS: '+(ConvertTo-Json -InputObject $public -Compress))
    } else { Write-Output 'LIVE SKIP: actual authenticated registry location requires -Live or batch -066.' }
} finally {
    if ($null -ne $linkPath -and [IO.Directory]::Exists($linkPath)) { [IO.Directory]::Delete($linkPath) }
    [IO.Directory]::Delete($base,$true)
}
Write-Output 'PASS PATCH-01: exact read-only backend registry location; actual proof separate as required.'
