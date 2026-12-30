#requires -Version 7.2
# BUILD-17 private compiler recipe from accepted BUILD-05 source blob 2425fe321923503867b8721bf3d0ce193e3e45e5.
# Only new entry name, explicit BUILD-17 admission, same trusted repository root.
# Loaded only by dedicated reviewed rebuild runtime. No legacy override.
function Invoke-Build17Stock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Source,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][string]$ToolchainRoot
    )
    # Public entry deliberately not a general compiler endpoint.
    $r=[ordered]@{Id='BUILD-05';Status='BLOCKED';Stage='approval';Reason=$null;Tag=$null;Commit=$null;SourceSha256=$null;VendorSha256=$null;SourceSigner=$null;VendorSigner=$null;GoVersion=$null;GoExeSha256=$null;GoZipSha256=$null;Target='windows/amd64';BuildAttempted=$false;BuildExecuted=$false;ArgVectorChecked=$false;ArgVectorExecuted=$false;ArgVector=$null;ChildSettingsObserved=$false;ChildSettings=$null;OrdinaryExtraction=$null;VendorExtraction=$null;RequiredModules=$null;VendorModules=$null;BuildExitCode=$null;VersionExitCode=$null;Version=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null;Format=$null;Machine=$null;SourceTreeBefore=$null;SourceTreeAfter=$null;ArchivesUnchanged=$false;VendorPackages=$null;GoModSha256=$null;StdoutBytes=$null;StderrBytes=$null;BuildElapsedMilliseconds=$null;LogPath=$null;NoUserConfig=$true;ModuleDownloadDisabled=$true;NoPatch=$true}
    if (!(Test-Build17ApprovedLab -ProfileName stock)) { $r.Reason='Explicit approved hosted Windows stock-build workflow required; no build.';return [pscustomobject]$r }
    $ordinaryGuard=$null;$vendorGuard=$null
    try {
        $r.Stage='isolation'
        $canonical=$null;$isolation=$null
        if (!(Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolation)) -or $isolation -cne 'Isolated' -or $canonical -cne $WorkspaceRoot) { throw 'BUILD-05 isolated workspace required.' }
        if ([IO.Path]::GetDirectoryName($LabRoot) -cne $ToolchainRoot -or [IO.Path]::GetDirectoryName($canonical) -cne $LabRoot) { throw 'BUILD-05 workspace not under exact portable lab.' }
        $repoRoot=Resolve-Build01Root -Root $script:Build17RepoRoot
        $comProofPath=Join-Path $repoRoot 'reports/com/COM-11.json'
        if (!(Test-PathWithinWorkspace -Path $comProofPath -WorkspaceRoot $repoRoot)) { throw 'BUILD-05 unsafe COM-11 prerequisite report.' }
        $comProof=Read-Build01ExactJson -Path $comProofPath -MaxBytes 1MB
        if ($comProof.id -cne 'COM-11' -or $comProof.issue -ne 41 -or $comProof.status -cne 'PASS' -or !(Get-Command Invoke-CheckedCommand -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-05 COM-11 prerequisite unavailable.' }
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $canonical
        $profile=Read-BuildProfile -Path (Join-Path $canonical 'config/build.json') -WorkspaceRoot $canonical
        if ($profile.Profile -cne 'stock' -or $profile.Tag -cne $lock.tag -or $profile.ModuleManifest -ne $null -or $profile.VersionSuffix -cne '') { throw 'BUILD-05 stock profile required.' }
        $r.Tag=$lock.tag;$r.Commit=$lock.commit;$r.GoZipSha256=$lock.toolchain.sha256
        $vector=New-BuildFlags -Profile $profile -WorkspaceRoot $canonical
        if ($vector -isnot [string[]] -or $vector.Count -ne 11) { throw 'BUILD-05 invalid reviewed argument vector.' }
        $outPath=$vector[9]
        $vendorReport=Read-Build04Report -Relative 'reports/build/BUILD-03.json'
        $vendorProof=$vendorReport.actualVerifiedMetadata
        $r.VendorSha256=$vendorProof.vendorDigest
        $r.Stage='toolchain'
        $go=Get-Build05VerifiedGo -ToolchainRoot $ToolchainRoot -Lock $lock
        $r.GoVersion=$go.Version;$r.GoExeSha256=$go.ExecutableSha256
        $private=New-Build05PrivateEnvironment -WorkspaceRoot $canonical -GoExe $go.Executable

        $r.Stage='signed-archives'
        $expectedSource=Join-Path $canonical "upstream/downloads/$($lock.sourceArchive)"
        $vendorAsset="rclone-$($lock.tag)-vendor.tar.gz"
        $vendorPath=Join-Path $canonical "upstream/downloads/$vendorAsset"
        if ($Source -cne $expectedSource -or !(Test-PathWithinWorkspace -Path $Source -WorkspaceRoot $canonical) -or !(Test-PathWithinWorkspace -Path $vendorPath -WorkspaceRoot $canonical)) { throw 'BUILD-05 only exact published locked archive paths accepted.' }
        $ordinary=Get-Src07CheckedArchive -Path $Source
        $vendor=Get-Src07CheckedArchive -Path $vendorPath
        if ($ordinary.Length -ne $lock.sourceArchiveBytes -or $vendor.Length -ne 17562899) { throw 'BUILD-05 signed archive byte counts mismatch.' }
        $ordinaryGuard=[IO.File]::Open($ordinary.Path,'Open','Read','Read')
        $vendorGuard=[IO.File]::Open($vendor.Path,'Open','Read','Read')
        $ordinaryProof=Verify-SourceArchive -Path $ordinary.Path -Hash $lock.sha256 -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $ordinaryProof -Tag $lock.tag -Asset $lock.sourceArchive -Digest $lock.sha256 -Primary $lock.primaryFingerprint -Bytes $ordinaryGuard.Length
        if ($ordinaryProof.SignerFingerprint -cne $lock.signerFingerprint -or $ordinaryProof.SignatureHashAlgorithm -cne $lock.signatureHashAlgorithm) { throw 'BUILD-05 signed source identity differs.' }
        $freshVendor=Verify-SourceArchive -Path $vendor.Path -Hash $vendorProof.vendorDigest -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $freshVendor -Tag $lock.tag -Asset $vendorAsset -Digest $vendorProof.vendorDigest -Primary $vendorProof.vendorSigner -Bytes $vendorGuard.Length
        $r.SourceSha256=$ordinaryProof.ExpectedHash;$r.SourceSigner=$ordinaryProof.PrimaryFingerprint;$r.VendorSigner=$freshVendor.PrimaryFingerprint
        $r.Stage='stock-materialization'
        $stockRoot=Join-Path $canonical 'work/stock'
        if (!(Test-PathWithinWorkspace -Path $stockRoot -WorkspaceRoot $canonical) -or (Test-Path -LiteralPath $stockRoot)) { throw 'BUILD-05 fresh stock work required.' }
        [void][IO.Directory]::CreateDirectory($stockRoot)
        $ordinaryExtraction=Invoke-Build05Extractor -GoExe $go.Executable -Archive $ordinary.Path -Destination $stockRoot -Prefix "rclone-$($lock.tag)" -Private $private
        if ($ordinaryExtraction.Prefix -cne "rclone-$($lock.tag)" -or $ordinaryExtraction.Files -ne 2850 -or $ordinaryExtraction.Directories -ne 562 -or $ordinaryExtraction.Bytes -ne 41878722) { throw 'BUILD-05 authenticated stock extraction mismatch.' }
        $r.OrdinaryExtraction=[ordered]@{Files=$ordinaryExtraction.Files;Directories=$ordinaryExtraction.Directories;Bytes=$ordinaryExtraction.Bytes}
        $vendorRoot=Join-Path $stockRoot 'vendor'
        if (Test-Path -LiteralPath $vendorRoot) { throw 'BUILD-05 refusing vendor overlay.' }
        [void][IO.Directory]::CreateDirectory($vendorRoot)
        $vendorExtraction=Invoke-Build05Extractor -GoExe $go.Executable -Archive $vendor.Path -Destination $vendorRoot -Prefix 'vendor' -Private $private
        if ($vendorExtraction.Prefix -cne 'vendor' -or $vendorExtraction.Files -ne $vendorProof.vendorFiles -or $vendorExtraction.Directories -ne $vendorProof.vendorDirectories -or $vendorExtraction.Bytes -ne $vendorProof.vendorBytes) { throw 'BUILD-05 authenticated vendor extraction mismatch.' }
        $r.VendorExtraction=[ordered]@{Files=$vendorExtraction.Files;Directories=$vendorExtraction.Directories;Bytes=$vendorExtraction.Bytes}
        $r.GoModSha256=Get-Build05FileHash -Path (Join-Path $stockRoot 'go.mod')
        if ($r.GoModSha256 -cne $vendorProof.authenticatedGoModDigest) { throw 'BUILD-05 stock go.mod digest mismatch.' }
        $catalog=Test-Build03VendorConsistency -Source $stockRoot -WorkspaceRoot $canonical -TimeoutSeconds 60
        if (!$catalog.MetadataConsistent -or $catalog.GoVersion -cne $lock.toolchain.requiredGoVersion -or $catalog.RequiredModules -ne $vendorProof.requiredModules -or
            $catalog.VendorModules -ne $vendorProof.vendorModules -or $catalog.VendorPackages -ne $vendorProof.vendorPackages) { throw 'BUILD-05 freshly materialized dependency metadata mismatch.' }
        $r.RequiredModules=$catalog.RequiredModules;$r.VendorModules=$catalog.VendorModules;$r.VendorPackages=$catalog.VendorPackages
        $before=Get-Build05TreeDigest -Root $stockRoot
        $r.SourceTreeBefore=$before
        $r.Stage='build'
        # Reverify exact portable binary immediately before invocation and
        # regenerate guarded vector; no alternate executable or flags.
        $goAgain=Get-Build05VerifiedGo -ToolchainRoot $ToolchainRoot -Lock $lock
        if ($goAgain.ExecutableSha256 -cne $go.ExecutableSha256 -or $goAgain.Executable -cne $go.Executable) { throw 'BUILD-05 Go changed before build.' }
        $again=New-BuildFlags -Profile $profile -WorkspaceRoot $canonical
        if ((ConvertTo-Json -InputObject $again -Compress) -cne (ConvertTo-Json -InputObject $vector -Compress)) { throw 'BUILD-05 argument vector changed.' }
        # The repeated reviewed vector already revalidated the exact guarded
        # absent output. Preserve the actual typed tokens, replacing only
        # that absolute output token with its known reviewed relative path.
        $receiptVector=[string[]]$again.Clone();$receiptVector[9]=$profile.Output
        $r.ArgVector=$receiptVector;$r.ArgVectorChecked=$true
        $r.BuildAttempted=$true
        $build=Invoke-Build05BoundedChild -Exe $go.Executable -Arguments $vector -WorkingDirectory $stockRoot -Settings $private.Settings -TimeoutSeconds 1200 -MaxOutputBytes 1048576
        $r.BuildExecuted=$true;$r.ArgVectorExecuted=$true;$r.ChildSettingsObserved=$true;$r.ChildSettings=$build.ObservedEnvironment;$r.BuildExitCode=$build.ExitCode;$r.StdoutBytes=$build.StdOutBytes;$r.StderrBytes=$build.StdErrBytes;$r.BuildElapsedMilliseconds=$build.ElapsedMilliseconds
        # Store only bounded diagnostics in the private lab. Child environment
        # is clean and input is public signed source; redact known absolute roots.
        $logParent=Join-Path $canonical 'reports/build'
        if (!(Test-PathWithinWorkspace -Path $logParent -WorkspaceRoot $canonical)) { throw 'BUILD-05 log directory unsafe.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($logParent))
        $logPath=Join-Path $logParent 'BUILD-05.native.json'
        if (!(Test-PathWithinWorkspace -Path $logPath -WorkspaceRoot $canonical) -or (Test-Path -LiteralPath $logPath)) { throw 'BUILD-05 fresh safe log path required.' }
        $safeOut=$build.StdOut.Replace($ToolchainRoot,'<LAB>',[StringComparison]::OrdinalIgnoreCase).Replace($script:Build17RepoRoot,'<REPO>',[StringComparison]::OrdinalIgnoreCase)
        $safeErr=$build.StdErr.Replace($ToolchainRoot,'<LAB>',[StringComparison]::OrdinalIgnoreCase).Replace($script:Build17RepoRoot,'<REPO>',[StringComparison]::OrdinalIgnoreCase)
        Write-JsonFile -Path $logPath -Data ([ordered]@{ExitCode=$build.ExitCode;StdOut=$safeOut;StdErr=$safeErr;ElapsedMilliseconds=$build.ElapsedMilliseconds})
        $r.LogPath=$logPath
        if ($build.ExitCode -ne 0) { throw 'BUILD-05 compiler exit nonzero.' }
        $r.Stage='verify-executable'
        if (!(Test-PathWithinWorkspace -Path $outPath -WorkspaceRoot $canonical)) { throw 'BUILD-05 output escaped workspace.' }
        $pe=Get-Build05PeIdentity -Path $outPath
        $r.ArtifactSha256=$pe.Sha256;$r.ArtifactBytes=$pe.Bytes;$r.Format=$pe.Format;$r.Machine=$pe.Machine
        # Fixed local version command only, private nonexistent config. No
        # Google Drive authentication, mount, API or user rclone.conf.
        $configProbe=Join-Path $private.Home 'stock-version.conf'
        $versionResult=Invoke-Build05BoundedChild -Exe $outPath -Arguments @('--config',$configProbe,'version') -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 30 -MaxOutputBytes 16384
        $r.VersionExitCode=$versionResult.ExitCode
        $firstLine=($versionResult.StdOut -split '\r?\n')[0]
        if ($versionResult.ExitCode -ne 0 -or $firstLine -cne "rclone $($lock.tag)" -or (Get-Build05FileHash -Path $outPath) -cne $pe.Sha256) { throw 'BUILD-05 compiled executable version or integrity mismatch.' }
        $r.Version=$firstLine;$r.Artifact=$outPath
        $r.Stage='source-unchanged'
        $after=Get-Build05TreeDigest -Root $stockRoot
        $r.SourceTreeAfter=$after
        if ($after.Sha256 -cne $before.Sha256 -or $after.Files -ne $before.Files -or $after.Directories -ne $before.Directories -or $after.Bytes -ne $before.Bytes) { throw 'BUILD-05 source tree changed.' }
        if ((Get-Build05FileHash -Path $ordinary.Path) -cne $lock.sha256 -or (Get-Build05FileHash -Path $vendor.Path) -cne $vendorProof.vendorDigest) { throw 'BUILD-05 signed archives changed.' }
        $r.ArchivesUnchanged=$true;$r.Stage='complete';$r.Status='PASS'
    } catch {
        $r.Reason='Stock build blocked at '+$r.Stage+' ('+$_.Exception.GetType().Name+').'
    } finally {
        if ($null -ne $ordinaryGuard) {$ordinaryGuard.Dispose()}
        if ($null -ne $vendorGuard) {$vendorGuard.Dispose()}
    }
    return [pscustomobject]$r
}
