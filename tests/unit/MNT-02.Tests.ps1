# Run: pwsh -NoProfile -File tests/unit/MNT-02.Tests.ps1
# Pure in-memory cases; no real drives, mounts, credentials, or cache access.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/mnt/MNT-02.ps1')

function Assert-DriveCase {
    param([string]$Name, [AllowNull()][object]$InputValue, [bool]$Expected, [AllowNull()][object]$Canonical)
    $normalized = 'sentinel'
    $actual = Test-DriveLetterFormat -Letter $InputValue -NormalizedLetter ([ref]$normalized)
    if ($actual -isnot [bool] -or $actual -ne $Expected) {
        throw "MNT-02: incorrect Boolean result for $Name (expected $Expected)."
    }
    if ($Expected) {
        if (-not [string]::Equals($normalized, $Canonical, [StringComparison]::Ordinal)) {
            throw "MNT-02: incorrect canonical value for $Name."
        }
    }
    elseif ($null -ne $normalized) {
        throw "MNT-02: stale canonical output for $Name."
    }
}

# Every ASCII first character, including A/Z/a/z and edge cases around them.
for ($n = 0; $n -lt 128; $n++) {
    $value = [string][char]$n + ':'
    $valid = ($n -ge 65 -and $n -le 90) -or ($n -ge 97 -and $n -le 122)
    $canonical = if ($valid) { $value.ToUpperInvariant() } else { $null }
    Assert-DriveCase -Name "ASCII $n" -InputValue $value -Expected $valid -Canonical $canonical
}
$invalid = @(
    @{ Name='null'; Value=$null }
    @{ Name='empty'; Value='' }
    @{ Name='no colon'; Value='Z' }
    @{ Name='two letters'; Value='ZZ:' }
    @{ Name='colon only'; Value=':' }
    @{ Name='trailing space'; Value='Z: ' }
    @{ Name='leading space'; Value=' Z:' }
    @{ Name='trailing newline'; Value=('Z:' + [char]10) }
    @{ Name='path'; Value='Z:\folder' }
    @{ Name='UNC path'; Value='\\server\share' }
    @{ Name='shell separator'; Value='Z:;echo' }
    @{ Name='auto selector'; Value='*' }
    @{ Name='non-ASCII letter'; Value=([string][char]0x017F + ':') }
    @{ Name='fullwidth colon'; Value=('Z' + [char]0xFF1A) }
    @{ Name='non-string'; Value=1 }
    @{ Name='array'; Value=@('Z:', 'X:') }
)
foreach ($case in $invalid) {
    Assert-DriveCase -Name $case.Name -InputValue $case.Value -Expected $false -Canonical $null
}
# A caller just requesting a Boolean gets exactly one Boolean without a ref.
$plain = Test-DriveLetterFormat 'Z:'
if ($plain -isnot [bool] -or -not $plain) { throw 'MNT-02: Z: must be valid.' }
Write-Output 'MNT-02 PASS: Boolean and canonicalization checks passed; no mount attempted.'
