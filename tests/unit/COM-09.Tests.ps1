#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-09.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'Assertion failed' } }
function Get-Thrown([scriptblock]$Action) {
    try { $null = & $Action } catch { return $_.Exception }
    throw 'Expected a terminating error'
}
function Case([string]$Name,[scriptblock]$Body) {
    try { & $Body; Write-Output ("PASS: " + $Name) } catch { throw ("FAIL: " + $Name + ': ' + $_.Exception.Message) }
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-COM-09-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $path = Join-Path $fixture 'sample[1].bin'
    Case 'known fixture and deterministic digest' {
        [IO.File]::WriteAllBytes($path,[byte[]](97,98,99))
        $digest = Get-Sha256 -Path $path
        Assert ($digest -ceq 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad')
        Assert ((Get-Sha256 $path) -ceq $digest)
    }
    Case 'missing file and directory rejected' {
        [void](Get-Thrown { Get-Sha256 (Join-Path $fixture 'absent') })
        [void](Get-Thrown { Get-Sha256 $fixture })
    }
} finally {
    [IO.Directory]::Delete($fixture,$true)
}
