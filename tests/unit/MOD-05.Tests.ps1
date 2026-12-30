#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $root 'scripts/components/mod/MOD-03.ps1')
. (Join-Path $root 'scripts/components/mod/MOD-05.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'MOD-05 assertion failed' } }
function Get-Core { Read-ModuleManifest (Join-Path $root 'config/modules-core.json') }
function Get-Plus { Read-ModuleManifest (Join-Path $root 'config/modules-plus.json') }

Assert (Test-RequiredModules (Get-Core))
Assert (Test-RequiredModules (Get-Plus))
Write-Output 'PASS: accepted core and plus manifests satisfy explicit allowlists'

foreach ($required in @('mount','config')) {
    $m = Get-Core
    $m.commands = [string[]]@($m.commands | Where-Object { $_ -cne $required })
    Assert (-not (Test-RequiredModules $m))
}
foreach ($required in @('drive','local')) {
    $m = Get-Core
    $m.backends = [string[]]@($m.backends | Where-Object { $_ -cne $required })
    Assert (-not (Test-RequiredModules $m))
}
Write-Output 'PASS: every required backend and command is individually mandatory'

foreach ($command in @('sync','bisync','purge','selfupdate','serve','server','rcd','mount2','SYNC','mount/extra',' mount')) {
    $m = Get-Plus
    $m.commands += $command
    Assert (-not (Test-RequiredModules $m))
}
foreach ($backend in @('s3','dropbox','chunker','DRIVE','drive/extra')) {
    $m = Get-Plus
    $m.backends += $backend
    Assert (-not (Test-RequiredModules $m))
}
Write-Output 'PASS: prohibited and unknown public imports are rejected'

foreach ($backend in @('crypt','union')) {
    $m = Get-Core
    $m.backends += $backend
    Assert (-not (Test-RequiredModules $m))
}
foreach ($command in @('cryptcheck','dedupe')) {
    $m = Get-Core
    $m.commands += $command
    Assert (-not (Test-RequiredModules $m))
}
$m = Get-Plus
$m.backends = [string[]]@('drive','local')
$m.commands = [string[]]@('mount','config')
Assert (Test-RequiredModules $m)
$m.commands += 'cryptcheck'
Assert (-not (Test-RequiredModules $m))
$m.backends += 'crypt'
Assert (Test-RequiredModules $m)
Write-Output 'PASS: optional crypt/union only in Plus; cryptcheck requires crypt'

Assert (-not (Test-RequiredModules $null))
Assert (-not (Test-RequiredModules ([pscustomobject]@{profile='plus';backends=@('drive','local')})))
Assert (-not (Test-RequiredModules ([pscustomobject]@{profile='unknown';backends=@('drive','local');commands=@('mount','config')})))
Assert (-not (Test-RequiredModules ([pscustomobject]@{profile='core';backends='drive local';commands=@('mount','config')})))
Write-Output 'PASS: malformed manifest cannot pass gate'
