# Success returns $true; absence or the wrong kind is a terminating error.
function Test-RequiredFile {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory, Position = 0)][ValidateNotNullOrEmpty()][string]$Path)

    if ((Test-Path -LiteralPath $Path -PathType Leaf -ErrorAction Stop) -and
        ((Get-Item -LiteralPath $Path -Force -ErrorAction Stop) -is [IO.FileInfo])) {
        return $true
    }
    throw [IO.IOException]::new("Required filesystem file missing or of the wrong kind: '$Path'.")
}
