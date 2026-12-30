# Run directly: pwsh -NoProfile -File tests/unit/ENV-06.Tests.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../../scripts/components/env/ENV-06.ps1')
$cases = @(
    [pscustomobject]@{Error=[TimeoutException]::new(); Kind='Timeout'}
    [pscustomobject]@{Error=[OperationCanceledException]::new(); Kind='Timeout'}
    [pscustomobject]@{Error=[Security.Authentication.AuthenticationException]::new(); Kind='TLS'}
    [pscustomobject]@{Error=[Net.Sockets.SocketException]::new([int][Net.Sockets.SocketError]::HostNotFound); Kind='DNS'}
    [pscustomobject]@{Error=[Exception]::new('unknown'); Kind='Transport'}
)
foreach ($c in $cases) {
    $wrapped = [Exception]::new('outer',$c.Error)
    if ((Get-Env06FailureKind -Exception $wrapped) -ne $c.Kind) { throw "Incorrect $($c.Kind) classification." }
}
# Probe real upstream pages, never count fixture-only checks as proof of connectivity.
$r = Test-InternetConnection
$r | ConvertTo-Json -Depth 4 -Compress
if ($r.Status -ne 'PASS' -or $r.Actual.Count -ne 2) { throw 'BLOCKED: both actual upstream release pages must be readable.' }
