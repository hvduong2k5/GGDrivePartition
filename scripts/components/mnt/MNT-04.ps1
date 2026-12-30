#requires -Version 7.2
# Read-only preflight. Never creates, probes by writing, deletes, or changes ACLs.
# Require an explicit user-selected local cache parent; not a volume root.
function Test-Mnt04PathSyntax {
    param([AllowNull()][object]$Path)
    if ($Path -isnot [string] -or $Path -cnotmatch '\A[A-Za-z]:[\\/]') { return $false }
    if ($Path.Substring(2) -match '[:<>"|?*\p{Cc}]|(^|[\\/])\.\.([\\/]|$)|~[0-9]+') { return $false }
    foreach ($part in ($Path.Substring(2) -split '[\\/]')) {
        if ($part -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') { return $false }
    }
    return [IO.Path]::IsPathFullyQualified($Path)
}
function Test-Mnt04DirectoryChain {
    param([string]$Path)
    $directory = [IO.DirectoryInfo]::new($Path)
    while ($null -ne $directory) {
        $attrs = [IO.File]::GetAttributes($directory.FullName)
        if (-not ($attrs -band [IO.FileAttributes]::Directory) -or ($attrs -band [IO.FileAttributes]::ReparsePoint)) { return $false }
        $directory = $directory.Parent
    }
    return $true
}
function Test-Mnt04PathOverlap {
    param([string]$First, [string]$Second)
    $a = [IO.Path]::TrimEndingDirectorySeparator($First)
    $b = [IO.Path]::TrimEndingDirectorySeparator($Second)
    if ($a.Equals($b,[StringComparison]::OrdinalIgnoreCase)) { return $true }
    $ab = if ($a.EndsWith('\')) { $a } else { $a + '\' }
    $bb = if ($b.EndsWith('\')) { $b } else { $b + '\' }
    return $a.StartsWith($bb,[StringComparison]::OrdinalIgnoreCase) -or $b.StartsWith($ab,[StringComparison]::OrdinalIgnoreCase)
}
function Test-Mnt04LocalVolume {
    param([string]$Letter, [int]$TimeoutSeconds)
    # A subst drive can appear fixed, so check both mapped-drive inventories.
    # Use the accepted read-only bounded subprocess helper from MNT-03.
    $subst = Invoke-Mnt03MappingQuery -Program 'subst.exe' -Arguments @() -TimeoutSeconds $TimeoutSeconds
    $net = Invoke-Mnt03MappingQuery -Program 'net.exe' -Arguments @('use') -TimeoutSeconds $TimeoutSeconds
    $mapped = @(Convert-Mnt03MappingLetters -Text $subst -Kind subst) + @(Convert-Mnt03MappingLetters -Text $net -Kind net)
    if ($mapped -contains $Letter) { return $false }
    $drive = [IO.DriveInfo]::new($Letter)
    if ($drive.DriveType -ne [IO.DriveType]::Fixed -or -not $drive.IsReady) { return $false }
    # Letter has a syntax validated before the WQL filter is constructed.
    $disk = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$Letter'" -Property DeviceID,DriveType,ProviderName -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
    if ($disk.Count -ne 1 -or $disk[0].DeviceID -ne $Letter -or $disk[0].DriveType -ne 3 -or $disk[0].ProviderName) { return $false }
    $parts = @(Get-CimAssociatedInstance -InputObject $disk[0] -Association Win32_LogicalDiskToPartition -ResultClassName Win32_DiskPartition -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
    return $parts.Count -ge 1
}
function Test-Mnt04CacheAcl {
    param([string]$Path)
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $principal = [Security.Principal.WindowsPrincipal]::new($identity)
        $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
        $rules = $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])
        $all = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $active = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        [void]$all.Add($identity.User.Value); [void]$active.Add($identity.User.Value)
        foreach ($sid in $identity.Groups) {
            [void]$all.Add($sid.Value)
            if ($principal.IsInRole($sid)) { [void]$active.Add($sid.Value) }
        }
        # Conservative DACL preflight (deny wins, disabled groups aren't
        # allowed to grant rights). No ACL write, no dummy file on real cache.
        $required = [int][Security.AccessControl.FileSystemRights]::Modify
        $allow = 0
        foreach ($rule in $rules) {
            if ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) { continue }
            $sid = $rule.IdentityReference.Value
            $rights = [int]$rule.FileSystemRights
            if ($rule.AccessControlType -eq [Security.AccessControl.AccessControlType]::Deny -and
                $all.Contains($sid) -and ($rights -band $required) -ne 0) { return $false }
            if ($rule.AccessControlType -eq [Security.AccessControl.AccessControlType]::Allow -and $active.Contains($sid)) {
                $allow = $allow -bor $rights
            }
        }
        return ($allow -band $required) -eq $required
    } finally { $identity.Dispose() }
}

function Test-CacheDirectory {
    <#
    .SYNOPSIS
    Fail-closed cache preflight for a validated mount profile and an existing,
    explicitly approved local cache parent. Checks DACL rights conservatively;
    no actual write is made or promised. Not an atomic filesystem reservation.
    .PARAMETER WorkspaceRoot
    The caller's chosen local cache parent, not a volume root. Cache must be
    its strict descendant. Do not infer the parent from untrusted profile data.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Position=0)][AllowNull()][object]$Path,
        [System.Collections.IDictionary]$Profile,
        [string]$WorkspaceRoot,
        [ValidateRange(1,15)][int]$TimeoutSeconds=5,
        [ref]$CanonicalPath,
        [ref]$Status
    )
    if ($null -ne $CanonicalPath) { $CanonicalPath.Value = $null }
    if ($null -ne $Status) { $Status.Value = 'Invalid' }
    if (-not $IsWindows -or $null -eq $Profile) { return $false }
    foreach ($key in @('cacheDir','config','letter','remote')) {
        if (@($Profile.Keys) -cnotcontains $key) { return $false }
    }
    if (-not (Test-Mnt04PathSyntax $Path) -or -not (Test-Mnt04PathSyntax $Profile.cacheDir) -or
        -not (Test-Mnt04PathSyntax $Profile.config) -or -not (Test-Mnt04PathSyntax $WorkspaceRoot)) { return $false }
    if (-not (Test-DriveLetterFormat $Profile.letter)) { return $false }
    try {
        $cache = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Path))
        $selected = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Profile.cacheDir))
        $root = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($WorkspaceRoot))
        $config = [IO.Path]::GetFullPath($Profile.config)
        $configParent = [IO.Path]::GetDirectoryName($config)
        if (-not $cache.Equals($selected,[StringComparison]::Ordinal) -or
            $null -eq $configParent -or -not $cache.StartsWith($root + '\',[StringComparison]::Ordinal)) { return $false }

        $cacheLetter = $cache.Substring(0,2).ToUpperInvariant()
        $configLetter = $config.Substring(0,2).ToUpperInvariant()
        if ($cacheLetter -eq $Profile.letter -or $configLetter -eq $Profile.letter -or
            (Test-Mnt04PathOverlap -First $cache -Second $configParent)) {
            if ($null -ne $Status) { $Status.Value = 'Overlap' }
            return $false
        }
        # Check drive kind before accessing path metadata (especially UNC/mapped).
        if (-not (Test-Mnt04LocalVolume -Letter $cacheLetter -TimeoutSeconds $TimeoutSeconds) -or
            ($configLetter -ne $cacheLetter -and -not (Test-Mnt04LocalVolume -Letter $configLetter -TimeoutSeconds $TimeoutSeconds))) {
            if ($null -ne $Status) { $Status.Value = 'NotLocal' }
            return $false
        }
        if (-not (Test-PathWithinWorkspace -Path $cache -WorkspaceRoot $root) -or
            -not (Test-Mnt04DirectoryChain $cache) -or -not (Test-Mnt04DirectoryChain $configParent)) {
            if ($null -ne $Status) { $Status.Value = 'UnsafePath' }
            return $false
        }
        # Config contents never read. Reject reparse/dir if config already exists.
        if ([IO.File]::Exists($config) -or [IO.Directory]::Exists($config)) {
            $configAttrs = [IO.File]::GetAttributes($config)
            if (($configAttrs -band [IO.FileAttributes]::ReparsePoint) -or ($configAttrs -band [IO.FileAttributes]::Directory)) {
                if ($null -ne $Status) { $Status.Value = 'UnsafePath' }
                return $false
            }
        }
        if (-not (Test-Mnt04CacheAcl $cache)) {
            if ($null -ne $Status) { $Status.Value = 'AccessDenied' }
            return $false
        }
        if ($null -ne $CanonicalPath) { $CanonicalPath.Value = $cache }
        if ($null -ne $Status) { $Status.Value = 'Available' }
        return $true
    } catch {
        if ($null -ne $Status) { $Status.Value = 'Blocked' }
        return $false
    }
}
