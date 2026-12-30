#requires -Version 7.0
[CmdletBinding()] param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$facade = Join-Path $PSScriptRoot '../../scripts/common.ps1'
if (Test-Path -LiteralPath $facade -PathType Leaf) {
    . $facade
} else {
    # The bootstrap facade lands with ENV-09; the component is independently testable.
    . (Join-Path $PSScriptRoot '../../scripts/components/com/COM-02.ps1')
}

function Assert-Case([bool]$Passed, [string]$Name) {
    if (-not $Passed) { throw "Case failed: $Name" }
}
function Assert-Terminating([scriptblock]$Action, [string]$Name) {
    $didThrow = $false
    try { $null = & $Action } catch { $didThrow = $true }
    Assert-Case $didThrow $Name
}

$before = [DateTimeOffset]::UtcNow
$text = 'Đã gắn ổ đĩa Z:'
$records = @(Write-ErrorLog -Message $text)
$after = [DateTimeOffset]::UtcNow
Assert-Case ($records.Count -eq 1 -and $records[0] -is [string]) 'one text record'
$parts = $records[0] -csplit ' ', 3
Assert-Case ($parts.Length -eq 3 -and $parts[1] -ceq 'ERROR' -and $parts[2] -ceq $text) 'level and Unicode payload'
$stamp = [DateTimeOffset]::ParseExact($parts[0], 'o', [Globalization.CultureInfo]::InvariantCulture)
Assert-Case ($stamp.Offset -eq [TimeSpan]::Zero -and $stamp -ge $before -and $stamp -le $after) 'current ISO-8601 UTC time'
$multiline = Write-ErrorLog -Message ('a' + [char]13 + [char]10 + 'b' + [char]27 + 'c')
Assert-Case ($multiline -notmatch '[\p{Cc}\u2028\u2029]') 'no control or injected line'
foreach ($field in @('token','password','key','client_secret','accessToken','refresh_token','api-key','Authorization')) {
    $secret = 'dummy-' + [Guid]::NewGuid().ToString('n')
    $record = Write-ErrorLog -Message ('{' + '"' + $field + '": "' + $secret + ' with spaces"}')
    Assert-Case ((-not $record.Contains($secret)) -and $record.EndsWith('[REDACTED]')) 'secret field removed'
}
Assert-Terminating { Write-ErrorLog -Message '' } 'reject empty message'
'COM-02 PASS'
