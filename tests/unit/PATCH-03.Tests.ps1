# Standalone, no Pester, no network, no mutation of upstream.
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/components/patch/PATCH-03.ps1')
$fixture = Join-Path ([IO.Path]::GetTempPath()) ("GGDrivePartition-PATCH-03-" + [guid]::NewGuid().ToString('N') + '.go')
$utf8 = [Text.UTF8Encoding]::new($false, $true)
try {
    $nonBmpName = [char]::ConvertFromUtf32(0x10400) + '9'
    $good = @(
        @{ Text="package all`nimport (`n)`n"; Expected='all' },
        @{ Text="// package fake`r`n/* package trap */`npackage/*compat*/all`r`n"; Expected='all' },
        @{ Text=([string][char]0xFEFF + "package Core; import `"fmt`""); Expected='Core' },
        @{ Text="package $nonBmpName"; Expected=$nonBmpName },
        @{ Text="package core/*line`nbreak*/import `"os`""; Expected='core' }
    )
    foreach ($case in $good) {
        [IO.File]::WriteAllText($fixture,$case.Text,$utf8)
        $got = @(Read-GoPackageDeclaration -Path $fixture)
        if ($got.Count -ne 1 -or $got[0] -cne $case.Expected) { throw 'Unexpected Go package result.' }
    }
    $bad = @('// package fake','/* missing end','package','package _','package func',
        'package 5tool','packageall','package all unexpected','var x = "package all"',
        "package one`rimport `"fmt`"")
    foreach ($s in $bad) {
        [IO.File]::WriteAllText($fixture,$s,$utf8)
        $failed = $false
        try { $null = Read-GoPackageDeclaration $fixture } catch { $failed = $true }
        if (-not $failed) { throw 'Accepted invalid package clause.' }
    }
    [IO.File]::WriteAllBytes($fixture, [byte[]]@(0xff,0xfe))
    $failed = $false
    try { $null = Read-GoPackageDeclaration $fixture } catch { $failed = $true }
    if (-not $failed) { throw 'Accepted invalid UTF-8.' }
    [IO.File]::Delete($fixture)
    $failed = $false
    try { $null = Read-GoPackageDeclaration $fixture } catch { $failed = $true }
    if (-not $failed) { throw 'Accepted missing file.' }
} finally {
    if ([IO.File]::Exists($fixture)) { [IO.File]::Delete($fixture) }
}
Write-Output 'PASS PATCH-03: valid and malformed package clauses, invalid UTF-8 and missing file'
