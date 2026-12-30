#requires -Version 7.2
# BUILD-17 private Lite compiler recipe from accepted BUILD-06 source blob 74ff15c7be011527ad55d5dc1b08d704cbb0e94f,
# exact Plus outer checks from accepted BUILD-07 source blob 88741411562d345871bf9db083cae27e823db6f4.
# Only new entry names, explicit BUILD-17 gate, same trusted repository root.
# No legacy function redefinition; declared only in dedicated reviewed runtime.
function Invoke-Build17Lite {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$ProfileName,[Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][string]$GoArchivePath,[Parameter(Mandatory)][string]$GoRoot,[Parameter(Mandatory)][object]$VerifiedExtraction)
    $identity=Get-Build06Identity -ProfileName $ProfileName
    $r=[ordered]@{Id=$identity.Id;Profile=$identity.Profile;Status='BLOCKED';Stage='approval';Reason=$null;Tag=$null;Commit=$null;Target='windows/amd64'
        SourceSha256=$null;VendorSha256=$null;SourceSigner=$null;VendorSigner=$null;GoVersion=$null;GoExeSha256=$null;GoZipSha256=$null;GoModSha256=$null
        PriorStock=$null;PriorRepeatability=$null;SelectedBackends=@();SelectedCommands=@();RegistryChecks=@();ProtectedCount=0;ProtectedChecks=@();ProfileSourceScopeVerified=$false;OriginalUnchanged=$false;PatchProof=$null
        VendorExtraction=$null;RequiredModules=$null;VendorModules=$null;VendorPackages=$null
        BuildAttempted=$false;BuildExecuted=$false;ArgVectorChecked=$false;ArgVectorExecuted=$false;ArgVector=$null;ChildSettingsObserved=$false;ChildSettings=$null
        BuildExitCode=$null;VersionExitCode=$null;Version=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null;Format=$null;Machine=$null;SizeDeltaVsStockBytes=$null
        SourceTreeBefore=$null;SourceTreeAfter=$null;OriginalBefore=$null;OriginalAfter=$null;ArchivesUnchanged=$false;StdoutBytes=$null;StderrBytes=$null;BuildElapsedMilliseconds=$null;LogPath=$null
        NoUserConfig=$true;ModuleDownloadDisabled=$true;PrivateRegistryPatchOnly=$true;RuntimeVerified=$false}
    if (!(Test-Build17ApprovedLab -ProfileName $ProfileName)) { $r.Reason='Exact approved hosted manual Lite profile workflow required; no build.';return [pscustomobject]$r }
    $tools=$null;$ordinaryGuard=$null;$vendorGuard=$null
    try {
        $r.Stage='isolation'
        $workspace=$null;$isolation=$null
        if (!(Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$workspace) -Status ([ref]$isolation)) -or
            $workspace -cne $WorkspaceRoot -or $isolation -cne 'Isolated' -or [IO.Path]::GetDirectoryName($workspace) -cne $LabRoot) { throw 'Exact isolated Lite workspace required.' }
        $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
        if ([IO.Path]::GetDirectoryName($LabRoot) -cne $runnerTemp -or [IO.Path]::GetFileName($LabRoot) -cnotmatch '\Aggdp-lite-[0-9a-f]{32}\z') { throw 'Exact disposable Lite lab required.' }
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $workspace
        $r.Tag=$lock.tag;$r.Commit=$lock.commit;$r.GoZipSha256=$lock.toolchain.sha256
        $r.PriorStock=Read-Build06PriorStock -Lock $lock
        $r.PriorRepeatability=Read-Build06RepeatabilityGate -Lock $lock
        $comPath=Join-Path (Resolve-Build01Root -Root $script:Build17RepoRoot) 'reports/com/COM-11.json'
        if (!(Test-PathWithinWorkspace -Path $comPath -WorkspaceRoot $script:Build17RepoRoot)) { throw 'Unsafe COM-11 evidence.' }
        $com=Read-Build01ExactJson -Path $comPath -MaxBytes 1MB
        if ($com.id -cne 'COM-11' -or $com.issue -ne 41 -or $com.status -cne 'PASS' -or !(Get-Command Invoke-CheckedCommand -CommandType Function -ErrorAction SilentlyContinue)) { throw 'COM-11 prerequisite missing.' }
        $r.Stage='profile-preflight'
        $buildProfile=Read-BuildProfile -Path (Join-Path $workspace 'config/build.json') -WorkspaceRoot $workspace
        $manifestEvidence=Get-Build06ReviewedManifest -Identity $identity
        $manifest=$manifestEvidence.Manifest
        $vector=New-BuildFlags -Profile $buildProfile -WorkspaceRoot $workspace
        Assert-Build06Profile -Identity $identity -Profile $buildProfile -Manifest $manifestEvidence -Vector $vector -WorkspaceRoot $workspace -Stock $r.PriorStock
        $r.SelectedBackends=[string[]]@($manifest.backends);$r.SelectedCommands=[string[]]@($manifest.commands)
        $outPath=$vector[9]
        $original=Join-Path $workspace "upstream/$($lock.tag)"
        if ($VerifiedExtraction.Id -cne 'SRC-08' -or $VerifiedExtraction.Status -cne 'PASS' -or $VerifiedExtraction.Stage -cne 'complete' -or $null -ne $VerifiedExtraction.Reason -or
            $null -ne $VerifiedExtraction.Diagnostic -or $VerifiedExtraction.Version -cne $lock.tag -or $VerifiedExtraction.Archive -cne $lock.sourceArchive -or
            $VerifiedExtraction.AuthenticatedDigest -cne $lock.sha256 -or $VerifiedExtraction.Destination -cne $original -or $VerifiedExtraction.Files -ne 2850 -or $VerifiedExtraction.Directories -ne 562 -or $VerifiedExtraction.Bytes -ne 41878722) { throw 'Actual signed original extraction required.' }
        $r.Stage='toolchain'
        $tools=Get-Patch09VerifiedToolchain -LabRoot $LabRoot -GoArchivePath $GoArchivePath -GoRoot $GoRoot -TimeoutSeconds 8
        if ($tools.Version -cne $lock.toolchain.goVersion -or $tools.Platform -cne 'windows/amd64' -or $tools.ArchiveSHA256 -cne $lock.toolchain.sha256 -or $tools.GoMember.SHA256 -cne $r.PriorStock.GoExeSha256) { throw 'Exact portable Go does not match stock baseline.' }
        $r.GoVersion=$tools.Version;$r.GoExeSha256=$tools.GoMember.SHA256
        $private=New-Build05PrivateEnvironment -WorkspaceRoot $workspace -GoExe $tools.GoExe

        $r.Stage='signed-inputs'
        $sourcePath=Join-Path $workspace "upstream/downloads/$($lock.sourceArchive)"
        $vendorAsset="rclone-$($lock.tag)-vendor.tar.gz";$vendorPath=Join-Path $workspace "upstream/downloads/$vendorAsset"
        if ($Source -cne $sourcePath -or !(Test-PathWithinWorkspace -Path $Source -WorkspaceRoot $workspace) -or !(Test-PathWithinWorkspace -Path $vendorPath -WorkspaceRoot $workspace) -or !(Test-PathWithinWorkspace -Path $original -WorkspaceRoot $workspace)) { throw 'Exact signed archive path required.' }
        $ordinary=Get-Src07CheckedArchive -Path $Source;$vendor=Get-Src07CheckedArchive -Path $vendorPath
        if ($ordinary.Length -ne $lock.sourceArchiveBytes -or $vendor.Length -ne 17562899) { throw 'Lite archive byte count mismatch.' }
        $ordinaryGuard=[IO.File]::Open($ordinary.Path,'Open','Read','Read');$vendorGuard=[IO.File]::Open($vendor.Path,'Open','Read','Read')
        $vendorReport=Read-Build04Report -Relative 'reports/build/BUILD-03.json'
        $priorVendor=$vendorReport.actualVerifiedMetadata
        if ($vendorReport.id -cne 'BUILD-03' -or $vendorReport.status -cne 'PASS' -or $priorVendor.status -cne 'PASS' -or $priorVendor.stage -cne 'complete' -or
            $priorVendor.sourceDigest -cne $lock.sha256 -or $priorVendor.vendorSigner -cne $lock.primaryFingerprint -or !$priorVendor.metadataConsistent -or $priorVendor.vendorDigest -cne 'ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e') { throw 'Exact accepted vendor proof unavailable.' }
        $ordinaryProof=Verify-SourceArchive -Path $ordinary.Path -Hash $lock.sha256 -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $ordinaryProof -Tag $lock.tag -Asset $lock.sourceArchive -Digest $lock.sha256 -Primary $lock.primaryFingerprint -Bytes $ordinaryGuard.Length
        if ($ordinaryProof.SignerFingerprint -cne $lock.signerFingerprint -or $ordinaryProof.SignatureHashAlgorithm -cne $lock.signatureHashAlgorithm) { throw 'Lite source signature differs from lock.' }
        $vendorProof=Verify-SourceArchive -Path $vendor.Path -Hash $priorVendor.vendorDigest -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $vendorProof -Tag $lock.tag -Asset $vendorAsset -Digest $priorVendor.vendorDigest -Primary $priorVendor.vendorSigner -Bytes $vendorGuard.Length
        $r.SourceSha256=$ordinaryProof.ExpectedHash;$r.SourceSigner=$ordinaryProof.PrimaryFingerprint;$r.VendorSha256=$vendorProof.ExpectedHash;$r.VendorSigner=$vendorProof.PrimaryFingerprint
        $r.OriginalBefore=Get-Build05TreeDigest -Root $original

        $r.Stage='exact-private-patch'
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName $identity.Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 100
        if ($copied.Status -cne 'PASS' -or $copied.Profile -cne $identity.Profile -or $copied.AuthenticatedDigest -cne $lock.sha256) { throw 'Fresh signed Lite source copy failed.' }
        $work=$copied.Destination
        if ($work -cne (Join-Path $workspace "work/$($identity.Profile)/$($lock.tag)")) { throw 'Lite work path not exact.' }
        $paths=@((Join-Path $work 'backend/all/all.go'),(Join-Path $work 'cmd/all/all.go'))
        $backend=Generate-BackendImportBlock -Manifest $manifest;$command=Generate-CommandImportBlock -Manifest $manifest
        $patch=Replace-RegistryImportBlock -Path $paths -Block @($backend,$command) -Manifest $manifest -WorkspaceRoot $workspace -VerifiedCopy $copied -VerifiedExtraction $VerifiedExtraction -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90 -ParserTimeoutSeconds 30 -TotalTimeoutSeconds 180
        if ($patch.Status -cne 'PASS' -or $patch.Profile -cne $identity.Profile -or !$patch.OriginalUnchanged -or !$patch.OnlyImportBlocksChanged -or $patch.PartialOrUnknown) { throw 'Fresh exact private Lite registry patch failed.' }
        $formatted=Format-GoSource -Path $paths -Manifest $manifest -PatchEvidence $patch -VerifiedCopy $copied -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -GoArchivePath $GoArchivePath -GoRoot $GoRoot -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90 -TotalTimeoutSeconds 270
        if ($formatted.Status -cne 'PASS' -or $formatted.Profile -cne $identity.Profile -or $formatted.FormattedCount -ne 2 -or !$formatted.OriginalUnchanged -or !$formatted.ScopeUnchanged -or !$formatted.NoRegistryWrite) { throw 'Fresh verified formatter proof failed.' }
        $diff=Get-SourceDiff -Original $original -Modified $work -Manifest $manifest -WorkspaceRoot $workspace -VerifiedCopy $copied -PatchEvidence $patch -FormatEvidence $formatted -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 120 -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90
        if ($diff.Status -cne 'PASS' -or $diff.Profile -cne $identity.Profile -or $diff.FormatEvidenceMode -cne 'DirectSuccessfulReceipt' -or !$diff.SourceScopeRechecked) { throw 'Fresh exact Lite diff failed.' }
        $allowed=Test-AllowedChangedPaths -Diff $diff -Manifest $manifest
        if ($allowed.Status -cne 'PASS' -or !$allowed.Valid -or $allowed.ChangedCount -ne 2 -or $allowed.AddedLines -ne 0) { throw 'Lite change scope includes unreviewed content.' }
        if ($identity.Profile -ceq 'core') {
            $artifact=Read-Build06PinnedText -Kind CorePatch
            if ($diff.DiffSha256 -cne $artifact.SHA256 -or ![string]::Equals($diff.UnifiedDiff,$artifact.Text,[StringComparison]::Ordinal) -or $allowed.DiffSha256 -cne $r.PriorRepeatability.ArtifactSHA256) { throw 'Fresh Core patch differs from accepted tracked repeatable artifact.' }
            $core=Test-CoreSourceUnchanged -WorkspaceRoot $workspace -Manifest $manifest -VerifiedCopy $copied -Diff $diff -AllowedEvidence $allowed -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 120 -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90
            if ($core.Status -cne 'PASS' -or !$core.Valid -or !$core.CoreSourceUnchanged -or !$core.OriginalUnchanged -or $core.ProtectedCount -ne 11 -or
                $core.DiffSha256 -cne $artifact.SHA256 -or $core.WorkContentHash -cne $r.PriorRepeatability.WorkContentHash) { throw 'Fresh Core protected scope failed.' }
            $r.ProtectedChecks=$core.ProtectedChecks;$r.ProtectedCount=$core.ProtectedCount
            $mode='FreshCorePATCH12'
        } else {
            # Actual Plus independent whole-tree signed scope and all the same
            # protected representative files, not a reused Core-only report.
            $scope=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName plus -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $copied -IncludeRelativeChanges -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 100
            Assert-Patch12Scope -Scope $scope -Copy $copied -Allowed $allowed
            $r.ProtectedChecks=Get-Build06ProtectedChecks -Original $original -Work $work
            $r.ProtectedCount=$r.ProtectedChecks.Count
            $mode='FreshPlusIndependentSignedScope'
        }
        $registry=[Collections.Generic.List[object]]::new()
        foreach ($fmt in $formatted.Files) {
            $prior=@($allowed.Files | Where-Object RelativePath -CEQ $fmt.RelativePath)
            if ($prior.Count -ne 1 -or $prior[0].AfterSHA256 -cne $fmt.OutputSHA256 -or !$fmt.ByteIdentical -or !$fmt.AstUnchanged) { throw 'Actual Lite registry proof mismatch.' }
            $selectedCount=if ($fmt.RelativePath -ceq 'backend/all/all.go') {$manifest.backends.Count} elseif ($fmt.RelativePath -ceq 'cmd/all/all.go') {$manifest.commands.Count} else {throw 'Unexpected registry proof.'}
            $registry.Add([pscustomobject]@{RelativePath=$fmt.RelativePath;BeforeSHA256=$prior[0].BeforeSHA256;AfterSHA256=$fmt.OutputSHA256;ImportCount=$fmt.ImportCount;SelectedCount=$selectedCount;ByteIdentical=$fmt.ByteIdentical;AstUnchanged=$fmt.AstUnchanged})
        }
        if ($registry.Count -ne 2 -or $r.ProtectedCount -ne 11) { throw 'Incomplete Lite registry/protected proofs.' }
        $r.RegistryChecks=$registry.ToArray();$r.ProfileSourceScopeVerified=$true
        $r.PatchProof=[ordered]@{Mode=$mode;ManifestSHA256=$manifestEvidence.SHA256;DiffSHA256=$allowed.DiffSha256;ChangedPaths=$allowed.ChangedPaths;WorkContentHash=$allowed.WorkContentHash;WorkMetadataHash=$allowed.WorkMetadataHash;OriginalUnchanged=$true;OnlyRegistryChanges=$true;FreshFormatterCount=$formatted.FormattedCount}

        $r.Stage='signed-vendor'
        $vendorRoot=Join-Path $work 'vendor'
        if (!(Test-PathWithinWorkspace -Path $work -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $vendorRoot)) { throw 'Unsafe Lite work or vendor overlay refused.' }
        [void][IO.Directory]::CreateDirectory($vendorRoot)
        $extracted=Invoke-Build05Extractor -GoExe $tools.GoExe -Archive $vendor.Path -Destination $vendorRoot -Prefix 'vendor' -Private $private
        if ($extracted.Prefix -cne 'vendor' -or $extracted.Files -ne $priorVendor.vendorFiles -or $extracted.Directories -ne $priorVendor.vendorDirectories -or $extracted.Bytes -ne $priorVendor.vendorBytes) { throw 'Actual signed Lite vendor count mismatch.' }
        $r.VendorExtraction=[ordered]@{Files=$extracted.Files;Directories=$extracted.Directories;Bytes=$extracted.Bytes}
        $r.GoModSha256=Get-Build05FileHash -Path (Join-Path $work 'go.mod')
        if ($r.GoModSha256 -cne $priorVendor.authenticatedGoModDigest) { throw 'Lite go.mod differs from signed source.' }
        $catalog=Test-Build03VendorConsistency -Source $work -WorkspaceRoot $workspace -TimeoutSeconds 90
        if (!$catalog.MetadataConsistent -or $catalog.GoVersion -cne $lock.toolchain.requiredGoVersion -or $catalog.RequiredModules -ne $priorVendor.requiredModules -or
            $catalog.VendorModules -ne $priorVendor.vendorModules -or $catalog.VendorPackages -ne $priorVendor.vendorPackages) { throw 'Fresh Lite vendor consistency mismatch.' }
        $r.RequiredModules=$catalog.RequiredModules;$r.VendorModules=$catalog.VendorModules;$r.VendorPackages=$catalog.VendorPackages
        $r.SourceTreeBefore=Get-Build05TreeDigest -Root $work

        $r.Stage='compile'
        $probe=Test-PinnedToolchain -RequiredVersion $lock.toolchain.requiredGoVersion -PinnedVersion $lock.toolchain.goVersion -TimeoutSeconds 8
        if ($probe.Status -cne 'PASS' -or $probe.Executable -cne $tools.GoExe -or $probe.ActualVersion -cne $tools.Version -or
            $probe.Platform -cne 'windows/amd64' -or $probe.ProbeToolchain -cne 'local' -or (Get-Build05FileHash -Path $tools.GoExe) -cne $tools.GoMember.SHA256) { throw 'Exact selected Go changed before Lite compile.' }
        $again=New-BuildFlags -Profile $buildProfile -WorkspaceRoot $workspace
        Assert-Build06Profile -Identity $identity -Profile $buildProfile -Manifest $manifestEvidence -Vector $again -WorkspaceRoot $workspace -Stock $r.PriorStock
        if ((ConvertTo-Json -InputObject $again -Compress) -cne (ConvertTo-Json -InputObject $vector -Compress)) { throw 'Exact Lite argument vector changed.' }
        $receiptVector=[string[]]$again.Clone();$receiptVector[9]=$identity.Output
        $r.ArgVector=$receiptVector;$r.ArgVectorChecked=$true;$r.BuildAttempted=$true
        $build=Invoke-Build05BoundedChild -Exe $tools.GoExe -Arguments $vector -WorkingDirectory $work -Settings $private.Settings -TimeoutSeconds 1200 -MaxOutputBytes 1048576
        $r.BuildExecuted=$true;$r.ArgVectorExecuted=$true;$r.ChildSettingsObserved=$true;$r.ChildSettings=$build.ObservedEnvironment
        $r.BuildExitCode=$build.ExitCode;$r.StdoutBytes=$build.StdOutBytes;$r.StderrBytes=$build.StdErrBytes;$r.BuildElapsedMilliseconds=$build.ElapsedMilliseconds
        foreach ($keyName in @('GOOS','GOARCH','CGO_ENABLED','GOTOOLCHAIN','GOPROXY','GOSUMDB','GOVCS')) {
            if ($r.ChildSettings[$keyName] -cne $r.PriorStock.ChildSettings[$keyName]) { throw 'Actual Lite child architecture/offline settings differ from stock.' }
        }
        $logParent=Join-Path $workspace 'reports/build'
        if (!(Test-PathWithinWorkspace -Path $logParent -WorkspaceRoot $workspace)) { throw 'Unsafe Lite log parent.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($logParent))
        $logPath=Join-Path $logParent "$($identity.Id).native.json"
        if (!(Test-PathWithinWorkspace -Path $logPath -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $logPath)) { throw 'Fresh Lite native log required.' }
        $safeOut=$build.StdOut.Replace($LabRoot,'<LAB>',[StringComparison]::OrdinalIgnoreCase).Replace($script:Build17RepoRoot,'<REPO>',[StringComparison]::OrdinalIgnoreCase)
        $safeErr=$build.StdErr.Replace($LabRoot,'<LAB>',[StringComparison]::OrdinalIgnoreCase).Replace($script:Build17RepoRoot,'<REPO>',[StringComparison]::OrdinalIgnoreCase)
        Write-JsonFile -Path $logPath -Data ([ordered]@{ExitCode=$build.ExitCode;StdOut=$safeOut;StdErr=$safeErr;ElapsedMilliseconds=$build.ElapsedMilliseconds})
        $r.LogPath=$logPath
        if ($build.ExitCode -ne 0) { throw 'Lite compiler failed.' }
        $r.Stage='verify-executable'
        if (!(Test-PathWithinWorkspace -Path $outPath -WorkspaceRoot $workspace)) { throw 'Unsafe Lite output.' }
        $pe=Get-Build05PeIdentity -Path $outPath
        $r.ArtifactSha256=$pe.Sha256;$r.ArtifactBytes=$pe.Bytes;$r.Format=$pe.Format;$r.Machine=$pe.Machine;$r.SizeDeltaVsStockBytes=$r.PriorStock.ArtifactBytes-$pe.Bytes
        $configProbe=Join-Path $private.Home 'lite-version.conf'
        $versionResult=Invoke-Build05BoundedChild -Exe $outPath -Arguments @('--config',$configProbe,'version') -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 30 -MaxOutputBytes 16384
        $r.VersionExitCode=$versionResult.ExitCode
        $firstLine=($versionResult.StdOut -split '\r?\n')[0]
        if ($versionResult.ExitCode -ne 0 -or $firstLine -cne ("rclone "+$lock.tag+$identity.Suffix) -or (Get-Build05FileHash -Path $outPath) -cne $pe.Sha256) { throw 'Actual Lite version or binary integrity mismatch.' }
        $r.Version=$firstLine;$r.Artifact=$outPath
        $r.Stage='source-unchanged'
        $r.SourceTreeAfter=Get-Build05TreeDigest -Root $work
        $r.OriginalAfter=Get-Build05TreeDigest -Root $original
        foreach ($pair in @(@{Before=$r.SourceTreeBefore;After=$r.SourceTreeAfter},@{Before=$r.OriginalBefore;After=$r.OriginalAfter})) {
            if ($pair.Before.Sha256 -cne $pair.After.Sha256 -or $pair.Before.Files -ne $pair.After.Files -or $pair.Before.Directories -ne $pair.After.Directories -or $pair.Before.Bytes -ne $pair.After.Bytes) { throw 'Lite source tree content changed during compile.' }
        }
        if ((Get-Build05FileHash -Path $ordinary.Path) -cne $lock.sha256 -or (Get-Build05FileHash -Path $vendor.Path) -cne $priorVendor.vendorDigest) { throw 'Lite signed archives changed.' }
        $r.ArchivesUnchanged=$true;$r.OriginalUnchanged=$true;$r.Stage='complete';$r.Status='PASS'
    } catch { $r.Reason='Lite build blocked at '+$r.Stage+' ('+$_.Exception.GetType().Name+').' }
    finally {
        if ($null -ne $ordinaryGuard) {$ordinaryGuard.Dispose()};if ($null -ne $vendorGuard) {$vendorGuard.Dispose()}
        Close-Patch09Toolchain -Tools $tools
    }
    return [pscustomobject]$r
}

function Invoke-Build17Plus {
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
        if ((Get-Command -Name Test-Build17ApprovedLab -CommandType Function -ErrorAction SilentlyContinue) -and
            (Get-Command -Name Invoke-Build17Lite -CommandType Function -ErrorAction SilentlyContinue)) {
            $gate=Test-Build17ApprovedLab -ProfileName plus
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
        $actual=Invoke-Build17Lite -ProfileName plus -Source $Source -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -GoArchivePath $GoArchivePath -GoRoot $GoRoot -VerifiedExtraction $VerifiedExtraction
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
