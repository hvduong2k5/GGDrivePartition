#requires -Version 7.2
# AUTH-06: handoff-only preflight for the human user's own interactive
# setup. This file NEVER starts Rclone, launches a browser, logs in,
# asks for credentials, reads config contents, or captures terminal output.
# A new local private non-synced lab, separately created sandbox config, separate test account and explicit
# personally-operated terminal are required. Actual reconnect and prior synthetic-data read remain BLOCKED
# until the user independently performs it. No CI or automation login.
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/docs/content/drive.md
$script:Auth06RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Auth06ExactString {
    param([AllowNull()][object]$Actual,[AllowNull()][object]$Expected)
    return ($Actual -is [string] -and $Expected -is [string] -and [string]::Equals($Actual,$Expected,[StringComparison]::Ordinal))
}
function Test-Auth06ArtifactSecurityPlan {
    param([AllowNull()][object]$Sha256)
    # Historical exact Lite Plus security alert is unresolved even though
    # OpenTIP reports Clean. Hash integrity is not a security clearance.
    return ($Sha256 -is [string] -and $Sha256 -cmatch '\A[0-9a-f]{64}\z' -and
        $Sha256 -cne 'f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c')
}
function Test-Auth06PrivateHumanTerminal {
    # Conservative gate; an interactive console cannot prove absence of
    # transcription or screen recording. Separate human confirmation is
    # necessary. Never run login in hosted CI or a managed runtime lab.
    if (-not $IsWindows -or -not [Environment]::UserInteractive) { return $false }
    if (-not [string]::IsNullOrEmpty($env:GITHUB_ACTIONS) -or -not [string]::IsNullOrEmpty($env:CI) -or
        -not [string]::IsNullOrEmpty($env:TF_BUILD) -or -not [string]::IsNullOrEmpty($env:GGDP_RUNTIME_LAB_TASK) -or
        -not [string]::IsNullOrEmpty($env:GGDP_ARTIFACT_TASK)) { return $false }
    try { return (-not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and -not [Console]::IsErrorRedirected) }
    catch { return $false }
}
function Resolve-Auth06PrivateLayout {
    # Read-only structure validation. The user creates the dedicated
    # handoff directory and its empty children personally, not this code.
    # Never create or overwrite a config file, read its bytes, or change ACL.
    param([string]$WorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots,[string]$HandoffRoot)
    $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    if (-not (Test-Auth06ExactString -Actual $root -Expected $WorkspaceRoot) -or
        -not (Test-Auth06ExactString -Actual $LabRoot -Expected (ConvertTo-GgdpIsolationPath -Path $LabRoot))) { throw 'Canonical marked private workspace and lab required.' }
    # Lexical separation from the trusted repo checkout: no config, logs
    # or handoff directories within any repository or vice versa.
    $checkout=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($script:Auth06RepositoryRoot))
    if ((Test-GgdpIsolationOverlap -First $root -Second $checkout) -or (Test-GgdpIsolationOverlap -First $LabRoot -Second $checkout)) {
        throw 'Human OAuth lab must be outside the repository checkout.'
    }
    # Also refuse any other Git worktree/repository marker in the existing
    # workspace ancestors. Check only metadata; do not inspect repo files.
    $ancestor=[IO.DirectoryInfo]::new($root)
    while ($null -ne $ancestor) {
        $gitMarker=[IO.Path]::Combine($ancestor.FullName,'.git');$noMarker=$false
        try { $null=[IO.File]::GetAttributes($gitMarker) } catch [IO.FileNotFoundException] { $noMarker=$true }
        if (-not $noMarker) { throw 'Human OAuth workspace cannot be under a Git repository marker.' }
        $ancestor=$ancestor.Parent
    }
    if ($HandoffRoot -cmatch '[\p{Cc}\p{Cf}]' -or -not (Test-Mnt04PathSyntax -Path $HandoffRoot)) { throw 'Canonical private handoff path required.' }
    $work=[IO.Path]::Combine($root,'work')
    $leaf=[IO.Path]::GetFileName($HandoffRoot)
    if ($leaf -cnotmatch '\Aauth06-[0-9a-f]{32}\z' -or
        -not (Test-Auth06ExactString -Actual $HandoffRoot -Expected ([IO.Path]::Combine($work,$leaf))) -or
        -not (Test-Auth06ExactString -Actual $HandoffRoot -Expected ([IO.Path]::GetFullPath($HandoffRoot)))) {
        throw 'One fresh exact workspace/work/auth06-GUID directory required.'
    }
    $actualWork=Resolve-Patch02ExactChild -Parent $root -Name 'work' -Directory $true
    $private=Resolve-Patch02ExactChild -Parent $actualWork -Name $leaf -Directory $true
    if (-not (Test-Auth06ExactString -Actual $private -Expected $HandoffRoot) -or
        -not (Test-PathWithinWorkspace -Path $private -WorkspaceRoot $root)) { throw 'Unsafe or aliased handoff directory.' }
    $parts=@('home','appdata','localappdata','cache','tmp')
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($private)) {
        $name=[IO.Path]::GetFileName($entry)
        if ($parts -cnotcontains $name -or -not $seen.Add($name) -or $seen.Count -gt 5) { throw 'Only exact fresh private handoff child directories allowed.' }
    }
    if ($seen.Count -ne 5) { throw 'Five existing empty handoff child directories required.' }
    $dirs=[ordered]@{}
    foreach ($part in $parts) {
        $actual=Resolve-Patch02ExactChild -Parent $private -Name $part -Directory $true
        if (-not (Test-Auth06ExactString -Actual $actual -Expected ([IO.Path]::Combine($private,$part))) -or
            -not (Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $root)) { throw 'Unsafe private handoff child directory.' }
        $items=[IO.Directory]::EnumerateFileSystemEntries($actual).GetEnumerator()
        try { if ($items.MoveNext()) { throw 'Handoff child directory must be empty.' } }
        finally { $items.Dispose() }
        $dirs[$part]=$actual
    }
    # Pinned Rclone initialization probes for executable-directory config
    # before applying explicit --config. Require none in this fresh lab.
    $dist=Resolve-Patch02ExactChild -Parent $root -Name 'dist' -Directory $true
    $adjacent=[IO.Path]::Combine($dist,'rclone.conf');$absent=$false
    try { $null=[IO.File]::GetAttributes($adjacent) } catch [IO.FileNotFoundException] { $absent=$true }
    if (-not $absent) { throw 'Unexpected executable-adjacent config; no human handoff.' }
    $cfg=[IO.Path]::Combine($root,'config',($leaf+'-test.conf'))
    $plan=Resolve-Auth01ExplicitPlan -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ConfigPath $cfg
    if (-not $plan.Exists -or -not (Test-Auth06ExactString -Actual $plan.ConfigPath -Expected $cfg) -or
        -not $plan.ExplicitConfigFlag -or $plan.ConfigContentRead -or $plan.ConfigWritten -or $plan.AmbientConfigRead) {
        throw 'New dedicated sandbox reconnect config must already exist; no ambient or former config reused.'
    }
    return [pscustomobject]@{WorkspaceRoot=$root;HandoffRoot=$private;ConfigPath=$cfg;RelativeConfigPath=$plan.RelativeConfigPath
        Home=$dirs.home;AppData=$dirs.appdata;LocalAppData=$dirs.localappdata;Cache=$dirs.cache;Temp=$dirs.tmp;ConfigExists=$true}
}
function New-Auth06LaunchSpecification {
    # Data-only specification. Does not create a Process, call Start,
    # open a browser, redirect stdin/out/err, or perform authentication.
    # The human separately constructs and launches an interactive command.
    param([string]$ExecutablePath,[object]$Layout)
    $system=[Environment]::SystemDirectory;$windows=[IO.Path]::GetDirectoryName($system)
    $settings=[ordered]@{
        SystemRoot=$windows;WINDIR=$windows;ComSpec=(Join-Path $system 'cmd.exe');PATH=($system+';'+$windows)
        HOME=$Layout.Home;USERPROFILE=$Layout.Home;APPDATA=$Layout.AppData;LOCALAPPDATA=$Layout.LocalAppData
        XDG_CONFIG_HOME=$Layout.AppData;XDG_CACHE_HOME=$Layout.Cache;TEMP=$Layout.Temp;TMP=$Layout.Temp
        RCLONE_CONFIG=$Layout.ConfigPath;RCLONE_CACHE_DIR=$Layout.Cache;RCLONE_TEMP_DIR=$Layout.Temp
    }
    return [pscustomobject]@{ExecutablePath=$ExecutablePath;WorkingDirectory=$Layout.HandoffRoot
        ArgVector=[string[]]@('--config',$Layout.ConfigPath,'--cache-dir',$Layout.Cache,'--temp-dir',$Layout.Temp,'config','reconnect','ggdp_test_drive:')
        ChildEnvironment=$settings;ClearInheritedEnvironment=$true;UseShellExecute=$false;CreateNoWindow=$false
        RedirectStandardInput=$false;RedirectStandardOutput=$false;RedirectStandardError=$false;CaptureOutput=$false;NoLogFile=$true
        HumanMustLaunch=$true;NoProcessStarted=$true}
}
function Reconnect-DriveRemote {
    <#
    .SYNOPSIS
    Prepare a private data-only handoff for the human's own test-only Rclone reconnect.
    Despite the task name, this guarded stage NEVER starts the reconnect or reads Drive data.
    .DESCRIPTION
    No-op default. All eight affirmative switches and an actual unredirected
    human Windows terminal outside CI are necessary even for read-only
    handoff validation. User supplies an independently private non-synced
    marked workspace and fresh empty handoff workspace layout for independently prepared test-only config. Only exact accepted
    retained artifact and dedicated existing sandbox config are planned. Returns
    Status BLOCKED with HandoffReady only when the human may personally
    review and run the documented command. No login or runtime success
    is implied. Do not call from a transcript, shared terminal, pipeline,
    CI, or agent session. No token/password/account/folder-ID arguments; only fixed synthetic alias.
    #>
    [CmdletBinding()]
    param(
        [string]$Path,
        [string]$WorkspaceRoot,
        [string]$LabRoot,
        [object[]]$ProtectedRoots,
        [string]$HandoffRoot,
        [switch]$PrepareHandoff,
        [switch]$ConfirmSeparateTestAccount,
        [switch]$ConfirmPrivateNonSyncedLab,
        [switch]$ConfirmPrivateTerminal,
        [switch]$ConfirmIndependentSecurityReview,
        [switch]$ConfirmReadOnlyScope,
        [string]$Remote,
        [switch]$ConfirmNewSeparateSandboxConfig,
        [switch]$ConfirmOldGrantRevoked,
        [ValidateRange(1,45)][int]$TimeoutSeconds=20
    )
    $r=[ordered]@{Id='AUTH-06';Status='BLOCKED';Stage='approval';HandoffReady=$false;HumanActionRequired=$true;Profile=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null
        BuildRunId=$null;ArtifactId=$null;RelativeConfigPath=$null;LaunchSpecification=$null;ExecutableVerified=$false
        NoExecutableRun=$true;ConfigContentRead=$false;ConfigWritten=$false;NoUserConfig=$true;NoRemoteCommand=$true
        AuthenticationAttempted=$false;UserLoginVerified=$false;OAuthVerified=$false;ReconnectVerified=$false;PriorSyntheticDataReadVerified=$false;LocalRemoteAliasVerified=$false;GoogleDriveReadVerified=$false;PriorGrantRevocationVerified=$false;OldGrantRevokedAttested=[bool]$ConfirmOldGrantRevoked;SelectedLabFolderVerified=$false;SecretsCaptured=$false;OutputCaptured=$false;Reason=$null}
    if (-not $PrepareHandoff -or -not $ConfirmSeparateTestAccount -or -not $ConfirmPrivateNonSyncedLab -or -not $ConfirmPrivateTerminal -or -not $ConfirmIndependentSecurityReview -or -not $ConfirmReadOnlyScope -or -not $ConfirmNewSeparateSandboxConfig -or -not $ConfirmOldGrantRevoked) {
        $r.Reason='Explicit human-only handoff consent for private local test account, lab and terminal required; no action.'
        return [pscustomobject]$r
    }
    if (-not (Test-Auth06ExactString -Actual $Remote -Expected 'ggdp_test_drive')) {
        $r.Stage='remote';$r.Reason='Only the fixed synthetic test alias is permitted; no arbitrary remote.'
        return [pscustomobject]$r
    }
    if (-not (Test-Auth06PrivateHumanTerminal)) {
        $r.Stage='terminal';$r.Reason='Unredirected personally operated private Windows terminal outside CI required; no action.'
        return [pscustomobject]$r
    }
    try {
        $r.Stage='private-layout'
        if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($WorkspaceRoot) -or
            [string]::IsNullOrWhiteSpace($LabRoot) -or [string]::IsNullOrWhiteSpace($HandoffRoot) -or
            $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1) { throw 'Explicit private scope required.' }
        # Verify artifact and current security policy BEFORE even metadata-only
        # inspection of an explicitly selected private sandbox config.
        $r.Stage='artifact-security'
        $artifact=Test-ExecutableExists -Path $Path -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Auth06ExactString -Actual $artifact.Id -Expected 'BUILD-08') -or
            -not (Test-Auth06ExactString -Actual $artifact.Status -Expected 'PASS') -or
            -not $artifact.NoExecution -or $artifact.RuntimeVerified -or
            -not (Test-Auth06ArtifactSecurityPlan -Sha256 $artifact.Sha256)) { throw 'Artifact security hold or unverified retained artifact.' }
        $layout=Resolve-Auth06PrivateLayout -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -HandoffRoot $HandoffRoot
        $r.Stage='artifact-config-plan'
        $location=Get-ConfigLocation -Path $Path -WorkspaceRoot $layout.WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ConfigPath $layout.ConfigPath -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Auth06ExactString -Actual $location.Id -Expected 'AUTH-01') -or
            -not (Test-Auth06ExactString -Actual $location.Status -Expected 'PASS') -or
            -not (Test-Auth06ExactString -Actual $location.Stage -Expected 'complete') -or
            -not (Test-Auth06ExactString -Actual $location.ConfigPath -Expected $layout.ConfigPath) -or
            -not $location.ConfigExists -or -not $location.ExecutableVerified -or -not $location.NoExecutableRun -or
            -not $location.ExplicitConfigFlag -or $location.RuntimePathObserved -or $location.ConfigContentRead -or
            $location.ConfigWritten -or $location.AmbientConfigRead -or -not $location.NoUserConfig -or
            -not $location.NoRemoteCommand -or $location.AuthenticationAttempted -or
            $location.ArgVector -isnot [array] -or $location.ArgVector.Count -ne 2 -or
            -not (Test-Auth06ExactString -Actual $location.ArgVector[0] -Expected '--config') -or
            -not (Test-Auth06ExactString -Actual $location.ArgVector[1] -Expected $layout.ConfigPath)) {
            throw 'Verified exact retained artifact and exact existing isolated private config plan required.'
        }
        $exe=[IO.Path]::GetFullPath((Join-Path $layout.WorkspaceRoot (Get-Build08ProfilePath -Profile $location.Profile)))
        if (-not (Test-Auth06ExactString -Actual $Path -Expected $exe)) { throw 'Artifact identity changed.' }
        $r.Stage='security-review'
        if (-not (Test-Auth06ArtifactSecurityPlan -Sha256 $location.ArtifactSha256)) {
            $r.Reason='Artifact security hold or invalid digest; do not launch or restore the executable.'
            return [pscustomobject]$r
        }
        $r.Profile=$location.Profile;$r.Artifact=$location.Artifact;$r.ArtifactSha256=$location.ArtifactSha256;$r.ArtifactBytes=$location.ArtifactBytes
        $r.BuildRunId=$location.BuildRunId;$r.ArtifactId=$location.ArtifactId;$r.RelativeConfigPath=$location.RelativeConfigPath;$r.ExecutableVerified=$true
        $r.LaunchSpecification=New-Auth06LaunchSpecification -ExecutablePath $exe -Layout $layout
        $r.Stage='human-reconnect-required';$r.HandoffReady=$true
        $r.Reason='Human must personally reconnect the fixed synthetic alias in the private sandbox after separate approval; no reconnect or old-data access verified.'
        # Status deliberately stays BLOCKED: preparation is not real OAuth.
    } catch {
        $r.Reason='Private human handoff preflight refused; no process launched or config written.'
        $r.LaunchSpecification=$null;$r.HandoffReady=$false
    }
    return [pscustomobject]$r
}
