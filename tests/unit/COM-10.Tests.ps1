#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $root 'scripts/components/com/COM-09.ps1')
. (Join-Path $root 'scripts/components/com/COM-10.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'Assertion failed' } }
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-COM-10-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $path = Join-Path $fixture 'sample[1].bin'
    $sha = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
    [IO.File]::WriteAllBytes($path, [byte[]](97,98,99))
    Assert (Test-FileChecksum -Path $path -Expected $sha)
    Assert (Test-FileChecksum $path (' ' + $sha.ToUpperInvariant() + ' '))
    Write-Output 'PASS: known fixture and trimmed uppercase digest'
    [IO.File]::WriteAllBytes($path, [byte[]](97,98,100))
    Assert (-not (Test-FileChecksum $path $sha))
    Write-Output 'PASS: changed bytes rejected'
    foreach ($bad in @('', ' ', $sha.Substring(1), ('g' + $sha.Substring(1)), ($sha + '0'), ($sha.Substring(0,32) + ' ' + $sha.Substring(32)))) {
        Assert (-not (Test-FileChecksum $path $bad))
    }
    Write-Output 'PASS: malformed hashes rejected'
    $err = $null
    try { $null = Test-FileChecksum (Join-Path $fixture 'missing') $sha } catch { $err = $_.Exception }
    Assert ($null -ne $err -and $err.Message.Contains('SHA-256'))
    Write-Output 'PASS: missing file preserves clear hash failure'
} finally { [IO.Directory]::Delete($fixture, $true) }
