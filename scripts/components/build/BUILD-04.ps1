#requires -Version 7.2
# Deterministic argument construction only. Never invokes a compiler, creates
# an output, downloads a dependency, changes the shell or runs upstream.
# Immutable upstream commit 90b51bb9bccc1df9ab0edb9524b30345315ab00b:
# Makefile and bin/cross-compile.go use -s -X github.com/rclone/rclone/fs.Version=...
# fs/version.go declares fs.Version string. Windows deploy uses cmount and
# -buildmode exe. BUILD-01 authorizes cmount only from exact signed source.
# Re-review these pinned assumptions for any upstream version change.
function Read-Build04Report {
    param([ValidateSet('reports/build/BUILD-02.json','reports/build/BUILD-03.json','reports/src/SRC-10.json','reports/src/SRC-09.json')][string]$Relative)
    $trustedRoot=Resolve-Build01Root -Root $script:Build01RepositoryRoot
    $reportPath=[IO.Path]::GetFullPath((Join-Path $trustedRoot $Relative))
    if (!(Test-PathWithinWorkspace -Path $reportPath -WorkspaceRoot $trustedRoot)) { throw 'BUILD-04 unsafe reviewed dependency report.' }
    $item=Get-Item -LiteralPath $reportPath -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -lt 1 -or $item.Length -gt 1MB) {
        throw 'BUILD-04 dependency report missing or outside bound.'
    }
    Read-Build01ExactJson -Path $reportPath -MaxBytes 1MB
}
function Assert-Build04Report {
    param([object]$Record,[string]$Id,[int]$Issue)
    if ($Record -isnot [Collections.IDictionary] -or $Record['id'] -isnot [string] -or $Record['id'] -cne $Id -or
        !(Test-Build01Integer -Value $Record['issue']) -or $Record['issue'] -ne $Issue -or $Record['status'] -isnot [string] -or $Record['status'] -cne 'PASS' -or
        $Record['tested_head'] -isnot [string] -or $Record['tested_head'] -cnotmatch '\A[0-9a-f]{40}\z' -or
        $Record['run_url'] -isnot [string] -or $Record['run_url'] -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z') {
        throw 'BUILD-04 accepted dependency evidence unavailable.'
    }
}
function Assert-Build04DependencyEvidence {
    param([object]$Profile,[object]$Architecture,[object]$Vendor,[object]$Toolchain,[object]$Metadata)
    Assert-Build04Report -Record $Architecture -Id 'BUILD-02' -Issue 82
    Assert-Build04Report -Record $Vendor -Id 'BUILD-03' -Issue 83
    Assert-Build04Report -Record $Toolchain -Id 'SRC-10' -Issue 54
    Assert-Build04Report -Record $Metadata -Id 'SRC-09' -Issue 53

    $lock=$Profile.Lock
    $arch=$Architecture['actualVerifiedMetadata']
    $go=$Toolchain['actualGoLab']
    $vendorProof=$Vendor['actualVerifiedMetadata']
    $sourceMetadata=$Metadata['actualUpstreamGoMetadata']
    if ($arch -isnot [Collections.IDictionary] -or $go -isnot [Collections.IDictionary] -or $vendorProof -isnot [Collections.IDictionary] -or $sourceMetadata -isnot [Collections.IDictionary]) { throw 'BUILD-04 reviewed proof records missing.' }
    foreach ($fieldName in @('Id','Status','Stage','Reason','SourceDigest','RequiredVersion','PinnedVersion','ActualVersion','Asset','OfficialUrl','ActualSha256','ExpectedSha256','Platform','ProbeToolchain','VerifiedArchive','SelectedVerifiedExecutable','CanBuild','UnitLiveExit','NoBuild','Head','RunId')) {
        if (@($go.Keys) -cnotcontains $fieldName) { throw 'BUILD-04 incomplete Go proof.' }
    }
    if ($go.Id -cne 'SRC-10' -or $go.Status -cne 'PASS' -or $go.Stage -cne 'complete' -or $null -ne $go.Reason -or
        $go.SourceDigest -cne $lock.sha256 -or $go.RequiredVersion -cne $lock.toolchain.requiredGoVersion -or
        $go.PinnedVersion -cne $lock.toolchain.goVersion -or $go.ActualVersion -cne $lock.toolchain.goVersion -or
        $go.Asset -cne $lock.toolchain.archive -or $go.OfficialUrl -cne $lock.toolchain.url -or
        $go.ActualSha256 -cne $lock.toolchain.sha256 -or $go.ExpectedSha256 -cne $lock.toolchain.sha256 -or
        $go.Platform -cne 'windows/amd64' -or $go.ProbeToolchain -cne 'local' -or
        $go.Head -cne $Toolchain.tested_head -or $go.RunId -isnot [string] -or $go.RunId -cnotmatch '\A[1-9][0-9]*\z' -or
        $Toolchain.run_url -cne "https://github.com/hvduong2k5/GGDrivePartition/actions/runs/$($go.RunId)" -or
        !(Test-Build01Integer -Value $go.UnitLiveExit) -or $go.UnitLiveExit -ne 0) { throw 'BUILD-04 actual Go proof disagrees with source lock.' }
    foreach ($fieldName in @('VerifiedArchive','SelectedVerifiedExecutable','CanBuild','NoBuild')) {
        if ($go[$fieldName] -isnot [bool] -or !$go[$fieldName]) { throw 'BUILD-04 prior actual Go proof required.' }
    }
    foreach ($fieldName in @('Id','Status','Stage','Reason','Version','Archive','AuthenticatedDigest','RequiredGoVersion','PinnedGoVersion','Sources')) {
        if (@($sourceMetadata.Keys) -cnotcontains $fieldName) { throw 'BUILD-04 incomplete source Go metadata.' }
    }
    if ($sourceMetadata.Id -cne 'SRC-09' -or $sourceMetadata.Status -cne 'PASS' -or $sourceMetadata.Stage -cne 'complete' -or $null -ne $sourceMetadata.Reason -or
        $sourceMetadata.Version -cne $lock.tag -or $sourceMetadata.Archive -cne $lock.sourceArchive -or $sourceMetadata.AuthenticatedDigest -cne $lock.sha256 -or
        $sourceMetadata.RequiredGoVersion -cne $lock.toolchain.requiredGoVersion -or $sourceMetadata.PinnedGoVersion -cne $lock.toolchain.goVersion) { throw 'BUILD-04 source Go proof disagrees with lock.' }
    # Actual architecture proof is tied to this exact authenticated source,
    # not merely a report header or a synthetic map from BUILD-02.
    foreach ($fieldName in @('Id','Status','Tag','Target','GOOS','GOARCH','CGO_ENABLED','ChildExitCode','FailureChildExitCode','ParentEnvironmentUnchanged','ChildScopeOnly','UpstreamWorkflowSha256','SourceArchiveSha256','BuildExecuted','GoExecuted','RuntimeMountVerified')) {
        if (@($arch.Keys) -cnotcontains $fieldName) { throw 'BUILD-04 incomplete actual architecture proof.' }
    }
    $workflowSource=@($sourceMetadata.Sources | Where-Object { $_.RelativePath -ceq '.github/workflows/build.yml' })
    if ($workflowSource.Count -ne 1 -or $workflowSource[0].SHA256 -cne 'f81ce76968b87b77277bcde1fafa4e42689e1516fb8e41ef5aa8c9abb3eeba51' -or
        $arch.Id -cne 'BUILD-02' -or $arch.Status -cne 'PASS' -or $arch.Tag -cne $lock.tag -or
        $arch.Target -cne $Profile.Target -or $arch.GOOS -cne $Profile.GOOS -or $arch.GOARCH -cne $Profile.GOARCH -or
        $arch.CGO_ENABLED -isnot [string] -or $arch.CGO_ENABLED -cne '0' -or
        $arch.UpstreamWorkflowSha256 -cne $workflowSource[0].SHA256 -or $arch.SourceArchiveSha256 -cne $lock.sha256 -or
        !(Test-Build01Integer -Value $arch.ChildExitCode) -or $arch.ChildExitCode -ne 0 -or
        !(Test-Build01Integer -Value $arch.FailureChildExitCode) -or $arch.FailureChildExitCode -ne 19) { throw 'BUILD-04 actual architecture evidence disagrees with pinned source/profile.' }
    foreach ($fieldName in @('ParentEnvironmentUnchanged','ChildScopeOnly')) {
        if ($arch[$fieldName] -isnot [bool] -or !$arch[$fieldName]) { throw 'BUILD-04 architecture child isolation not proven.' }
    }
    foreach ($fieldName in @('BuildExecuted','GoExecuted','RuntimeMountVerified')) {
        if ($arch[$fieldName] -isnot [bool] -or $arch[$fieldName]) { throw 'BUILD-04 architecture proof scope inconsistent.' }
    }
    $goModSource=@($sourceMetadata.Sources | Where-Object { $_.RelativePath -ceq 'go.mod' })
    if ($goModSource.Count -ne 1 -or $goModSource[0].SHA256 -isnot [string] -or $goModSource[0].SHA256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'BUILD-04 authenticated go.mod digest unavailable.' }
    foreach ($fieldName in @('status','stage','reason','sourceDigest','sourceSigner','authenticatedGoModDigest','vendorDigest','vendorSigner','vendorFiles','vendorDirectories','vendorBytes','requiredModules','vendorModules','vendorPackages','go','metadataConsistent','buildExecuted')) {
        if (@($vendorProof.Keys) -cnotcontains $fieldName) { throw 'BUILD-04 incomplete signed vendor proof.' }
    }
    if ($vendorProof.status -cne 'PASS' -or $vendorProof.stage -cne 'complete' -or $null -ne $vendorProof.reason -or
        $vendorProof.sourceDigest -cne $lock.sha256 -or $vendorProof.sourceSigner -cne $lock.primaryFingerprint -or
        $vendorProof.vendorSigner -cne $lock.primaryFingerprint -or $vendorProof.vendorDigest -isnot [string] -or
        $vendorProof.vendorDigest -cnotmatch '\A[0-9a-f]{64}\z' -or $vendorProof.vendorDigest -ceq $lock.sha256 -or
        $vendorProof.authenticatedGoModDigest -cne $goModSource[0].SHA256 -or $vendorProof.go -cne $lock.toolchain.requiredGoVersion -or
        $vendorProof.metadataConsistent -isnot [bool] -or !$vendorProof.metadataConsistent -or $vendorProof.buildExecuted -isnot [bool] -or $vendorProof.buildExecuted) {
        throw 'BUILD-04 accepted signed vendor proof disagrees with source lock.'
    }
    foreach ($fieldName in @('vendorFiles','vendorDirectories','vendorBytes','requiredModules','vendorModules','vendorPackages')) {
        if (!(Test-Build01Integer -Value $vendorProof[$fieldName]) -or $vendorProof[$fieldName] -lt 1) { throw 'BUILD-04 invalid vendor proof counts.' }
    }
    if ($vendorProof.requiredModules -gt $vendorProof.vendorModules -or $vendorProof.vendorFiles -gt 50000 -or $vendorProof.vendorBytes -gt 512MB) { throw 'BUILD-04 vendor proof bounds inconsistent.' }
}
function Assert-Build04ExactProfile {
    param([object]$Profile,[object]$Expected)
    if ($Profile -isnot [pscustomobject] -or $Expected -isnot [pscustomobject] -or
        (ConvertTo-Json -InputObject $Profile -Depth 30 -Compress -WarningAction Stop) -cne (ConvertTo-Json -InputObject $Expected -Depth 30 -Compress -WarningAction Stop)) {
        throw 'BUILD-04 use the exact fresh normalized BUILD-01 profile; overrides are forbidden.'
    }
    if ($Expected.Tag -cne 'v1.76.1' -or $Expected.UpstreamCommit -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -or
        $Expected.Profile -cnotin @('stock','core','plus') -or $Expected.Target -cne 'windows/amd64' -or
        $Expected.GOOS -cne 'windows' -or $Expected.GOARCH -cne 'amd64' -or
        $Expected.BuildExecuted -isnot [bool] -or $Expected.BuildExecuted -or $Expected.RuntimeVerified -isnot [bool] -or $Expected.RuntimeVerified -or
        $Expected.BuildIntent.TrimPath -isnot [bool] -or !$Expected.BuildIntent.TrimPath -or
        $Expected.BuildIntent.ModuleMode -cne 'vendor' -or $Expected.BuildIntent.GoToolchain -cne 'local' -or
        @($Expected.BuildIntent.Tags).Count -ne 1 -or @($Expected.BuildIntent.Tags)[0] -cne 'cmount') {
        throw 'BUILD-04 pinned Windows build intent requires review.'
    }
    $suffix=switch ($Expected.Profile) {'stock' {''}; 'core' {'-lite-core'}; 'plus' {'-lite-plus'}}
    $relative=switch ($Expected.Profile) {'stock' {'dist/rclone-stock.exe'}; 'core' {'dist/rclone-lite-core.exe'}; 'plus' {'dist/rclone-lite-plus.exe'}}
    if ($Expected.Version -cne $Expected.Tag -or $Expected.VersionSuffix -cne $suffix -or $Expected.Output -cne $relative -or $Expected.OutputFileName -cne [IO.Path]::GetFileName($relative)) {
        throw 'BUILD-04 profile-specific version/output mismatch.'
    }
}
function Resolve-Build04Workspace {
    param([string]$Root)
    $workspace=Resolve-Build01Root -Root $Root
    $markerPath=Join-Path $workspace '.ggdrivepartition-workspace'
    $signature='GGDrivePartition dedicated workspace v1'
    if (!(Test-PathWithinWorkspace -Path $markerPath -WorkspaceRoot $workspace)) { throw 'BUILD-04 unsafe workspace marker.' }
    $marker=Get-Item -LiteralPath $markerPath -Force -ErrorAction Stop
    if ($marker -isnot [IO.FileInfo] -or ($marker.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $marker.Length -ne $signature.Length -or
        [IO.File]::ReadAllText($markerPath) -cne $signature) { throw 'BUILD-04 dedicated private workspace required.' }
    $dist=Join-Path $workspace 'dist'
    if (!(Test-PathWithinWorkspace -Path $dist -WorkspaceRoot $workspace) -or !(Test-GgdpWorkspaceDirectory -Path $dist)) { throw 'BUILD-04 safe existing dist directory required.' }
    return $workspace
}
function Resolve-Build04Output {
    param([string]$Root,[object]$Profile)
    $workspace=Resolve-Build04Workspace -Root $Root
    $dist=Join-Path $workspace 'dist'
    $target=[IO.Path]::GetFullPath((Join-Path $workspace $Profile.Output))
    if (!(Test-PathWithinWorkspace -Path $target -WorkspaceRoot $workspace) -or [IO.Path]::GetDirectoryName($target) -cne $dist -or
        [IO.Path]::GetFileName($target) -cne $Profile.OutputFileName) { throw 'BUILD-04 output path escaped reviewed dist target.' }
    try {
        $attributes=[IO.File]::GetAttributes($target)
        throw 'BUILD-04 refuses existing output; allocate a fresh approved build workspace.'
    } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] { throw 'BUILD-04 dist directory disappeared.' }
    return $target
}
function New-BuildFlags {
    <#
    .SYNOPSIS
    Deterministic typed Go argument vector for reviewed v1.76.1 profile.
    Caller supplies exact fresh Read-BuildProfile object and dedicated
    workspace. This validates prior committed proof, not a fresh build.
    Future build owner must reverify actual pinned executable, source/vendor
    materialization, isolated work/output, local-only environment, then pass
    each token to ProcessStartInfo.ArgumentList (never shell-join/Invoke-Expression).
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNull()][object]$Profile,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot
    )
    # Validate the marked local workspace and dist before reading any profile.
    $workspace=Resolve-Build04Workspace -Root $WorkspaceRoot
    $fresh=Read-BuildProfile -Path (Join-Path $workspace 'config/build.json') -WorkspaceRoot $workspace
    Assert-Build04ExactProfile -Profile $Profile -Expected $fresh
    $outputPath=Resolve-Build04Output -Root $workspace -Profile $fresh
    $architecture=Set-TargetArchitecture -Target $fresh.Target
    if ($architecture.Count -ne 3 -or $architecture.GOOS -cne 'windows' -or $architecture.GOARCH -cne 'amd64' -or $architecture.CGO_ENABLED -cne '0') { throw 'BUILD-04 target environment mismatch.' }
    Assert-Build04DependencyEvidence -Profile $fresh -Architecture (Read-Build04Report -Relative 'reports/build/BUILD-02.json') -Vendor (Read-Build04Report -Relative 'reports/build/BUILD-03.json') -Toolchain (Read-Build04Report -Relative 'reports/src/SRC-10.json') -Metadata (Read-Build04Report -Relative 'reports/src/SRC-09.json')
    if ((Resolve-Build04Output -Root $workspace -Profile $fresh) -cne $outputPath) { throw 'BUILD-04 output destination changed.' }
    $linkerValue='-s -X github.com/rclone/rclone/fs.Version='+$fresh.Version+$fresh.VersionSuffix
    # ldflags is a single token; output with spaces is likewise one token.
    # Relative package "." is fixed. Output is absolute because the later
    # approved Go process works in an isolated source copy, not the dist root.
    [string[]]$vector=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags',$linkerValue,'-o',$outputPath,'.')
    return ,$vector
}
