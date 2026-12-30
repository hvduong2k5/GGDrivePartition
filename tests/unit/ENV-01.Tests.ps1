# Run directly: pwsh -NoProfile -File tests/unit/ENV-01.Tests.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/env/ENV-01.ps1')
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    $x = Test-WindowsVersion
    if ($x.Status -ne 'BLOCKED') { throw 'Non-Windows must be BLOCKED.' }
    throw 'BLOCKED: real Windows CIM runtime is required.'
}
# Default invocation writes the requested reports/environment/windows.json.
$r = Test-WindowsVersion
$r | ConvertTo-Json -Depth 4 -Compress
if ($r.Status -ne 'PASS') { throw 'Windows CIM lookup or report write failed.' }
$path = Join-Path $PSScriptRoot '../../reports/environment/windows.json'
$written = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
if (!$written.Architecture -or !$written.Version -or $written.Build -ne $r.Actual.Build) { throw 'Windows report does not match live probe.' }
# Failure case: report directory is a file. Only a new owned temporary file is touched.
$notDirectory = [IO.Path]::GetTempFileName()
try {
    if ((Test-WindowsVersion -ReportRoot $notDirectory).Status -ne 'FAIL') { throw 'Invalid report directory accepted.' }
} finally { [IO.File]::Delete($notDirectory) }
