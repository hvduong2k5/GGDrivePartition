#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-07.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'Assertion failed' } }
function Get-Thrown([scriptblock]$Action) {
    try { $null = & $Action } catch { return $_.Exception }
    throw 'Expected a terminating error'
}
function Case([string]$Name,[scriptblock]$Body) {
    try { & $Body; Write-Output ("PASS: " + $Name) } catch { throw ("FAIL: " + $Name + ': ' + $_.Exception.Message) }
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-COM-07-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $path = Join-Path $fixture 'input[1].json'
    Case 'UTF-8 object and one-element array' {
        [IO.File]::WriteAllText($path,'{"name":"Tiếng Việt","nested":[17]}',[Text.UTF8Encoding]::new($false))
        $value = Read-JsonFile -Path $path
        Assert ($value.name -ceq 'Tiếng Việt' -and $value.nested[0] -eq 17)
        [IO.File]::WriteAllText($path,'[17]')
        $value = Read-JsonFile $path
        Assert ($value -is [array] -and $value.Length -eq 1 -and $value[0] -eq 17)
    }
    Case 'malformed JSON rejects without exposing contents' {
        [IO.File]::WriteAllText($path,'{"secret-fixture-marker": }')
        $err = Get-Thrown { Read-JsonFile $path }
        Assert ($err.Message.Contains($path) -and -not $err.Message.Contains('secret-fixture-marker'))
    }
    Case 'strict UTF-8 and missing file rejected' {
        [IO.File]::WriteAllBytes($path,[byte[]](34,255,34))
        [void](Get-Thrown { Read-JsonFile $path })
        [void](Get-Thrown { Read-JsonFile (Join-Path $fixture 'absent') })
    }
} finally {
    [IO.Directory]::Delete($fixture,$true)
}
