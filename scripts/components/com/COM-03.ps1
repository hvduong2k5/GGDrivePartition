# A string such as 'false' must never silently turn into Boolean true.
function Assert-Condition {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][AllowNull()][object]$Value,
        [Parameter(Mandatory, Position = 1)][ValidateNotNullOrEmpty()][string]$Message
    )
    if ($Value -isnot [bool]) {
        throw [ArgumentException]::new('Value must be a Boolean ($true or $false).', 'Value')
    }
    if (-not $Value) {
        if ($Message -match '(?i)(?<![\p{L}\p{Nd}])(?:token|password|passwd|key|secret|authorization|bearer|(?:access|refresh|api|client|private|secret|oauth|signing|encryption|session|auth)(?:token|key|secret|password))(?![\p{L}\p{Nd}])') {
            throw [InvalidOperationException]::new('Assertion failed: [REDACTED]')
        }
        throw [InvalidOperationException]::new($Message)
    }
}
