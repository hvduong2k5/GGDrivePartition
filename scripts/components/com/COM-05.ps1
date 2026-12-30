# Success returns $true; absence or the wrong kind is a terminating error.
function Test-RequiredDirectory {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory, Position = 0)][ValidateNotNullOrEmpty()][string]$Path)

    if ((Test-Path -LiteralPath $Path -PathType Container -ErrorAction Stop) -and
        ((Get-Item -LiteralPath $Path -Force -ErrorAction Stop) -is [IO.DirectoryInfo])) {
        return $true
    }
    throw [IO.IOException]::new("Required filesystem directory missing or of the wrong kind: '$Path'.")
}
