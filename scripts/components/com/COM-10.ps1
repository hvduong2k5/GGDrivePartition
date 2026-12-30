#requires -Version 7.2
# SHA-256 integrity comparison; an unreadable/missing file raises the existing Get-Sha256 error.
function Test-FileChecksum {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory, Position=1)][AllowEmptyString()][AllowNull()][string]$Expected
    )
    if ([string]::IsNullOrWhiteSpace($Expected)) { return $false }
    $hex = $Expected.Trim()
    if ($hex -cnotmatch '\A[0-9a-fA-F]{64}\z') { return $false }
    $actual = Get-Sha256 -Path $Path
    return [string]::Equals($actual, $hex, [StringComparison]::OrdinalIgnoreCase)
}
