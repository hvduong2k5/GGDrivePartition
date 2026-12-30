function New-TestResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Id,
        [Parameter(Mandatory, Position=1)][ValidateSet('PASS','FAIL','SKIP','BLOCKED')][string]$Status,
        [Parameter(Mandatory, Position=2)][ValidateNotNullOrEmpty()][string]$Evidence
    )
    # Evidence is a non-secret reference or summary, not raw credentials, command args or logs.
    [pscustomobject][ordered]@{
        id = $Id
        status = $Status.ToUpperInvariant()
        evidence = $Evidence
        time = [DateTimeOffset]::UtcNow.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    }
}
