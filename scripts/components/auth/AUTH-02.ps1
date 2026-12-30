#requires -Version 7.2
# AUTH-02: deliberately limited synthetic hosted-lab listremotes probe.
# No real user aliases, credentials, OAuth or remote/Drive access. The
# default plain listremotes prints names only; avoid --long/--json because
# those include descriptions. The pinned command calls config.GetRemotes,
# which reads config section names/type labels and environment, not NewFs.
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/listremotes/listremotes.go
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/fs/config/config.go
# https://rclone.org/drive/
$script:Auth02RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Auth02ExactString {
    param([AllowNull()][object]$Actual,[AllowNull()][object]$Expected)
    return ($Actual -is [string] -and $Expected -is [string] -and [string]::Equals($Actual,$Expected,[StringComparison]::Ordinal))
}
function Get-Auth02ExpectedFixture {
    param([ValidateSet('missing','empty','synthetic',IgnoreCase=$false)][string]$FixtureKind)
    [byte[]]$expectedBytes=@()
    [string[]]$names=@()
    if ($FixtureKind -ceq 'synthetic') {
        # Entire known fake fixture; no token, password, URL, client ID,
        # description, endpoint or backend options. The drive type is a
        # label only; listremotes will not instantiate or contact a backend.
        $expectedBytes=[Text.Encoding]::ASCII.GetBytes("[ggdp_fixture_drive]`n" + "type = drive`n`n" + "[ggdp_fixture_local]`n" + "type = local`n")
        $names=[string[]]@('ggdp_fixture_drive','ggdp_fixture_local')
    }
    return [pscustomobject]@{Kind=$FixtureKind;FileName=('auth02-'+$FixtureKind+'.conf');Bytes=$expectedBytes;Names=$names}
}
function Read-Auth02FixtureRemoteNames {
    # Pure parser. Return only exact admitted fixture names, never raw
    # stdout/stderr, descriptions or sensitive-looking text. An unexpected
    # name or malformed line blocks the whole result rather than escaping it.
    param([AllowNull()][object]$Text,[ValidateSet('empty','synthetic',IgnoreCase=$false)][string]$FixtureKind)
    $expected=Get-Auth02ExpectedFixture -FixtureKind $FixtureKind
    if ($Text -isnot [string] -or $Text.Length -gt 16384 -or $Text -cmatch '[^\x0a\x0d\x20-\x7e]') { throw 'Malformed or out-of-bound listremotes response.' }
    if ($Text.Length -eq 0) {
        if ($expected.Names.Count -ne 0) { throw 'Expected fixture aliases absent.' }
        return [pscustomobject]@{Names=[string[]]@();Count=0}
    }
    $textLF=[regex]::Replace($Text,"`r`n","`n")
    if ($textLF.Contains("`r") -or
        -not $textLF.EndsWith("`n",[StringComparison]::Ordinal) -or
        ($Text.Contains("`r`n") -and -not [string]::Equals($Text,$textLF.Replace("`n","`r`n"),[StringComparison]::Ordinal))) {
        throw 'Unexpected listremotes line endings.'
    }
    $lines=$textLF.Substring(0,$textLF.Length-1).Split([char]10)
    if ($lines.Count -ne $expected.Names.Count -or $lines.Count -gt 2) { throw 'Unexpected fixture listremotes count.' }
    $allowed=[Collections.Generic.HashSet[string]]::new([string[]]$expected.Names,[StringComparer]::Ordinal)
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $names=[Collections.Generic.List[string]]::new()
    foreach ($line in $lines) {
        if ($line -cnotmatch '\Aggdp_fixture_(?:drive|local):\z') { throw 'Unexpected or sensitive listremotes output refused.' }
        $name=$line.Substring(0,$line.Length-1)
        if (-not $allowed.Contains($name) -or -not $seen.Add($name)) { throw 'Unexpected or duplicate fixture alias.' }
        $names.Add($name)
    }
    $names.Sort([StringComparer]::Ordinal)
    return [pscustomobject]@{Names=$names.ToArray();Count=$names.Count}
}
function Test-Auth02ApprovedLab {
    return ($IsWindows -and [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq [Runtime.InteropServices.Architecture]::X64 -and
        (Test-Auth02ExactString -Actual $env:GITHUB_ACTIONS -Expected 'true') -and
        (Test-Auth02ExactString -Actual $env:GITHUB_EVENT_NAME -Expected 'workflow_dispatch') -and
        (Test-Auth02ExactString -Actual $env:GITHUB_REPOSITORY -Expected 'hvduong2k5/GGDrivePartition') -and
        (Test-Auth02ExactString -Actual $env:GITHUB_REF -Expected 'refs/heads/main') -and
        (Test-Auth02ExactString -Actual $env:GGDP_RUNNER_ENVIRONMENT -Expected 'github-hosted') -and
        (Test-Auth02ExactString -Actual $env:GGDP_RUNTIME_LAB_TASK -Expected '100') -and
        (Test-Auth02ExactString -Actual $env:GGDP_AUTH02_APPROVED -Expected 'true') -and
        $env:GGDP_RUNTIME_LAB_BRANCH -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GGDP_RUNTIME_LAB_BRANCH -cmatch '-100(?:-|\z)' -and
        $env:GGDP_RUNTIME_LAB_SHA -cmatch '\A[0-9a-f]{40}\z')
}
function New-Auth02PrivateEnvironment {
    param([string]$WorkspaceRoot,[string]$ConfigPath)
    # Caller established separate marked physical-local hosted lab. New
    # GUID directory only; never use real profile/config/cache or mutate
    # config. Explicit cleared child env, no RCLONE_CONFIG_* remote entries.
    $work=Resolve-Patch02ExactChild -Parent $WorkspaceRoot -Name 'work' -Directory $true
    $private=[IO.Path]::Combine($work,('auth02-listremotes-'+[guid]::NewGuid().ToString('N')))
    if (-not (Test-PathWithinWorkspace -Path $private -WorkspaceRoot $WorkspaceRoot) -or
        [IO.File]::Exists($private) -or [IO.Directory]::Exists($private)) { throw 'Fresh private listremotes work directory required.' }
    [void][IO.Directory]::CreateDirectory($private)
    foreach ($part in @('home','appdata','localappdata','cache','tmp')) {
        $child=[IO.Path]::Combine($private,$part)
        if (-not (Test-PathWithinWorkspace -Path $child -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe private probe child path.' }
        [void][IO.Directory]::CreateDirectory($child)
        if (-not (Test-PathWithinWorkspace -Path $child -WorkspaceRoot $WorkspaceRoot)) { throw 'Private probe child changed.' }
    }
    $probeHome=[IO.Path]::Combine($private,'home');$appdata=[IO.Path]::Combine($private,'appdata')
    $local=[IO.Path]::Combine($private,'localappdata');$cache=[IO.Path]::Combine($private,'cache');$temp=[IO.Path]::Combine($private,'tmp')
    $system=[Environment]::SystemDirectory;$windows=[IO.Path]::GetDirectoryName($system)
    return [pscustomobject]@{Root=$private;Cache=$cache;Temp=$temp;Settings=[ordered]@{
        SystemRoot=$windows;WINDIR=$windows;ComSpec=(Join-Path $system 'cmd.exe');PATH=($system+';'+$windows)
        HOME=$probeHome;USERPROFILE=$probeHome;APPDATA=$appdata;LOCALAPPDATA=$local;TEMP=$temp;TMP=$temp
        XDG_CONFIG_HOME=$appdata;XDG_CACHE_HOME=$cache;RCLONE_CONFIG=$ConfigPath;RCLONE_CACHE_DIR=$cache;RCLONE_TEMP_DIR=$temp
    }}
}
function Assert-Auth02Checkout {
    param([object]$Private)
    # Actual local reviewed checkout proof. No fetch or arbitrary command.
    $repo=Resolve-Build01Root -Root $script:Auth02RepositoryRoot
    $git=Get-Patch13TrustedGit
    $settings=[ordered]@{}
    foreach ($keyName in $Private.Settings.Keys) { $settings[$keyName]=$Private.Settings[$keyName] }
    $settings.GIT_CONFIG_NOSYSTEM='1';$settings.GIT_CONFIG_GLOBAL=[IO.Path]::Combine($Private.Root,'nonexistent-git-config')
    $settings.GIT_CONFIG_SYSTEM=$settings.GIT_CONFIG_GLOBAL;$settings.GIT_TERMINAL_PROMPT='0';$settings.GIT_OPTIONAL_LOCKS='0'
    $probe=Invoke-Build05BoundedChild -Exe $git.Path -Arguments @('-C',$repo,'rev-parse','HEAD') -WorkingDirectory $Private.Root -Settings $settings -TimeoutSeconds 5 -MaxOutputBytes 1024
    if ($probe.ExitCode -ne 0 -or $probe.StdErrBytes -ne 0 -or
        -not (Test-Auth02ExactString -Actual $probe.StdOut.TrimEnd([char[]]@(13,10)) -Expected $env:GGDP_RUNTIME_LAB_SHA)) { throw 'Exact reviewed listremotes checkout could not be verified.' }
}
function Get-Auth02FixtureFacts {
    # Read only previously authorized exact synthetic config, bounded to
    # its reviewed byte count. Never expose mismatching bytes or hash.
    param([IO.FileStream]$Stream,[object]$Expected)
    Assert-Build08SingleLinkHandle -Stream $Stream
    if ($null -eq $Expected.Bytes -or $Expected.Bytes -isnot [byte[]] -or $Expected.Bytes.Length -gt 256 -or
        $Stream.Length -ne $Expected.Bytes.Length) { throw 'Config is not exact reviewed synthetic fixture.' }
    $Stream.Position=0
    $buffer=[byte[]]::new($Expected.Bytes.Length);$offset=0
    while ($offset -lt $buffer.Length) {
        $count=$Stream.Read($buffer,$offset,$buffer.Length-$offset)
        if ($count -le 0) { throw 'Synthetic fixture interrupted.' }
        $offset+=$count
    }
    if ($Stream.Length -ne $buffer.Length) { throw 'Synthetic fixture length changed.' }
    for ($index=0;$index -lt $buffer.Length;$index++) {
        if ($buffer[$index] -ne $Expected.Bytes[$index]) { throw 'Nonfixture config bytes refused; no alias or config output.' }
    }
    Assert-Build08SingleLinkHandle -Stream $Stream
    return [pscustomobject]@{Bytes=$buffer.Length;Sha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($buffer)).ToLowerInvariant()}
}
function Get-ConfiguredRemotes {
    <#
    .SYNOPSIS
    List only the reviewed synthetic config aliases in an explicitly
    approved hosted disposable #100 lab, from exact retained artifacts.
    Missing config returns empty without starting an executable.
    .DESCRIPTION
    This task intentionally does not read real user config or accept
    arbitrary alias names; actual user OAuth and account access require
    separate explicit user action. Output contains only known fake names.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][ValidateSet('missing','empty','synthetic',IgnoreCase=$false)][string]$FixtureKind,
        [switch]$ApprovedDisposableLab,
        [ValidateRange(1,30)][int]$TimeoutSeconds=20
    )
    $r=[ordered]@{Id='AUTH-02';Status='BLOCKED';Stage='approval';Profile=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null
        BuildRunId=$null;ArtifactId=$null;ExecutableVerified=$false;RelativeConfigPath=$null;FixtureKind=$FixtureKind;ConfigExists=$null;MissingConfigHandled=$false
        RemoteNames=@();RemoteCount=0;SyntheticAliasesOnly=$true;ConfigBeforeSha256=$null;ConfigAfterSha256=$null;ConfigBytes=$null
        ArtifactBeforeSha256=$null;ArtifactAfterSha256=$null;InputArtifactUnchanged=$false;ConfigUnchanged=$false;InvocationAttempted=$false
        ExecutionVerified=$false;ExitCode=$null;StdoutBytes=$null;StderrBytes=$null;RawOutputRetained=$false;NoUserConfig=$true
        NoRemoteCommand=$true;RemoteAccessAttempted=$false;AuthenticationAttempted=$false;NoInstall=$true;NoBuild=$true;MountRuntimeVerified=$false;Reason=$null}
    if (-not $ApprovedDisposableLab -or -not (Test-Auth02ApprovedLab)) {
        $r.Reason='Exact approved hosted synthetic listremotes task -100 required; no execution.'
        return [pscustomobject]$r
    }
    $artifactGuard=$null;$configGuard=$null
    try {
        $r.Stage='scope'
        $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
        $lab=Resolve-Build01Root -Root $LabRoot
        if (-not (Test-Auth02ExactString -Actual $root -Expected $WorkspaceRoot) -or
            -not $lab.StartsWith(($runnerTemp+[IO.Path]::DirectorySeparatorChar),[StringComparison]::Ordinal) -or
            -not $root.StartsWith(($lab+[IO.Path]::DirectorySeparatorChar),[StringComparison]::Ordinal)) { throw 'Hosted disposable synthetic workspace required.' }
        $expected=Get-Auth02ExpectedFixture -FixtureKind $FixtureKind
        $expectedConfig=[IO.Path]::Combine($root,'config',$expected.FileName)
        # Exact fixture path selection before any data access; not arbitrary
        # config location supplied by user, environment, or a previous receipt.
        if (-not (Test-Auth02ExactString -Actual $ConfigPath -Expected $expectedConfig)) { throw 'Only exact reviewed synthetic fixture config allowed.' }
        $r.Stage='config-location'
        $location=Get-ConfigLocation -Path $Path -WorkspaceRoot $root -LabRoot $lab -ProtectedRoots $ProtectedRoots -ConfigPath $expectedConfig -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Auth02ExactString -Actual $location.Id -Expected 'AUTH-01') -or
            -not (Test-Auth02ExactString -Actual $location.Status -Expected 'PASS') -or
            -not (Test-Auth02ExactString -Actual $location.Stage -Expected 'complete') -or
            -not (Test-Auth02ExactString -Actual $location.ConfigPath -Expected $expectedConfig) -or
            -not (Test-Auth02ExactString -Actual $location.Selection -Expected 'explicit-flag') -or
            -not $location.ExecutableVerified -or -not $location.ExplicitConfigFlag -or -not $location.NoExecutableRun -or
            $location.RuntimePathObserved -or $location.ConfigContentRead -or $location.ConfigWritten -or $location.AmbientConfigRead -or
            -not $location.NoUserConfig -or $location.AuthenticationAttempted -or -not $location.NoRemoteCommand -or
            $location.ArgVector -isnot [array] -or $location.ArgVector.Count -ne 2 -or
            -not (Test-Auth02ExactString -Actual $location.ArgVector[0] -Expected '--config') -or
            -not (Test-Auth02ExactString -Actual $location.ArgVector[1] -Expected $expectedConfig)) { throw 'Exact accepted AUTH-01 location plan unavailable.' }
        $r.Profile=$location.Profile;$r.Artifact=$location.Artifact;$r.ArtifactSha256=$location.ArtifactSha256;$r.ArtifactBytes=$location.ArtifactBytes
        $r.BuildRunId=$location.BuildRunId;$r.ArtifactId=$location.ArtifactId;$r.ExecutableVerified=$true;$r.RelativeConfigPath=$location.RelativeConfigPath;$r.ConfigExists=$location.ConfigExists
        if ($FixtureKind -ceq 'missing') {
            # Missing config is a valid empty remote list; no command or
            # input creation. This is not an observed listremotes execution.
            if ($location.ConfigExists -or [IO.File]::Exists($expectedConfig) -or [IO.Directory]::Exists($expectedConfig)) { throw 'Missing fixture unexpectedly exists.' }
            $r.MissingConfigHandled=$true;$r.ConfigUnchanged=$true;$r.Status='PASS';$r.Stage='missing-config'
            return [pscustomobject]$r
        }
        $r.Stage='fixture-guard'
        if (-not $location.ConfigExists) { throw 'Required exact synthetic fixture is absent.' }
        $configGuard=Open-Build14ArtifactGuard -Path $expectedConfig
        $beforeConfig=Get-Auth02FixtureFacts -Stream $configGuard -Expected $expected
        $r.ConfigBeforeSha256=$beforeConfig.Sha256;$r.ConfigBytes=$beforeConfig.Bytes
        $r.Stage='artifact-guard'
        $expectedExe=[IO.Path]::GetFullPath((Join-Path $root (Get-Build08ProfilePath -Profile $location.Profile)))
        if (-not (Test-Auth02ExactString -Actual $Path -Expected $expectedExe)) { throw 'Exact executable path changed.' }
        # Pinned upstream initialization probes for executable-side config
        # before processing flags. In this fresh lab no adjacent rclone.conf
        # of any kind is allowed; do not inspect its bytes.
        $dist=Resolve-Patch02ExactChild -Parent $root -Name 'dist' -Directory $true
        $adjacent=[IO.Path]::Combine($dist,'rclone.conf');$adjacentAbsent=$false
        try { $null=[IO.File]::GetAttributes($adjacent) } catch [IO.FileNotFoundException] { $adjacentAbsent=$true }
        if (-not $adjacentAbsent) { throw 'Unexpected adjacent config in synthetic artifact lab.' }
        $artifactGuard=Open-Build14ArtifactGuard -Path $expectedExe
        $r.ArtifactBeforeSha256=Get-Build14GuardHash -Stream $artifactGuard -ExpectedBytes $location.ArtifactBytes -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Auth02ExactString -Actual $r.ArtifactBeforeSha256 -Expected $location.ArtifactSha256)) { throw 'Artifact SHA differs from verified AUTH01 input.' }
        $r.Stage='private-environment'
        $private=New-Auth02PrivateEnvironment -WorkspaceRoot $root -ConfigPath $expectedConfig
        Assert-Auth02Checkout -Private $private
        $r.Stage='listremotes'
        [string[]]$argv=@('--config',$expectedConfig,'--cache-dir',$private.Cache,'--temp-dir',$private.Temp,'--log-level','ERROR','listremotes')
        # Exact fixed command, no filters, -long/--json, remote name,
        # password, arbitrary executable or arguments. Cleared environment.
        $r.InvocationAttempted=$true
        $result=Invoke-Build05BoundedChild -Exe $expectedExe -Arguments $argv -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds $TimeoutSeconds -MaxOutputBytes 16384
        $r.ExitCode=$result.ExitCode;$r.StdoutBytes=$result.StdOutBytes;$r.StderrBytes=$result.StdErrBytes
        $r.Stage='unchanged'
        $afterConfig=Get-Auth02FixtureFacts -Stream $configGuard -Expected $expected
        $r.ConfigAfterSha256=$afterConfig.Sha256;$r.ConfigUnchanged=(Test-Auth02ExactString -Actual $beforeConfig.Sha256 -Expected $afterConfig.Sha256)
        $r.ArtifactAfterSha256=Get-Build14GuardHash -Stream $artifactGuard -ExpectedBytes $location.ArtifactBytes -TimeoutSeconds $TimeoutSeconds
        $r.InputArtifactUnchanged=Test-Auth02ExactString -Actual $r.ArtifactBeforeSha256 -Expected $r.ArtifactAfterSha256
        if (-not $r.ConfigUnchanged -or -not $r.InputArtifactUnchanged -or $result.ExitCode -ne 0 -or $result.StdErrBytes -ne 0) {
            throw 'Synthetic listremotes command or immutable-input check failed.'
        }
        $r.Stage='parse'
        $names=Read-Auth02FixtureRemoteNames -Text $result.StdOut -FixtureKind $FixtureKind
        # No raw output, even on failure; only exact known fixture aliases.
        $r.RemoteNames=$names.Names;$r.RemoteCount=$names.Count;$r.ExecutionVerified=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Synthetic fixture listremotes blocked or invalid; no real user alias, config or raw command output retained.'
        $r.RemoteNames=@();$r.RemoteCount=0
    } finally {
        if ($null -ne $artifactGuard) { $artifactGuard.Dispose() }
        if ($null -ne $configGuard) { $configGuard.Dispose() }
    }
    return [pscustomobject]$r
}
