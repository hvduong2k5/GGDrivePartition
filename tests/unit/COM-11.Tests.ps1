#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-11.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'Assertion failed' } }
function Get-Thrown([scriptblock]$Action) {
    try { $null = & $Action } catch { return $_.Exception }
    throw 'Expected a terminating error'
}
function Case([string]$Name,[scriptblock]$Body) {
    try { & $Body; Write-Output ("PASS: " + $Name) } catch { throw ("FAIL: " + $Name + ': ' + $_.Exception.Message) }
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-COM-11-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $exe = (Get-Process -Id $PID).Path
    $child = Join-Path $fixture 'child with spaces.ps1'
    Case 'argument vector and separate output streams' {
        [IO.File]::WriteAllText($child, '[Console]::Write($args[0]); [Console]::Error.Write("stderr-fixture"); exit 0')
        $literal = 'value with spaces; $ and "quotes"'
        $result = Invoke-CheckedCommand -Exe $exe -Arguments @('-NoLogo','-NoProfile','-NonInteractive','-File',$child,$literal) -TimeoutSeconds 30
        Assert ($result.ExitCode -eq 0 -and $result.StdOut -ceq $literal -and $result.StdErr -ceq 'stderr-fixture')
    }
    Case 'nonzero exit throws with code, not command output' {
        [IO.File]::WriteAllText($child, '[Console]::Error.Write("sensitive-output-fixture"); exit 7')
        $err = Get-Thrown { Invoke-CheckedCommand -Exe $exe -Args @('-NoLogo','-NoProfile','-NonInteractive','-File',$child) }
        Assert ($err.Data['ExitCode'] -eq 7 -and -not $err.Message.Contains('sensitive-output-fixture'))
    }
    Case 'hung process terminated by deadline' {
        [IO.File]::WriteAllText($child, 'Start-Sleep -Seconds 30')
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $err = Get-Thrown { Invoke-CheckedCommand -Exe $exe -Arguments @('-NoLogo','-NoProfile','-NonInteractive','-File',$child) -TimeoutSeconds 1 }
        Assert ($err -is [TimeoutException] -and $timer.Elapsed.TotalSeconds -lt 15)
    }
} finally {
    [IO.Directory]::Delete($fixture,$true)
}
