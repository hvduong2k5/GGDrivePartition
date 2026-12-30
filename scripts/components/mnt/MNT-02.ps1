function Test-DriveLetterFormat {
    <#
    .SYNOPSIS
    Checks the syntax of a Windows drive-letter mount target; never probes a drive.
    .EXAMPLE
    $drive = $null
    if (Test-DriveLetterFormat -Letter 'z:' -NormalizedLetter ([ref]$drive)) {
        # $drive is the canonical ASCII target 'Z:'.
    }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Position = 0)]
        [AllowNull()]
        [object]$Letter,

        [ref]$NormalizedLetter
    )

    if ($null -ne $NormalizedLetter) { $NormalizedLetter.Value = $null }
    # Don't trim, coerce objects, or use a culture-sensitive comparison.  Check
    # ASCII before uppercasing so that Unicode look-alikes cannot become targets.
    if ($Letter -isnot [string] -or $Letter.Length -ne 2) { return $false }
    $code = [int][char]$Letter[0]
    $asciiLetter = ($code -ge 65 -and $code -le 90) -or ($code -ge 97 -and $code -le 122)
    if (-not $asciiLetter -or [int][char]$Letter[1] -ne 58) { return $false }
    if ($null -ne $NormalizedLetter) { $NormalizedLetter.Value = $Letter.ToUpperInvariant() }
    return $true
}
