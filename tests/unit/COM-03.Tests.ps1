#requires -Version 7.0
[CmdletBinding()] param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$facade = Join-Path $PSScriptRoot '../../scripts/common.ps1'
if (Test-Path -LiteralPath $facade -PathType Leaf) {
    . $facade
} else {
    # The bootstrap facade lands with ENV-09; the component is independently testable.
    . (Join-Path $PSScriptRoot '../../scripts/components/com/COM-03.ps1')
}

function Assert-Case([bool]$Passed, [string]$Name) {
    if (-not $Passed) { throw "Case failed: $Name" }
}
function Assert-Terminating([scriptblock]$Action, [string]$Name) {
    $didThrow = $false
    try { $null = & $Action } catch { $didThrow = $true }
    Assert-Case $didThrow $Name
}

Assert-Case (@(Assert-Condition -Value $true -Message 'ok').Count -eq 0) 'true is silent'
$caught = $null
try { Assert-Condition -Value $false -Message 'expected failure' } catch { $caught = $_.Exception }
Assert-Case ($caught -is [InvalidOperationException] -and $caught.Message -ceq 'expected failure') 'false throws caller message'
Assert-Terminating { Assert-Condition -Value 'false' -Message 'wrong type' } 'string never becomes true'
Assert-Terminating { Assert-Condition -Value $null -Message 'wrong type' } 'null is not a Boolean'
$caught = $null
try { Assert-Condition $false 'password=synthetic-lab-value' } catch { $caught = $_.Exception }
Assert-Case ($null -ne $caught -and $caught.Message -ceq 'Assertion failed: [REDACTED]') 'no credential in exception'
'COM-03 PASS'
