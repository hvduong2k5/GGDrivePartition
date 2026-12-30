#requires -Version 7.2
# Preflight only: callers must control concurrent writes/renames in the workspace.
# Only strict descendants are accepted; neither the workspace nor a volume root is a deletion target.
function Test-PathWithinWorkspace {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position=0)][AllowEmptyString()][string]$Path,
        [Parameter(Mandatory, Position=1)][AllowEmptyString()][string]$WorkspaceRoot
    )
    try {
        if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($WorkspaceRoot)) { return $false }
        foreach ($raw in @($WorkspaceRoot,$Path)) {
            # No UNC, device namespaces, ADS, ambiguous drive-relative names, wildcard expansion, or traversal.
            if ($raw -match '^[\\/]{2}|[\x00-\x1f*?]|(^|[\\/])\.\.([\\/]|$)') { return $false }
            if ($IsWindows) {
                if ($raw -match '^([a-zA-Z]:(?![\\/])|[\\/](?![\\/]))') { return $false }
                $tail = $raw -replace '^[a-zA-Z]:',''
                if ($tail -match '[:<>"|]') { return $false }
                foreach ($part in ($tail -split '[\\/]')) {
                    if ($part -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') { return $false }
                }
            }
        }
        if (-not [IO.Path]::IsPathFullyQualified($WorkspaceRoot)) { return $false }
        $root = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($WorkspaceRoot))
        $volume = [IO.Path]::GetPathRoot($root)
        if ($root -eq $volume) { return $false }
        $full = [IO.Path]::GetFullPath($Path, $root)
        $boundary = $root + [IO.Path]::DirectorySeparatorChar
        # Ordinal (also on Windows) is deliberately conservative for case-sensitive NTFS subtrees.
        if (-not $full.StartsWith($boundary, [StringComparison]::Ordinal)) { return $false }
        if ([IO.Path]::TrimEndingDirectorySeparator($full) -ceq $root) { return $false }
        if (-not [IO.Directory]::Exists($root)) { return $false }
        $current = $volume
        $parts = $full.Substring($volume.Length).Split([IO.Path]::DirectorySeparatorChar, [StringSplitOptions]::RemoveEmptyEntries)
        for ($i=0; $i -lt $parts.Length; $i++) {
            $current = [IO.Path]::Combine($current, $parts[$i])
            try {
                $attr = [IO.File]::GetAttributes($current)
                if (($attr -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
                if ($i -lt $parts.Length-1 -and ($attr -band [IO.FileAttributes]::Directory) -eq 0) { return $false }
            } catch [IO.FileNotFoundException] {
                # Target may be new only after all existing ancestors through the workspace were verified.
                return $current.StartsWith($boundary, [StringComparison]::Ordinal)
            } catch [IO.DirectoryNotFoundException] {
                return $current.StartsWith($boundary, [StringComparison]::Ordinal)
            }
        }
        return $true
    } catch { return $false }
}
