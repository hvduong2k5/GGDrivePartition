# Returns one text record on the success stream. Pipe it to the selected sink.
# Credentials themselves must never be supplied as free text. When a credential
# field is present, redact the whole message (including nested/multiline data).
function Write-ErrorLog {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory, Position = 0)][ValidateNotNullOrEmpty()][string]$Message)

    if ($Message -match '(?i)(?<![\p{L}\p{Nd}])(?:token|password|passwd|key|secret|authorization|bearer|(?:access|refresh|api|client|private|secret|oauth|signing|encryption|session|auth)(?:token|key|secret|password))(?![\p{L}\p{Nd}])') {
        $text = '[REDACTED]'
    } else {
        # Prevent a message from injecting a new log line or terminal controls.
        $text = $Message -replace '[\p{Cc}\u2028\u2029]', ' '
    }
    $utc = [DateTimeOffset]::UtcNow.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    '{0} ERROR {1}' -f $utc, $text
}
