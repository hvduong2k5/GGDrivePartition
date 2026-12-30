#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/build.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'BUILD-03 assertion failed' } }
function Assert-Throws([scriptblock]$Action) {
    try { $null=& $Action } catch { return }
    throw 'Expected terminating dependency consistency rejection.'
}
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp BUILD03-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $fixtureSource=[IO.Directory]::CreateDirectory((Join-Path $fixture 'source')).FullName
    $vendor=[IO.Directory]::CreateDirectory((Join-Path $fixtureSource 'vendor')).FullName
    $one=[IO.Directory]::CreateDirectory((Join-Path $vendor 'example.org/one/pkg')).FullName
    $single=[IO.Directory]::CreateDirectory((Join-Path $vendor 'go4.org')).FullName
    [IO.File]::WriteAllText((Join-Path $one 'fixture.go'),'package pkg')
    [IO.File]::WriteAllText((Join-Path $single 'fixture.go'),'package go4')
    $goMod=Join-Path $fixtureSource 'go.mod'
    $modules=Join-Path $vendor 'modules.txt'
    $goText=@'
module github.com/rclone/rclone
go 1.26.0
godebug (
    multipathtcp=0
)
require (
    example.org/one v1.2.3 // upstream rationale; see https://example.invalid/fixture
    go4.org v0.0.0-20260112195520-a5071408f32f // indirect
)
'@
    $vendorText=@'
# example.org/one v1.2.3
## explicit; go 1.20
example.org/one/pkg
# go4.org v0.0.0-20260112195520-a5071408f32f
## explicit; go 1.22.0
go4.org
'@
    [IO.File]::WriteAllText($goMod,$goText)
    [IO.File]::WriteAllText($modules,$vendorText)
    # This fixture simulates a separately materialized authenticated copy;
    # actual authenticated bytes are independently extracted during live run.
    $authFixture=[IO.Directory]::CreateDirectory((Join-Path $fixture 'archive-copy')).FullName
    $authGo=Join-Path $authFixture 'go.mod'
    [IO.File]::WriteAllText($authGo,$goText)
    Assert ((Get-Build03VerifiedGoModDigest -CallerGoMod $goMod -AuthenticatedGoMod $authGo -WorkspaceRoot $fixture) -ceq (Get-Sha256 -Path $authGo))
    [IO.File]::WriteAllText($goMod,$goText.Replace('v1.2.3','v1.2.4'))
    Assert-Throws { Get-Build03VerifiedGoModDigest -CallerGoMod $goMod -AuthenticatedGoMod $authGo -WorkspaceRoot $fixture }
    Assert ((Get-Sha256 -Path $goMod) -cne (Get-Sha256 -Path $authGo))
    [IO.File]::WriteAllText($goMod,$goText)
    Write-Output 'PASS: caller module metadata diverging from separately materialized copy rejected'
    $before=Get-Sha256 -Path $modules
    $fixtureResult=Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15
    Assert ($fixtureResult.MetadataConsistent -and $fixtureResult.RequiredModules -eq 2 -and $fixtureResult.VendorModules -eq 2 -and $fixtureResult.VendorPackages -eq 2 -and $fixtureResult.GoVersion -ceq '1.26.0')
    Assert ((Get-Sha256 -Path $modules) -ceq $before)
    Write-Output 'PASS: go.mod and modules.txt consistent, indirect and single-segment module, both package directories present and unchanged'

    [IO.File]::WriteAllText($modules,$vendorText.Replace('v1.2.3','v1.2.4'))
    Assert-Throws { Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15 }
    [IO.File]::WriteAllText($modules,$vendorText.Replace('## explicit; go 1.20','## go 1.20'))
    Assert-Throws { Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15 }
    [IO.File]::WriteAllText($modules,$vendorText.Substring(0,$vendorText.IndexOf('# go4.org',[StringComparison]::Ordinal)))
    Assert-Throws { Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15 }
    Write-Output 'PASS: wrong vendored version, missing explicit marker and missing declared module refused'

    [IO.File]::WriteAllText($modules,$vendorText.Replace('example.org/one/pkg','example.org/one/missing'))
    Assert-Throws { Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15 }
    [IO.File]::WriteAllText($modules,$vendorText.Replace('example.org/one/pkg','example.org/one/../escape'))
    Assert-Throws { Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15 }
    [IO.File]::WriteAllText($modules,$vendorText.Replace('example.org/one/pkg','example.org/one/pkg'+[Environment]::NewLine+'example.org/one/pkg'))
    Assert-Throws { Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15 }
    [IO.File]::WriteAllText($modules,$vendorText)
    [IO.File]::WriteAllText($goMod,$goText+[Environment]::NewLine+'replace example.org/one => ../real')
    Assert-Throws { Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15 }
    [IO.File]::WriteAllText($goMod,$goText)
    Write-Output 'PASS: missing package directory, traversal, duplicate manifest package and unsupported replace rejected'

    $fixtureOutside=[IO.Directory]::CreateDirectory((Join-Path $fixture 'outside')).FullName
    $outsideGo=Join-Path $fixtureOutside 'outside.go'
    [IO.File]::WriteAllText($outsideGo,'package outside')
    $link=Join-Path $vendor 'example.org/one/link'
    if ($IsWindows) { [void](New-Item -ItemType Junction -Path $link -Target $fixtureOutside -ErrorAction Stop) }
    else { [void][IO.Directory]::CreateSymbolicLink($link,$fixtureOutside) }
    try {
        [IO.File]::WriteAllText($modules,$vendorText.Replace('example.org/one/pkg','example.org/one/link'))
        Assert-Throws { Test-Build03VendorConsistency -Source $fixtureSource -WorkspaceRoot $fixture -TimeoutSeconds 15 }
        Assert ([IO.File]::ReadAllText($outsideGo) -ceq 'package outside')
    } finally { [IO.Directory]::Delete($link,$false) }
    Write-Output 'PASS: reparse/symlink vendor package refused without accessing source content'

    # Public function cannot mark synthetic ordinary source as dependency-ready.
    $blocked=Test-VendorDirectory -Source $fixtureSource -WorkspaceRoot $fixture -VerifiedExtraction ([pscustomobject]@{fixture=$true}) -LabRoot $fixture -ProtectedRoots @($fixtureOutside)
    Assert ($blocked.Status -ceq 'BLOCKED' -and -not $blocked.BuildExecuted)
    Write-Output 'PASS: forged fixture receipt rejected by public build facade'
} finally { [IO.Directory]::Delete($fixture,$true) }

$isBatch=($env:GITHUB_HEAD_REF -cmatch '^batch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -match '-083(?:-|$)')
if ($Live -or $isBatch) {
    if (-not $IsWindows) { throw 'BLOCKED: BUILD-03 actual proof requires Windows.' }
    $liveBase=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp BUILD03 live-' + [Guid]::NewGuid().ToString('N')))).FullName
    try {
        $labRoot=[IO.Directory]::CreateDirectory((Join-Path $liveBase 'private-lab')).FullName
        $protectedRoot=[IO.Directory]::CreateDirectory((Join-Path $liveBase 'protected-fixture')).FullName
        $sentinel=Join-Path $protectedRoot 'sentinel.txt'
        [IO.File]::WriteAllText($sentinel,'must remain unchanged')
        $workspace=New-Workspace -Root (Join-Path $labRoot 'workspace')
        $downloads=[IO.Directory]::CreateDirectory((Join-Path $workspace 'upstream/downloads')).FullName
        $tag='v1.76.1';$sourceAsset="rclone-$tag.tar.gz";$vendorAsset="rclone-$tag-vendor.tar.gz"
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $asset=@($selected.assets | Where-Object name -ceq $sourceAsset)
        $vendorMeta=@($selected.assets | Where-Object name -ceq $vendorAsset)
        Assert ($asset.Count -eq 1 -and $asset[0].size -eq 17326632 -and $vendorMeta.Count -eq 1 -and $vendorMeta[0].size -eq 17562899)
        $sourceUrl=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $vendorUrl=Get-SourceDownloadUrl -Version $tag -ArchiveKind Vendor -MetadataPath $snapshot
        # Two exact official release assets only. No Go module/toolchain fetch.
        $sourceDownload=Download-SourceArchive -Url $sourceUrl -Path (Join-Path $downloads $sourceAsset) -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        Assert ($sourceDownload.Status -ceq 'PASS' -and -not $sourceDownload.HashVerified -and $sourceDownload.Length -eq $asset[0].size)
        $destination=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $sourceDownload.Path -Destination $destination -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 30
        Assert ($expanded.Status -ceq 'PASS' -and $expanded.Stage -ceq 'complete' -and $expanded.Destination -ceq $destination -and $expanded.Files -eq 2850 -and $expanded.Bytes -eq 41878722)
        $modulePath=Join-Path $destination 'go.mod'
        $beforeGo=Get-Sha256 -Path $modulePath
        Assert (-not [IO.Directory]::Exists((Join-Path $destination 'vendor')))
        $withoutVendor=Test-VendorDirectory -Source $destination -WorkspaceRoot $workspace -VerifiedExtraction $expanded -LabRoot $labRoot -ProtectedRoots @($protectedRoot)
        Assert ($withoutVendor.Status -ceq 'BLOCKED' -and $withoutVendor.Stage -ceq 'vendor-required' -and $null -eq $withoutVendor.AuthenticatedGoModDigest -and $null -eq $withoutVendor.RequiredModules -and -not $withoutVendor.MetadataConsistent)
        Write-Output 'ACTUAL BUILD-03 SOURCE: freshly extracted ordinary archive has no vendor dir; early BLOCKED without claiming authenticated module metadata; no implicit dependency download.'

        $vendorDownload=Download-SourceArchive -Url $vendorUrl -Path (Join-Path $downloads $vendorAsset) -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        Assert ($vendorDownload.Status -ceq 'PASS' -and -not $vendorDownload.HashVerified -and $vendorDownload.Length -eq $vendorMeta[0].size)
        $actual=Test-VendorDirectory -Source $destination -WorkspaceRoot $workspace -VerifiedExtraction $expanded -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VendorArchivePath $vendorDownload.Path -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 35 -ScanTimeoutSeconds 30
        $summary=[ordered]@{status=$actual.Status;stage=$actual.Stage;reason=$actual.Reason;sourceDigest=$actual.SourceDigest;sourceSigner=$actual.SourceSigner;authenticatedGoModDigest=$actual.AuthenticatedGoModDigest;vendorDigest=$actual.VendorDigest;vendorSigner=$actual.VendorSigner;vendorFiles=$actual.VendorFiles;vendorDirectories=$actual.VendorDirectories;vendorBytes=$actual.VendorBytes;requiredModules=$actual.RequiredModules;vendorModules=$actual.VendorModules;vendorPackages=$actual.VendorPackages;go=$actual.GoVersion;metadataConsistent=$actual.MetadataConsistent;buildExecuted=$actual.BuildExecuted}
        Write-Output ('ACTUAL BUILD-03 CHECKS: '+(ConvertTo-Json -InputObject $summary -Compress))
        Assert ($actual.Status -ceq 'PASS' -and $actual.Stage -ceq 'complete' -and $actual.VendorDigest -ceq 'ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e' -and $actual.SourceDigest -ceq $expanded.AuthenticatedDigest.ToLowerInvariant() -and $actual.AuthenticatedGoModDigest -ceq $beforeGo -and $actual.SourceSigner -ceq $actual.VendorSigner -and $actual.RequiredModules -eq 270 -and $actual.VendorModules -ge 270 -and $actual.VendorPackages -gt 0 -and $actual.VendorFiles -gt 0 -and $actual.MetadataConsistent -and -not $actual.BuildExecuted)
        Assert ((Get-Sha256 -Path $modulePath) -ceq $beforeGo -and -not [IO.Directory]::Exists((Join-Path $destination 'vendor')) -and [IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged')
        Assert (@(Get-ChildItem -LiteralPath (Join-Path $workspace 'work') -Force -Filter '.expand-*.partial').Count -eq 0)
        Write-Output ("ACTUAL BUILD-03 PASS: tag={0}; sourceSHA={1}; vendorSHA={2}; signer={3}; required={4}; vendorModules={5}; vendorPackages={6}; vendorFiles={7}; authenticatedGoModSHA={8}; official vendor dependencies materialized only in disposable validation copy and removed; immutable source unchanged; no build." -f $tag,$actual.SourceDigest,$actual.VendorDigest,$actual.VendorSigner,$actual.RequiredModules,$actual.VendorModules,$actual.VendorPackages,$actual.VendorFiles,$actual.AuthenticatedGoModDigest)
    } finally { [IO.Directory]::Delete($liveBase,$true) }
} else { Write-Output 'LIVE SKIP: signed BUILD-03 vendor validation requires -Live or batch -083.' }
