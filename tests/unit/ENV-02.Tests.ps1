# Run directly: pwsh -NoProfile -File tests/unit/ENV-02.Tests.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/env/ENV-02.ps1')
$r = Test-GitInstalled
$r | ConvertTo-Json -Depth 4 -Compress
if ($r.Status -ne 'PASS' -or !$r.Actual) { throw 'Real version probe failed.' }
# With no tool on PATH, return actionable BLOCKED instead of prompting or installing.
$empty = [IO.Directory]::CreateDirectory([IO.Path]::Combine([IO.Path]::GetTempPath(),[guid]::NewGuid().ToString('N')))
$saved = $env:PATH
try {
    $env:PATH = $empty.FullName
    $notFound = Test-GitInstalled
    if ($notFound.Status -ne 'BLOCKED' -or $notFound.Reason -notmatch 'https://') { throw 'Missing tool was not handled correctly.' }
} finally {
    $env:PATH = $saved
    $empty.Delete()
}
