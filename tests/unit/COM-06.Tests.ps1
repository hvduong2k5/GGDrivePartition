#requires -Version 7.0
[CmdletBinding()] param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$facade = Join-Path $PSScriptRoot '../../scripts/common.ps1'
if (Test-Path -LiteralPath $facade -PathType Leaf) {
    . $facade
} else {
    # The bootstrap facade lands with ENV-09; the component is independently testable.
    . (Join-Path $PSScriptRoot '../../scripts/components/com/COM-06.ps1')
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
    Push-Location -LiteralPath $fixture.FullName
    try {
        $relative = [IO.Path]::Combine('parent with spaces', 'child [1]')
        $directory = New-DirectoryIfMissing -Path $relative
        Assert-Case ($directory -is [IO.DirectoryInfo] -and $directory.Exists) 'create nested literal directory'
        Assert-Case ($directory.FullName -ceq (Join-Path $fixture.FullName $relative)) 'honour PowerShell working directory'
        $marker = Join-Path $directory.FullName 'retain.txt'
        [IO.File]::WriteAllText($marker, 'untouched')
        $again = New-DirectoryIfMissing -Path $relative
        Assert-Case ($again.FullName -ceq $directory.FullName -and [IO.File]::ReadAllText($marker) -ceq 'untouched') 'repeat preserves content'
        Assert-Terminating { New-DirectoryIfMissing -Path $marker } 'file collision'
        Assert-Case ([IO.File]::ReadAllText($marker) -ceq 'untouched') 'refuse to replace file'
        Assert-Terminating { New-DirectoryIfMissing -Path 'env:PATH' } 'refuse non-filesystem'
    } finally {
        Pop-Location
    }
} finally {
    # This is a unique directory allocated by this test, not a user path.
    $fixture.Delete($true)
}
'COM-06 PASS'
