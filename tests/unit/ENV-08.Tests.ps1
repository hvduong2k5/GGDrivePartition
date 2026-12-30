#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/env/ENV-08.ps1')

if ((Get-Env08FreeDriveLetter -Occupied @('Y:\','X','w:','Z:\')) -ne 'V:') { throw 'Drive-letter exclusion failed.' }
if (Get-Env08FreeDriveLetter -Occupied @(65..90 | ForEach-Object {[string][char]$_})) { throw 'Busy drive must not be returned.' }
if ((Get-Env08Readiness $false $true $true 'X:') -notmatch 'driver') { throw 'Missing driver incorrectly accepted.' }
if ((Get-Env08Readiness $true $false $true 'X:') -notmatch 'launcher') { throw 'Missing launcher incorrectly accepted.' }
if ((Get-Env08Readiness $true $true $false 'X:') -notmatch 'MEMFS') { throw 'Missing sample incorrectly accepted.' }
if ((Get-Env08Readiness $true $true $true $null) -notmatch 'unused') { throw 'Busy drives incorrectly accepted.' }
if (Get-Env08Readiness $true $true $true 'X:') { throw 'Complete inventory incorrectly rejected.' }

# Actual Windows probe remains read-only even if an installer was previously present.
$r = Test-WinFspInstalled
$r | Select-Object Id,Status,Expected,Actual,Reason,ReadyForLab | ConvertTo-Json -Depth 6 -Compress
if ($r.Status -ne 'BLOCKED' -or ($r.Actual -and $r.Actual.RuntimeMountTested)) { throw 'Inventory must not claim a real mount.' }
'ENV-08 fixture and read-only inventory assertions passed; runtime remains BLOCKED.'
