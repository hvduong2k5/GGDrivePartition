#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if (-not $IsWindows) { throw 'MOD-06 fixture validation requires Windows.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($command in @('Read-GoPackageDeclaration','Read-RegistryImports','Test-PathWithinWorkspace','Find-UpstreamBackendPackages','Get-Mod06BackendInventory','Get-Sha256','Test-WorkspaceIsolation','New-Workspace','Expand-SourceArchive','Invoke-RcloneReleasePage','Select-StableRelease','Get-SourceDownloadUrl','Download-SourceArchive')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Prepare facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Rejected([scriptblock]$Action,[string]$Label) {
    $threw=$false
    try { $null=& $Action } catch {$threw=$true}
    Assert-Case $threw $Label
}
function New-FixtureText([string]$FilePath,[string]$Content) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($FilePath))
    [IO.File]::WriteAllText($FilePath,$Content,[Text.UTF8Encoding]::new($false))
}
$totalTimer=[Diagnostics.Stopwatch]::StartNew()
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('mod06-'+[Guid]::NewGuid().ToString('N')))).FullName
$junction=$null
try {
    $sourceRoot=[IO.Directory]::CreateDirectory((Join-Path $fixture 'synthetic source')).FullName
    New-FixtureText (Join-Path $sourceRoot 'go.mod') "module github.com/rclone/rclone`ngo 1.22`n"
    $registryPath=Join-Path $sourceRoot 'backend/all/all.go'
    $regLines=@('package all','import (')
    foreach ($moduleName in @('drive','local','crypt','union','other')) {
        $regLines+=(' _ "github.com/rclone/rclone/backend/'+$moduleName+'"')
        New-FixtureText (Join-Path $sourceRoot "backend/$moduleName/backend.go") ("// synthetic package"+[Environment]::NewLine+"package $moduleName"+[Environment]::NewLine)
    }
    $regLines+=')'
    $registryText=$regLines -join [Environment]::NewLine
    New-FixtureText $registryPath ($registryText+[Environment]::NewLine)
    New-FixtureText (Join-Path $sourceRoot 'backend/drive/other_linux.go') "package drive`n"
    New-FixtureText (Join-Path $sourceRoot 'backend/drive/drive_test.go') "package drive_test`n"
    New-FixtureText (Join-Path $sourceRoot 'backend/drive/helper/helper.go') "package helper`n"
    New-FixtureText (Join-Path $sourceRoot 'backend/testdata/invalid.go') 'not Go source; testdata excluded'
    $before=Get-FileHash -LiteralPath $registryPath -Algorithm SHA256
    $result=Get-Mod06BackendInventory -Source $sourceRoot -WorkspaceRoot $fixture
    Assert-Case ($result.RegistryImports.Count -eq 5 -and $result.GoFileCount -eq 8) 'all imports and non-test source files inventoried'
    Assert-Case (($result.CoreBackends -join ',') -ceq 'drive,local' -and ($result.OptionalPlusBackends -join ',') -ceq 'crypt,union') 'exact core and plus candidates'
    $helper=@($result.Packages | Where-Object RelativePath -CEQ 'backend/drive/helper')
    $other=@($result.Packages | Where-Object RelativePath -CEQ 'backend/other')
    Assert-Case ($helper.Count -eq 1 -and -not $helper[0].RegistryImported -and $other.Count -eq 1 -and $other[0].Role -ceq 'backend') 'registered backend distinguished from helper'
    Assert-Case ((Get-FileHash -LiteralPath $registryPath -Algorithm SHA256).Hash -ceq $before.Hash) 'registry unchanged'
    Assert-Rejected { Get-Mod06BackendInventory -Source $fixture -WorkspaceRoot $fixture } 'workspace root not an extracted source descendant'
    Assert-Rejected { Find-UpstreamBackendPackages -Source $sourceRoot -WorkspaceRoot $fixture -VerifiedExtraction ([pscustomobject]@{Status='PASS'}) -LabRoot $fixture -ProtectedRoots @((Join-Path $fixture 'unrelated')) } 'unverified synthetic root cannot yield production PASS'
    $badReceipt=[pscustomobject]@{Id='SRC-08';Status='PASS';Stage='complete';Diagnostic=$null;Reason=$null;Version='v1.76.1';
        Archive='rclone-v1.76.1.tar.gz';Destination=$sourceRoot;AuthenticatedDigest=('a'*64);Files=8;Directories=5;Bytes=1024}
    Assert-Rejected { Find-UpstreamBackendPackages -Source $sourceRoot -WorkspaceRoot $fixture -VerifiedExtraction $badReceipt -LabRoot $fixture -ProtectedRoots @((Join-Path $fixture 'unrelated')) } 'well-shaped receipt cannot authorize unrelated fixture path'
    New-FixtureText $registryPath ($registryText.Replace('backend/union','backend/notpresent')+[Environment]::NewLine)
    Assert-Rejected { Get-Mod06BackendInventory -Source $sourceRoot -WorkspaceRoot $fixture } 'registered import missing package'
    New-FixtureText $registryPath ($registryText+[Environment]::NewLine)
    $junction=Join-Path $sourceRoot 'backend/linked'
    $null=New-Item -ItemType Junction -Path $junction -Target (Join-Path $sourceRoot 'backend/drive')
    Assert-Rejected { Get-Mod06BackendInventory -Source $sourceRoot -WorkspaceRoot $fixture } 'reparse rejected without following target'
    [IO.Directory]::Delete($junction);$junction=$null
    New-FixtureText (Join-Path $sourceRoot 'backend/crypt/backend.go') "package mismatch`n"
    Assert-Rejected { Get-Mod06BackendInventory -Source $sourceRoot -WorkspaceRoot $fixture } 'required package identity mismatch'
    Write-Output 'MOD-06 FIXTURES PASS: read-only synthetic inventory and rejected unverified receipt; not official source proof.'
    $branch=[string]$env:GITHUB_HEAD_REF
    $batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-063(?:-|\z)'
    if ($Live -or $batchLive) {
        # No substitute source tree or fabricated extraction result. The public
        # functions authenticate and expand a genuine release in a fresh lab.
        $remaining=[int][Math]::Floor(112-$totalTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 55) { throw 'BLOCKED: not enough test budget for actual source proof.' }
        $labRoot=[IO.Directory]::CreateDirectory((Join-Path $fixture 'private-lab')).FullName
        $protectedRoot=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected-fixture')).FullName
        $sentinel=Join-Path $protectedRoot 'sentinel.txt'
        [IO.File]::WriteAllText($sentinel,'must remain unchanged')
        $workspace=New-Workspace -Root (Join-Path $labRoot 'workspace')
        $downloads=[IO.Directory]::CreateDirectory((Join-Path $workspace 'upstream/downloads')).FullName
        $tag='v1.76.1';$assetName="rclone-$tag.tar.gz"
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $asset=@($selected.assets | Where-Object name -ceq $assetName)
        if ($asset.Count -ne 1 -or $asset[0].size -ne 17326632) { throw 'BLOCKED: pinned official archive metadata changed.' }
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $remaining=[int][Math]::Floor(112-$totalTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 48) { throw 'BLOCKED: insufficient budget for authenticated download/extraction/scan.' }
        $downloadTimeout=[Math]::Min(30,[Math]::Max(10,$remaining-38))
        $download=Download-SourceArchive -Url $url -Path (Join-Path $downloads $assetName) -MetadataPath $snapshot -TimeoutSeconds $downloadTimeout -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.HashVerified -or $download.Length -ne $asset[0].size) {
            throw 'BLOCKED: official archive download incomplete; no scan.'
        }
        $destination=Join-Path $workspace "upstream/$tag"
        $remaining=[int][Math]::Floor(112-$totalTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 32) { throw 'BLOCKED: insufficient budget for fresh signature and inventory.' }
        $extractTimeout=[Math]::Min(40,[Math]::Max(10,$remaining-22))
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $destination -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds $extractTimeout
        if ($expanded.Status -cne 'PASS' -or $expanded.Stage -cne 'complete' -or $expanded.Destination -cne $destination -or
            $expanded.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z' -or $expanded.Files -le 1000) { throw 'BLOCKED: signed extraction unavailable.' }
        $remaining=[int][Math]::Floor(112-$totalTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 10) { throw 'BLOCKED: insufficient budget for actual source inventory.' }
        $actual=Find-UpstreamBackendPackages -Source $expanded.Destination -WorkspaceRoot $workspace -VerifiedExtraction $expanded -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -TimeoutSeconds ([Math]::Min(40,$remaining))
        Assert-Case ($actual.Version -ceq $tag -and $actual.AuthenticatedDigest -ceq $expanded.AuthenticatedDigest -and
            $actual.RegistrySha256 -cmatch '\A[0-9a-f]{64}\z' -and $actual.RegistryImports.Count -gt 20 -and $actual.GoFileCount -gt 100 -and
            $actual.ExtractedFileCount -eq $expanded.Files -and $actual.CoreBackends.Count -eq 2 -and $actual.OptionalPlusBackends.Count -eq 2) 'actual authenticated backend package inventory'
        foreach ($backendName in @('drive','local','crypt','union')) {
            $record=@($actual.Packages | Where-Object RelativePath -CEQ "backend/$backendName")
            Assert-Case ($record.Count -eq 1 -and $record[0].RegistryImported -and $record[0].PackageNames -ccontains $backendName -and
                $actual.RegistryImports -ccontains $backendName) "actual exact $backendName package and registry import"
        }
        Assert-Case ((Get-Sha256 -Path (Join-Path $destination 'backend/all/all.go')) -ceq $actual.RegistrySha256 -and
            [IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged' -and
            @(Get-ChildItem -LiteralPath (Join-Path $workspace 'upstream') -Force -Filter '.expand-*.partial').Count -eq 0) 'source registry/protected fixture preserved'
        Write-Output ("ACTUAL MOD-06 PASS: {0}; signed SHA256 {1}; extraction files={2}; registry SHA256 {3}; imports={4}; packages={5}; GoFiles={6}; exact drive/local/crypt/union; read-only" -f $actual.Archive,$actual.AuthenticatedDigest,$actual.ExtractedFileCount,$actual.RegistrySha256,$actual.RegistryImports.Count,$actual.Packages.Count,$actual.GoFileCount)
    } else { Write-Output 'MOD-06 LIVE SKIP: actual authenticated scan requires -Live or exact batch -063.' }
} finally {
    if ($junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    [IO.Directory]::Delete($fixture,$true)
}

'PASS MOD-06: backend registry/package inventory controls; actual proof separate as required.'
