#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-13.ps1')
. (Join-Path $repo 'scripts/components/com/COM-14.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'Assertion failed' } }
function Assert-Refused([scriptblock]$Action) {
    try { $null = & $Action } catch { return }
    throw 'Expected refusal, not silent deletion.'
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-COM-14-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $tmp = [IO.Directory]::CreateDirectory((Join-Path $fixture 'work/tmp')).FullName
    $cache = [IO.Directory]::CreateDirectory((Join-Path $fixture 'cache')).FullName
    $sentinel = Join-Path $cache 'fixture.txt'
    [IO.File]::WriteAllText($sentinel,'must-stay')
    $name = 'ggdp-generated-' + [Guid]::NewGuid().ToString('N')
    $dir = [IO.Directory]::CreateDirectory((Join-Path $tmp $name)).FullName
    $sub = [IO.Directory]::CreateDirectory((Join-Path $dir 'nested')).FullName
    [IO.File]::WriteAllText((Join-Path $sub 'data.txt'),'lab')
    [IO.File]::WriteAllText((Join-Path $dir '.ggdp-generated'),('GGDrivePartition-generated-temp-v1:' + $name))
    Assert (-not (Remove-GeneratedTemp $dir $fixture -WhatIf))
    Assert ([IO.Directory]::Exists($dir))
    Assert (Remove-GeneratedTemp $dir $fixture)
    Assert (-not [IO.Directory]::Exists($dir))
    Write-Output 'PASS: owned generated directory removed; WhatIf preserves it'

    $name = 'ggdp-generated-' + [Guid]::NewGuid().ToString('N') + '.txt'
    $file = Join-Path $tmp $name
    [IO.File]::WriteAllText($file,'temp')
    [IO.File]::WriteAllText("$file.ggdp-generated",('GGDrivePartition-generated-temp-v1:' + $name))
    Assert (Remove-GeneratedTemp $file $fixture)
    Assert (-not [IO.File]::Exists($file) -and -not [IO.File]::Exists("$file.ggdp-generated"))
    Write-Output 'PASS: owned generated file and marker removed'

    $name = 'ggdp-generated-' + [Guid]::NewGuid().ToString('N')
    $unowned = [IO.Directory]::CreateDirectory((Join-Path $tmp $name)).FullName
    Assert-Refused { Remove-GeneratedTemp $unowned $fixture }
    [IO.File]::WriteAllText((Join-Path $unowned '.ggdp-generated'),'incorrect-owner')
    Assert-Refused { Remove-GeneratedTemp $unowned $fixture }
    Assert-Refused { Remove-GeneratedTemp $cache $fixture }
    Assert-Refused { Remove-GeneratedTemp $tmp $fixture }
    Assert-Refused { Remove-GeneratedTemp $fixture $fixture }
    Assert ([IO.Directory]::Exists($unowned) -and [IO.File]::ReadAllText($sentinel) -ceq 'must-stay')
    Write-Output 'PASS: missing/invalid ownership marker, cache and roots refused'

    [IO.File]::WriteAllText((Join-Path $unowned '.ggdp-generated'),('GGDrivePartition-generated-temp-v1:' + $name))
    $keep = Join-Path $unowned 'must-stay.txt'
    [IO.File]::WriteAllText($keep,'preflight')
    $link = Join-Path $unowned 'link'
    if ($IsWindows) { [void](New-Item -ItemType Junction -Path $link -Target $cache -ErrorAction Stop) }
    else { [void][IO.Directory]::CreateSymbolicLink($link,$cache) }
    try {
        Assert-Refused { Remove-GeneratedTemp $unowned $fixture }
        Assert ([IO.File]::ReadAllText($sentinel) -ceq 'must-stay' -and [IO.File]::Exists($keep))
        Write-Output 'PASS: nested reparse-point refusal occurs before payload deletion'
    } finally { [IO.Directory]::Delete($link,$false) }
} finally { [IO.Directory]::Delete($fixture,$true) }
