#requires -Version 7.2
# AUTH-01: select the explicit config path for an intended GGDrivePartition
# command. Never discover a person's default config, launch rclone, read
# config bytes, open a remote, or initiate OAuth. Upstream configflags
# applies --config after RCLONE_CONFIG has set the flag default:
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/fs/config/configflags/configflags.go
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/fs/config/flags/flags.go
# https://rclone.org/drive/
function Test-Auth01ExactString {
    param([AllowNull()][object]$Actual,[AllowNull()][object]$Expected)
    return ($Actual -is [string] -and $Expected -is [string] -and [string]::Equals($Actual,$Expected,[StringComparison]::Ordinal))
}
function Resolve-Auth01ConfigPath {
    # Internal: caller has already validated physical local workspace,
    # marker and isolation. Never inspect an unselected override or any
    # file outside the exact private workspace/config parent.
    param([string]$WorkspaceRoot,[AllowNull()][object]$Value)
    if ($Value -isnot [string] -or $Value.Length -gt 240 -or
        [string]::IsNullOrWhiteSpace($Value) -or $Value -cmatch '[\p{Cc}\p{Cf}\u2028\u2029]' -or
        -not (Test-Mnt04PathSyntax -Path $Value)) { throw 'Config selection must be a bounded canonical local path.' }
    $parent=[IO.Path]::Combine($WorkspaceRoot,'config')
    $fileName=[IO.Path]::GetFileName($Value)
    if ($fileName -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_. -]{0,79}\.conf\z' -or
        $fileName -cmatch '[. ]\.conf\z' -or
        -not (Test-Auth01ExactString -Actual $Value -Expected ([IO.Path]::Combine($parent,$fileName))) -or
        -not (Test-Auth01ExactString -Actual $Value -Expected ([IO.Path]::GetFullPath($Value)))) {
        throw 'Config path must be one ordinary .conf file directly under the private config directory.'
    }
    $exactParent=Resolve-Patch02ExactChild -Parent $WorkspaceRoot -Name 'config' -Directory $true
    if (-not (Test-Auth01ExactString -Actual $exactParent -Expected $parent)) { throw 'Private config directory case or path differs.' }
    $matchesFound=[Collections.Generic.List[string]]::new()
    $count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($exactParent)) {
        $count++
        if ($count -gt 4096) { throw 'Private config directory entry bound exceeded.' }
        if ([string]::Equals([IO.Path]::GetFileName($entry),$fileName,[StringComparison]::OrdinalIgnoreCase)) { $matchesFound.Add($entry) }
    }
    if ($matchesFound.Count -gt 1 -or ($matchesFound.Count -eq 1 -and
        -not (Test-Auth01ExactString -Actual $matchesFound[0] -Expected $Value))) { throw 'Private config path case alias or ambiguity.' }
    if (-not (Test-PathWithinWorkspace -Path $Value -WorkspaceRoot $WorkspaceRoot)) { throw 'Private config path containment denied.' }
    $exists=$false
    if ($matchesFound.Count -eq 1) {
        $exactFile=Resolve-Patch02ExactChild -Parent $exactParent -Name $fileName -Directory $false
        if (-not (Test-Auth01ExactString -Actual $exactFile -Expected $Value)) { throw 'Private config file identity differs.' }
        # Native no-follow and single-link check only. We do not read even
        # one config byte or hash. A real private config can contain secrets.
        $guard=Open-Build14ArtifactGuard -Path $exactFile
        try { Assert-Build08SingleLinkHandle -Stream $guard; $exists=$true }
        finally { $guard.Dispose() }
    } else {
        # Verify actual absence; never accept an alternate Windows short name
        # or other exact-path alias not seen in the bounded enumeration.
        $absent=$false
        try { $null=[IO.File]::GetAttributes($Value) }
        catch [IO.FileNotFoundException] { $absent=$true }
        if (-not $absent) { throw 'Config path appeared or aliases an existing entry.' }
    }
    return [pscustomobject]@{Path=$Value;RelativePath=('config/'+$fileName);Exists=$exists}
}

function Resolve-Auth01ExplicitPlan {
    # Internal read-only plan helper. Workspace authority is independent
    # of any supplied path. Never read the ambient RCLONE_CONFIG,
    # APPDATA, USERPROFILE, executable-directory config, or XDG state.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [AllowNull()][object]$ConfigPath,
        [AllowNull()][object]$EnvironmentConfigPath
    )
    $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    if (-not (Test-Auth01ExactString -Actual $root -Expected $WorkspaceRoot)) { throw 'Explicit marked workspace must be canonical.' }
    if ($PSBoundParameters.ContainsKey('ConfigPath')) {
        $selection='explicit-flag';$selected=$ConfigPath
        # An explicit flag overrides the private environment default. The
        # unselected value is intentionally never validated, accessed or logged.
    } elseif ($PSBoundParameters.ContainsKey('EnvironmentConfigPath')) {
        $selection='private-environment';$selected=$EnvironmentConfigPath
    } else {
        $selection='lab-default';$selected=[IO.Path]::Combine($root,'config','rclone.conf')
    }
    $resolved=Resolve-Auth01ConfigPath -WorkspaceRoot $root -Value $selected
    # Even environment/default selection is converted to an explicit flag.
    # This is intended effective config path, not observed process state.
    return [pscustomobject]@{ConfigPath=$resolved.Path;RelativeConfigPath=$resolved.RelativePath;Exists=$resolved.Exists;Selection=$selection
        ArgVector=[string[]]@('--config',$resolved.Path);ExplicitConfigFlag=$true;AmbientConfigRead=$false;ConfigContentRead=$false;ConfigWritten=$false}
}
function Get-ConfigLocation {
    <#
    .SYNOPSIS
    Determine the exact intended Rclone config location from a verified
    retained Stock/Core/Plus executable and an independently approved
    dedicated local lab workspace.
    .DESCRIPTION
    Uses the issue's allowed explicit --config method. Precedence is caller
    explicit ConfigPath, caller supplied private EnvironmentConfigPath,
    then workspace/config/rclone.conf. All cases return TWO typed argv
    elements, not a shell command. The caller must use that vector unchanged
    in a separately approved command. Existing private config is not read
    or modified. Missing config is a valid location for later user setup.
    Does not query any running process, infer an arbitrary executable's
    default config, execute a real EXE or initiate authentication.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [AllowNull()][object]$ConfigPath,
        [AllowNull()][object]$EnvironmentConfigPath,
        [ValidateRange(1,45)][int]$TimeoutSeconds=20
    )
    $r=[ordered]@{Id='AUTH-01';Status='BLOCKED';Stage='scope';Profile=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null
        BuildRunId=$null;ArtifactId=$null;ConfigPath=$null;RelativeConfigPath=$null;ConfigExists=$null;Selection=$null;ArgVector=@()
        ExplicitConfigFlag=$false;ExecutableVerified=$false;NoExecutableRun=$true;RuntimePathObserved=$false;AmbientConfigRead=$false
        ConfigContentRead=$false;ConfigWritten=$false;NoUserConfig=$true;NoRemoteCommand=$true;AuthenticationAttempted=$false;Reason=$null}
    try {
        $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        if (-not (Test-Auth01ExactString -Actual $root -Expected $WorkspaceRoot) -or $Path -cmatch '[\p{Cc}\p{Cf}]') { throw 'Exact private artifact workspace required.' }
        # Lexical check before any candidate-specific path metadata.
        $profileName=$null
        foreach ($candidate in @('stock','core','plus')) {
            $expected=[IO.Path]::GetFullPath((Join-Path $root (Get-Build08ProfilePath -Profile $candidate)))
            if (Test-Auth01ExactString -Actual $Path -Expected $expected) { $profileName=$candidate;break }
        }
        if ($null -eq $profileName) { throw 'Exact retained Stock/Core/Plus executable required.' }
        $r.Stage='artifact'
        $artifact=Test-ExecutableExists -Path $Path -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Auth01ExactString -Actual $artifact.Id -Expected 'BUILD-08') -or
            -not (Test-Auth01ExactString -Actual $artifact.Status -Expected 'PASS') -or
            -not (Test-Auth01ExactString -Actual $artifact.Stage -Expected 'complete') -or
            -not (Test-Auth01ExactString -Actual $artifact.Path -Expected $Path) -or
            -not (Test-Auth01ExactString -Actual $artifact.Profile -Expected $profileName) -or
            $artifact.NoExecution -isnot [bool] -or -not $artifact.NoExecution -or
            $artifact.RuntimeVerified -isnot [bool] -or $artifact.RuntimeVerified) {
            if (Test-Auth01ExactString -Actual $artifact.Status -Expected 'FAIL') { $r.Status='FAIL' }
            throw 'Accepted real executable verification failed.'
        }
        $r.Profile=$profileName;$r.Artifact=$artifact.Artifact;$r.ArtifactSha256=$artifact.Sha256;$r.ArtifactBytes=$artifact.Bytes
        $r.ArtifactId=$artifact.ArtifactId;$r.BuildRunId=$artifact.RunId;$r.ExecutableVerified=$true
        $r.Stage='config-plan'
        $planArgs=@{WorkspaceRoot=$root;LabRoot=$LabRoot;ProtectedRoots=$ProtectedRoots}
        foreach ($fieldName in @('ConfigPath','EnvironmentConfigPath')) {
            if ($PSBoundParameters.ContainsKey($fieldName)) { $planArgs[$fieldName]=$PSBoundParameters[$fieldName] }
        }
        $plan=Resolve-Auth01ExplicitPlan @planArgs
        $r.ConfigPath=$plan.ConfigPath;$r.RelativeConfigPath=$plan.RelativeConfigPath;$r.ConfigExists=$plan.Exists
        $r.Selection=$plan.Selection;$r.ArgVector=$plan.ArgVector;$r.ExplicitConfigFlag=$true
        $r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Exact private explicit config location could not be determined; no fallback to user config.'
        $r.ConfigPath=$null;$r.RelativeConfigPath=$null;$r.ConfigExists=$null;$r.Selection=$null;$r.ArgVector=@();$r.ExplicitConfigFlag=$false
    }
    return [pscustomobject]$r
}
