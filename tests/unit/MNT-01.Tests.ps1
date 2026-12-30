#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-07.ps1')
. (Join-Path $repo 'scripts/components/mnt/MNT-01.ps1')
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('mnt01-' + [Guid]::NewGuid().ToString('N')))).FullName
$path = Join-Path $fixture 'profile.json'
function New-CaseProfile {
    @{ remote='fixture:folder'; config='C:\Fixture\config.conf'; letter='z:'; cacheDir='C:\Fixture\cache'; mode='fixed'; sizes=@{
        cacheMaxBytes=5GB; bufferBytes=4MB; maxBufferMemoryBytes=32MB; readAheadBytes=32MB; minFreeBytes=1GB } }
}
function Write-Case([object]$Value) {
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $Value -Depth 6), [Text.UTF8Encoding]::new($false))
}
function Assert-Invalid([object]$Value, [string]$Name) {
    Write-Case $Value
    $caught = $null
    try { $null = Read-MountProfile $path } catch { $caught = $_.Exception }
    if ($caught -isnot [IO.InvalidDataException]) { throw "Expected rejection for $Name." }
    if ($caught.Message.Contains('fake-secret-marker')) { throw 'Secret was echoed in validation error.' }
}
try {
    $template = Read-MountProfile (Join-Path $repo 'config/mount-profile.example.json')
    if ($template.letter -cne 'X:' -or $template.sizes.cacheMaxBytes -ne 5GB) { throw 'Example profile does not match schema/preset.' }
    Write-Case (New-CaseProfile)
    $valid = Read-MountProfile $path
    if ($valid.remote -cne 'fixture:folder' -or $valid.config -cne 'C:\Fixture\config.conf' -or
        $valid.cacheDir -cne 'C:\Fixture\cache' -or $valid.letter -cne 'Z:' -or $valid.mode -cne 'fixed' -or
        $valid.vfsCacheMode -cne 'full' -or $valid.transfers -ne 2 -or $valid.writebackSeconds -ne 5 -or
        $valid.sizes.bufferBytes -ne 4MB -or $valid.sizes.maxBufferMemoryBytes -ne 32MB -or
        $valid.sizes.readAheadBytes -ne 32MB -or $valid.sizes.minFreeBytes -ne 1GB) { throw 'Profile parsing failed.' }
    $network = New-CaseProfile; $network.mode = 'network'; $network.transfers=3; $network.writebackSeconds=0
    Write-Case $network
    $parsed = Read-MountProfile $path
    if ($parsed.mode -ne 'network' -or $parsed.transfers -ne 3 -or $parsed.writebackSeconds -ne 0) { throw 'Explicit options were not preserved.' }
    foreach ($key in @('remote','config','letter','cacheDir','mode','sizes')) {
        $bad = New-CaseProfile; $bad.Remove($key); Assert-Invalid $bad "missing $key"
    }
    foreach ($key in @('cacheMaxBytes','bufferBytes','maxBufferMemoryBytes','readAheadBytes','minFreeBytes')) {
        $bad = New-CaseProfile; $bad.sizes.Remove($key); Assert-Invalid $bad "missing size $key"
        $bad = New-CaseProfile; $bad.sizes[$key] = -1; Assert-Invalid $bad "negative size $key"
    }
    $bad = New-CaseProfile; $bad.sizes.bufferBytes='4M'; Assert-Invalid $bad 'string size'
    $bad = New-CaseProfile; $bad.sizes.bufferBytes=0.5; Assert-Invalid $bad 'fractional size'
    $bad = New-CaseProfile; $bad.letter='ZZ:'; Assert-Invalid $bad 'invalid letter'
    $bad = New-CaseProfile; $bad.mode='other'; Assert-Invalid $bad 'invalid mode'
    $bad = New-CaseProfile; $bad.remote='--config'; Assert-Invalid $bad 'invalid remote'
    $bad = New-CaseProfile; $bad.config=' '; Assert-Invalid $bad 'blank config'
    $bad = New-CaseProfile; $bad.transfers=0; Assert-Invalid $bad 'zero transfers'
    $bad = New-CaseProfile; $bad.writebackSeconds=-1; Assert-Invalid $bad 'negative writeback'
    $bad = New-CaseProfile; $bad.vfsCacheMode='off'; Assert-Invalid $bad 'unsupported cache mode'
    $bad = New-CaseProfile; $bad['token']='fake-secret-marker'; Assert-Invalid $bad 'unexpected sensitive field'
    Assert-Invalid @(1,2) 'non-object JSON'
    [IO.File]::WriteAllText($path, '{invalid')
    $caught = $null
    try { $null = Read-MountProfile $path } catch { $caught = $_.Exception }
    if ($caught -isnot [IO.InvalidDataException]) { throw 'Invalid JSON not rejected.' }
} finally {
    [IO.Directory]::Delete($fixture,$true)
}
Write-Output 'MNT-01 PASS: example, required fields, integer sizes and secret-safe validation.'
