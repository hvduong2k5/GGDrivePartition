function Get-Sha256 {
    [CmdletBinding()]
    param([Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Path)
    try {
        $item = Get-Item -LiteralPath $Path -ErrorAction Stop
        if ($item -isnot [IO.FileInfo]) { throw 'Not a regular file' }
        $result = Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256 -ErrorAction Stop
        if ($null -eq $result -or $result.Hash -notmatch '^[0-9A-Fa-f]{64}$') { throw 'No digest' }
        $result.Hash.ToLowerInvariant()
    } catch {
        throw [IO.IOException]::new("Unable to compute SHA-256 for '$Path'.")
    }
}
