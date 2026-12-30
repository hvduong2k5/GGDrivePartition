#requires -Version 7.2
# REST-01: actual local config path/selected synthetic alias only, in a
# separately approved retained-artifact hosted Windows lab. Never real user
# config discovery, running mount inspection, remote connection or OAuth.
# https://rclone.org/commands/rclone_config_paths/
# https://rclone.org/commands/rclone_listremotes/
# Locked upstream config path precedence:
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/fs/config/config.go
$script:Rest01RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Rest01ApprovedLab {
    if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
        $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GITHUB_WORKFLOW_REF -cne 'hvduong2k5/GGDrivePartition/.github/workflows/rest01-config-path-lab.yml@refs/heads/main' -or
        $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
        $env:GGDP_REST01_APPROVED -cne 'true' -or $env:GGDP_REST01_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
        $env:GGDP_REST01_BRANCH -cnotmatch '-132(?:-|\z)' -or $env:GGDP_REST01_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z' -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64' -or
        (Test-Path Env:GGDP_ARTIFACT_READ_TOKEN)) {return $false}
    try {
        $root=Resolve-Build01Root -Root $script:Rest01RepoRoot
        $git=Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1
        $head=& $git.Source -C $root rev-parse HEAD
        if ($LASTEXITCODE -ne 0 -or @($head).Count -ne 1 -or ([string]$head).Trim() -cne $env:GGDP_REST01_SHA) {return $false}
        $branch=& $git.Source -C $root symbolic-ref --short HEAD
        return ($LASTEXITCODE -eq 0 -and @($branch).Count -eq 1 -and ([string]$branch).Trim() -ceq $env:GGDP_REST01_BRANCH)
    } catch {return $false}
}
function Get-Rest01AuthEvidence {
    # #99 source report is immutable accepted actual real-EXE intended
    # private config path only; distinguish the new observed child commands.
    $blob='61ee12c2a7e0894499e20c05b5e43bb313fa7975';$sha='9abd50c3e3d8612671ff739a20c8e0cf7f859f437b6f0214ac2c0e14533a3caf'
    $bytes=Read-Build13PinnedRepositoryBytes -Segments @('reports','auth','AUTH-01.json') -CanonicalBytes 7171 -Newlines 145 -GitBlob $blob -SHA256 $sha
    $report=[Text.UTF8Encoding]::new($false,$true).GetString($bytes) | ConvertFrom-Json -AsHashtable -Depth 40
    if ($report.id -cne 'AUTH-01' -or $report.issue -ne 99 -or $report.status -cne 'PASS' -or
        $report.tested_head -cne '3b8b9def9387170600eb4e9b3058536756f088d6' -or
        $report.tested_blob_shas['scripts/components/auth/AUTH-01.ps1'] -cne 'bfb4c03c7be96bf6fb9c38a33baf1d7e6b9e9143' -or
        $report.tested_blob_shas['tests/unit/AUTH-01.Tests.ps1'] -cne 'd9182c1814cf19f2dd05402b6624244043595b3e' -or
        $report.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52826780736' -or
        $report.manualLab.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52826976605' -or
        $report.manualLab.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52826976605/job/163526735372' -or
        $report.manualLab.artifact.id -ne 18271931941 -or $report.manualLab.artifact.digest -cne 'sha256:75e4810d91adf18cc058f31daa2932b6504208a223d201cdf61ea7f6045e0fc8') {throw 'REST-01 exact accepted AUTH-01 report mismatch.'}
    $proof=$report.actualVerifiedMetadata
    if ($proof.Id -cne 'AUTH-01' -or $proof.Status -cne 'PASS' -or $proof.Mode -cne 'ExplicitConfigPlan' -or
        $proof.Results.Count -ne 3 -or !$proof.ExactCanonicalArgumentsVerified -or !$proof.NoExecutableRun -or $proof.RuntimePathObserved -or
        !$proof.NoUserConfig -or !$proof.NoRemoteCommand -or $proof.AuthenticationAttempted) {throw 'REST-01 AUTH-01 intended-path scope mismatch.'}
    foreach ($name in @('stock','plus')) {
        $rows=@($proof.Results | Where-Object {$_.Profile -ceq $name});$pin=Get-Build08AcceptedArtifact -Profile $name
        if ($rows.Count -ne 1 -or $rows[0].ArtifactSha256 -cne $pin.Sha256 -or $rows[0].ArtifactBytes -ne $pin.Bytes -or
            $rows[0].BuildRunId -cne $pin.RunId -or $rows[0].ArtifactId -cne $pin.ArtifactId -or
            !$rows[0].ExecutableVerified -or !$rows[0].ExplicitConfigFlag -or !$rows[0].ExactCanonicalArgumentVerified -or $rows[0].RuntimePathObserved -or
            $rows[0].ConfigContentRead -or $rows[0].ConfigWritten -or $rows[0].AmbientConfigRead -or !$rows[0].NoUserConfig -or $rows[0].AuthenticationAttempted) {throw 'REST-01 prior actual artifact intended-path proof mismatch.'}
    }
    return [pscustomobject]@{ReportGitBlob=$blob;ReportSHA256=$sha;SourceManualRunId='52826976605';SourceOrdinaryRunId='52826780736';FinalHead='7a9dc14c8f5aaa2dd57e27ddde4eb9d1b4896e86';FinalManualRunId='52827928916';FinalManualJobId='163529969054';FinalManualArtifactId='18272686469';FinalManualArtifactSHA256='7e6f868cd10bd1768a478a590ff964ec9fb76882f9e643c058455ccf2b523677';FinalOrdinaryRunId='52827828663';FinalOrdinaryJobId='163529612592';FinalOrdinaryArtifactId='18271354178';FinalOrdinaryArtifactSHA256='6f6714bad490d34351bf6f8e587ba25f8fc0666613b140df5b3bb636c8b10ef5';RawClosedCompleted=$true;AcceptedMerge='1437b78d7fb52b6eb72789581cd4114649933116';PriorRuntimePathObserved=$false}
}
function Get-Rest01ExactChild {
    param([string]$Parent,[string]$Name,[bool]$Directory,[string]$WorkspaceRoot)
    $child=Resolve-Patch02ExactChild -Parent $Parent -Name $Name -Directory $Directory
    if (![string]::Equals($child,[IO.Path]::Combine($Parent,$Name),[StringComparison]::Ordinal) -or
        !(Test-PathWithinWorkspace -Path $child -WorkspaceRoot $WorkspaceRoot)) {throw 'REST-01 exact private child path required.'}
    return $child
}
function New-Rest01PrivateDirectory {
    param([string]$Parent,[string]$Name,[string]$WorkspaceRoot)
    if ($Name -cnotmatch '\A(?:rest01-[0-9a-f]{32}|home|appdata|localappdata|cache|tmp|xdg|rclone)\z') {throw 'REST-01 fixed private child name required.'}
    if (!(Test-GgdpWorkspaceDirectory -Path $Parent) -or !(Test-PathWithinWorkspace -Path $Parent -WorkspaceRoot $WorkspaceRoot)) {throw 'REST-01 unsafe private directory parent.'}
    $path=[IO.Path]::Combine($Parent,$Name)
    if (!(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $WorkspaceRoot) -or [IO.Directory]::Exists($path) -or [IO.File]::Exists($path)) {throw 'REST-01 fresh private directory required.'}
    [void][IO.Directory]::CreateDirectory($path)
    return (Get-Rest01ExactChild -Parent $Parent -Name $Name -Directory $true -WorkspaceRoot $WorkspaceRoot)
}
function New-Rest01SyntheticConfig {
    param([string]$Parent,[string]$FileName,[ValidateSet('rest01-explicit','rest01-default',IgnoreCase=$false)][string]$AliasName,[string]$WorkspaceRoot)
    if ($FileName -cnotmatch '\A(?:rest01-[0-9a-f]{32}-explicit\.conf|rclone\.conf)\z') {throw 'REST-01 synthetic config filename required.'}
    $path=[IO.Path]::Combine($Parent,$FileName)
    if (!(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $WorkspaceRoot) -or !(Test-GgdpWorkspaceDirectory -Path $Parent)) {throw 'REST-01 synthetic config path unsafe.'}
    # Exact synthetic local backend only, no Google credential/token/secret.
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes(('['+$AliasName+']'+[char]10+'type = local'+[char]10))
    $file=[IO.File]::Open($path,'CreateNew','Write','None')
    try {$file.Write($bytes,0,$bytes.Length);$file.Flush($true)} finally {$file.Dispose()}
    $actual=Get-Rest01ExactChild -Parent $Parent -Name $FileName -Directory $false -WorkspaceRoot $WorkspaceRoot
    return [pscustomobject]@{Path=$actual;Bytes=$bytes.Length;Sha256=([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))).ToLowerInvariant();Alias=($AliasName+':')}
}
function Assert-Rest01NoPortableConfig {
    param([string]$WorkspaceRoot)
    # Upstream checks executable-neighbor rclone.conf before APPDATA even
    # for an explicit CLI flag. Refuse any exact/case-aliased entry,
    # including dangling reparse links, without inspecting its contents.
    $dist=Get-Rest01ExactChild -Parent $WorkspaceRoot -Name 'dist' -Directory $true -WorkspaceRoot $WorkspaceRoot
    $candidate=[IO.Path]::Combine($dist,'rclone.conf');$count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($dist)) {
        if (++$count -gt 256) {throw 'REST-01 artifact directory entry bound exceeded.'}
        if ([string]::Equals([IO.Path]::GetFileName($entry),'rclone.conf',[StringComparison]::OrdinalIgnoreCase)) {throw 'REST-01 portable config unexpectedly present; no invocation.'}
    }
    $absent=$false
    try {$null=[IO.File]::GetAttributes($candidate)} catch [IO.FileNotFoundException] {$absent=$true}
    if (!$absent) {throw 'REST-01 portable config appeared or aliases an entry.'}
}
function New-Rest01SyntheticEnvironment {
    param([string]$WorkspaceRoot)
    # Check portable/executable-neighbor candidate absence before running
    # even an explicit --config command (upstream initializes default path
    # before parsing flags). Never read any existing file.
    Assert-Rest01NoPortableConfig -WorkspaceRoot $WorkspaceRoot
    $work=Get-Rest01ExactChild -Parent $WorkspaceRoot -Name 'work' -Directory $true -WorkspaceRoot $WorkspaceRoot
    $cfgDir=Get-Rest01ExactChild -Parent $WorkspaceRoot -Name 'config' -Directory $true -WorkspaceRoot $WorkspaceRoot
    $uuid=[Guid]::NewGuid().ToString('N')
    $private=New-Rest01PrivateDirectory -Parent $work -Name ('rest01-'+$uuid) -WorkspaceRoot $WorkspaceRoot
    $dirs=[ordered]@{}
    foreach ($name in @('home','appdata','localappdata','cache','tmp','xdg')) {
        $dirs[$name]=New-Rest01PrivateDirectory -Parent $private -Name $name -WorkspaceRoot $WorkspaceRoot
    }
    $defaultParent=New-Rest01PrivateDirectory -Parent $dirs.appdata -Name 'rclone' -WorkspaceRoot $WorkspaceRoot
    $default=New-Rest01SyntheticConfig -Parent $defaultParent -FileName 'rclone.conf' -AliasName 'rest01-default' -WorkspaceRoot $WorkspaceRoot
    $explicit=New-Rest01SyntheticConfig -Parent $cfgDir -FileName ('rest01-'+$uuid+'-explicit.conf') -AliasName 'rest01-explicit' -WorkspaceRoot $WorkspaceRoot
    $system=[Environment]::SystemDirectory;$windows=[IO.Path]::GetDirectoryName($system)
    $settings=[ordered]@{
        SystemRoot=$windows;WINDIR=$windows;ComSpec=(Join-Path $system 'cmd.exe');PATH=($system+';'+$windows)
        USERPROFILE=$dirs.home;HOME=$dirs.home;HOMEDRIVE=$dirs.home.Substring(0,2);HOMEPATH=$dirs.home.Substring(2)
        APPDATA=$dirs.appdata;LOCALAPPDATA=$dirs.localappdata;TEMP=$dirs.tmp;TMP=$dirs.tmp
        XDG_CONFIG_HOME=$dirs.xdg;XDG_CACHE_HOME=$dirs.cache;RCLONE_CACHE_DIR=$dirs.cache;RCLONE_TEMP_DIR=$dirs.tmp
    }
    # No RCLONE_CONFIG or remote env. Existing accepted bounded child
    # clears inherited environment before setting this exact private map.
    return [pscustomobject]@{Root=$private;Explicit=$explicit;Default=$default;Cache=$dirs.cache;Temp=$dirs.tmp;Settings=$settings}
}
function Assert-Rest01PrivateEnvironment {
    param([object]$Private,[string]$WorkspaceRoot)
    $keys=@('SystemRoot','WINDIR','ComSpec','PATH','USERPROFILE','HOME','HOMEDRIVE','HOMEPATH','APPDATA','LOCALAPPDATA','TEMP','TMP','XDG_CONFIG_HOME','XDG_CACHE_HOME','RCLONE_CACHE_DIR','RCLONE_TEMP_DIR')
    if ($Private.Settings -isnot [Collections.IDictionary] -or $Private.Settings.Count -ne $keys.Count) {throw 'REST-01 private env shape mismatch.'}
    foreach ($key in $keys) {if (@($Private.Settings.Keys | Where-Object {$_ -ceq $key}).Count -ne 1) {throw 'REST-01 unexpected child environment.'}}
    foreach ($key in @('USERPROFILE','HOME','APPDATA','LOCALAPPDATA','TEMP','TMP','XDG_CONFIG_HOME','XDG_CACHE_HOME','RCLONE_CACHE_DIR','RCLONE_TEMP_DIR')) {
        if (!(Test-GgdpWorkspaceDirectory -Path $Private.Settings[$key]) -or !(Test-PathWithinWorkspace -Path $Private.Settings[$key] -WorkspaceRoot $Private.Root)) {throw 'REST-01 private child directory escaped.'}
    }
    foreach ($path in @($Private.Explicit.Path,$Private.Default.Path,$Private.Cache,$Private.Temp)) {
        if (!(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $WorkspaceRoot)) {throw 'REST-01 synthetic data path escaped.'}
    }
    if ($Private.Settings.APPDATA -cne [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($Private.Default.Path)) -or
        $Private.Settings.RCLONE_CACHE_DIR -cne $Private.Cache -or $Private.Settings.TEMP -cne $Private.Temp -or
        ($Private.Settings.HOMEDRIVE+$Private.Settings.HOMEPATH) -cne $Private.Settings.HOME) {throw 'REST-01 expected private config/cache/temp path binding mismatch.'}
    Assert-Rest01NoPortableConfig -WorkspaceRoot $WorkspaceRoot
}
function ConvertFrom-Rest01PathsOutput {
    param([string]$Text,[string]$ExpectedConfig,[string]$ExpectedCache,[string]$ExpectedTemp)
    if ($Text.Length -lt 1 -or $Text.Length -gt 4096 -or $Text.Contains([char]0xfffd)) {throw 'REST-01 config paths output malformed.'}
    $normalized=$Text.Replace(([string][char]13+[char]10),[string][char]10)
    if ($normalized.Replace([string][char]10,'') -cmatch '[\p{Cc}\p{Cf}\u2028\u2029]') {throw 'REST-01 unexpected output controls or format characters.'}
    $lines=$normalized.Split([char]10)
    if ($lines.Count -ne 4 -or $lines[3].Length -ne 0 -or !$lines[0].StartsWith('Config file: ',[StringComparison]::Ordinal) -or
        !$lines[1].StartsWith('Cache dir:   ',[StringComparison]::Ordinal) -or !$lines[2].StartsWith('Temp dir:    ',[StringComparison]::Ordinal)) {throw 'REST-01 exact config/cache/temp response required.'}
    $config=$lines[0].Substring(13);$cache=$lines[1].Substring(13);$temp=$lines[2].Substring(13)
    # TempDir may have a terminal directory separator. Only canonical same
    # selected private directory is allowed; no other normalization/fallback.
    if (![string]::Equals($config,$ExpectedConfig,[StringComparison]::Ordinal) -or
        ![string]::Equals([IO.Path]::TrimEndingDirectorySeparator($cache),$ExpectedCache,[StringComparison]::Ordinal) -or
        ![string]::Equals([IO.Path]::TrimEndingDirectorySeparator($temp),$ExpectedTemp,[StringComparison]::Ordinal)) {throw 'REST-01 observed path differs from exact approved private expectation.'}
    return [pscustomobject]@{ConfigPath=$config;CachePath=[IO.Path]::TrimEndingDirectorySeparator($cache);TempPath=[IO.Path]::TrimEndingDirectorySeparator($temp)}
}
function ConvertFrom-Rest01AliasOutput {
    param([string]$Text,[ValidateSet('rest01-explicit:','rest01-default:',IgnoreCase=$false)][string]$ExpectedAlias)
    if ($Text.Length -gt 128 -or $Text.Contains([char]0xfffd)) {throw 'REST-01 local alias response invalid.'}
    $normalized=$Text.Replace(([string][char]13+[char]10),[string][char]10)
    if ($normalized.Replace([string][char]10,'') -cmatch '[\p{Cc}\p{Cf}\u2028\u2029]' -or
        ![string]::Equals($normalized,($ExpectedAlias+[char]10),[StringComparison]::Ordinal)) {throw 'REST-01 exact sole selected synthetic configured alias not observed.'}
    return $ExpectedAlias
}
function ConvertTo-Rest01Relative {
    param([string]$Root,[string]$Path)
    if (!(Test-PathWithinWorkspace -Path $Path -WorkspaceRoot $Root)) {throw 'REST-01 relative evidence escaped workspace.'}
    $name=[IO.Path]::GetRelativePath($Root,$Path).Replace('\','/')
    if ($name -cnotmatch '\A(?:config/rest01-[0-9a-f]{32}-explicit\.conf|work/rest01-[0-9a-f]{32}/(?:appdata/rclone/rclone\.conf|cache|tmp))\z') {throw 'REST-01 unexpected relative evidence path.'}
    return $name
}
function Get-ActiveConfigPath {
    <#
    .SYNOPSIS
    Observe effective private config path with real retained Stock/Plus
    local config paths and listremotes commands in approved synthetic lab.
    .DESCRIPTION
    Explicit and true private APPDATA default modes. No caller config
    path/content, remote argument, credentials, arbitrary CLI or actual
    running mount discovery. Selected alias is the exact sole configured
    synthetic local alias, not proof of any cloud connection.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][ValidateSet('explicit','default',IgnoreCase=$false)][string]$Mode,
        [switch]$ApprovedDisposableLab)
    $r=[ordered]@{Id='REST-01';Status='BLOCKED';Stage='approval';Reason=$null;Mode=$Mode;Profile=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null;BuildRunId=$null;ArtifactId=$null;AuthEvidence=$null
        ConfigPath=$null;RelativeConfigPath=$null;RelativeCachePath=$null;RelativeTempPath=$null;SelectedRemote=$null;ConfiguredAliasVerified=$false
        ExplicitConfigFlag=$false;TruePrivateDefaultObserved=$false;RcloneConfigEnvAbsent=$false;PrivateEnvironmentOnly=$false;BeforeSHA256=$null;AfterSHA256=$null
        PathInvocationAttempted=$false;AliasInvocationAttempted=$false;PathExitCode=$null;AliasExitCode=$null;PathStdOutBytes=$null;AliasStdOutBytes=$null
        RuntimePathObserved=$false;ExecutableVerified=$false;SyntheticConfigsUnchanged=$false;CacheInitiallyEmpty=$false;CacheFinallyEmpty=$false;InputArtifactUnchanged=$false
        NoUserConfig=$true;NoUserData=$true;NoRemoteConnection=$true;NoOAuth=$true;NoMount=$true;RunningMountObserved=$false;NoSecretLog=$true}
    if (!$ApprovedDisposableLab -or !(Test-Rest01ApprovedLab)) {$r.Reason='Explicit approved hosted task132 synthetic config metadata lab required.';return [pscustomobject]$r}
    $guard=$null;$defaultGuard=$null;$explicitGuard=$null
    try {
        $r.Stage='scope'
        $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $target=Resolve-Build08Path -Path $Path -WorkspaceRoot $root
        if ($target.Profile -cnotin @('stock','plus')) {throw 'REST-01 Stock and Plus only.'}
        $r.AuthEvidence=Get-Rest01AuthEvidence
        $r.Stage='artifact'
        $architecture=Get-BinaryArchitecture -Path $Path -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 20
        if ($architecture.Id -cne 'BUILD-10' -or $architecture.Status -cne 'PASS' -or $architecture.Profile -cne $target.Profile -or $architecture.Path -cne $Path -or
            $architecture.Format -cne 'PE32+' -or $architecture.Machine -cne 'amd64' -or $architecture.MachineCode -cne '0x8664' -or
            $architecture.Tag -cne 'v1.76.1' -or $architecture.Commit -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -or
            !$architecture.NoExecution -or $architecture.BuildExecuted -or $architecture.RuntimeVerified -or !(Assert-Build14ReviewedArchitecture -Architecture $architecture)) {throw 'REST-01 exact accepted PE/artifact proof required.'}
        $r.Profile=$architecture.Profile;$r.Artifact=$architecture.Artifact;$r.ArtifactSha256=$architecture.Sha256;$r.ArtifactBytes=$architecture.Bytes
        $r.BuildRunId=$architecture.RunId;$r.ArtifactId=$architecture.ArtifactId;$r.ExecutableVerified=$true
        $r.Stage='synthetic-environment'
        $private=New-Rest01SyntheticEnvironment -WorkspaceRoot $root
        Assert-Rest01PrivateEnvironment -Private $private -WorkspaceRoot $root
        $r.RcloneConfigEnvAbsent=(@($private.Settings.Keys | Where-Object {$_ -ceq 'RCLONE_CONFIG'}).Count -eq 0)
        $r.PrivateEnvironmentOnly=$true
        $r.CacheInitiallyEmpty=(@([IO.Directory]::EnumerateFileSystemEntries($private.Cache)).Count -eq 0)
        if (!$r.RcloneConfigEnvAbsent -or !$r.CacheInitiallyEmpty) {throw 'REST-01 private default/cache preflight refused.'}
        $chosen=if ($Mode -ceq 'explicit') {$private.Explicit} else {$private.Default}
        [string[]]$prefix=@()
        if ($Mode -ceq 'explicit') {
            # AUTH-01 verifies actual EXE identity and intended private flag
            # independently. Existing synthetic explicit file is not read by it.
            $plan=Get-ConfigLocation -Path $Path -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ConfigPath $chosen.Path -TimeoutSeconds 20
            if ($plan.Id -cne 'AUTH-01' -or $plan.Status -cne 'PASS' -or $plan.Stage -cne 'complete' -or $plan.Selection -cne 'explicit-flag' -or
                !$plan.ConfigExists -or !$plan.ExplicitConfigFlag -or !$plan.ExecutableVerified -or !$plan.NoExecutableRun -or $plan.RuntimePathObserved -or $plan.ConfigContentRead -or $plan.ConfigWritten -or
                $plan.ConfigPath -cne $chosen.Path -or $plan.ArtifactSha256 -cne $architecture.Sha256 -or $plan.ArgVector.Count -ne 2 -or
                $plan.ArgVector[0] -cne '--config' -or $plan.ArgVector[1] -cne $chosen.Path) {throw 'REST-01 accepted explicit config plan mismatch.'}
            $prefix=[string[]]$plan.ArgVector;$r.ExplicitConfigFlag=$true
        }
        [string[]]$safeOptions=@('--cache-dir',$private.Cache,'--temp-dir',$private.Temp,'--log-level','ERROR')
        [string[]]$pathsArgv=@($prefix)+$safeOptions+@('config','paths')
        [string[]]$aliasArgv=@($prefix)+$safeOptions+@('listremotes')
        # Default mode carries NO --config and NO RCLONE_CONFIG, with exact
        # pre-existing APPDATA/rclone/rclone.conf synthetic candidate only.
        $r.Stage='held-inputs'
        $dist=Get-Rest01ExactChild -Parent $root -Name 'dist' -Directory $true -WorkspaceRoot $root
        $actual=Get-Rest01ExactChild -Parent $dist -Name ([IO.Path]::GetFileName($Path)) -Directory $false -WorkspaceRoot $root
        if ($actual -cne $Path) {throw 'REST-01 artifact path changed.'}
        $guard=Open-Build14ArtifactGuard -Path $actual
        $r.BeforeSHA256=Get-Build14GuardHash -Stream $guard -ExpectedBytes $architecture.Bytes
        if ($r.BeforeSHA256 -cne $architecture.Sha256) {throw 'REST-01 actual artifact changed before command.'}
        $defaultGuard=Open-Build14ArtifactGuard -Path $private.Default.Path
        $explicitGuard=Open-Build14ArtifactGuard -Path $private.Explicit.Path
        if ((Get-Build14GuardHash -Stream $defaultGuard -ExpectedBytes $private.Default.Bytes) -cne $private.Default.Sha256 -or
            (Get-Build14GuardHash -Stream $explicitGuard -ExpectedBytes $private.Explicit.Bytes) -cne $private.Explicit.Sha256) {throw 'REST-01 exact synthetic config bytes mismatch.'}
        Assert-Rest01PrivateEnvironment -Private $private -WorkspaceRoot $root
        if (!(Test-Rest01ApprovedLab)) {throw 'REST-01 execution scope changed.'}
        $r.Stage='local-config-paths';$r.PathInvocationAttempted=$true
        $paths=Invoke-Build05BoundedChild -Exe $actual -Arguments $pathsArgv -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 12 -MaxOutputBytes 4096
        $r.PathExitCode=$paths.ExitCode;$r.PathStdOutBytes=$paths.StdOutBytes
        if ($paths.ExitCode -ne 0 -or $paths.StdErrBytes -ne 0 -or [Text.Encoding]::UTF8.GetByteCount($paths.StdOut) -ne $paths.StdOutBytes) {throw 'REST-01 bounded local config paths invocation failed.'}
        $observed=ConvertFrom-Rest01PathsOutput -Text $paths.StdOut -ExpectedConfig $chosen.Path -ExpectedCache $private.Cache -ExpectedTemp $private.Temp
        $r.RuntimePathObserved=$true;$r.TruePrivateDefaultObserved=($Mode -ceq 'default' -and !$r.ExplicitConfigFlag -and $r.RcloneConfigEnvAbsent)
        $r.Stage='local-selected-alias'
        Assert-Rest01PrivateEnvironment -Private $private -WorkspaceRoot $root
        if (!(Test-Rest01ApprovedLab)) {throw 'REST-01 execution scope changed before alias check.'}
        $r.AliasInvocationAttempted=$true
        $aliases=Invoke-Build05BoundedChild -Exe $actual -Arguments $aliasArgv -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 12 -MaxOutputBytes 1024
        $r.AliasExitCode=$aliases.ExitCode;$r.AliasStdOutBytes=$aliases.StdOutBytes
        if ($aliases.ExitCode -ne 0 -or $aliases.StdErrBytes -ne 0 -or [Text.Encoding]::UTF8.GetByteCount($aliases.StdOut) -ne $aliases.StdOutBytes) {throw 'REST-01 bounded local listremotes failed.'}
        $alias=ConvertFrom-Rest01AliasOutput -Text $aliases.StdOut -ExpectedAlias $chosen.Alias
        $r.Stage='post-integrity'
        $r.AfterSHA256=Get-Build14GuardHash -Stream $guard -ExpectedBytes $architecture.Bytes
        $r.InputArtifactUnchanged=($r.AfterSHA256 -ceq $r.BeforeSHA256 -and $r.AfterSHA256 -ceq $architecture.Sha256)
        $r.SyntheticConfigsUnchanged=((Get-Build14GuardHash -Stream $defaultGuard -ExpectedBytes $private.Default.Bytes) -ceq $private.Default.Sha256 -and
            (Get-Build14GuardHash -Stream $explicitGuard -ExpectedBytes $private.Explicit.Bytes) -ceq $private.Explicit.Sha256)
        Assert-Rest01PrivateEnvironment -Private $private -WorkspaceRoot $root
        $r.CacheFinallyEmpty=(@([IO.Directory]::EnumerateFileSystemEntries($private.Cache)).Count -eq 0)
        if (!$r.InputArtifactUnchanged -or !$r.SyntheticConfigsUnchanged -or !$r.CacheFinallyEmpty) {throw 'REST-01 post-invocation synthetic state changed.'}
        $r.ConfigPath=$observed.ConfigPath
        $r.RelativeConfigPath=ConvertTo-Rest01Relative -Root $root -Path $observed.ConfigPath
        $r.RelativeCachePath=ConvertTo-Rest01Relative -Root $root -Path $observed.CachePath
        $r.RelativeTempPath=ConvertTo-Rest01Relative -Root $root -Path $observed.TempPath
        $r.SelectedRemote=$alias;$r.ConfiguredAliasVerified=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        if ($r.PathInvocationAttempted -or $r.AliasInvocationAttempted) {$r.Status='FAIL'}
        $r.Reason='Private config metadata probe refused or incomplete at '+$r.Stage+'; no config details logged.'
        $r.ConfigPath=$null;$r.RelativeConfigPath=$null;$r.RelativeCachePath=$null;$r.RelativeTempPath=$null;$r.SelectedRemote=$null;$r.ConfiguredAliasVerified=$false
        $r.RuntimePathObserved=$false;$r.TruePrivateDefaultObserved=$false
    } finally {
        if ($null -ne $explicitGuard) {$explicitGuard.Dispose()}
        if ($null -ne $defaultGuard) {$defaultGuard.Dispose()}
        if ($null -ne $guard) {$guard.Dispose()}
    }
    return [pscustomobject]$r
}
