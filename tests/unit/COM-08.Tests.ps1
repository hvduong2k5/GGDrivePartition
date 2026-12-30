#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-08.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'Assertion failed' } }
function Get-Thrown([scriptblock]$Action) {
    try { $null = & $Action } catch { return $_.Exception }
    throw 'Expected a terminating error'
}
function Case([string]$Name,[scriptblock]$Body) {
    try { & $Body; Write-Output ("PASS: " + $Name) } catch { throw ("FAIL: " + $Name + ': ' + $_.Exception.Message) }
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-COM-08-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $path = Join-Path $fixture 'output[1].json'
    Case 'creates and overwrites UTF-8, preserving nested data' {
        Write-JsonFile -Path $path -Data @{ state='initial' }
        Write-JsonFile -Path $path -Data @{ label='ảnh'; items=@(@{n=1},@{n=2}) }
        $bytes = [IO.File]::ReadAllBytes($path)
        Assert (-not ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191))
        $value = ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($bytes))
        Assert ($value.label -ceq 'ảnh' -and $value.items.Count -eq 2 -and $value.items[1].n -eq 2)
    }
    Case 'serialization failure preserves old bytes and removes owned temp' {
        $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($path))
        $nested = @{ secret='not-in-error' }
        for ($i=0; $i -lt 110; $i++) { $nested = @{ child=$nested } }
        $err = Get-Thrown { Write-JsonFile -Path $path -Data $nested }
        Assert (-not $err.Message.Contains('not-in-error'))
        Assert ([Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) -ceq $before)
        Assert ([IO.Directory]::GetFiles($fixture,'.liteplus-*.tmp').Length -eq 0)
    }
    Case 'missing parent fails without creating directories' {
        [void](Get-Thrown { Write-JsonFile -Path (Join-Path $fixture 'missing/out.json') -Data 1 })
        Assert (-not [IO.Directory]::Exists((Join-Path $fixture 'missing')))
    }
} finally {
    [IO.Directory]::Delete($fixture,$true)
}
