#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if (-not $IsWindows) { throw 'MOD-08 acceptance requires Windows.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($command in @('Read-ModuleManifest','Test-NoDuplicateModules','Test-RequiredModules','Compare-Mod08SelectedPaths','Test-ModulePathsExist','Find-UpstreamBackendPackages','Find-UpstreamCommandPackages','New-Workspace','Expand-SourceArchive')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function New-FixtureInventory([object]$Manifest,[string]$Category) {
    $names=if ($Category -ceq 'backend') {$Manifest.backends} else {$Manifest.commands}
    $registryNames=[Collections.Generic.List[string]]::new()
    $packages=[Collections.Generic.List[object]]::new()
    foreach ($moduleName in $names) {
        $relative="$Category/$moduleName"
        $registryNames.Add($(if ($Category -ceq 'backend') {$moduleName} else {$relative}))
        $role=if ($Category -ceq 'backend') {'backend'} else {'command'}
        $packageNames=[string[]]@($moduleName)
        # Commands are identified by import path, not inferred package name.
        if ($Category -ceq 'cmd' -and $moduleName -ceq 'copyto') { $packageNames=[string[]]@('copy_destination') }
        $packages.Add([pscustomobject]@{RelativePath=$relative;ImportPath="github.com/rclone/rclone/$relative";PackageNames=$packageNames;GoFiles=[string[]]@("$relative/file.go");RegistryImported=$true;Role=$role})
    }
    return [pscustomobject]@{
        RegistryPath="$Category/all/all.go"; RegistryImports=$registryNames.ToArray(); Packages=$packages.ToArray()
        WindowsMount=[pscustomobject]@{MountEligibleOnWindows=$false;CmountEligibleWithWindowsCmountTag=$true;ObservedWindowsPrimaryCommand='mount';ObservedWindowsAlias='cmount';RuntimeVerified=$false}
    }
}
function Get-FixturePackage([object]$Inventory,[string]$RelativePath) {
    return @($Inventory.Packages | Where-Object RelativePath -CEQ $RelativePath)[0]
}
$totalTimer=[Diagnostics.Stopwatch]::StartNew()
$core=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plus=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$backendFixture=New-FixtureInventory -Manifest $plus -Category 'backend'
$commandFixture=New-FixtureInventory -Manifest $plus -Category 'cmd'
$r=Compare-Mod08SelectedPaths -Manifest $core -BackendInventory $backendFixture -CommandInventory $commandFixture
Assert-Case ($r.Valid -and $r.Status -ceq 'PASS' -and $r.Checked -eq ($core.backends.Count+$core.commands.Count)) 'all Core selected paths'
$r=Compare-Mod08SelectedPaths -Manifest $plus -BackendInventory $backendFixture -CommandInventory $commandFixture
Assert-Case ($r.Valid -and $r.Checked -eq ($plus.backends.Count+$plus.commands.Count)) 'all Plus selected paths'
$minimalPlus=[pscustomobject]@{profile='plus';backends=[string[]]@('drive','local');commands=[string[]]@('mount','config')}
$r=Compare-Mod08SelectedPaths -Manifest $minimalPlus -BackendInventory $backendFixture -CommandInventory $commandFixture
Assert-Case ($r.Valid -and $r.Checked -eq 4) 'crypt/union optional when not selected'
foreach ($badManifest in @(
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local');commands=[string[]]@('config')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','Drive','local');commands=[string[]]@('mount','config')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local','crypt');commands=[string[]]@('mount','config')},
    [pscustomobject]@{profile='plus';backends=[string[]]@('drive','local');commands=[string[]]@('mount','config','cryptcheck')},
    [pscustomobject]@{profile='core';backends=[string[]]@('drive','local');commands=[string[]]@('mount','config','sync')}
)) {
    $r=Compare-Mod08SelectedPaths -Manifest $badManifest -BackendInventory $backendFixture -CommandInventory $commandFixture
    Assert-Case (-not $r.Valid -and $r.Status -ceq 'BLOCKED' -and $r.Checked -eq 0) 'reject invalid manifest before inventory matching'
}
$missingCmd=New-FixtureInventory -Manifest $plus -Category 'cmd'
$missingCmd.Packages=[object[]]@($missingCmd.Packages | Where-Object RelativePath -CNE 'cmd/mount')
$r=Compare-Mod08SelectedPaths -Manifest $core -BackendInventory $backendFixture -CommandInventory $missingCmd
Assert-Case (-not $r.Valid -and $r.Missing.Count -eq 1 -and $r.Missing[0].RelativePath -ceq 'cmd/mount') 'missing mount cannot silently drop'
$missingCrypt=New-FixtureInventory -Manifest $plus -Category 'backend'
$missingCrypt.RegistryImports=[string[]]@($missingCrypt.RegistryImports | Where-Object {$_ -cne 'crypt'})
$r=Compare-Mod08SelectedPaths -Manifest $plus -BackendInventory $missingCrypt -CommandInventory $commandFixture
Assert-Case (-not $r.Valid -and $r.Missing.Count -eq 1 -and $r.Missing[0].Module -ceq 'crypt') 'selected optional crypt must exist'
$r=Compare-Mod08SelectedPaths -Manifest $minimalPlus -BackendInventory $missingCrypt -CommandInventory $commandFixture
Assert-Case ($r.Valid) 'unselected optional crypt not required'
$alias=New-FixtureInventory -Manifest $plus -Category 'cmd'
(Get-FixturePackage -Inventory $alias -RelativePath 'cmd/config').RelativePath='cmd/Config'
$r=Compare-Mod08SelectedPaths -Manifest $core -BackendInventory $backendFixture -CommandInventory $alias
Assert-Case (-not $r.Valid -and $r.Changed[0].Module -ceq 'config' -and $r.Changed[0].Reason -ceq 'CaseAliasOrDuplicatePath') 'case alias is changed path'
$alias=New-FixtureInventory -Manifest $plus -Category 'cmd'
$alias.RegistryImports=[string[]]@($alias.RegistryImports+@('cmd/MOUNT'))
$r=Compare-Mod08SelectedPaths -Manifest $core -BackendInventory $backendFixture -CommandInventory $alias
Assert-Case (-not $r.Valid -and $r.Changed[0].Module -ceq 'mount') 'registry case collision rejected'
$changed=New-FixtureInventory -Manifest $plus -Category 'cmd'
(Get-FixturePackage -Inventory $changed -RelativePath 'cmd/mount').ImportPath='github.com/rclone/rclone/cmd/cmount'
$r=Compare-Mod08SelectedPaths -Manifest $core -BackendInventory $backendFixture -CommandInventory $changed
Assert-Case (-not $r.Valid -and $r.Changed[0].Module -ceq 'mount') 'mount not substituted by cmount'
$changed=New-FixtureInventory -Manifest $plus -Category 'cmd'
(Get-FixturePackage -Inventory $changed -RelativePath 'cmd/config').GoFiles=[string[]]@('cmd/config/helper/file.go')
$r=Compare-Mod08SelectedPaths -Manifest $core -BackendInventory $backendFixture -CommandInventory $changed
Assert-Case (-not $r.Valid -and $r.Changed[0].Module -ceq 'config') 'nested helper not exact package source'
$changed=New-FixtureInventory -Manifest $plus -Category 'cmd'
$changed.WindowsMount.CmountEligibleWithWindowsCmountTag=$false
$r=Compare-Mod08SelectedPaths -Manifest $core -BackendInventory $backendFixture -CommandInventory $changed
Assert-Case (-not $r.Valid -and @($r.Changed | Where-Object Reason -CEQ 'WindowsMountStructureChanged').Count -gt 0) 'static mount distinction changed'
Write-Output 'MOD-08 FIXTURES PASS: exact selected paths, required/optional policy, missing/changed/case alias rejection; not actual upstream proof.'

# Invalid manifest must block before touching any supplied source/path.
$invalid=[pscustomobject]@{profile='core';backends=[string[]]@('drive','local');commands=[string[]]@('config')}
$preflight=Test-ModulePathsExist -Manifest $invalid -Source 'untrusted-input' -WorkspaceRoot 'untrusted-root' -VerifiedExtraction $null -LabRoot 'untrusted-lab' -ProtectedRoots @('untrusted-protected')
Assert-Case (-not $preflight.Valid -and $preflight.Reason -ceq 'ManifestPolicy') 'public preflight rejects missing mount before source'

$branch=[string]$env:GITHUB_HEAD_REF
$batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-065(?:-|\z)'
if ($Live -or $batchLive) {
    $fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('mod08-'+[Guid]::NewGuid().ToString('N')))).FullName
    try {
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
        $asset=@($selected.assets | Where-Object name -CEQ $assetName)
        if ($asset.Count -ne 1 -or $asset[0].size -ne 17326632) { throw 'BLOCKED: pinned archive metadata changed.' }
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $remaining=[int][Math]::Floor(112-$totalTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 70) { throw 'BLOCKED: deadline insufficient for authenticated source path checks.' }
        $download=Download-SourceArchive -Url $url -Path (Join-Path $downloads $assetName) -MetadataPath $snapshot -TimeoutSeconds ([Math]::Min(25,[Math]::Max(10,$remaining-60))) -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.HashVerified -or $download.Length -ne $asset[0].size) { throw 'BLOCKED: official source download unavailable.' }
        $remaining=[int][Math]::Floor(112-$totalTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 52) { throw 'BLOCKED: deadline insufficient for fresh extraction and source checks.' }
        $destination=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $destination -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds ([Math]::Min(30,[Math]::Max(10,$remaining-40)))
        if ($expanded.Status -cne 'PASS' -or $expanded.Stage -cne 'complete' -or $expanded.Destination -cne $destination -or $expanded.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z') {
            throw 'BLOCKED: actual signed extraction unavailable.'
        }
        $remaining=[int][Math]::Floor(112-$totalTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 30) { throw 'BLOCKED: deadline insufficient for two verified inventories.' }
        $actual=Test-ModulePathsExist -Manifest @($core,$plus) -Source $expanded.Destination -WorkspaceRoot $workspace -VerifiedExtraction $expanded -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -TimeoutSeconds ([Math]::Min(80,$remaining))
        if (-not $actual.Valid -or $actual.Status -cne 'PASS') {
            # Stage and safe allowlisted module path diagnostics only, no lab paths.
            Write-Output ("ACTUAL MOD-08 BLOCKED: {0}; checked={1}; matched={2}" -f $actual.Reason,$actual.Checked,$actual.Matched)
            foreach ($oneResult in $actual.Profiles) {
                foreach ($entry in @($oneResult.Missing)+@($oneResult.Changed)) { Write-Output ("MOD-08 BLOCKED MODULE: {0} {1}" -f $entry.RelativePath,$entry.Reason) }
            }
            throw 'BLOCKED: actual selected module paths not verified.'
        }
        $expectedCount=$core.backends.Count+$core.commands.Count+$plus.backends.Count+$plus.commands.Count
        Assert-Case ($actual.Version -ceq $tag -and $actual.AuthenticatedDigest -ceq $expanded.AuthenticatedDigest -and
            $actual.Checked -eq $expectedCount -and $actual.Matched -eq $expectedCount -and $actual.Profiles.Count -eq 2 -and -not $actual.RuntimeVerified) 'all selected Core/Plus exact paths from one authenticated source'
        foreach ($pResult in $actual.Profiles) { Assert-Case ($pResult.Valid -and $pResult.Missing.Count -eq 0 -and $pResult.Changed.Count -eq 0) 'no dropped selected module' }
        Assert-Case ([IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged' -and
            @(Get-ChildItem -LiteralPath (Join-Path $workspace 'upstream') -Force -Filter '.expand-*.partial').Count -eq 0) 'protected fixture unchanged'
        $coreResult=@($actual.Profiles | Where-Object Profile -CEQ 'core')[0]
        $plusResult=@($actual.Profiles | Where-Object Profile -CEQ 'plus')[0]
        Write-Output ("ACTUAL MOD-08 PASS: {0}; signed SHA256 {1}; backend registry SHA256 {2}; command registry SHA256 {3}; core={4}/{4}, plus={5}/{5}, total={6}/{6}; missing=0 changed=0; read-only" -f $tag,$actual.AuthenticatedDigest,$actual.BackendRegistrySha256,$actual.CommandRegistrySha256,$coreResult.Checked,$plusResult.Checked,$actual.Checked)
    } finally { [IO.Directory]::Delete($fixture,$true) }
} else { Write-Output 'MOD-08 LIVE SKIP: actual module path acceptance requires -Live or exact batch -065.' }
'PASS MOD-08: fixture policy and path controls; actual proof separate as required.'
