# Standalone, real accepted manifests plus in-memory fixtures.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/components/mod/MOD-03.ps1')
. (Join-Path $root 'scripts/components/mod/MOD-04.ps1')
foreach ($profile in @('core','plus')) {
    $m=Read-ModuleManifest (Join-Path $root "config/modules-$profile.json")
    $got=@(Test-NoDuplicateModules $m)
    if ($got.Count -ne 1 -or $got[0] -isnot [bool] -or -not $got[0]) { throw "Actual $profile manifest must pass." }
}
$composed = 'caf' + [char]0x00e9
$decomposed = 'cafe' + [char]0x0301
$fixtures=@(
    [pscustomobject]@{backends=@('drive','drive');commands=@('mount');list='backends'},
    [pscustomobject]@{backends=@('drive');commands=@('mount',' MOUNT ');list='commands'},
    [pscustomobject]@{backends=@($composed,$decomposed);commands=@('mount');list='backends'},
    [pscustomobject]@{backends=@('SECRET_VALUE','secret_value');commands=@('mount');list='backends'}
)
foreach ($fixture in $fixtures) {
    $warnings=@()
    $before=ConvertTo-Json -InputObject $fixture -Depth 5 -Compress
    $got=@(Test-NoDuplicateModules $fixture -WarningVariable warnings -WarningAction SilentlyContinue)
    if ($got.Count -ne 1 -or $got[0] -isnot [bool] -or $got[0]) { throw 'Duplicate ID was accepted.' }
    $escaped=[regex]::Escape($fixture.list)
    if (($warnings -join ' ') -notmatch "$escaped\[0\].*$escaped\[1\]" -or ($warnings -join ' ') -match 'SECRET_VALUE') {
        throw 'Duplicate ID locations missing or unsafe warning.'
    }
    if ((ConvertTo-Json -InputObject $fixture -Depth 5 -Compress) -cne $before) { throw 'Input was modified.' }
}
if (-not (Test-NoDuplicateModules @{backends=@('drive');commands=@('drive')})) {
    throw 'Separate namespaces were incorrectly treated as duplicates.'
}
if (Test-NoDuplicateModules @{backends='drive';commands=@('mount')} -WarningAction SilentlyContinue) {
    throw 'Malformed list was accepted.'
}
Write-Output 'PASS MOD-04: actual manifests, case/trim/Unicode duplicates with safe ID locations, no cross-list collision'
