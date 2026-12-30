# Run directly: pwsh -NoProfile -File tests/unit/ENV-05.Tests.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/env/ENV-05.ps1')
# The actual workspace, not a drive filled with synthetic data.
$workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$r = Test-AvailableDiskSpace -Path $workspace
$r | ConvertTo-Json -Depth 4 -Compress
if ($r.Status -ne 'PASS' -or $r.Actual.AvailableBytes -lt 10GB) { throw 'BLOCKED: real lab workspace needs 10 GiB free.' }
$candidate = Join-Path $workspace ('not-created-'+[guid]::NewGuid().ToString('N'))
if ((Test-AvailableDiskSpace -Path $candidate -RequiredBytes 0).Status -ne 'PASS' -or (Test-Path -LiteralPath $candidate)) { throw 'Prospective workspace detection failed.' }
if ((Test-AvailableDiskSpace -Path $workspace -RequiredBytes ([long]::MaxValue) -WarningAction SilentlyContinue).Status -ne 'BLOCKED') { throw 'Impossible free-space threshold incorrectly accepted.' }
if ((Test-AvailableDiskSpace -Path $PSCommandPath).Status -ne 'BLOCKED') { throw 'Workspace path must be a directory.' }
