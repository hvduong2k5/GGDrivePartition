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
    param([string]$Stage,[string]$Reason,[AllowNull()][object]$Actual=$null,[string]$FailureStage='none',[string]$FailureField='none')
    $attempted=$false;$executed=$false
    if ($null -ne $Actual) {
        if ($Actual.PSObject.Properties['BuildAttempted'] -and $Actual.BuildAttempted -is [bool]) { $attempted=$Actual.BuildAttempted }
        if ($Actual.PSObject.Properties['BuildExecuted'] -and $Actual.BuildExecuted -is [bool]) { $executed=$Actual.BuildExecuted }
    }
    return [pscustomobject]@{Id='BUILD-07';Profile='plus';Status='BLOCKED';Stage=$Stage;Reason=$Reason
        BuildAttempted=$attempted;BuildExecuted=$executed;PlusWrapperValidated=$false;RuntimeVerified=$false;FailureStage=$FailureStage;FailureField=$FailureField}
}

function Assert-Build07Proof {
    param([bool]$Passed,[string]$Stage,[string]$Field)
    if (-not $Passed) { throw ('BUILD07_RECEIPT:'+ $Stage + ':' + $Field) }
}
function Assert-Build07ExactChildSettings {
    param([object]$Settings)
    # This is an environment map, NOT a general PATCH-11 receipt field map.
    # CGO_ENABLED legitimately includes an underscore. Exact key names,
    # ordinal uniqueness/case-alias rejection and exact string values only.
    $wanted=[ordered]@{GOOS='windows';GOARCH='amd64';CGO_ENABLED='0';GOTOOLCHAIN='local';GOPROXY='off';GOSUMDB='off';GOVCS='*:off'}
    Assert-Build07Proof -Passed ($null -ne $Settings -and $Settings -isnot [array] -and ($Settings -is [Collections.IDictionary] -or $Settings -is [pscustomobject])) -Stage 'child-environment' -Field 'ChildSettings'
    $names=if ($Settings -is [Collections.IDictionary]) {@($Settings.Keys)} else {@($Settings.PSObject.Properties.Name)}
    Assert-Build07Proof -Passed ($names.Count -eq $wanted.Count) -Stage 'child-environment' -Field 'KeyCount'
    foreach ($keyName in $wanted.Keys) {
        $exact=@($names | Where-Object {$_ -is [string] -and [string]::Equals($_,$keyName,[StringComparison]::Ordinal)}).Count
        $aliases=@($names | Where-Object {$_ -is [string] -and [string]::Equals($_,$keyName,[StringComparison]::OrdinalIgnoreCase)}).Count
        Assert-Build07Proof -Passed ($exact -eq 1 -and $aliases -eq 1) -Stage 'child-environment' -Field $keyName
        $actualValue=if ($Settings -is [Collections.IDictionary]) {$Settings[$keyName]} else {$Settings.$keyName}
        Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $actualValue -Expected $wanted[$keyName]) -Stage 'child-environment' -Field $keyName
    }
}
function Assert-Build07PlusReceiptMetadata {
    # Pure validation of the exact shared result shape. Does not reread an
    # artifact or prove actual compilation from a fixture. Caller must still
    # validate the final real file with Assert-Build07PlusReceipt.
    param([object]$Actual,[object]$Preflight)
    $checkStage='receipt-shape';$checkField='Receipt'
    try {
        Assert-Patch11ReceiptFields -Record $Actual -Required @('Id','Profile','Status','Stage','Reason','BuildAttempted','BuildExecuted','BuildExitCode','VersionExitCode','Version','Target',
            'SourceSha256','VendorSha256','GoVersion','GoExeSha256','GoZipSha256','PatchProof','SelectedBackends','SelectedCommands','RegistryChecks','ProfileSourceScopeVerified','ProtectedCount',
            'OriginalUnchanged','ArgVector','ChildSettings','Artifact','ArtifactSha256','ArtifactBytes','Format','Machine','SourceTreeBefore','SourceTreeAfter','ArchivesUnchanged',
            'NoUserConfig','ModuleDownloadDisabled','RuntimeVerified','RequiredModules','VendorModules','VendorPackages','VendorExtraction','PriorRepeatability')
        $checkStage='build-identity'
        foreach ($checkField in @('BuildAttempted','BuildExecuted','ProfileSourceScopeVerified','OriginalUnchanged','ArchivesUnchanged','NoUserConfig','ModuleDownloadDisabled')) {
            Assert-Build07Proof -Passed ($Actual.$checkField -is [bool] -and $Actual.$checkField) -Stage $checkStage -Field $checkField
        }
        $expectedStrings=[ordered]@{
            Id='BUILD-07';Profile='plus';Status='PASS';Stage='complete';Version='rclone v1.76.1-lite-plus';Target='windows/amd64'
            SourceSha256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2'
            VendorSha256='ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e';GoVersion='1.27.5'
            GoExeSha256='cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109'
            GoZipSha256='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847';Format='PE32+';Machine='amd64'
        }
        foreach ($checkField in $expectedStrings.Keys) {
            Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $Actual.$checkField -Expected $expectedStrings[$checkField]) -Stage $checkStage -Field $checkField
        }
        Assert-Build07Proof -Passed ($null -eq $Actual.Reason) -Stage $checkStage -Field 'Reason'
        foreach ($checkField in @('BuildExitCode','VersionExitCode')) {
            Assert-Build07Proof -Passed (Test-Patch11Integer -Value $Actual.$checkField -Expected 0) -Stage $checkStage -Field $checkField
        }
        Assert-Build07Proof -Passed ($Actual.ArtifactSha256 -is [string] -and $Actual.ArtifactSha256 -cmatch '\A[0-9a-f]{64}\z') -Stage $checkStage -Field 'ArtifactSha256'
        Assert-Build07Proof -Passed (($Actual.ArtifactBytes -is [int] -or $Actual.ArtifactBytes -is [long]) -and $Actual.ArtifactBytes -ge 1 -and $Actual.ArtifactBytes -le 512MB) -Stage $checkStage -Field 'ArtifactBytes'
        Assert-Build07Proof -Passed ($Actual.RuntimeVerified -is [bool] -and -not $Actual.RuntimeVerified) -Stage $checkStage -Field 'RuntimeVerified'
        $numbers=[ordered]@{ProtectedCount=11;RequiredModules=270;VendorModules=270;VendorPackages=1187}
        foreach ($checkField in $numbers.Keys) {
            Assert-Build07Proof -Passed (Test-Patch11Integer -Value $Actual.$checkField -Expected $numbers[$checkField]) -Stage $checkStage -Field $checkField
        }

        $checkStage='signed-vendor';$checkField='VendorExtraction'
        Assert-Patch11ReceiptFields -Record $Actual.VendorExtraction -Required @('Files','Directories','Bytes')
        $vendorCounts=[ordered]@{Files=8611;Directories=1633;Bytes=85824103}
        foreach ($checkField in $vendorCounts.Keys) {
            Assert-Build07Proof -Passed (Test-Patch11Integer -Value $Actual.VendorExtraction.$checkField -Expected $vendorCounts[$checkField]) -Stage $checkStage -Field $checkField
        }
        $checkStage='plus-selection';$checkField='SelectedBackends'
        Assert-Build07ExactSet -Actual $Actual.SelectedBackends -Expected ([string[]]$Preflight.Manifest.backends)
        $checkField='SelectedCommands'
        Assert-Build07ExactSet -Actual $Actual.SelectedCommands -Expected ([string[]]$Preflight.Manifest.commands)
        $checkStage='typed-vector';$checkField='ArgVector'
        Assert-Build07PlusVector -Normalized $Preflight.Profile -Vector $Actual.ArgVector -ExpectedOutput 'dist/rclone-lite-plus.exe'
        $checkStage='plus-patch';$checkField='PatchProof'
        $patch=$Actual.PatchProof;$expected=$Preflight.PatchPlan
        Assert-Patch11ReceiptFields -Record $patch -Required @('Mode','ManifestSHA256','DiffSHA256','ChangedPaths','WorkContentHash','WorkMetadataHash','OriginalUnchanged','OnlyRegistryChanges','FreshFormatterCount')
        foreach ($checkField in @('OriginalUnchanged','OnlyRegistryChanges')) {
            Assert-Build07Proof -Passed ($patch.$checkField -is [bool] -and $patch.$checkField) -Stage $checkStage -Field $checkField
        }
        $patchExpected=[ordered]@{Mode='FreshPlusIndependentSignedScope';ManifestSHA256=$Preflight.ManifestSha256;DiffSHA256=$expected.DiffSHA256}
        foreach ($checkField in $patchExpected.Keys) {Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $patch.$checkField -Expected $patchExpected[$checkField]) -Stage $checkStage -Field $checkField}
        Assert-Build07Proof -Passed (Test-Patch11Integer -Value $patch.FreshFormatterCount -Expected 2) -Stage $checkStage -Field 'FreshFormatterCount'
        Assert-Build07Proof -Passed ($patch.ChangedPaths -is [array] -and $patch.ChangedPaths.Count -eq 2) -Stage $checkStage -Field 'ChangedPaths'
        foreach ($checkField in @('WorkContentHash','WorkMetadataHash')) {
            Assert-Build07Proof -Passed ($patch.$checkField -is [string] -and $patch.$checkField -cmatch '\A[0-9a-f]{64}\z') -Stage $checkStage -Field $checkField
        }
        Assert-Build07Proof -Passed ($Actual.RegistryChecks -is [array] -and $Actual.RegistryChecks.Count -eq 2) -Stage $checkStage -Field 'RegistryChecks'

        # Historical Core repeatability is separate, never Plus patch proof.
        $checkStage='historical-core-gate';$checkField='PriorRepeatability'
        $prior=$Actual.PriorRepeatability
        Assert-Patch11ReceiptFields -Record $prior -Required @('TestedHead','RunUrl','ArtifactRelativePath','ArtifactSHA256','ArtifactBytes','ArtifactGitBlob','HistoricalProfile')
        Assert-Build07Proof -Passed ($prior.TestedHead -is [string] -and $prior.TestedHead -cmatch '\A[0-9a-f]{40}\z') -Stage $checkStage -Field 'TestedHead'
        Assert-Build07Proof -Passed ($prior.RunUrl -is [string] -and $prior.RunUrl -cmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z') -Stage $checkStage -Field 'RunUrl'
        Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $prior.ArtifactRelativePath -Expected 'patches/v1.76.1-core.patch') -Stage $checkStage -Field 'ArtifactRelativePath'
        Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $prior.ArtifactSHA256 -Expected '97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa') -Stage $checkStage -Field 'ArtifactSHA256'
        Assert-Build07Proof -Passed (Test-Patch11Integer -Value $prior.ArtifactBytes -Expected 7066) -Stage $checkStage -Field 'ArtifactBytes'
        Assert-Build07Proof -Passed ($prior.ArtifactGitBlob -is [string] -and $prior.ArtifactGitBlob -cmatch '\A[0-9a-f]{40}\z') -Stage $checkStage -Field 'ArtifactGitBlob'
        Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $prior.HistoricalProfile -Expected 'core') -Stage $checkStage -Field 'HistoricalProfile'

        for ($i=0;$i -lt 2;$i++) {
            $checkStage=if ($i -eq 0) {'registry-backend'} else {'registry-command'}
            $checkField='RegistryChecks'
            $entry=$expected.RegistryChecks[$i];$verified=$Actual.RegistryChecks[$i]
            Assert-Patch11ReceiptFields -Record $verified -Required @('RelativePath','BeforeSHA256','AfterSHA256','ImportCount','SelectedCount','ByteIdentical','AstUnchanged')
            foreach ($checkField in @('ByteIdentical','AstUnchanged')) {Assert-Build07Proof -Passed ($verified.$checkField -is [bool] -and $verified.$checkField) -Stage $checkStage -Field $checkField}
            Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $patch.ChangedPaths[$i] -Expected $entry.RelativePath) -Stage $checkStage -Field 'ChangedPaths'
            foreach ($checkField in @('RelativePath','BeforeSHA256','AfterSHA256')) {Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $verified.$checkField -Expected $entry.$checkField) -Stage $checkStage -Field $checkField}
            foreach ($checkField in @('ImportCount','SelectedCount')) {Assert-Build07Proof -Passed (Test-Patch11Integer -Value $verified.$checkField -Expected $entry.$checkField) -Stage $checkStage -Field $checkField}
        }
        $checkStage='child-environment';$checkField='ChildSettings'
        Assert-Build07ExactChildSettings -Settings $Actual.ChildSettings
        $checkStage='source-tree';$checkField='SourceTreeBefore'
        foreach ($tree in @($Actual.SourceTreeBefore,$Actual.SourceTreeAfter)) {
            Assert-Patch11ReceiptFields -Record $tree -Required @('Sha256','Files','Directories','Bytes')
            Assert-Build07Proof -Passed ($tree.Sha256 -is [string] -and $tree.Sha256 -cmatch '\A[0-9a-f]{64}\z' -and $tree.Files -ge 1 -and $tree.Directories -ge 1 -and $tree.Bytes -ge 1) -Stage $checkStage -Field 'TreeIdentity'
            $checkField='SourceTreeAfter'
        }
        Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $Actual.SourceTreeBefore.Sha256 -Expected $Actual.SourceTreeAfter.Sha256) -Stage $checkStage -Field 'Sha256'
        foreach ($checkField in @('Files','Directories','Bytes')) {
            Assert-Build07Proof -Passed ($Actual.SourceTreeBefore.$checkField -eq $Actual.SourceTreeAfter.$checkField) -Stage $checkStage -Field $checkField
        }
    } catch {
        # Propagate only controlled enum Stage/Field messages. For a lower
        # helper or unexpected type/property error use the tracked stage/field.
        $message=$_.Exception.Message
        if ($message -cmatch '\ABUILD07_RECEIPT:[a-z-]+:[A-Za-z0-9_]+\z') { throw $message }
        throw ('BUILD07_RECEIPT:'+$checkStage+':'+$checkField)
    }
}
function Assert-Build07PlusReceipt {
    param([object]$Actual,[object]$Preflight,[string]$WorkspaceRoot)
    Assert-Build07PlusReceiptMetadata -Actual $Actual -Preflight $Preflight
    try {
        $workspace=Resolve-Build04Workspace -Root $WorkspaceRoot
        $expectedArtifact=[IO.Path]::Combine($workspace,'dist','rclone-lite-plus.exe')
        Assert-Build07Proof -Passed ((Test-Patch11ExactString -Actual $Actual.Artifact -Expected $expectedArtifact) -and
            (Test-PathWithinWorkspace -Path $expectedArtifact -WorkspaceRoot $workspace)) -Stage 'artifact-path' -Field 'Artifact'
    } catch {throw 'BUILD07_RECEIPT:artifact-path:Artifact'}
    try { $pe=Get-Build05PeIdentity -Path $expectedArtifact }
    catch { throw 'BUILD07_RECEIPT:artifact-pe:ReadIdentity' }
    foreach ($fieldName in @('Format','Machine')) {
        Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $pe.$fieldName -Expected $Actual.$fieldName) -Stage 'artifact-pe' -Field $fieldName
    }
    Assert-Build07Proof -Passed (Test-Patch11ExactString -Actual $pe.Sha256 -Expected $Actual.ArtifactSha256) -Stage 'artifact-pe' -Field 'ArtifactSha256'
    Assert-Build07Proof -Passed ($pe.Bytes -eq $Actual.ArtifactBytes) -Stage 'artifact-pe' -Field 'ArtifactBytes'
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
        $failureStage='shared-invoke-or-receipt';$failureField='unknown'
        $diagnostic=$_.Exception.Message
        $stages=@('receipt-shape','build-identity','signed-vendor','plus-selection','typed-vector','plus-patch','historical-core-gate','registry-backend','registry-command','child-environment','source-tree','artifact-path','artifact-pe')
        $fields=@('Receipt','BuildAttempted','BuildExecuted','ProfileSourceScopeVerified','OriginalUnchanged','ArchivesUnchanged','NoUserConfig','ModuleDownloadDisabled','Id','Profile','Status','Stage','Version','Target',
            'SourceSha256','VendorSha256','GoVersion','GoExeSha256','GoZipSha256','Format','Machine','Reason','BuildExitCode','VersionExitCode','ArtifactSha256','ArtifactBytes','RuntimeVerified',
            'ProtectedCount','RequiredModules','VendorModules','VendorPackages','VendorExtraction','Files','Directories','Bytes','SelectedBackends','SelectedCommands','ArgVector','PatchProof','OnlyRegistryChanges',
            'Mode','ManifestSHA256','DiffSHA256','FreshFormatterCount','ChangedPaths','WorkContentHash','WorkMetadataHash','RegistryChecks','PriorRepeatability','TestedHead','RunUrl','ArtifactRelativePath',
            'ArtifactSHA256','ArtifactGitBlob','HistoricalProfile','ByteIdentical','AstUnchanged','RelativePath','BeforeSHA256','AfterSHA256','ImportCount','SelectedCount','ChildSettings','KeyCount',
            'GOOS','GOARCH','CGO_ENABLED','GOTOOLCHAIN','GOPROXY','GOSUMDB','GOVCS','SourceTreeBefore','SourceTreeAfter','TreeIdentity','Sha256','Artifact','ReadIdentity')
        if ($diagnostic -cmatch '\ABUILD07_RECEIPT:([a-z-]+):([A-Za-z0-9_]+)\z') {
            $candidateStage=$Matches[1];$candidateField=$Matches[2]
            if ($stages -ccontains $candidateStage -and $fields -ccontains $candidateField) {$failureStage=$candidateStage;$failureField=$candidateField}
        }
        return New-Build07Blocked -Stage 'plus-receipt' -Reason 'Shared Plus compile or exact final proof failed; no successful build claimed.' -Actual $actual -FailureStage $failureStage -FailureField $failureField
    }
}
