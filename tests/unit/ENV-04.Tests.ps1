# Run directly: pwsh -NoProfile -File tests/unit/ENV-04.Tests.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/env/ENV-04.ps1')
$r = Test-PowerShellInstalled
$r | ConvertTo-Json -Depth 4 -Compress
if ($r.Status -ne 'PASS' -or $r.Actual.ScriptResult -ne 42 -or $r.Actual.Version -ne $PSVersionTable.PSVersion.ToString()) {
    throw 'Current PowerShell runtime was not correctly identified.'
}
if ((Test-PowerShellInstalled -MinimumMajor ($PSVersionTable.PSVersion.Major + 1)).Status -ne 'BLOCKED') { throw 'Unsupported host incorrectly passed.' }
