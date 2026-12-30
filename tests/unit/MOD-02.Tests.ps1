# Standalone: pwsh -NoProfile -File tests/unit/MOD-02.Tests.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$core = Get-Content -LiteralPath (Join-Path $root 'config/modules-core.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$plusJson = Get-Content -LiteralPath (Join-Path $root 'config/modules-plus.json') -Raw -Encoding UTF8
function Assert-PlusFixture($candidate) {
    if ($candidate.profile -cne 'plus') { throw 'Wrong profile' }
    if ($candidate.backends -isnot [array] -or $candidate.commands -isnot [array]) {
        throw 'Expected arrays'
    }
    $expectBackends = @($core.backends) + @('crypt','union')
    $expectCommands = @($core.commands) + @('cryptcheck','dedupe')
    foreach ($pair in @(
        @{Expected=$expectBackends; Actual=$candidate.backends; Kind='backend'},
        @{Expected=$expectCommands; Actual=$candidate.commands; Kind='command'}
    )) {
        if ($pair.Actual.Count -ne $pair.Expected.Count) { throw "Unexpected $($pair.Kind) count" }
        foreach ($name in $pair.Expected) {
            if ($pair.Actual -cnotcontains $name) { throw "Missing $($pair.Kind): $name" }
        }
    }
    foreach ($name in @('sync','bisync','purge','selfupdate','serve','rcd')) {
        if ($candidate.commands -contains $name) { throw "Forbidden command: $name" }
    }
}
Assert-PlusFixture ($plusJson | ConvertFrom-Json)
foreach ($variant in @('missing-union','missing-dedupe','additional-sync','additional-backend','duplicate','wrong-profile')) {
    $bad = $plusJson | ConvertFrom-Json
    switch ($variant) {
        'missing-union' { $bad.backends = @($bad.backends | Where-Object { $_ -ne 'union' }) }
        'missing-dedupe' { $bad.commands = @($bad.commands | Where-Object { $_ -ne 'dedupe' }) }
        'additional-sync' { $bad.commands = @($bad.commands) + 'sync' }
        'additional-backend' { $bad.backends = @($bad.backends) + 's3' }
        'duplicate' { $bad.backends = @($bad.backends | Where-Object { $_ -ne 'union' }) + 'crypt' }
        'wrong-profile' { $bad.profile = 'core' }
    }
    $rejected = $false
    try { Assert-PlusFixture $bad } catch { $rejected = $true }
    if (-not $rejected) { throw "Invalid manifest was accepted: $variant" }
}
Write-Output 'PASS MOD-02: Plus extends exact Core and rejects six invalid variants'
