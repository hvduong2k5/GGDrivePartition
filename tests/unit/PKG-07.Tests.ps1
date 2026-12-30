#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'PKG-07 Windows lab required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/package.ps1')
if(-not (Get-Command Copy-LicenseNotices -CommandType Function -ErrorAction SilentlyContinue)){throw 'PKG-07 package facade unavailable.'}
function Expect-Pkg07Refused([scriptblock]$Action){$failed=$false;try{$null=& $Action}catch{$failed=$true};if(-not $failed){throw 'Unsafe notice fixture accepted.'}}
foreach($name in @('COPYING','LICENSE','LICENSE-MIT','LICENCE.txt','NOTICE.md','COPYRIGHT','PATENTS','AUTHORS','THIRD-PARTY-NOTICES.txt')){
    if(-not (Test-Pkg07NoticeName -Name $name)){throw 'Required notice filename not recognized.'}
}
foreach($name in @('rclone.exe','secrets.conf','LICENSE.exe','NOTICE.go','README.md','LICENSE.sh','token.json')){
    if(Test-Pkg07NoticeName -Name $name){throw 'Nonnotice/executable filename accepted.'}
}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PKG07-'+[guid]::NewGuid().ToString('N')))).FullName
$junction=$null;$hardlink=$null
try{
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=Join-Path $protected 'synthetic.txt'
    [IO.File]::WriteAllText($sentinel,'protected synthetic unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $fixture=[IO.Directory]::CreateDirectory((Join-Path $workspace 'work/pkg07-fixture')).FullName
    $vendor=[IO.Directory]::CreateDirectory((Join-Path $fixture 'vendor')).FullName
    $module=[IO.Directory]::CreateDirectory((Join-Path $vendor 'example.org/demo')).FullName
    $license=[IO.Path]::Combine($module,'LICENSE')
    # Synthetic exact mixed CRLF/LF/UTF8 BOM; no upstream license claim.
    $textBytes=[byte[]](0xef,0xbb,0xbf,65,13,10,66,10,0xc3,0xa9,10)
    [IO.File]::WriteAllBytes($license,$textBytes)
    [IO.File]::WriteAllText((Join-Path $module 'secret.conf'),'synthetic-not-copied')
    [IO.File]::WriteAllText((Join-Path $module 'LICENSE.go'),'synthetic-source-not-copied')
    $licenseFolder=[IO.Directory]::CreateDirectory((Join-Path $module 'LICENSES')).FullName
    [IO.File]::WriteAllText((Join-Path $licenseFolder 'MIT.txt'),'synthetic second notice')
    $bundle=[IO.Directory]::CreateDirectory((Join-Path $fixture 'bundle')).FullName
    $items=@(Get-Pkg07NoticeInventory -Root $vendor -Tree vendor -Clock $clock -TimeoutSeconds 45)
    if($items.Count -ne 2 -or @($items|Where-Object RelativePath -ceq 'example.org/demo/LICENSE').Count -ne 1){throw 'Synthetic notice inventory/exclusion mismatch.'}
    $picked=($items|Where-Object RelativePath -ceq 'example.org/demo/LICENSE')
    $rec=Write-Pkg07ExactNotice -Item $picked -BundleRoot $bundle -Clock $clock -TimeoutSeconds 45
    $out=Join-Path $bundle $rec.BundlePath
    $expectedSHA=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($textBytes)).ToLowerInvariant()
    if($rec.Sha256 -cne $expectedSHA -or $rec.Bytes -ne $textBytes.Length -or
       [Convert]::ToBase64String([IO.File]::ReadAllBytes($out)) -cne [Convert]::ToBase64String($textBytes)){throw 'Synthetic notice bytes changed.'}
    Expect-Pkg07Refused {Write-Pkg07ExactNotice -Item $picked -BundleRoot $bundle -Clock $clock -TimeoutSeconds 45}
    if((Get-Sha256 -Path $out) -cne $expectedSHA){throw 'Existing bundle notice mutated.'}
    $hardlink=Join-Path $module 'NOTICE'
    $null=New-Item -ItemType HardLink -Path $hardlink -Target $sentinel -ErrorAction Stop
    $linked=[pscustomobject]@{Tree='vendor';RelativePath='example.org/demo/NOTICE';Path=$hardlink;BundlePath='vendor/example.org/demo/NOTICE'}
    Expect-Pkg07Refused {Write-Pkg07ExactNotice -Item $linked -BundleRoot $bundle -Clock $clock -TimeoutSeconds 45}
    [IO.File]::Delete($hardlink);$hardlink=$null
    $junction=Join-Path $vendor 'linked'
    $null=New-Item -ItemType Junction -Path $junction -Target $protected -ErrorAction Stop
    Expect-Pkg07Refused {Get-Pkg07NoticeInventory -Root $vendor -Tree vendor -Clock $clock -TimeoutSeconds 45}
    [IO.Directory]::Delete($junction,$false);$junction=$null
    $modules=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $modules.Add('example.org/demo',[pscustomobject]@{Version='v1.0.0'})
    $modules.Add('example.org/missing',[pscustomobject]@{Version='v1.0.0'})
    $modules.Add('example.org/demo/sub',[pscustomobject]@{Version='v1.0.0'})
    $coverage=@(Get-Pkg07ModuleNoticeCoverage -Catalog ([pscustomobject]@{Modules=$modules}) -VendorNotices @($rec))
    if($coverage.Count -ne 3 -or @($coverage|Where-Object Coverage -ceq 'ModuleTreeCandidate').Count -ne 1 -or
       @($coverage|Where-Object Coverage -ceq 'MissingStandaloneCandidate').Count -ne 1 -or @($coverage|Where-Object Coverage -ceq 'AncestorCandidate').Count -ne 1){throw 'Module coverage fixture mismatch.'}
    $staging=New-PackageStagingDirectory -Version 'v1.76.1' -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    $priorFile=Join-Path $staging.Path 'preserve.txt';[IO.File]::WriteAllText($priorFile,'old stage unchanged')
    $profileParent=[IO.Path]::GetDirectoryName($staging.Path)
    $beforeCount=@([IO.Directory]::EnumerateFileSystemEntries($profileParent)).Count
    Expect-Pkg07Refused {Resolve-Pkg07Staging -Staging $staging -WorkspaceRoot $workspace -Clock $clock -TimeoutSeconds 45}
    if((Get-Command Copy-LicenseNotices).Parameters.ContainsKey('Staging')){throw 'Public copy cannot accept a forged/old staging receipt.'}
    $blocked=Copy-LicenseNotices -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    if($blocked.Status -cne 'BLOCKED' -or $blocked.CopyBytesVerified -or (Test-Path -LiteralPath (Join-Path $staging.Path 'licenses')) -or
       @([IO.Directory]::EnumerateFileSystemEntries($profileParent)).Count -ne $beforeCount -or [IO.File]::ReadAllText($priorFile) -cne 'old stage unchanged'){
        throw 'Absent signed input or existing-stage preservation fixture failed.'
    }
    if([IO.File]::ReadAllText($sentinel) -cne 'protected synthetic unchanged'){throw 'Protected fixture changed.'}
    Write-Output 'FIXTURE PKG-07 PASS: exact mixed-byte copy, no overwrite, notice name filter, coverage inventory, real hardlink/junction refusal, missing signed inputs block; no actual upstream copy claim.'

    $ownBatch=($env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-208(?:-|\z)')
    if($Live -or $ownBatch){
        if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
           $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64'){
            throw 'BLOCKED: actual signed notice lab only on approved hosted Windows.'
        }
        $tag='v1.76.1'
        # SRC-02/SRC-04/SRC-05 require this exact snapshot basename.
        # Use fresh existing private reports parent, as accepted SRC-08 test.
        $metadata=Join-Path $workspace 'reports/selected-release.json'
        if((ConvertTo-Src05LocalPath -RawPath $metadata) -cne $metadata -or
           -not (Test-PathWithinWorkspace -Path $metadata -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $metadata)){throw 'Fresh private release snapshot required.'}
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($metadata)))
        $release=Select-StableRelease -Version $tag -Releases (Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10) -ReportPath $metadata
        $snapshot=Get-Item -LiteralPath $metadata -Force -ErrorAction Stop
        if($snapshot -isnot [IO.FileInfo] -or ($snapshot.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
           $snapshot.FullName -cne $metadata){throw 'Private selected-release snapshot differs.'}
        $assets=@{Source=@{Name='rclone-v1.76.1.tar.gz';Length=17326632};Vendor=@{Name='rclone-v1.76.1-vendor.tar.gz';Length=17562899}}
        foreach($kind in @('Source','Vendor')){
            $pin=$assets[$kind]
            $found=@($release.assets|Where-Object name -ceq $pin.Name)
            if($found.Count -ne 1 -or $found[0].size -ne $pin.Length){throw 'Published signed source/vendor asset identity differs.'}
            if($kind -ceq 'Source'){$url=Get-SourceDownloadUrl -Version $tag -MetadataPath $metadata}
            else{$url=Get-SourceDownloadUrl -Version $tag -ArchiveKind Vendor -MetadataPath $metadata}
            $dest=[IO.Path]::Combine($workspace,'upstream','downloads',$pin.Name)
            $download=Download-SourceArchive -Url $url -Path $dest -MetadataPath $metadata -TimeoutSeconds 45 -MaxAttempts 1
            if($download.Status -cne 'PASS' -or $download.Length -ne $pin.Length -or $download.HashVerified){throw 'Actual official download incomplete.'}
        }
        $old=New-PackageStagingDirectory -Version $tag -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
        $oldFile=Join-Path $old.Path 'keep.txt';[IO.File]::WriteAllText($oldFile,'existing private package fixture')
        # Copy creates its own fresh PKG01 staging directory, not caller UUID.
        $actual=Copy-LicenseNotices -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 240
        $summary=[ordered]@{Id=$actual.Id;Status=$actual.Status;Stage=$actual.Stage;Reason=$actual.Reason;Tag=$actual.Tag;Profile=$actual.Profile
            SourceSha256=$actual.SourceSha256;VendorSha256=$actual.VendorSha256;SourceFiles=$actual.SourceFiles;VendorFiles=$actual.VendorFiles
            NoticeCount=$actual.NoticeCount;NoticeBytes=$actual.NoticeBytes;NoticeManifestSHA256=$actual.NoticeManifestSHA256;CopyingSHA256=$actual.CopyingSHA256
            ModuleCount=$actual.ModuleCount;MissingModuleNotices=$actual.MissingModuleNotices;AncestorCandidateCount=$actual.AncestorCandidateCount
            CopyBytesVerified=$actual.CopyBytesVerified;SourceUnchanged=$actual.SourceUnchanged;ArchivesUnchanged=$actual.ArchivesUnchanged
            LegalComplianceCertified=$actual.LegalComplianceCertified;WinFspBundled=$actual.WinFspBundled;NoUpstreamExecutableRun=$actual.NoUpstreamExecutableRun
            NoSourceBuild=$actual.NoSourceBuild;NoPackagePublished=$actual.NoPackagePublished;OldStageUnchanged=([IO.File]::ReadAllText($oldFile) -ceq 'existing private package fixture')
            ProtectedSentinelUnchanged=([IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic unchanged')}
        Write-Output ('ACTUAL PKG-07 CHECKS: '+(ConvertTo-Json -InputObject $summary -Depth 10 -Compress))
        if($actual.Status -cne 'PASS' -or $actual.Stage -cne 'complete' -or $actual.NoticeCount -lt 1 -or $actual.NoticeBytes -lt 1 -or $actual.ModuleCount -ne 270 -or
           $actual.MissingModuleNotices.Count -ne 0 -or -not $actual.CopyBytesVerified -or -not $actual.SourceUnchanged -or -not $actual.ArchivesUnchanged -or
           -not $summary.OldStageUnchanged -or -not $summary.ProtectedSentinelUnchanged -or $actual.LegalComplianceCertified -or $actual.WinFspBundled -or
           -not $actual.NoUpstreamExecutableRun -or -not $actual.NoSourceBuild -or -not $actual.NoPackagePublished){throw 'Actual signed notice copy blocked or failed; no release.'}
        if($actual.RelativeOutput -cnotmatch '\Adist/staging/v1\.76\.1/plus/[0-9a-f]{32}/licenses\z' -or $actual.RelativeOutput -ceq ($old.RelativePath+'/licenses')){throw 'Fresh distinct private package output identity mismatch.'}
        $licenses=[IO.Path]::GetFullPath((Join-Path $workspace $actual.RelativeOutput))
        if(-not (Test-PathWithinWorkspace -Path $licenses -WorkspaceRoot $workspace)){throw 'Private license output escaped.'}
        $manifest=Join-Path $licenses 'THIRD-PARTY-NOTICES.json'
        if((Get-Sha256 -Path $manifest) -cne $actual.NoticeManifestSHA256 -or (Get-Sha256 -Path (Join-Path $licenses 'COPYING')) -cne $actual.CopyingSHA256 -or
           -not [IO.File]::Exists((Join-Path $licenses 'THIRD-PARTY-NOTICES.txt'))){throw 'Published private notice bundle differs.'}
        $manifestData=Read-JsonFile -Path $manifest
        if($manifestData.Notices.Count -ne $actual.NoticeCount -or $manifestData.ModuleCoverage.Count -ne 270){throw 'Actual private manifest count mismatch.'}
        if((Get-Sha256 -Path $manifest) -cne $actual.NoticeManifestSHA256 -or [IO.File]::ReadAllText($oldFile) -cne 'existing private package fixture'){throw 'Private package output or earlier stage changed.'}
        # These safe synthetic relative UUID paths are reported only after
        # exact actual path, manifest, COPYING, count and old-stage postchecks.
        $summary['RelativeOutput']=$actual.RelativeOutput
        $summary['PriorStageRelativePath']=$old.RelativePath
        $summary['FreshStageDistinct']=$true
        Write-Output ('ACTUAL PKG-07 PASS: '+(ConvertTo-Json -InputObject $summary -Depth 10 -Compress))
    }else{Write-Output 'LIVE SKIP PKG-07: synthetic fixture is not actual signed upstream notice copy.'}
}finally{
    if($null -ne $hardlink -and [IO.File]::Exists($hardlink)){[IO.File]::Delete($hardlink)}
    if($null -ne $junction -and [IO.Directory]::Exists($junction)){[IO.Directory]::Delete($junction,$false)}
    [IO.Directory]::Delete($base,$true)
}
Write-Output 'PASS PKG-07: guarded exact notice copying and staged inventory policy.'
