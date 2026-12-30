# Run in Windows CI: pwsh -NoProfile -NonInteractive -File tests/unit/MNT-03.Tests.ps1
# No mount, subst-add, net-use-add, removal, or user-data access.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/mnt/MNT-02.ps1')
. (Join-Path $PSScriptRoot '../../scripts/components/mnt/MNT-03.ps1')

function Assert-Occupancy {
    param([AllowNull()][object]$Letter, [bool]$Expected, [string]$ExpectedStatus)
    $resultStatus = 'stale'
    $result = Test-DriveLetterAvailable -Letter $Letter -Status ([ref]$resultStatus) -TimeoutSeconds 5
    if ($result -isnot [bool] -or $result -ne $Expected -or $resultStatus -cne $ExpectedStatus) {
        throw "MNT-03 wrong result/status. Expected $Expected/$ExpectedStatus, got $result/$resultStatus."
    }
}
Assert-Occupancy -Letter 'C:\folder' -Expected $false -ExpectedStatus 'Invalid'
Assert-Occupancy -Letter 'ZZ:' -Expected $false -ExpectedStatus 'Invalid'

# Representative mapping-table fixtures without touching existing mappings.
$substFixture = @('X:\: => C:\fixture','q:\: => C:\source') -join [Environment]::NewLine
$netFixture = @('OK       Y:       \\server\fixture','Disconnected       v:       \\server\other','OK                \\server\deviceless') -join [Environment]::NewLine
$subst = @(Convert-Mnt03MappingLetters -Text $substFixture -Kind subst)
$net = @(Convert-Mnt03MappingLetters -Text $netFixture -Kind net)
if (($subst -join ',') -cne 'X:,Q:' -or ($net -join ',') -cne 'Y:,V:') {
    throw 'MNT-03 mapping fixture parsing failed.'
}
if (@(Convert-Mnt03MappingLetters -Text '' -Kind net).Count -ne 0) {
    throw 'MNT-03 empty mapping list is not empty.'
}
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'MNT-03 Windows evidence required; non-Windows runs cannot PASS.'
}
# Real read-only check on the occupied Windows system drive.
if (-not (Test-DriveLetterFormat -Letter $env:SystemDrive)) { throw 'SystemDrive is unavailable.' }
Assert-Occupancy -Letter $env:SystemDrive -Expected $false -ExpectedStatus 'Occupied'
# Deterministic fixture, never mount an unused drive to test the function.
function Get-Mnt03DriveInventory { param([int]$TimeoutSeconds) 'X:'; 'Y:' }
Assert-Occupancy -Letter 'x:' -Expected $false -ExpectedStatus 'Occupied'
Assert-Occupancy -Letter 'Y:' -Expected $false -ExpectedStatus 'Occupied'
Assert-Occupancy -Letter 'Z:' -Expected $true -ExpectedStatus 'Available'
# Partial output followed by failure must never make a drive look free.
function Get-Mnt03DriveInventory { param([int]$TimeoutSeconds) 'X:'; throw 'Fixture failure' }
Assert-Occupancy -Letter 'Z:' -Expected $false -ExpectedStatus 'Blocked'
Write-Output 'MNT-03 PASS: actual occupied Windows drive, in-memory mappings, and fail-closed inventory.'
