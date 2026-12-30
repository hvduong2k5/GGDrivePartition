# Standalone: pwsh -NoProfile -File tests/unit/MOD-01.Tests.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$json = Get-Content -LiteralPath (Join-Path $root 'config/modules-core.json') -Raw -Encoding UTF8
function Assert-CoreFixture($m) {
    if ($m.profile -cne 'core') { throw 'Wrong profile' }
    if ($m.backends -isnot [array] -or $m.commands -isnot [array]) { throw 'Expected module arrays' }
    if ($m.backends.Count -ne 2 -or $m.backends -cnotcontains 'drive' -or $m.backends -cnotcontains 'local') {
        throw 'Core requires only drive and local'
    }
    $expected = 'about authorize backend cat check checksum cmount config copy copyto delete deletefile listremotes ls lsd lsf lsjson mkdir mount move moveto obscure rc rmdir rmdirs size version'.Split(' ')
    if ($m.commands.Count -ne $expected.Count) { throw 'Unexpected command count' }
    foreach ($name in $expected) {
        if ($m.commands -cnotcontains $name) { throw "Missing Core command: $name" }
    }
}
Assert-CoreFixture (ConvertFrom-Json -InputObject $json)
foreach ($variant in @('missing-mount','forbidden-sync','extra-backend')) {
    $bad = ConvertFrom-Json -InputObject $json
    switch ($variant) {
        'missing-mount' { $bad.commands = @($bad.commands | Where-Object { $_ -ne 'mount' }) }
        'forbidden-sync' { $bad.commands = @($bad.commands) + 'sync' }
        'extra-backend' { $bad.backends = @($bad.backends) + 'crypt' }
    }
    $rejected = $false
    try { Assert-CoreFixture $bad } catch { $rejected = $true }
    if (-not $rejected) { throw "Accepted invalid fixture: $variant" }
}
Write-Output 'PASS MOD-01: Core manifest and three negative controls'
