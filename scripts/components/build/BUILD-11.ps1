#requires -Version 7.2
# Read only accepted actual Windows amd64 metadata and dependency lists.
# Never call go, build, an EXE, runtime mount, provider API or module resolver.
# Package presence is not public command/backend equivalence.
# https://github.com/rclone/rclone/releases
. (Join-Path $PSScriptRoot '../patch/PATCH-02.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-05.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-10.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-11.ps1')
$script:Build11RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Build11Pins {
    # Exact canonical tracked bytes from accepted BUILD-05/06/07 and MOD-09,
    # their implementation/tests and selected profile manifests.
    return [ordered]@{
        'reports/build/BUILD-05.json' = @{Blob='fa3a1e2052e30dda528aea53f901c6a042017f5e';SHA256='f7542ed49af31920cb5c142652d203f82fe190e750a02f1d992294b572d444cd';Bytes=8929;Newlines=185}
        'reports/build/BUILD-06.json' = @{Blob='0712b63d90535c9c1d44f13e78708134ba1b77cc';SHA256='13509d69c4dad9567ae7cc8f9362643be7ef0add48972b1df6e22933f631422f';Bytes=20231;Newlines=444}
        'reports/build/BUILD-07.json' = @{Blob='c5d6c4592db82f12e80604e7d7a95d10b8c0ebde';SHA256='f640858422b6630ae6e98875030b75d658028731bb91c3fcb00b92a15def0728';Bytes=20415;Newlines=440}
        'reports/mod/MOD-09.json' = @{Blob='a6465eda4cb8050833e06deb35f1785dfc11c139';SHA256='8a95697295e2b6e43aeb19b55f063775c25b7ab1923a31ff360f66647c77d489';Bytes=20170;Newlines=453}
        'reports/deps/stock.txt' = @{Blob='b9ef02b56a5b25cd259cd58bd0e564354a74797d';SHA256='e2fba5743ee280e93b63c985990f38e3e2867a93b7250186b4984f91cd1e02a8';Bytes=61801;Newlines=1657}
        'reports/deps/core.txt' = @{Blob='454d297f1d170ca7f0d14d7d5e531448bc550758';SHA256='a284387842d4f260171954cecb431a17668b64b45f36fbfbf6a91e628130b0e1';Bytes=21543;Newlines=685}
        'reports/deps/plus.txt' = @{Blob='d3ba5f61cfa0b3209a1ef20eab9309e7220939c2';SHA256='67bf07f281604d4e077749e265468c26329f3afc2cf11b960a9a46c119f0484b';Bytes=21798;Newlines=691}
        'scripts/components/build/BUILD-05.ps1' = @{Blob='2425fe321923503867b8721bf3d0ce193e3e45e5';SHA256='34477314a74496734f9089c3df8f0168bd07affd05569a737e351c4661d9cd29';Bytes=29563;Newlines=343}
        'tests/unit/BUILD-05.Tests.ps1' = @{Blob='1d4cb6a17dc9972a28b7044ac63155da1f0c818e';SHA256='f4e375bb8b95943c701fba520478d9203df67b2f0e08bc1b166d8f03c52007a3';Bytes=7663;Newlines=83}
        'scripts/components/build/BUILD-06.ps1' = @{Blob='74ff15c7be011527ad55d5dc1b08d704cbb0e94f';SHA256='771c347912893b0012ee8af50fb1844048042b8fec8a54ea77f5bb56de6dd8e2';Bytes=39721;Newlines=367}
        'tests/unit/BUILD-06.Tests.ps1' = @{Blob='0a2a4c8d7760774ce9500b174c4895ca21aeb4df';SHA256='b7e990b14967243d7afb8b99434d870d3d35147ee2021fbfd26d4911b63079b3';Bytes=8805;Newlines=68}
        'scripts/components/build/BUILD-07.ps1' = @{Blob='88741411562d345871bf9db083cae27e823db6f4';SHA256='24d668b9eb27de5a2c0eabf88e2b5c3556f8e01bc20257d753cb132cdd6fbfa7';Bytes=25588;Newlines=300}
        'tests/unit/BUILD-07.Tests.ps1' = @{Blob='1a0b84dd4dbadf49f17155fc6a6031fcc49dd7f6';SHA256='23b7724c799cabf890a7ecdbd03771cc3f409db2f90727146af6e4459a76fc38';Bytes=16601;Newlines=184}
        'scripts/components/mod/MOD-09.ps1' = @{Blob='53ba5f560845e055a47315afef516404e2e09189';SHA256='cacb27c8e4ddfc7d238e5a1bf4a7146dfcceba9850d5f5f86f19cc7025f26532';Bytes=33680;Newlines=354}
        'tests/unit/MOD-09.Tests.ps1' = @{Blob='71268c8c679888fd68c35b4b345c84523c349083';SHA256='496804e993b85cce717e0c33926dca27888c5a97fdfa80902e207f45acd6291c';Bytes=8638;Newlines=85}
        'config/modules-core.json' = @{Blob='497ebb4abf2bd4bdd34de6eed0bb6908394794f2';SHA256='8522f74c0e8ce1d49dd14844284dc80f71f7e38e93bba8f9ee20604141cfb6f7';Bytes=457;Newlines=36}
        'config/modules-plus.json' = @{Blob='8d06eeb306c46629ec318e9dc9b3748a7f64adcc';SHA256='38d150723e30f8900f9737d218440c1cb9b107b3001a7c3b036d7c7681fe8a4f';Bytes=515;Newlines=40}
    }
}
function Read-Build11PinnedFile {
    param([string]$RelativePath)
    $pins=Get-Build11Pins
    $names=@($pins.Keys | Where-Object {[string]::Equals($_,$RelativePath,[StringComparison]::Ordinal)})
    if ($names.Count -ne 1) { throw 'Unreviewed dependency evidence path.' }
    $pin=$pins[$names[0]]
    $root=Resolve-Build01Root -Root $script:Build11RepoRoot
    $parts=$RelativePath.Split('/');$path=$root
    for ($i=0;$i -lt $parts.Count;$i++) {
        $path=Resolve-Patch02ExactChild -Parent $path -Name $parts[$i] -Directory ($i -lt $parts.Count-1)
    }
    if (-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $root)) { throw 'Unsafe tracked dependency evidence path.' }
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($path,65536,5000)
    $rawSHA=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($raw)).ToLowerInvariant()
    $mode=if ($raw.Length -eq $pin.Bytes) {'ExactLF'} else {'FullCRLFCheckoutCanonicalized'}
    # Complete CRLF checkout only when canonical Git/SHA and line/byte count
    # exactly match. No silent mutation or normalization of package identities.
    $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.Newlines -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.SHA256 -Kind $RelativePath
    return [pscustomobject]@{RelativePath=$RelativePath;GitBlob=$pin.Blob;SHA256=$pin.SHA256;Bytes=$pin.Bytes;Newlines=$pin.Newlines;CheckoutMode=$mode;CheckoutBytes=$raw.Length;CheckoutSHA256=$rawSHA
        Text=[Text.UTF8Encoding]::new($false,$true).GetString($canonical)}
}
function Test-Build11ExactList {
    param([AllowNull()][object]$Actual,[AllowNull()][object]$Expected)
    if ($Actual -isnot [array] -or $Expected -isnot [array] -or $Actual.Count -ne $Expected.Count) { return $false }
    for ($i=0;$i -lt $Actual.Count;$i++) { if (-not (Test-Patch11ExactString -Actual $Actual[$i] -Expected $Expected[$i])) { return $false } }
    return $true
}
function ConvertTo-Build11PackageList {
    param([string]$Text,[ValidateRange(1,20000)][int]$ExpectedCount)
    if ([string]::IsNullOrEmpty($Text) -or [Text.Encoding]::UTF8.GetByteCount($Text) -gt 65536 -or
        -not $Text.EndsWith([string][char]10,[StringComparison]::Ordinal) -or $Text -cmatch '[^\x0a\x20-\x7e]') { throw 'Canonical LF dependency list required.' }
    [string[]]$lines=$Text.Substring(0,$Text.Length-1).Split([char]10)
    if ($lines.Count -ne $ExpectedCount) { throw 'Actual dependency package count differs.' }
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    for ($i=0;$i -lt $lines.Count;$i++) {
        $line=$lines[$i]
        if ($line.Length -gt 512 -or $line -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._~+-]*(?:/[A-Za-z0-9][A-Za-z0-9._~+-]*)*\z' -or
            -not $seen.Add($line) -or ($i -gt 0 -and [string]::CompareOrdinal($lines[$i-1],$line) -ge 0)) { throw 'Malformed, duplicate, aliased or noncanonical ordered dependency entry.' }
    }
    return ,$lines
}
function Assert-Build11ExactFields {
    param([object]$Record,[Collections.IDictionary]$Expected)
    foreach ($keyName in $Expected.Keys) {
        $wanted=$Expected[$keyName];$actual=$Record.$keyName
        if ($wanted -is [string]) {
            if (-not (Test-Patch11ExactString -Actual $actual -Expected $wanted)) { throw 'Accepted dependency/build identity mismatch.' }
        } elseif ($wanted -is [bool]) {
            if ($actual -isnot [bool] -or $actual -ne $wanted) { throw 'Accepted dependency/build flag mismatch.' }
        } elseif ($wanted -is [array]) {
            if (-not (Test-Build11ExactList -Actual $actual -Expected $wanted)) { throw 'Accepted dependency/build vector mismatch.' }
        } elseif (($actual -isnot [int] -and $actual -isnot [long]) -or $actual -ne $wanted) { throw 'Accepted dependency/build count mismatch.' }
    }
}
function Assert-Build11TreeBinding {
    param([object]$Tree,[object]$Expected)
    if ($Tree.Sha256 -isnot [string] -or $Tree.Sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        -not (Test-Patch11ExactString -Actual $Tree.Sha256 -Expected $Expected.Sha256) -or
        $Tree.Files -ne $Expected.Files -or $Tree.Directories -ne $Expected.Directories -or $Tree.Bytes -ne $Expected.Bytes) { throw 'Actual materialized source/vendor tree mismatch.' }
}
function Assert-Build11Header {
    param([object]$Report,[string]$Id,[int]$Issue,[string]$Head,[string]$ManualRun,[string]$ManualJob,[string[]]$SourcePaths)
    Assert-Build11ExactFields -Record $Report -Expected ([ordered]@{id=$Id;issue=$Issue;status='PASS';tested_head=$Head})
    Assert-Build11ExactFields -Record $Report.manualLab -Expected ([ordered]@{run_url=$ManualRun;job_url=$ManualJob})
    $pins=Get-Build11Pins
    foreach ($path in $SourcePaths) {
        $found=@($Report.tested_blob_shas.PSObject.Properties | Where-Object {[string]::Equals($_.Name,$path,[StringComparison]::Ordinal)})
        if ($found.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $found[0].Value -Expected $pins[$path].Blob)) { throw 'Actual source/test report blob binding mismatch.' }
    }
    $runId=$ManualRun.Substring($ManualRun.LastIndexOf('/')+1)
    Assert-Build11ExactFields -Record $Report.actualVerifiedMetadata -Expected ([ordered]@{Id=$Id;Status='PASS';Stage='complete';Head=$Head;RunId=$runId;UnitLiveExit=0;VerifiedArchive=$true;
        SelectedVerifiedExecutable=$true;ParentPathRestored=$true;ExactCheckoutVerified=$true;ActualVersion='1.27.5';Platform='windows/amd64';ProbeToolchain='local';NoMachineInstall=$true;NoMachinePathChange=$true})
    if ($null -ne $Report.actualVerifiedMetadata.Reason) { throw 'Actual manual proof has failure reason.' }
}
function Get-Build11ProviderGroups {
    param([string[]]$Packages,[string[]]$Explicit,[string[]]$StockProviderRoots)
    $selected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $knownProviders=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($name in $Explicit) { [void]$selected.Add($name) }
    foreach ($name in $StockProviderRoots) { [void]$knownProviders.Add($name) }
    $prefix='github.com/rclone/rclone/backend/'
    $chosen=[Collections.Generic.List[string]]::new();$transitive=[Collections.Generic.List[string]]::new();$infrastructure=[Collections.Generic.List[string]]::new()
    foreach ($package in $Packages) {
        if (-not $package.StartsWith($prefix,[StringComparison]::Ordinal)) { continue }
        $provider=$package.Substring($prefix.Length).Split('/')[0]
        if ($selected.Contains($provider)) {$chosen.Add($package)}
        elseif ($knownProviders.Contains($provider)) {$transitive.Add($package)}
        else {$infrastructure.Add($package)}
    }
    # Illustrative observed support namespaces, not causal import edges or
    # claims of public provider registration. Full exact package lists are
    # already stored in the accepted MOD-09 files.
    $sdkRows=[Collections.Generic.List[object]]::new()
    foreach ($entry in @(
        @{Name='Google Drive API';Prefix='google.golang.org/api/drive'},
        @{Name='Google Cloud auth';Prefix='cloud.google.com/go/auth'},
        @{Name='OAuth2';Prefix='golang.org/x/oauth2'},
        @{Name='WinFsp cgofuse';Prefix='github.com/winfsp/cgofuse'},
        @{Name='AWS SDK v2';Prefix='github.com/aws/aws-sdk-go-v2'},
        @{Name='Azure SDK';Prefix='github.com/Azure/azure-sdk-for-go'},
        @{Name='Dropbox SDK';Prefix='github.com/dropbox/dropbox-sdk-go-unofficial'}
    )) {
        $sdk=[string[]]@($Packages | Where-Object {[string]::Equals($_,$entry.Prefix,[StringComparison]::Ordinal) -or $_.StartsWith(($entry.Prefix+'/'),[StringComparison]::Ordinal)})
        if ($sdk.Count -gt 0) { $sdkRows.Add([pscustomobject]@{Namespace=$entry.Name;Prefix=$entry.Prefix;Count=$sdk.Count;ExamplePackages=@($sdk | Select-Object -First 4)}) }
    }
    return [pscustomobject]@{SelectedProviderPackages=$chosen.ToArray();NonSelectedProviderPackages=$transitive.ToArray();BackendInfrastructurePackages=$infrastructure.ToArray();IllustrativeExternalSupportNamespaces=$sdkRows.ToArray()}
}
function Get-BuildDependencyReport {
    <#
    .SYNOPSIS
    Report already-observed, pinned stock/Core/Plus Windows amd64 dependency
    lists. Bind each separate actual compiler and actual go list record to
    the same complete source+vendor content tree, module and toolchain.
    Preserve the actual saved list files; no new execution or write.
    Package graph/selected registry evidence is NOT a runtime feature list:
    transitive Go packages may have initialization effects, and package
    presence/absence does not prove CLI or backend availability.
    #>
    [CmdletBinding()]
    param([switch]$IncludePackages)
    $r=[ordered]@{Id='BUILD-11';Status='BLOCKED';Stage='input';ProfileCount=0;Profiles=@();Comparison=$null;SourceTreesMatched=$false;ActualAcceptedDependencyLists=$false
        PublicFunctionEquivalenceVerified=$false;PublicBackendRegistrationVerified=$false;RuntimeVerified=$false;NewGoExecution=$false;NewBuild=$false;NoWrites=$true;Reason=$null}
    try {
        if (-not $IsWindows) { throw 'Fixed local package checkout requires Windows.' }
        $r.Stage='read-pins'
        $pins=Get-Build11Pins
        $read=[ordered]@{}
        foreach ($path in $pins.Keys) { $read[$path]=Read-Build11PinnedFile -RelativePath $path }
        $modReport=ConvertFrom-Json -InputObject $read['reports/mod/MOD-09.json'].Text -Depth 50
        $stockReport=ConvertFrom-Json -InputObject $read['reports/build/BUILD-05.json'].Text -Depth 50
        $coreReport=ConvertFrom-Json -InputObject $read['reports/build/BUILD-06.json'].Text -Depth 50
        $plusReport=ConvertFrom-Json -InputObject $read['reports/build/BUILD-07.json'].Text -Depth 50
        $coreManifest=ConvertFrom-Json -InputObject $read['config/modules-core.json'].Text
        $plusManifest=ConvertFrom-Json -InputObject $read['config/modules-plus.json'].Text
        $r.Stage='actual-proof'
        Assert-Build11Header -Report $modReport -Id 'MOD-09' -Issue 78 -Head '921e6f00d588213c77b5a120a9700ec0f610d0e4' -ManualRun 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52794155911' -ManualJob 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52794155911/job/163414829623' -SourcePaths @('scripts/components/mod/MOD-09.ps1','tests/unit/MOD-09.Tests.ps1')
        Assert-Build11Header -Report $stockReport -Id 'BUILD-05' -Issue 85 -Head '591e9ce813e05ed80330687c553b60e7aa5a9c0d' -ManualRun 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52778544880' -ManualJob 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52778544880/job/163361214613' -SourcePaths @('scripts/components/build/BUILD-05.ps1','tests/unit/BUILD-05.Tests.ps1')
        Assert-Build11Header -Report $coreReport -Id 'BUILD-06' -Issue 86 -Head 'c58eeef2b98804b0442b3e30571bfe1fe8023265' -ManualRun 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52804085882' -ManualJob 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52804085882/job/163448756852' -SourcePaths @('scripts/components/build/BUILD-06.ps1','tests/unit/BUILD-06.Tests.ps1')
        Assert-Build11Header -Report $plusReport -Id 'BUILD-07' -Issue 87 -Head 'c58eeef2b98804b0442b3e30571bfe1fe8023265' -ManualRun 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52804144988' -ManualJob 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52804144988/job/163448956608' -SourcePaths @('scripts/components/build/BUILD-07.ps1','tests/unit/BUILD-07.Tests.ps1')
        $metadata=$modReport.actualVerifiedMetadata
        Assert-Build11ExactFields -Record $metadata -Expected ([ordered]@{DependencyFilesValidated=$true;CanonicalPackageLogValidated=$true;NoRcloneBuild=$true;NoRcloneExecution=$true})
        $stockLayout=Get-Patch05PinnedLayout -Kind backend
        $cmdLayout=Get-Patch05PinnedLayout -Kind cmd
        $backendPrefix='github.com/rclone/rclone/backend/'
        $cmdPrefix='github.com/rclone/rclone/cmd/'
        [string[]]$stockProviders=@($stockLayout.Imports | ForEach-Object {$_.Substring($backendPrefix.Length)})
        $specs=@(
            @{Name='stock';Build=$stockReport.actualVerifiedMetadata.StockBuild;Report=$stockReport;BuildId='BUILD-05';Version='rclone v1.76.1';Count=1657;Backends=$stockProviders;
                Commands=[string[]]@($cmdLayout.Imports | Where-Object {$_.StartsWith($cmdPrefix,[StringComparison]::Ordinal)} | ForEach-Object {$_.Substring($cmdPrefix.Length)})},
            @{Name='core';Build=$coreReport.actualVerifiedMetadata.LiteBuild;Report=$coreReport;BuildId='BUILD-06';Version='rclone v1.76.1-lite-core';Count=685;Backends=[string[]]$coreManifest.backends;Commands=[string[]]$coreManifest.commands},
            @{Name='plus';Build=$plusReport.actualVerifiedMetadata.LiteBuild;Report=$plusReport;BuildId='BUILD-07';Version='rclone v1.76.1-lite-plus';Count=691;Backends=[string[]]$plusManifest.backends;Commands=[string[]]$plusManifest.commands}
        )
        $environment=[ordered]@{GOOS='windows';GOARCH='amd64';CGO_ENABLED='0';GOTOOLCHAIN='local';GOPROXY='off';GOSUMDB='off';GOVCS='*:off'}
        $common=[ordered]@{Tag='v1.76.1';Commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b';Target='windows/amd64';GoVersion='1.27.5';GoModSHA256='524c87dc5a14e9933c48e2aeac64397e15fd2023ef315a19e26190928fbc3e64'
            SourceSHA256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2';VendorSHA256='ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e';RequiredModules=270;VendorModules=270;VendorPackages=1187}
        $r.Stage='bind-profiles'
        $lists=[ordered]@{};$rows=[Collections.Generic.List[object]]::new()
        foreach ($spec in $specs) {
            $name=$spec.Name;$build=$spec.Build;$dep=$metadata.Profiles.$name
            # Both independent actual operations must agree on exact source
            # identity, toolchain, private offline target and full vendored
            # materialized tree (not merely an explicit selection list).
            Assert-Build11ExactFields -Record $dep -Expected $common
            Assert-Build11ExactFields -Record $build -Expected $common
            Assert-Build11ExactFields -Record $dep -Expected ([ordered]@{Id='MOD-09';Profile=$name;Status='PASS';Stage='complete';ListAttempted=$true;ListInvoked=$true;ListExitCode=0;ListStderrBytes=0;
                ArchivesUnchanged=$true;NoRcloneBuild=$true;NoRcloneExecution=$true;ModuleDownloadDisabled=$true;RuntimeVerified=$false
                GoSHA256='cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109';Arguments=@('list','-deps','-mod=vendor','-tags','cmount','-f','{{.ImportPath}}','.')})
            Assert-Build11ExactFields -Record $build -Expected ([ordered]@{Id=$spec.BuildId;Status='PASS';Stage='complete';BuildAttempted=$true;BuildExecuted=$true;BuildExitCode=0;VersionExitCode=0;Version=$spec.Version;
                GoExeSha256='cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109';GoZipSha256='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847'
                NoUserConfig=$true;ModuleDownloadDisabled=$true;ArchivesUnchanged=$true;ArgVectorChecked=$true;ArgVectorExecuted=$true;ChildSettingsObserved=$true;Format='PE32+';Machine='amd64'})
            if ($null -ne $dep.Reason -or $null -ne $build.Reason -or $build.ArtifactSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or $build.ArtifactBytes -lt 1) { throw 'Actual build/list success or artifact hash missing.' }
            Assert-Build11ExactFields -Record $build.ChildSettings -Expected $environment
            Assert-Build11ExactFields -Record $dep.ChildSettings -Expected $environment
            if (@($build.ChildSettings.PSObject.Properties.Name).Count -ne $environment.Count -or @($dep.ChildSettings.PSObject.Properties.Name).Count -ne $environment.Count) { throw 'Unexpected actual build/list environment field.' }
            $artifactName=if ($name -eq 'stock') {'dist/rclone-stock.exe'} else {"dist/rclone-lite-$name.exe"}
            $ld=if ($name -eq 'stock') {'-s -X github.com/rclone/rclone/fs.Version=v1.76.1'} else {"-s -X github.com/rclone/rclone/fs.Version=v1.76.1-lite-$name"}
            Assert-Build11ExactFields -Record $build -Expected ([ordered]@{Artifact=$artifactName;ArgVector=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags',$ld,'-o',$artifactName,'.')})
            Assert-Build11TreeBinding -Tree $dep.SourceAfter -Expected $dep.SourceBefore
            Assert-Build11TreeBinding -Tree $build.SourceTreeAfter -Expected $build.SourceTreeBefore
            Assert-Build11TreeBinding -Tree $dep.SourceBefore -Expected $build.SourceTreeBefore
            if ($name -eq 'stock') {
                Assert-Build11ExactFields -Record $build -Expected ([ordered]@{NoPatch=$true})
                Assert-Build11ExactFields -Record $dep.PatchProof -Expected ([ordered]@{Mode='FreshSignedStock';NoRegistryPatch=$true;Files=2850;Directories=562;Bytes=41878722})
            } else {
                Assert-Build11ExactFields -Record $build -Expected ([ordered]@{Profile=$name;SelectedBackends=$spec.Backends;SelectedCommands=$spec.Commands;ProfileSourceScopeVerified=$true;OriginalUnchanged=$true;RuntimeVerified=$false})
                $bp=$build.PatchProof;$dp=$dep.PatchProof
                foreach ($keyName in @('ManifestSHA256','DiffSHA256','WorkContentHash')) {
                    if ($bp.$keyName -cnotmatch '\A[0-9a-f]{64}\z' -or -not (Test-Patch11ExactString -Actual $dp.$keyName -Expected $bp.$keyName)) { throw 'Actual build/list patch identity mismatch.' }
                }
                Assert-Build11ExactFields -Record $dp -Expected ([ordered]@{Mode=$bp.Mode;ChangedPaths=@('backend/all/all.go','cmd/all/all.go');OriginalUnchanged=$true;OnlyRegistryChanges=$true;FreshFormatterCount=2})
                Assert-Build11ExactFields -Record $bp -Expected ([ordered]@{ChangedPaths=@('backend/all/all.go','cmd/all/all.go');OriginalUnchanged=$true;OnlyRegistryChanges=$true;FreshFormatterCount=2})
                if ($build.RegistryChecks.Count -ne 2 -or $dp.RegistryChecks.Count -ne 2) { throw 'Actual build/list registry proof incomplete.' }
                for ($i=0;$i -lt 2;$i++) {
                    $b=$build.RegistryChecks[$i];$d=$dp.RegistryChecks[$i]
                    Assert-Build11ExactFields -Record $d -Expected ([ordered]@{RelativePath=$b.RelativePath;InputSHA256=$b.AfterSHA256;OutputSHA256=$b.AfterSHA256;ByteIdentical=$true;AstUnchanged=$true})
                    if ($b.AfterSHA256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Malformed actual registry hash.' }
                }
                # Metadata times vary independently; full materialized content
                # identity and manifest/import bytes are the cross-run gates.
            }
            $listPath="reports/deps/$name.txt";$file=$read[$listPath];$fileMeta=$modReport.actualDependencyFiles.$listPath
            Assert-Build11ExactFields -Record $dep.Report -Expected ([ordered]@{RelativePath=$listPath;SHA256=$file.SHA256;Bytes=$file.Bytes;Count=$spec.Count})
            Assert-Build11ExactFields -Record $fileMeta -Expected ([ordered]@{sha256=$file.SHA256;bytes=$file.Bytes;packages=$spec.Count})
            [string[]]$packages=ConvertTo-Build11PackageList -Text $file.Text -ExpectedCount $spec.Count
            $lists[$name]=$packages
            $set=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach ($package in $packages) { [void]$set.Add($package) }
            foreach ($requested in @($spec.Backends)) { if (-not $set.Contains($backendPrefix+$requested)) { throw 'Explicit backend package missing from exact graph.' } }
            foreach ($requested in @($spec.Commands)) {
                # Stock cmd registry includes OS-gated stubs; actual graph must
                # not be overinterpreted as a public feature register.
                if ($name -ne 'stock' -and -not $set.Contains($cmdPrefix+$requested)) { throw 'Explicit Lite command package missing from exact graph.' }
            }
            if ($name -ne 'stock' -and @($packages | Where-Object {$_ -cmatch '\Agithub\.com/rclone/rclone/cmd/(?:sync|bisync|purge|selfupdate|serve)(?:/|\z)'}).Count -ne 0) { throw 'Excluded Lite command package unexpectedly present.' }
            $groups=Get-Build11ProviderGroups -Packages $packages -Explicit $spec.Backends -StockProviderRoots $stockProviders
            $row=[ordered]@{Profile=$name;PackageCount=$packages.Count;DependencyFile=$listPath;DependencyGitBlob=$file.GitBlob;DependencySHA256=$file.SHA256;DependencyBytes=$file.Bytes
                CheckoutMode=$file.CheckoutMode;CheckoutBytes=$file.CheckoutBytes;CheckoutSHA256=$file.CheckoutSHA256
                ActualListRun=$modReport.manualLab.run_url;ActualBuildRun=$spec.Report.manualLab.run_url;BuildArtifactSHA256=$build.ArtifactSha256;BuildArtifactBytes=$build.ArtifactBytes
                SourceTreeSHA256=$dep.SourceBefore.Sha256;SourceTreeFiles=$dep.SourceBefore.Files;SourceTreeDirectories=$dep.SourceBefore.Directories;SourceTreeBytes=$dep.SourceBefore.Bytes
                ActualBuildAndListTreesMatch=$true;ExplicitBackendModules=[string[]]$spec.Backends;ExplicitCommandRegistrySelectors=[string[]]$spec.Commands;ExplicitCommandRegistryPaths=[string[]]@($spec.Commands | ForEach-Object {$cmdPrefix+$_})
                SelectedProviderPackages=$groups.SelectedProviderPackages;NonSelectedProviderPackages=$groups.NonSelectedProviderPackages
                BackendInfrastructurePackages=$groups.BackendInfrastructurePackages;IllustrativeExternalSupportNamespaces=$groups.IllustrativeExternalSupportNamespaces
                PublicRegistrationVerified=$false;RuntimeVerified=$false}
            if ($IncludePackages) {$row.Packages=$packages}
            $rows.Add([pscustomobject]$row)
        }
        $r.Stage='compare'
        $stockSet=[Collections.Generic.HashSet[string]]::new([string[]]$lists['stock'],[StringComparer]::Ordinal)
        $coreSet=[Collections.Generic.HashSet[string]]::new([string[]]$lists['core'],[StringComparer]::Ordinal)
        $plusSet=[Collections.Generic.HashSet[string]]::new([string[]]$lists['plus'],[StringComparer]::Ordinal)
        if (-not $coreSet.IsSubsetOf($plusSet) -or -not $plusSet.IsSubsetOf($stockSet)) { throw 'Actual graph subset relationship differs.' }
        [string[]]$plusOnly=@($lists['plus'] | Where-Object {-not $coreSet.Contains($_)})
        $expectedPlus=[string[]]@('github.com/rclone/rclone/backend/union','github.com/rclone/rclone/backend/union/common','github.com/rclone/rclone/backend/union/policy','github.com/rclone/rclone/backend/union/upstream','github.com/rclone/rclone/cmd/cryptcheck','github.com/rclone/rclone/cmd/dedupe')
        if (-not (Test-Build11ExactList -Actual $plusOnly -Expected $expectedPlus) -or
            -not (Test-Build11ExactList -Actual $rows[1].NonSelectedProviderPackages -Expected @('github.com/rclone/rclone/backend/crypt','github.com/rclone/rclone/backend/crypt/pkcs7'))) { throw 'Actual transitive provider/profile difference changed.' }
        $comparison=[pscustomobject]@{CoreSubsetPlus=$true;PlusSubsetStock=$true;RemovedFromStockCore=($lists.stock.Count-$lists.core.Count);RemovedFromStockPlus=($lists.stock.Count-$lists.plus.Count);AddedPlusVsCore=$plusOnly.Count;PlusOnlyPackages=$plusOnly
            CoreNonSelectedProviderPackages=$rows[1].NonSelectedProviderPackages;PackageGraphIsNotPublicFunctionList=$true;RegistrySelectionIsStaticOnly=$true}
        Assert-Build11ExactFields -Record $metadata.ProfileComparison -Expected ([ordered]@{CoreSubsetPlus=$true;PlusSubsetStock=$true;RemovedFromStockCore=972;RemovedFromStockPlus=966;AddedPlusVsCore=6})
        $r.Profiles=$rows.ToArray();$r.ProfileCount=$rows.Count;$r.Comparison=$comparison;$r.SourceTreesMatched=$true;$r.ActualAcceptedDependencyLists=$true
        $r.Status='PASS';$r.Stage='complete'
    } catch {
        # Only safe fixed stage/type-free refusal, no arbitrary paths, report
        # payload, environment, secret, source or user data on failure.
        $r.Reason='Accepted build/dependency report verification refused; see Stage. No new build or public functionality claim.'
    }
    return [pscustomobject]$r
}
