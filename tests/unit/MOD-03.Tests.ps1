# Standalone; real Core and Plus from accepted manifests.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/components/mod/MOD-03.ps1')
foreach ($profile in @('core','plus')) {
    $path = Join-Path $root "config/modules-$profile.json"
    $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $m = Read-ModuleManifest -Path $path
    if ($m.profile -cne $profile -or
        $m.backends -isnot [string[]] -or $m.commands -isnot [string[]] -or
        ($m.backends -join '|') -cne ($raw.backends -join '|') -or
        ($m.commands -join '|') -cne ($raw.commands -join '|')) {
        throw 'Did not preserve manifest lists exactly.'
    }
}
$fixture = Join-Path ([IO.Path]::GetTempPath()) ("GGDrivePartition-MOD-03-" + [guid]::NewGuid().ToString('N') + '.json')
try {
    foreach ($bad in @(
        '{"backends":[],"commands":[]}',
        '{"profile":"core","commands":[]}',
        '{"profile":"core","backends":[]}',
        '{"profile":42,"backends":[],"commands":[]}',
        '{"profile":"other","backends":[],"commands":[]}',
        '{"profile":"core","backends":"drive","commands":[]}',
        '{"profile":"core","backends":[],"commands":null}',
        '{"profile":"core","backends":["drive"],"commands":[42]}',
        '{"profile":"core","backends":[["drive"]],"commands":[]}',
        '{"profile":"core","backends":[" "],"commands":[]}',
        '{"profile":"core","backends":["SECRET_VALUE"],"commands":false}',
        '["core",[],[]]',
        '{"profile":'
    )) {
        [IO.File]::WriteAllText($fixture,$bad,[Text.UTF8Encoding]::new($false))
        $rejected = $false
        try { $null = Read-ModuleManifest -Path $fixture } catch {
            $rejected = $true
            if ($_.Exception.Message -like '*SECRET_VALUE*') { throw 'Error echoed manifest value.' }
        }
        if (-not $rejected) { throw 'Malformed manifest was accepted.' }
    }
    [IO.File]::Delete($fixture)
    $rejected = $false
    try { $null = Read-ModuleManifest -Path $fixture } catch { $rejected=$true }
    if (-not $rejected) { throw 'Missing manifest was accepted.' }
} finally { if ([IO.File]::Exists($fixture)) { [IO.File]::Delete($fixture) } }
Write-Output 'PASS MOD-03: Core and Plus exact typed lists, malformed/missing-field/type/path controls'
