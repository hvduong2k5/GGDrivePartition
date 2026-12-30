# Lists source components from an explicitly selected, trusted package group.
# Call only with paths rooted at the checked-out package, not user profile paths.
function Get-GgdpComponentFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Directory,
          [Parameter(Mandatory)][ValidatePattern('\A[A-Z]+\z')][string]$Prefix)
    if (-not [IO.Directory]::Exists($Directory)) {
        if ([IO.File]::Exists($Directory)) { throw 'Component directory is a file.' }
        return
    }
    $directoryItem = Get-Item -LiteralPath $Directory -Force -ErrorAction Stop
    if ($directoryItem.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'A component directory cannot be a reparse point.'
    }
    $pattern = '\A' + [regex]::Escape($Prefix) + '-[0-9]{2,3}\.ps1\z'
    $list = [Collections.Generic.List[string]]::new()
    foreach ($item in @(Get-ChildItem -LiteralPath $Directory -File -Force -ErrorAction Stop)) {
        if ($item.Name -cmatch $pattern) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw 'A component file cannot be a reparse point.'
            }
            $list.Add($item.FullName)
        }
    }
    $paths = $list.ToArray()
    [Array]::Sort($paths, [StringComparer]::Ordinal)
    $paths
}
