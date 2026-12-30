$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/env/ENV-07.ps1')

# No download for an unreviewed release. No external or non-HTTPS redirects.
$unknown = Get-OfficialWinFspInstaller -Version 'latest'
if ($unknown.Status -ne 'BLOCKED' -or $unknown.Path) { throw 'Unpinned version accepted.' }
if (Test-Env07Redirect -Uri ([uri]'http://release-assets.githubusercontent.com/file')) { throw 'Non-HTTPS accepted.' }
if (Test-Env07Redirect -Uri ([uri]'https://release-assets.githubusercontent.com.example.invalid/file')) { throw 'External hostname accepted.' }
if (Test-Env07Redirect -Uri ([uri]'https://release-assets.githubusercontent.com:1234/file')) { throw 'Non-default port accepted.' }
if (!(Test-Env07Redirect -Uri ([uri]'https://release-assets.githubusercontent.com/fixture'))) { throw 'Expected GitHub release host rejected.' }

# A synthetic corrupt package must fail cryptographic verification, not reach installation.
$fixture = [IO.Path]::GetTempFileName()
try {
    [IO.File]::WriteAllText($fixture,'not an MSI')
    $bad = Test-Env07OfficialInstaller -Path $fixture
    if ($bad.Status -ne 'FAIL' -or $bad.Reason -ne 'SHA-256 mismatch.' -or $bad.Signature) { throw 'Corrupt package accepted.' }
} finally { [IO.File]::Delete($fixture) }

$r = Get-OfficialWinFspInstaller
# Report pinned provenance + actual signature/hash. Never expose local temp path.
$r | Select-Object Id,Status,Command,Expected,Actual,Reason | ConvertTo-Json -Depth 5 -Compress
try {
    if ($r.Status -ne 'PASS' -or !$r.Path) { throw 'BLOCKED: official MSI retrieval and Windows Authenticode verification must succeed.' }
    $pin = Get-Env07ReleasePin
    if ($r.Actual.SHA256 -ne $pin.SHA256 -or $r.Actual.Authenticode -ne 'Valid' -or !$r.Actual.Signer) { throw 'MSI provenance not verified.' }
    if (!(Test-Path -LiteralPath $r.Path -PathType Leaf)) { throw 'Verified MSI missing.' }
    if ((Get-Item -LiteralPath $r.Path).Name -ne $pin.FileName) { throw 'Wrong MSI name.' }
} finally {
    # This function returns only its own unique lab file. No install/driver/UAC.
    if ($r.Status -eq 'PASS' -and $r.Path) {
        $owned = Get-Item -LiteralPath $r.Path
        [IO.File]::Delete($owned.FullName)
        $owned.Directory.Delete($false)
    }
}
