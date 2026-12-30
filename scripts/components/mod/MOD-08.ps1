#requires -Version 7.2
# Check exact manifest import module paths against the verified inventory.
# Do not infer public commands from Go package clause names, build source, or
# silently map a missing/renamed entry to another package.
# Load scripts/env.ps1 and scripts/prepare.ps1 before actual source validation.
# https://github.com/rclone/rclone/blob/v1.76.1/backend/all/all.go
# https://github.com/rclone/rclone/blob/v1.76.1/cmd/all/all.go
function Test-Mod08ManifestPolicy {
    param([AllowNull()][object]$Manifest)
    if ($null -eq $Manifest) { return $false }
    try {
        if (-not (Test-NoDuplicateModules -Manifest $Manifest)) { return $false }
        if (-not (Test-RequiredModules -Manifest $Manifest)) { return $false }
        return $true
    } catch { return $false }
}
function Get-Mod08ManifestField {
    param([object]$Manifest,[string]$Name)
    if ($Manifest -is [System.Collections.IDictionary]) { return ,$Manifest[$Name] }
    return ,$Manifest.$Name
}
function Compare-Mod08SelectedPaths {
    <#
    Compare one allowed manifest with the MOD-06 and MOD-07 inventory shapes.
    This internal read-only comparator is fixture-testable; it cannot establish
    source authenticity by itself. Public Test-ModulePathsExist always obtains
    both inventories directly from the actual authenticated extraction receipt.
    #>
    param(
        [Parameter(Mandatory)][object]$Manifest,
        [Parameter(Mandatory)][object]$BackendInventory,
        [Parameter(Mandatory)][object]$CommandInventory
    )
    $result=[ordered]@{Profile=$null;Status='BLOCKED';Valid=$false;Reason='ManifestPolicy';Checked=0;Matched=@();Missing=@();Changed=@()}
    if (-not (Test-Mod08ManifestPolicy -Manifest $Manifest)) { return [pscustomobject]$result }
    $result.Profile=[string](Get-Mod08ManifestField -Manifest $Manifest -Name 'profile')
    $matched=[Collections.Generic.List[object]]::new()
    $missing=[Collections.Generic.List[object]]::new()
    $changed=[Collections.Generic.List[object]]::new()
    foreach ($category in @('backend','cmd')) {
        $inventory=if ($category -ceq 'backend') {$BackendInventory} else {$CommandInventory}
        $listField=if ($category -ceq 'backend') {'backends'} else {'commands'}
        $expectedRole=if ($category -ceq 'backend') {'backend'} else {'command'}
        if ($null -eq $inventory -or $inventory.RegistryPath -cne "$category/all/all.go" -or
            $inventory.RegistryImports -isnot [array] -or $inventory.Packages -isnot [array]) {
            $result.Reason='InvalidInventory';return [pscustomobject]$result
        }
        $selectedNames=Get-Mod08ManifestField -Manifest $Manifest -Name $listField
        foreach ($moduleName in $selectedNames) {
            # Module names were admitted exactly by MOD-05. Safe diagnostics
            # contain only these allowlisted ids and expected package paths.
            $result.Checked++
            $relativePath="$category/$moduleName"
            $importPath="github.com/rclone/rclone/$relativePath"
            $registryName=if ($category -ceq 'backend') {$moduleName} else {$relativePath}
            $matchingRegistry=@($inventory.RegistryImports | Where-Object {$_ -is [string] -and [string]::Equals($_,$registryName,[StringComparison]::OrdinalIgnoreCase)})
            $matchingPackages=@($inventory.Packages | Where-Object {$null -ne $_ -and $_.RelativePath -is [string] -and [string]::Equals($_.RelativePath,$relativePath,[StringComparison]::OrdinalIgnoreCase)})
            $entryResult=[ordered]@{Module=$moduleName;Kind=$category;RelativePath=$relativePath;ImportPath=$importPath;Reason=$null}
            if ($matchingPackages.Count -eq 0 -or $matchingRegistry.Count -eq 0) {
                $entryResult.Reason=if ($matchingPackages.Count -eq 0) {'PackagePathMissing'} else {'RegistryImportMissing'}
                $missing.Add([pscustomobject]$entryResult)
                continue
            }
            if ($matchingPackages.Count -ne 1 -or $matchingRegistry.Count -ne 1 -or
                $matchingPackages[0].RelativePath -cne $relativePath -or $matchingRegistry[0] -cne $registryName) {
                $entryResult.Reason='CaseAliasOrDuplicatePath'
                $changed.Add([pscustomobject]$entryResult);continue
            }
            $packageRecord=$matchingPackages[0]
            $recordFields=@('RelativePath','ImportPath','RegistryImported','Role','PackageNames','GoFiles')
            if (@($recordFields | Where-Object { @($packageRecord.PSObject.Properties.Name) -cnotcontains $_ }).Count -gt 0) {
                $entryResult.Reason='RegistryOrPackageIdentityChanged'
                $changed.Add([pscustomobject]$entryResult);continue
            }
            if ($packageRecord.ImportPath -cne $importPath -or $packageRecord.RegistryImported -isnot [bool] -or
                -not $packageRecord.RegistryImported -or $packageRecord.Role -cne $expectedRole -or
                $packageRecord.PackageNames -isnot [array] -or $packageRecord.PackageNames.Count -lt 1 -or
                $packageRecord.GoFiles -isnot [array] -or $packageRecord.GoFiles.Count -lt 1) {
                $entryResult.Reason='RegistryOrPackageIdentityChanged'
                $changed.Add([pscustomobject]$entryResult);continue
            }
            # Every listed file must be a direct ordinary non-test Go file of
            # that exact directory. Go clause names are evidence, NOT command
            # names: a command's declared package may differ from its path.
            $validFiles=$true
            $fileNames=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($goFile in $packageRecord.GoFiles) {
                if ($goFile -isnot [string] -or -not $goFile.StartsWith($relativePath+'/',[StringComparison]::Ordinal) -or
                    $goFile -cnotmatch '\.go\z' -or $goFile.EndsWith('_test.go',[StringComparison]::Ordinal) -or
                    -not $fileNames.Add($goFile)) { $validFiles=$false;break }
                $leaf=$goFile.Substring($relativePath.Length+1)
                if ($leaf -cmatch '[\\/]|^[._]|[\p{Cc}:*?<>"]' -or $leaf.Length -lt 4) { $validFiles=$false;break }
            }
            $validNames=$true
            $hasOrdinaryPackage=$false
            foreach ($packageName in $packageRecord.PackageNames) {
                if ($packageName -isnot [string] -or [string]::IsNullOrWhiteSpace($packageName) -or $packageName -ceq '_') { $validNames=$false;break }
                if ($packageName -cne 'main') { $hasOrdinaryPackage=$true }
            }
            if (-not $validFiles -or -not $validNames -or -not $hasOrdinaryPackage -or
                ($category -ceq 'backend' -and $packageRecord.PackageNames -cnotcontains $moduleName)) {
                $entryResult.Reason='PackageCodeChanged'
                $changed.Add([pscustomobject]$entryResult);continue
            }
            # The selected mount/cmount import paths remain distinct on
            # Windows. MOD-07 owns static build-condition evidence; do not treat
            # either declaration as proof of WinFsp runtime or drop required mount.
            if ($category -ceq 'cmd' -and $moduleName -cin @('mount','cmount')) {
                $mountShape=if (@($inventory.PSObject.Properties.Name) -ccontains 'WindowsMount') {$inventory.WindowsMount} else {$null}
                if ($null -eq $mountShape -or $mountShape.MountEligibleOnWindows -isnot [bool] -or
                    $mountShape.MountEligibleOnWindows -or $mountShape.CmountEligibleWithWindowsCmountTag -isnot [bool] -or
                    -not $mountShape.CmountEligibleWithWindowsCmountTag -or $mountShape.ObservedWindowsPrimaryCommand -cne 'mount' -or
                    $mountShape.ObservedWindowsAlias -cne 'cmount') {
                    $entryResult.Reason='WindowsMountStructureChanged'
                    $changed.Add([pscustomobject]$entryResult);continue
                }
            }
            $entryResult.Reason='ExactRegistryAndPackagePath'
            $matched.Add([pscustomobject]$entryResult)
        }
    }
    $result.Matched=$matched.ToArray()
    $result.Missing=$missing.ToArray()
    $result.Changed=$changed.ToArray()
    if ($missing.Count -eq 0 -and $changed.Count -eq 0 -and $matched.Count -eq $result.Checked -and $result.Checked -gt 0) {
        $result.Status='PASS';$result.Valid=$true;$result.Reason='AllSelectedPathsExist'
    } else { $result.Reason='MissingOrChangedModule' }
    return [pscustomobject]$result
}

function Test-ModulePathsExist {
    <#
    .SYNOPSIS
    Check one manifest (or both distinct Core/Plus manifests in one bounded
    scan) against a fresh authenticated extracted source. Returns a structured
    result; test its Valid property/Status, not truthiness of the object.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][AllowNull()][AllowEmptyCollection()][object[]]$Manifest,
        [Parameter(Mandatory,Position=1)][ValidateNotNullOrEmpty()][string]$Source,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [Parameter(Mandatory)][AllowNull()][object]$VerifiedExtraction,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(30,120)][int]$TimeoutSeconds=80
    )
    $summary=[ordered]@{Id='MOD-08';Status='BLOCKED';Valid=$false;Reason='ManifestPolicy';Version=$null;AuthenticatedDigest=$null;BackendRegistrySha256=$null;CommandRegistrySha256=$null;Profiles=@();Checked=0;Matched=0;RuntimeVerified=$false}
    if ($null -eq $Manifest -or $Manifest.Count -lt 1 -or $Manifest.Count -gt 2) { return [pscustomobject]$summary }
    $profiles=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($oneManifest in $Manifest) {
        if (-not (Test-Mod08ManifestPolicy -Manifest $oneManifest) -or
            -not $profiles.Add([string](Get-Mod08ManifestField -Manifest $oneManifest -Name 'profile'))) {
            return [pscustomobject]$summary
        }
    }
    if (-not $IsWindows) { $summary.Reason='WindowsLabRequired';return [pscustomobject]$summary }
    $timer=[Diagnostics.Stopwatch]::StartNew()
    # Scanners themselves validate the actual SRC-08 result, physical local
    # isolation, exact canonical destination and archive digest. Any scanner
    # failure is a blocker; never fall back to a fixture or arbitrary checkout.
    try {
        $summary.Reason='BackendInventoryBlocked'
        $backendBudget=[int][Math]::Min(60,[Math]::Max(10,$TimeoutSeconds-16))
        $backendInventory=Find-UpstreamBackendPackages -Source $Source -WorkspaceRoot $WorkspaceRoot -VerifiedExtraction $VerifiedExtraction -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $backendBudget
        $remaining=[int][Math]::Floor($TimeoutSeconds-$timer.Elapsed.TotalSeconds)
        if ($remaining -lt 15) { $summary.Reason='ScanDeadline';return [pscustomobject]$summary }
        $summary.Reason='CommandInventoryBlocked'
        # The successful backend scanner has now checked authorized local root.
        # Hash cmd registry before/after accepted command scanner; no Go build.
        $commandRegistry=Join-Path $Source 'cmd/all/all.go'
        if (-not (Test-PathWithinWorkspace -Path $commandRegistry -WorkspaceRoot $Source)) { return [pscustomobject]$summary }
        $commandHashBefore=Get-Sha256 -Path $commandRegistry
        $commandInventory=Find-UpstreamCommandPackages -Source $Source -WorkspaceRoot $WorkspaceRoot -VerifiedExtraction $VerifiedExtraction -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $remaining
        $commandHashAfter=Get-Sha256 -Path $commandRegistry
        $backendRegistry=Join-Path $Source 'backend/all/all.go'
        if (-not (Test-PathWithinWorkspace -Path $backendRegistry -WorkspaceRoot $Source)) { return [pscustomobject]$summary }
        $backendHashAfter=Get-Sha256 -Path $backendRegistry
        $summary.Reason='InventoryProvenanceMismatch'
        if ($backendInventory.Version -cne $VerifiedExtraction.Version -or $commandInventory.Version -cne $backendInventory.Version -or
            $backendInventory.AuthenticatedDigest -cne $VerifiedExtraction.AuthenticatedDigest -or
            $commandInventory.AuthenticatedDigest -cne $backendInventory.AuthenticatedDigest -or
            $backendInventory.RegistrySha256 -cne $backendHashAfter -or $commandHashBefore -cne $commandHashAfter -or
            $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { return [pscustomobject]$summary }
        $summary.Version=$backendInventory.Version;$summary.AuthenticatedDigest=$backendInventory.AuthenticatedDigest
        $summary.BackendRegistrySha256=$backendHashAfter;$summary.CommandRegistrySha256=$commandHashAfter
        $results=[Collections.Generic.List[object]]::new()
        foreach ($oneManifest in $Manifest) {
            $result=Compare-Mod08SelectedPaths -Manifest $oneManifest -BackendInventory $backendInventory -CommandInventory $commandInventory
            $results.Add($result)
            $summary.Checked += $result.Checked
            $summary.Matched += $result.Matched.Count
        }
        $summary.Profiles=$results.ToArray()
        $summary.Reason='MissingOrChangedModule'
        if (@($summary.Profiles | Where-Object {-not $_.Valid}).Count -eq 0 -and $summary.Checked -eq $summary.Matched -and $summary.Checked -gt 0 -and
            $timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
            $summary.Status='PASS';$summary.Valid=$true;$summary.Reason='AllSelectedPathsExist'
        }
    } catch {
        # Keep diagnostics bounded; do not echo arbitrary source paths, errors,
        # manifest payload, or credentials. Prior blocked reason identifies stage.
        return [pscustomobject]$summary
    }
    return [pscustomobject]$summary
}
