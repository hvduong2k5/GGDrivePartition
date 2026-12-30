#requires -Version 7.0
[CmdletBinding()] param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Join-Path $PSScriptRoot '../..'
$common = Join-Path $root 'scripts/common.ps1'
$fixtures = Join-Path $root 'tests/fixtures.ps1'
if (Test-Path -LiteralPath $common -PathType Leaf) {
    . $common
} else {
    . (Join-Path $root 'scripts/components/com/COM-09.ps1')
}
if (Test-Path -LiteralPath $fixtures -PathType Leaf) {
    . $fixtures
} else {
    . (Join-Path $root 'tests/fixtures/TEST-06.ps1')
}
function Assert-Case([bool]$Value, [string]$Case) {
    if (-not $Value) { throw "Case failed: $Case" }
}
function Assert-Terminating([scriptblock]$Action, [string]$Case) {
    $didThrow = $false
    try { $null = & $Action } catch { $didThrow = $true }
    Assert-Case $didThrow $Case
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('n'))))
try {
    $left = Join-Path $fixture.FullName 'gốc [fixture].bin'
    $right = Join-Path $fixture.FullName 'bản tải [fixture].bin'
    $bytes = [byte[]]@(97,98,99)
    [IO.File]::WriteAllBytes($left,$bytes)
    [IO.File]::WriteAllBytes($right,$bytes)
    $r = Compare-FileHashes -Original $left -Downloaded $right
    Assert-Case ($r.Equal -is [bool] -and $r.Equal) 'same content and length'
    Assert-Case ($r.SizeMatches -and $r.HashesMatch -and $r.Algorithm -ceq 'SHA256') 'true evidence'
    Assert-Case ($r.OriginalHash -ceq 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' -and $r.OriginalHash -ceq $r.DownloadedHash) 'known SHA256 for abc'
    Assert-Case ($r.OriginalLength -eq 3 -and $r.DownloadedLength -eq 3) 'three byte size'

    [IO.File]::WriteAllBytes($right, [byte[]]@(97,98,100))
    $r = Compare-FileHashes $left $right
    Assert-Case (-not $r.Equal -and $r.SizeMatches -and -not $r.HashesMatch) 'different content, same size'
    [IO.File]::WriteAllBytes($right, [byte[]]@(97,98))
    $r = Compare-FileHashes $left $right
    Assert-Case (-not $r.Equal -and -not $r.SizeMatches -and -not $r.HashesMatch -and $r.DownloadedLength -eq 2) 'different size'

    [IO.File]::WriteAllBytes($left, [byte[]]@())
    [IO.File]::WriteAllBytes($right, [byte[]]@())
    $r = Compare-FileHashes $left $right
    Assert-Case ($r.Equal -and $r.OriginalLength -eq 0 -and $r.OriginalHash -ceq 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855') 'empty files'

    $absent = Join-Path $fixture.FullName 'missing.bin'
    Assert-Terminating { Compare-FileHashes $left $absent } 'missing download'
    Assert-Terminating { Compare-FileHashes $absent $right } 'missing original'
    Assert-Terminating { Compare-FileHashes $left $fixture.FullName } 'directory is not file'
} finally {
    # Only remove the unique fixture allocated by this test.
    $fixture.Delete($true)
}
'TEST-06 PASS'
