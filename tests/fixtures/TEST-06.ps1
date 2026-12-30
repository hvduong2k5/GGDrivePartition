# Compare two completed, immutable fixture files. The caller is responsible for
# keeping both files in the test lab and supervising mounted/network I/O with
# a process timeout. This helper reads only; it never creates or deletes files.
# Get-Sha256 is provided by COM-09 (load scripts/common.ps1 first).
function Compare-FileHashes {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Original,
        [Parameter(Mandatory, Position=1)][ValidateNotNullOrEmpty()][string]$Downloaded
    )
    $left = Get-Item -LiteralPath $Original -ErrorAction Stop
    $right = Get-Item -LiteralPath $Downloaded -ErrorAction Stop
    if ($left -isnot [IO.FileInfo] -or $right -isnot [IO.FileInfo]) {
        throw [ArgumentException]::new('Both inputs must be existing filesystem files.')
    }
    $leftLength = $left.Length
    $rightLength = $right.Length
    $leftWrite = $left.LastWriteTimeUtc
    $rightWrite = $right.LastWriteTimeUtc
    $leftHash = Get-Sha256 -Path $left.FullName
    $rightHash = Get-Sha256 -Path $right.FullName
    if ($leftHash -cnotmatch '^[0-9a-f]{64}$' -or $rightHash -cnotmatch '^[0-9a-f]{64}$') {
        throw [IO.IOException]::new('A SHA-256 digest is invalid.')
    }

    # Catch an obvious concurrent change, without claiming a transactional snapshot.
    # Fixtures must be immutable throughout the comparison.
    $left.Refresh()
    $right.Refresh()
    if (-not $left.Exists -or -not $right.Exists -or
        $left.Length -ne $leftLength -or $right.Length -ne $rightLength -or
        $left.LastWriteTimeUtc -ne $leftWrite -or $right.LastWriteTimeUtc -ne $rightWrite) {
        throw [IO.IOException]::new('A fixture changed during hashing.')
    }

    $sizeMatches = $leftLength -eq $rightLength
    $hashesMatch = $leftHash -ceq $rightHash
    [pscustomobject]@{
        Equal = [bool]($sizeMatches -and $hashesMatch)
        SizeMatches = [bool]$sizeMatches
        HashesMatch = [bool]$hashesMatch
        OriginalLength = [long]$leftLength
        DownloadedLength = [long]$rightLength
        OriginalHash = $leftHash
        DownloadedHash = $rightHash
        Algorithm = 'SHA256'
    }
}
