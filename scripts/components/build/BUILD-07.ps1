#requires -Version 7.2
# Fixed Plus wrapper for the shared approved Lite-build lab. No alternative
# profile, caller flags, toolchain/provider, Core patch proof or build path.
# https://github.com/rclone/rclone/releases
$script:Build07RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Assert-Build07ExactSet {
    param([object]$Actual,[string[]]$Expected)
    if ($Actual -isnot [array] -or $Actual.Count -ne $Expected.Count) { throw 'Plus module count does not match reviewed selection.' }
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $approved=[Collections.Generic.HashSet[string]]::new($Expected,[StringComparer]::Ordinal)
    foreach ($name in $Actual) {
        if ($name -isnot [string] -or $name -cnotmatch '\A[a-z0-9]+\z' -or -not $approved.Contains($name) -or -not $seen.Add($name)) { throw 'Unknown, ambiguous or duplicate Plus module identifier.' }
    }
}
function Assert-Build07PlusManifest {
    param([object]$Manifest)
    Assert-Patch11ReceiptFields -Record $Manifest -Required @('profile','backends','commands')
    if (-not (Test-Patch11ExactString -Actual $Manifest.profile -Expected 'plus')) { throw 'Exact Plus manifest required, never Core.' }
    Assert-Build07ExactSet -Actual $Manifest.backends -Expected @('crypt','drive','local','union')
    Assert-Build07ExactSet -Actual $Manifest.commands -Expected @('about','authorize','backend','cat','check','checksum','cmount','config','copy','copyto','cryptcheck','dedupe','delete','deletefile',
        'listremotes','ls','lsd','lsf','lsjson','mkdir','mount','move','moveto','obscure','rc','rmdir','rmdirs','size','version')
    if (-not (Test-NoDuplicateModules -Manifest $Manifest) -or -not (Test-RequiredModules -Manifest $Manifest)) { throw 'Reviewed Plus module policy refused manifest.' }
}
function Assert-Build07PlusVector {
    param([object]$Normalized,[object]$Vector,[string]$ExpectedOutput)
    if ($Normalized -isnot [pscustomobject] -or
        -not (Test-Patch11ExactString -Actual $Normalized.Profile -Expected 'plus') -or
        -not (Test-Patch11ExactString -Actual $Normalized.Tag -Expected 'v1.76.1') -or
        -not (Test-Patch11ExactString -Actual $Normalized.Version -Expected 'v1.76.1') -or
        -not (Test-Patch11ExactString -Actual $Normalized.VersionSuffix -Expected '-lite-plus') -or
        -not (Test-Patch11ExactString -Actual $Normalized.Target -Expected 'windows/amd64') -or
        -not (Test-Patch11ExactString -Actual $Normalized.Output -Expected 'dist/rclone-lite-plus.exe') -or
        -not (Test-Patch11ExactString -Actual $Normalized.ModuleManifest -Expected 'config/modules-plus.json') -or
        $Normalized.ModuleManifestSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        $Normalized.BuildExecuted -isnot [bool] -or $Normalized.BuildExecuted -or
        $Normalized.RuntimeVerified -isnot [bool] -or $Normalized.RuntimeVerified) { throw 'Exact normalized Plus profile required.' }
    [string[]]$wanted=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags','-s -X github.com/rclone/rclone/fs.Version=v1.76.1-lite-plus','-o',$ExpectedOutput,'.')
    if ($Vector -isnot [string[]] -or $Vector.Count -ne $wanted.Count) { throw 'Typed Plus build vector required.' }
    for ($i=0;$i -lt $wanted.Count;$i++) {
        if (-not (Test-Patch11ExactString -Actual $Vector[$i] -Expected $wanted[$i])) { throw 'Reviewed Plus flags/version/output differ.' }
    }
}
function New-Build07PlusPatchPlan {
    # Pure exact expected profile/registry/diff. Actual source scope is
    # established independently by the shared approved lab, not here.
    param([object]$Manifest)
    Assert-Build07PlusManifest -Manifest $Manifest
    $plan=@(New-Patch10Plan -Manifest $Manifest)
    if ($plan.Count -ne 2 -or $plan[0].Generated.SelectedCount -ne 4 -or $plan[0].Generated.ImportCount -ne 4 -or
        $plan[1].Generated.SelectedCount -ne 29 -or $plan[1].Generated.ImportCount -ne 30) { throw 'Exact Plus generated registry counts changed.' }
    $paths=[string[]]@($plan | ForEach-Object {$_.RelativePath})
    $records=@(foreach ($entry in $plan) {
        $diffFile=New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Modified.Text
        [pscustomobject]@{RelativePath=$entry.RelativePath;BeforeSHA256=$entry.Stock.SHA256;AfterSHA256=$entry.Modified.SHA256;SelectedCount=$entry.Generated.SelectedCount
            ImportCount=$entry.Generated.ImportCount;UnifiedDiff=$diffFile.UnifiedDiff;RemovedLines=$diffFile.RemovedLines}
    })
    $combined=($records | ForEach-Object {$_.UnifiedDiff}) -join ''
    if (($records | Measure-Object -Property RemovedLines -Sum).Sum -ne 114) { throw 'Exact Plus registry pruning count changed.' }
    return [pscustomobject]@{Profile='plus';ChangedPaths=$paths;RegistryChecks=$records;DiffSHA256=(Get-Patch10Hash -Text $combined);RemovedLines=114;AddedLines=0;SelectedBackends=4;SelectedCommands=29}
}
function Read-Build07PlusPreflight {
    # Call only after explicit profile-specific hosted approval.
    param([string]$WorkspaceRoot)
    $root=Resolve-Build04Workspace -Root $WorkspaceRoot
    $normalized=Read-BuildProfile -Path (Join-Path $root 'config/build.json') -WorkspaceRoot $root
    $repo=Resolve-Build01Root -Root $script:Build07RepoRoot
    $manifestPath=[IO.Path]::Combine($repo,'config','modules-plus.json')
    if (-not (Test-PathWithinWorkspace -Path $manifestPath -WorkspaceRoot $repo)) { throw 'Unsafe reviewed Plus module manifest.' }
    $manifest=Read-ModuleManifest -Path $manifestPath
    $manifestSha=Get-Sha256 -Path $manifestPath
    Assert-Build07PlusManifest -Manifest $manifest
    $vector=New-BuildFlags -Profile $normalized -WorkspaceRoot $root
    $target=[IO.Path]::Combine($root,'dist','rclone-lite-plus.exe')
    Assert-Build07PlusVector -Normalized $normalized -Vector $vector -ExpectedOutput $target
    if (-not (Test-Patch11ExactString -Actual $manifestSha -Expected $normalized.ModuleManifestSha256)) { throw 'Reviewed Plus manifest hash differs from build profile.' }
    $patchPlan=New-Build07PlusPatchPlan -Manifest $manifest
    return [pscustomobject]@{Profile=$normalized;Manifest=$manifest;ManifestSha256=$manifestSha;ExpectedOutput=$target;Vector=$vector;PatchPlan=$patchPlan}
}
function New-Build07Blocked {
    param([string]$Stage,[string]$Reason,[AllowNull()][object]$Actual=$null)
    $attempted=$false;$executed=$false
    if ($null -ne $Actual) {
        if ($Actual.PSObject.Properties['BuildAttempted'] -and $Actual.BuildAttempted -is [bool]) { $attempted=$Actual.BuildAttempted }
        if ($Actual.PSObject.Properties['BuildExecuted'] -and $Actual.BuildExecuted -is [bool]) { $executed=$Actual.BuildExecuted }
    }
    return [pscustomobject]@{Id='BUILD-07';Profile='plus';Status='BLOCKED';Stage=$Stage;Reason=$Reason
        BuildAttempted=$attempted;BuildExecuted=$executed;PlusWrapperValidated=$false;RuntimeVerified=$false}
}

function Assert-Build07PlusReceipt {
    # Shared actual build receipt must bind to independently generated exact
    # Plus selectors/vector and the actual produced PE; never relabel a Core
    # result or a partial/failed operation as a successful Plus build.
    param([object]$Actual,[object]$Preflight,[string]$WorkspaceRoot)
    Assert-Patch11ReceiptFields -Record $Actual -Required @('Id','Profile','Status','Stage','Reason','BuildAttempted','BuildExecuted','BuildExitCode','VersionExitCode','Version','Target',
        'SourceSha256','VendorSha256','GoVersion','GoExeSha256','GoZipSha256','PatchProof','SelectedBackends','SelectedCommands','RegistryChecks','ProfileSourceScopeVerified','ProtectedCount',
        'OriginalUnchanged','ArgVector','ChildSettings','Artifact','ArtifactSha256','ArtifactBytes','Format','Machine','SourceTreeBefore','SourceTreeAfter','ArchivesUnchanged',
        'NoUserConfig','ModuleDownloadDisabled','RuntimeVerified','RequiredModules','VendorModules','VendorPackages','VendorExtraction','PriorRepeatability')
    Assert-Patch10True -Record $Actual -Names @('BuildAttempted','BuildExecuted','ProfileSourceScopeVerified','OriginalUnchanged','ArchivesUnchanged','NoUserConfig','ModuleDownloadDisabled')
    if (-not (Test-Patch11ExactString -Actual $Actual.Id -Expected 'BUILD-07') -or
        -not (Test-Patch11ExactString -Actual $Actual.Profile -Expected 'plus') -or
        -not (Test-Patch11ExactString -Actual $Actual.Status -Expected 'PASS') -or
        -not (Test-Patch11ExactString -Actual $Actual.Stage -Expected 'complete') -or $null -ne $Actual.Reason -or
        -not (Test-Patch11Integer -Value $Actual.BuildExitCode -Expected 0) -or -not (Test-Patch11Integer -Value $Actual.VersionExitCode -Expected 0) -or
        -not (Test-Patch11ExactString -Actual $Actual.Version -Expected 'rclone v1.76.1-lite-plus') -or
        -not (Test-Patch11ExactString -Actual $Actual.Target -Expected 'windows/amd64') -or
        -not (Test-Patch11ExactString -Actual $Actual.SourceSha256 -Expected '94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2') -or
        -not (Test-Patch11ExactString -Actual $Actual.VendorSha256 -Expected 'ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e') -or
        -not (Test-Patch11ExactString -Actual $Actual.GoVersion -Expected '1.27.5') -or
        -not (Test-Patch11ExactString -Actual $Actual.GoExeSha256 -Expected 'cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109') -or
        -not (Test-Patch11ExactString -Actual $Actual.GoZipSha256 -Expected 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847') -or
        -not (Test-Patch11ExactString -Actual $Actual.Format -Expected 'PE32+') -or
        -not (Test-Patch11ExactString -Actual $Actual.Machine -Expected 'amd64') -or
        $Actual.ArtifactSha256 -isnot [string] -or $Actual.ArtifactSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        ($Actual.ArtifactBytes -isnot [int] -and $Actual.ArtifactBytes -isnot [long]) -or $Actual.ArtifactBytes -lt 1 -or $Actual.ArtifactBytes -gt 512MB -or
        $Actual.RuntimeVerified -isnot [bool] -or $Actual.RuntimeVerified -or $Actual.ProtectedCount -ne 11 -or
        $Actual.RequiredModules -ne 270 -or $Actual.VendorModules -ne 270 -or $Actual.VendorPackages -ne 1187) { throw 'Shared Plus actual build receipt disagrees with exact source, vendor, Go, PE or build gate.' }
    Assert-Patch11ReceiptFields -Record $Actual.VendorExtraction -Required @('Files','Directories','Bytes')
    if ($Actual.VendorExtraction.Files -ne 8611 -or $Actual.VendorExtraction.Directories -ne 1633 -or $Actual.VendorExtraction.Bytes -ne 85824103) { throw 'Actual Plus signed vendor materialization count differs.' }
    Assert-Build07ExactSet -Actual $Actual.SelectedBackends -Expected ([string[]]$Preflight.Manifest.backends)
    Assert-Build07ExactSet -Actual $Actual.SelectedCommands -Expected ([string[]]$Preflight.Manifest.commands)
    Assert-Build07PlusVector -Normalized $Preflight.Profile -Vector $Actual.ArgVector -ExpectedOutput 'dist/rclone-lite-plus.exe'
    $patch=$Actual.PatchProof;$expected=$Preflight.PatchPlan
    Assert-Patch11ReceiptFields -Record $patch -Required @('Mode','ManifestSHA256','DiffSHA256','ChangedPaths','WorkContentHash','WorkMetadataHash','OriginalUnchanged','OnlyRegistryChanges','FreshFormatterCount')
    Assert-Patch10True -Record $patch -Names @('OriginalUnchanged','OnlyRegistryChanges')
    if (-not (Test-Patch11ExactString -Actual $patch.Mode -Expected 'FreshPlusIndependentSignedScope') -or
        -not (Test-Patch11ExactString -Actual $patch.ManifestSHA256 -Expected $Preflight.ManifestSha256) -or
        -not (Test-Patch11ExactString -Actual $patch.DiffSHA256 -Expected $expected.DiffSHA256) -or
        $patch.FreshFormatterCount -ne 2 -or $patch.ChangedPaths -isnot [array] -or $patch.ChangedPaths.Count -ne 2 -or
        $patch.WorkContentHash -isnot [string] -or $patch.WorkContentHash -cnotmatch '\A[0-9a-f]{64}\z' -or
        $patch.WorkMetadataHash -isnot [string] -or $patch.WorkMetadataHash -cnotmatch '\A[0-9a-f]{64}\z' -or
        $Actual.RegistryChecks -isnot [array] -or $Actual.RegistryChecks.Count -ne 2 -or $null -eq $Actual.PriorRepeatability) { throw 'Fresh independent Plus signed patch/formatter/scope and prior repeatability gate required.' }
    # Historical repeatability acceptance is the Core artifact gate (#80),
    # not Plus patch evidence. Require its explicit profile and actual path/
    # immutable identity, then independently validate the Plus checks below.
    $prior=$Actual.PriorRepeatability
    Assert-Patch11ReceiptFields -Record $prior -Required @('TestedHead','RunUrl','ArtifactRelativePath','ArtifactSHA256','ArtifactBytes','ArtifactGitBlob','HistoricalProfile')
    if ($prior.TestedHead -isnot [string] -or $prior.TestedHead -cnotmatch '\A[0-9a-f]{40}\z' -or
        $prior.RunUrl -isnot [string] -or $prior.RunUrl -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z' -or
        -not (Test-Patch11ExactString -Actual $prior.ArtifactRelativePath -Expected 'patches/v1.76.1-core.patch') -or
        -not (Test-Patch11ExactString -Actual $prior.ArtifactSHA256 -Expected '97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa') -or
        $prior.ArtifactBytes -ne 7066 -or $prior.ArtifactGitBlob -isnot [string] -or $prior.ArtifactGitBlob -cnotmatch '\A[0-9a-f]{40}\z' -or
        -not (Test-Patch11ExactString -Actual $prior.HistoricalProfile -Expected 'core')) { throw 'Prior accepted Core repeatability gate provenance differs.' }
    for ($i=0;$i -lt 2;$i++) {
        $entry=$expected.RegistryChecks[$i];$verified=$Actual.RegistryChecks[$i]
        Assert-Patch11ReceiptFields -Record $verified -Required @('RelativePath','BeforeSHA256','AfterSHA256','ImportCount','SelectedCount','ByteIdentical','AstUnchanged')
        Assert-Patch10True -Record $verified -Names @('ByteIdentical','AstUnchanged')
        if (-not (Test-Patch11ExactString -Actual $patch.ChangedPaths[$i] -Expected $entry.RelativePath) -or
            -not (Test-Patch11ExactString -Actual $verified.RelativePath -Expected $entry.RelativePath) -or
            -not (Test-Patch11ExactString -Actual $verified.BeforeSHA256 -Expected $entry.BeforeSHA256) -or
            -not (Test-Patch11ExactString -Actual $verified.AfterSHA256 -Expected $entry.AfterSHA256) -or
            $verified.ImportCount -ne $entry.ImportCount -or $verified.SelectedCount -ne $entry.SelectedCount) { throw 'Actual registry import/formatter byte pins do not match independent Plus plan.' }
    }
    $settings=$Actual.ChildSettings
    Assert-Patch11ReceiptFields -Record $settings -Required @('GOOS','GOARCH','CGO_ENABLED','GOTOOLCHAIN','GOPROXY','GOSUMDB','GOVCS')
    $wantedEnv=[ordered]@{GOOS='windows';GOARCH='amd64';CGO_ENABLED='0';GOTOOLCHAIN='local';GOPROXY='off';GOSUMDB='off';GOVCS='*:off'}
    foreach ($keyName in $wantedEnv.Keys) {
        if (-not (Test-Patch11ExactString -Actual $settings.$keyName -Expected $wantedEnv[$keyName])) { throw 'Actual Plus build child environment differs.' }
    }
    foreach ($tree in @($Actual.SourceTreeBefore,$Actual.SourceTreeAfter)) {
        Assert-Patch11ReceiptFields -Record $tree -Required @('Sha256','Files','Directories','Bytes')
        if ($tree.Sha256 -isnot [string] -or $tree.Sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
            $tree.Files -lt 1 -or $tree.Directories -lt 1 -or $tree.Bytes -lt 1) { throw 'Actual Plus source/vendor tree digest missing.' }
    }
    if (-not (Test-Patch11ExactString -Actual $Actual.SourceTreeBefore.Sha256 -Expected $Actual.SourceTreeAfter.Sha256) -or
        $Actual.SourceTreeBefore.Files -ne $Actual.SourceTreeAfter.Files -or
        $Actual.SourceTreeBefore.Directories -ne $Actual.SourceTreeAfter.Directories -or
        $Actual.SourceTreeBefore.Bytes -ne $Actual.SourceTreeAfter.Bytes) { throw 'Shared Plus source/vendor changed during build.' }
    # Confirm the produced artifact through the reviewed local workspace guard;
    # no executing a second version probe or any other executable here.
    $workspace=Resolve-Build04Workspace -Root $WorkspaceRoot
    $expectedArtifact=[IO.Path]::Combine($workspace,'dist','rclone-lite-plus.exe')
    if (-not (Test-Patch11ExactString -Actual $Actual.Artifact -Expected $expectedArtifact) -or
        -not (Test-PathWithinWorkspace -Path $expectedArtifact -WorkspaceRoot $workspace)) { throw 'Actual Plus artifact path is not exact reviewed output.' }
    $pe=Get-Build05PeIdentity -Path $expectedArtifact
    if (-not (Test-Patch11ExactString -Actual $pe.Format -Expected 'PE32+') -or
        -not (Test-Patch11ExactString -Actual $pe.Machine -Expected 'amd64') -or
        -not (Test-Patch11ExactString -Actual $pe.Sha256 -Expected $Actual.ArtifactSha256) -or $pe.Bytes -ne $Actual.ArtifactBytes) { throw 'Actual Plus output PE/hash/size does not match shared verified receipt.' }
}
function Build-LitePlus {
    <#
    .SYNOPSIS
    Compile the exact reviewed Windows AMD64 Plus profile only in its
    separately approved hosted disposable build lab. This wrapper delegates
    to the shared bounded Lite-build owner after explicit approval, checks
    fixed Plus preflight and actual receipt, and re-reads only the guarded
    output PE. No Core interchange, user config, module download, Drive API,
    mount/runtime test, release, machine install or alternate build flags.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Source,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][string]$GoArchivePath,
        [Parameter(Mandatory)][string]$GoRoot,
        [Parameter(Mandatory)][object]$VerifiedExtraction
    )
    $actual=$null
    $approved=$false
    try {
        if ((Get-Command -Name Test-Build06ApprovedLab -CommandType Function -ErrorAction SilentlyContinue) -and
            (Get-Command -Name Invoke-Build06Lite -CommandType Function -ErrorAction SilentlyContinue)) {
            $gate=Test-Build06ApprovedLab -ProfileName plus
            $approved=($gate -is [bool] -and $gate)
        }
    } catch { $approved=$false }
    if (-not $approved) {
        return New-Build07Blocked -Stage 'approval' -Reason 'Explicit approved hosted Plus-only BUILD-07 workflow required; no build.'
    }
    try {
        $preflight=Read-Build07PlusPreflight -WorkspaceRoot $WorkspaceRoot
    } catch {
        return New-Build07Blocked -Stage 'plus-preflight' -Reason 'Exact normalized Plus profile, manifest and build vector required; no build.'
    }
    try {
        $actual=Invoke-Build06Lite -ProfileName plus -Source $Source -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -GoArchivePath $GoArchivePath -GoRoot $GoRoot -VerifiedExtraction $VerifiedExtraction
        # Preserve the shared actual BLOCKED receipt (including truthful
        # attempted/executed flags) only when its issue/profile/status bind.
        if ($null -ne $actual -and $actual.PSObject.Properties['Id'] -and $actual.PSObject.Properties['Profile'] -and $actual.PSObject.Properties['Status'] -and
            (Test-Patch11ExactString -Actual $actual.Id -Expected 'BUILD-07') -and (Test-Patch11ExactString -Actual $actual.Profile -Expected 'plus') -and
            (Test-Patch11ExactString -Actual $actual.Status -Expected 'BLOCKED')) {
            $actual | Add-Member -NotePropertyName PlusWrapperValidated -NotePropertyValue $false -Force
            return $actual
        }
        Assert-Build07PlusReceipt -Actual $actual -Preflight $preflight -WorkspaceRoot $WorkspaceRoot
        $actual | Add-Member -NotePropertyName PlusWrapperValidated -NotePropertyValue $true -Force
        return $actual
    } catch {
        return New-Build07Blocked -Stage 'plus-receipt' -Reason 'Shared Plus compile or exact final proof failed; no successful build claimed.' -Actual $actual
    }
}
