#requires -Version 7.2
# Read-only workspace gate. The caller must supply the private lab parent and
# all relevant *local* data roots; no path is inferred from untrusted profile
# data and no directory contents from protected roots are inspected.
function ConvertTo-GgdpIsolationPath {
    param([AllowNull()][object]$Path)
    if ($Path -isnot [string] -or $Path -cnotmatch '\A[A-Za-z]:[\\/]') { throw 'An absolute local path is required.' }
    $tail=$Path.Substring(2)
    if ($tail -match '[:<>"|?*\p{Cc}]|(^|[\\/])\.\.?([\\/]|$)|~[0-9]+') { throw 'Ambiguous or unsafe path is not supported.' }
    foreach ($part in ($tail -split '[\\/]')) {
        if ($part -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') {
            throw 'Ambiguous or reserved path segment is not supported.'
        }
    }
    return [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Path))
}
function Test-GgdpIsolationDirectoryChain {
    param([string]$Path)
    try {
        $d=[IO.DirectoryInfo]::new($Path)
        while ($null -ne $d) {
            if (-not (Test-GgdpWorkspaceDirectory $d.FullName)) { return $false }
            $d=$d.Parent
        }
        return $true
    } catch {
        # ENV-09 throws for reparse points/files or unavailable metadata.
        # Translate this directory-chain rejection to false; the caller can
        # distinguish UnsafePath without weakening its fail-closed decision.
        return $false
    }
}
function Test-GgdpIsolationOverlap {
    param([string]$First,[string]$Second)
    if ($First.Equals($Second,[StringComparison]::OrdinalIgnoreCase)) { return $true }
    $a = if ($First.EndsWith('\')) { $First } else { $First+'\' }
    $b = if ($Second.EndsWith('\')) { $Second } else { $Second+'\' }
    return $First.StartsWith($b,[StringComparison]::OrdinalIgnoreCase) -or $Second.StartsWith($a,[StringComparison]::OrdinalIgnoreCase)
}
function Test-WorkspaceIsolation {
    <#
    .SYNOPSIS
    Confirms an existing marked workspace is strictly within a caller-selected
    local lab and disjoint from every declared local protected data root.
    .PARAMETER ProtectedRoots
    All relevant real local data roots, independently selected by the caller.
    They must be existing canonical local directories, not aliases or remote
    paths. Only metadata is read. Unknown/omitted roots are not safe.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Position=0)][AllowNull()][object]$Workspace,
        [Parameter(Position=1)][AllowNull()][object]$LabRoot,
        [Parameter(Position=2)][AllowEmptyCollection()][AllowNull()][object[]]$ProtectedRoots,
        [ref]$CanonicalPath,
        [ref]$Status
    )
    if ($null -ne $CanonicalPath) { $CanonicalPath.Value=$null }
    if ($null -ne $Status) { $Status.Value='Blocked' }
    if (-not $IsWindows -or $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1) { return $false }
    try {
        $ws=ConvertTo-GgdpIsolationPath $Workspace
        $lab=ConvertTo-GgdpIsolationPath $LabRoot
        $boundary=$lab+'\'
        if ($lab -eq [IO.Path]::GetPathRoot($lab) -or -not $ws.StartsWith($boundary,[StringComparison]::Ordinal)) {
            if ($null -ne $Status) { $Status.Value='OutsideLab' }
            return $false
        }
        $protected=@()
        foreach ($p in $ProtectedRoots) {
            $root=ConvertTo-GgdpIsolationPath $p
            # A private lab itself cannot be inside or contain a protected data
            # root; nor can a selected workspace overlap one.
            if ((Test-GgdpIsolationOverlap $ws $root) -or (Test-GgdpIsolationOverlap $lab $root)) {
                if ($null -ne $Status) { $Status.Value='Overlap' }
                return $false
            }
            $protected += $root
        }
        # Verify local partition before any path metadata access. Do not access
        # unidentified network or mapped roots. Avoid duplicate volume queries.
        $letters=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($path in @($ws,$lab)+$protected) {
            $letter=$path.Substring(0,2).ToUpperInvariant()
            if ($letters.Add($letter) -and -not (Test-GgdpWorkspaceLocalVolume -Letter $letter)) { return $false }
        }
        if (-not (Test-GgdpIsolationDirectoryChain $lab) -or -not (Test-GgdpIsolationDirectoryChain $ws)) {
            if ($null -ne $Status) { $Status.Value='UnsafePath' }
            return $false
        }
        foreach ($p in $protected) {
            # Check only directory metadata; never enumerate or read data.
            if (-not (Test-GgdpIsolationDirectoryChain $p)) { return $false }
        }
        $marker=[IO.Path]::Combine($ws,'.ggdrivepartition-workspace')
        $signature='GGDrivePartition dedicated workspace v1'
        $info=Get-Item -LiteralPath $marker -Force -ErrorAction Stop
        if ($info -isnot [IO.FileInfo] -or ($info.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $info.Length -ne $signature.Length -or [IO.File]::ReadAllText($marker) -cne $signature) {
            if ($null -ne $Status) { $Status.Value='Unmarked' }
            return $false
        }
        if ($null -ne $CanonicalPath) { $CanonicalPath.Value=$ws }
        if ($null -ne $Status) { $Status.Value='Isolated' }
        return $true
    } catch { return $false }
}
