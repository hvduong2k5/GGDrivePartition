#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $root 'scripts/components/com/COM-07.ps1')
. (Join-Path $root 'scripts/components/mnt/MNT-01.ps1')
. (Join-Path $root 'scripts/components/mnt/MNT-07.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'MNT-07 assertion failed' } }
function Get-Profile { Read-MountProfile (Join-Path $root 'config/mount-profile.example.json') }

$p = Get-Profile
Assert (Test-BufferCompatibility $p)
$p.sizes.maxBufferMemoryBytes = [long]8MB
Assert (Test-BufferCompatibility $p)
$p.sizes.readAheadBytes = [long]64MB
Assert (Test-BufferCompatibility $p)
Write-Output 'PASS: example, exact chunk cap and disk read-ahead independent of RAM cap'

$p = Get-Profile
$p.sizes.bufferBytes = [long]0
$p.sizes.maxBufferMemoryBytes = [long]512KB
Assert (-not (Test-BufferCompatibility $p))
$p = Get-Profile
$p.sizes.bufferBytes = [long]32MB
$p.sizes.maxBufferMemoryBytes = [long]16MB
Assert (-not (Test-BufferCompatibility $p))
$p = Get-Profile
$p.sizes.maxBufferMemoryBytes = [long]4MB
Assert (-not (Test-BufferCompatibility $p))
Write-Output 'PASS: regression #10803, configured buffer and default Drive chunk exceed finite cap'

$p = Get-Profile
$p.sizes.maxBufferMemoryBytes = [long]0
$p.sizes.bufferBytes = [long]0
$p.sizes.readAheadBytes = [long]0
Assert (Test-BufferCompatibility $p)
Write-Output 'PASS: explicit upstream unlimited cap and disabled read buffering'

foreach ($name in @('bufferBytes','maxBufferMemoryBytes','readAheadBytes')) {
    foreach ($bad in @(-1, '4M', 1.5, $true)) {
        $p = Get-Profile
        $p.sizes[$name] = $bad
        Assert (-not (Test-BufferCompatibility $p))
    }
}
$p = Get-Profile
$p.sizes.Remove('bufferBytes')
Assert (-not (Test-BufferCompatibility $p))
$p = Get-Profile
$p.sizes.readAheadBytes = [long]::MaxValue
Assert (-not (Test-BufferCompatibility $p))
$p = Get-Profile
$p.vfsCacheMode = 'writes'
Assert (-not (Test-BufferCompatibility $p))
foreach ($bad in @(0, -1, '2', 2.5, [long]2147483648, $true)) {
    $p = Get-Profile
    $p.transfers = $bad
    Assert (-not (Test-BufferCompatibility $p))
}
Assert (-not (Test-BufferCompatibility $null))
Write-Output 'PASS: invalid or missing fields, overflow, non-full cache and transfer count rejected'
