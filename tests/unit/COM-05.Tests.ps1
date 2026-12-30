#requires -Version 7.0
[CmdletBinding()] param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$facade = Join-Path $PSScriptRoot '../../scripts/common.ps1'
if (Test-Path -LiteralPath $facade -PathType Leaf) {
    . $facade
} else {
    # The bootstrap facade lands with ENV-09; the component is independently testable.
    . (Join-Path $PSScriptRoot '../../scripts/components/com/COM-05.ps1')
}

function Assert-Case([bool]$Passed, [string]$Name) {
    if (-not $Passed) { throw "Case failed: $Name" }
}
function Assert-Terminating([scriptblock]$Action, [string]$Name) {
    $didThrow = $false
    try { $null = & $Action } catch { $didThrow = $true }
    Assert-Case $didThrow $Name
}

$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('n'))))
try {
    $file = Join-Path $fixture.FullName 'name [abc] with spaces.txt'
    $dir = Join-Path $fixture.FullName 'dir [1] with spaces'
    [IO.File]::WriteAllText($file, 'fixture')
    $null = [IO.Directory]::CreateDirectory($dir)
    $answer = @(Test-RequiredDirectory -Path $dir)
    Assert-Case ($answer.Count -eq 1 -and $answer[0] -is [bool] -and $answer[0]) 'literal required path'
    Assert-Terminating { Test-RequiredDirectory -Path $file } 'wrong filesystem kind'
    Assert-Terminating { Test-RequiredDirectory -Path (Join-Path $fixture.FullName 'not-here') } 'missing path'
    Assert-Terminating { Test-RequiredDirectory -Path '' } 'empty path'
} finally {
    # This is a unique directory allocated by this test, not a user path.
    $fixture.Delete($true)
}
'COM-05 PASS'
