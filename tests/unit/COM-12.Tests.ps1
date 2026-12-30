#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-12.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'Assertion failed' } }
function Get-Thrown([scriptblock]$Action) {
    try { $null = & $Action } catch { return $_.Exception }
    throw 'Expected a terminating error'
}
function Case([string]$Name,[scriptblock]$Body) {
    try { & $Body; Write-Output ("PASS: " + $Name) } catch { throw ("FAIL: " + $Name + ': ' + $_.Exception.Message) }
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-COM-12-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    Case 'all supported statuses serialize with UTC time and evidence' {
        foreach ($s in @('PASS','FAIL','SKIP','BLOCKED')) {
            $v = New-TestResult -Id 'fixture' -Status $s -Evidence 'reports/lab/fixture.json'
            $copy = ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $v)
            Assert ($copy.id -ceq 'fixture' -and $copy.status -ceq $s -and $copy.evidence -ceq 'reports/lab/fixture.json')
            $parsed = [DateTimeOffset]::Parse($v.time, [Globalization.CultureInfo]::InvariantCulture)
            Assert ($parsed.Offset -eq [TimeSpan]::Zero)
        }
    }
    Case 'unsupported status rejected' {
        [void](Get-Thrown { New-TestResult -Id 'fixture' -Status 'UNKNOWN' -Evidence 'fixture' })
    }
} finally {
    [IO.Directory]::Delete($fixture,$true)
}
