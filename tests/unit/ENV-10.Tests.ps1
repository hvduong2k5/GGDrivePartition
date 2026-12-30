#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (-not $IsWindows) { throw 'ENV-10 requires the Windows lab.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('env10-'+[guid]::NewGuid().ToString('N')))).FullName
$junction=$null
function Assert-Isolation([string]$Workspace,[string]$Root,[AllowNull()][object[]]$Protected,[bool]$Expected,[string]$ExpectStatus='') {
    $canonical='stale'; $status='stale'
    $result=Test-WorkspaceIsolation -Workspace $Workspace -LabRoot $Root -ProtectedRoots $Protected -CanonicalPath ([ref]$canonical) -Status ([ref]$status)
    if ($result -isnot [bool] -or $result -ne $Expected -or ($ExpectStatus -and $status -cne $ExpectStatus)) {
        throw "ENV-10 mismatch: expected $Expected/$ExpectStatus, got $result/$status."
    }
    if ($Expected -and $canonical -cne $Workspace) { throw 'Missing canonical workspace.' }
    if (-not $Expected -and $null -ne $canonical) { throw 'Rejected workspace returned a canonical path.' }
}
try {
    $lab=[IO.Directory]::CreateDirectory((Join-Path $fixture 'lab')).FullName
    $data=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected-data')).FullName
    $sentinel=Join-Path $data 'must-preserve.txt'
    [IO.File]::WriteAllText($sentinel,'untouched')
    $ws=New-Workspace (Join-Path $lab 'isolated-workspace')
    Assert-Isolation $ws $lab @($data) $true 'Isolated'
    Assert-Isolation $data $lab @($data) $false 'OutsideLab'
    Assert-Isolation $lab $lab @($data) $false 'OutsideLab'
    Assert-Isolation $ws $lab @($ws) $false 'Overlap'
    Assert-Isolation $ws $lab @($fixture) $false 'Overlap'
    Assert-Isolation $ws $lab @((Join-Path $ws 'config')) $false 'Overlap'
    Assert-Isolation (Join-Path $lab '../protected-data') $lab @($data) $false
    Assert-Isolation $ws $lab @() $false 'Blocked'
    Assert-Isolation $ws $lab @((Join-Path $fixture 'missing-data-root')) $false
    $unmarked=[IO.Directory]::CreateDirectory((Join-Path $lab 'unmarked')).FullName
    Assert-Isolation $unmarked $lab @($data) $false
    $junction=Join-Path $lab 'linked-data'
    $null=New-Item -ItemType Junction -Path $junction -Target $data -ErrorAction Stop
    Assert-Isolation $junction $lab @($data) $false 'UnsafePath'
    # No content under the protected fixture is touched.
    if ([IO.File]::ReadAllText($sentinel) -cne 'untouched' -or [IO.Directory]::GetFileSystemEntries($data).Length -ne 1) { throw 'Protected fixture changed.' }
    # Mock an unidentified partition/mapped volume; it must never be accepted.
    function Test-GgdpWorkspaceLocalVolume { param([string]$Letter,[int]$TimeoutSeconds) return $false }
    Assert-Isolation $ws $lab @($data) $false 'Blocked'
} finally {
    if ($junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    [IO.Directory]::Delete($fixture,$true)
}
Write-Output 'ENV-10 PASS: local lab workspace only, protected roots disjoint, invalid/linked roots rejected.'
