#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
# Package entry points: no fixture files or arbitrary code are loaded.
$facades = @('scripts/common.ps1','scripts/env.ps1','scripts/fetch.ps1','scripts/prepare.ps1',
    'scripts/build.ps1','scripts/mount.ps1','scripts/backup-config.ps1','scripts/package.ps1',
    'scripts/update.ps1','scripts/install-update.ps1','tests/fixtures.ps1','tests/integration/run.ps1',
    'tests/recovery/run.ps1','tests/performance/run.ps1','tests/performance/tune.ps1')
foreach ($facade in $facades) { . (Join-Path $repo $facade) }
if (-not (Get-Command New-Workspace -CommandType Function -ErrorAction SilentlyContinue)) {
    throw 'ENV-09 facade did not expose New-Workspace.'
}
if (-not (Get-Command Read-JsonFile -CommandType Function -ErrorAction SilentlyContinue)) {
    throw 'ENV-09 common facade did not load the merged COM-07 component.'
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('env09-' + [guid]::NewGuid().ToString('N')))).FullName
function Assert-Throws([scriptblock]$Action, [string]$Case) {
    $didThrow = $false
    try { $null = & $Action } catch { $didThrow = $true }
    if (-not $didThrow) { throw "Expected rejection: $Case" }
}
try {
    $root = Join-Path $fixture 'lab'
    $result = New-Workspace $root
    if ($result -cne $root) { throw 'Workspace did not return canonical root.' }
    foreach ($relative in @('config','scripts/components/env','scripts/components/com','scripts/components/mnt',
            'tests/unit','tests/fixtures','tests/integration/cases','tests/recovery/cases','tests/performance/tuning',
            'upstream','work','dist','docs','reports/env','reports/environment')) {
        if (-not [IO.Directory]::Exists((Join-Path $root $relative))) { throw "Missing workspace directory: $relative" }
    }
    $sentinel = Join-Path $root 'work/sentinel'
    [IO.File]::WriteAllText($sentinel,'keep')
    if ((New-Workspace $root) -cne $root -or [IO.File]::ReadAllText($sentinel) -cne 'keep') {
        throw 'Idempotent bootstrap did not preserve existing content.'
    }
    $alien = [IO.Directory]::CreateDirectory((Join-Path $fixture 'unmarked')).FullName
    $alienFile = Join-Path $alien 'keep.txt'
    [IO.File]::WriteAllText($alienFile,'untouched')
    Assert-Throws { New-Workspace $alien } 'nonempty unmarked root'
    if ([IO.File]::ReadAllText($alienFile) -cne 'untouched' -or [IO.Directory]::Exists((Join-Path $alien 'config'))) {
        throw 'Rejected root was altered.'
    }
    Assert-Throws { New-Workspace 'relative-name' } 'relative root'
    Assert-Throws { New-Workspace ([IO.Path]::GetPathRoot($fixture)) } 'volume root'
    Assert-Throws { New-Workspace (Join-Path $fixture 'missing-parent/lab') } 'missing parent'
    # Synthetic network/subst/unknown-partition fixture; no real mappings.
    if (Test-GgdpWorkspaceVolumeMetadata -Letter 'Z:' -DriveType 4 -ProviderName '\\server\share' -PartitionCount 0 -SubstOutput '' -NetOutput 'OK Z: \\server\share') { throw 'Network volume accepted.' }
    if (Test-GgdpWorkspaceVolumeMetadata -Letter 'Z:' -DriveType 3 -ProviderName '' -PartitionCount 1 -SubstOutput 'Z:\: => C:\fixture' -NetOutput '') { throw 'Subst mapping accepted.' }
    if (Test-GgdpWorkspaceVolumeMetadata -Letter 'Z:' -DriveType 3 -ProviderName '' -PartitionCount 1 -SubstOutput '' -NetOutput 'OK Z: \\server\share') { throw 'Mapped letter accepted.' }
    if (Test-GgdpWorkspaceVolumeMetadata -Letter 'Z:' -DriveType 3 -ProviderName '' -PartitionCount 0 -SubstOutput '' -NetOutput '') { throw 'Unknown fixed volume accepted.' }
    if (-not (Test-GgdpWorkspaceVolumeMetadata -Letter 'C:' -DriveType 3 -ProviderName '' -PartitionCount 1 -SubstOutput 'Z:\: => C:\fixture' -NetOutput 'OK Y: \\server\share')) { throw 'Local-volume fixture failed.' }
    # The actual creation entry point must reject preflight failures before I/O.
    function Test-GgdpWorkspaceLocalVolume { param([string]$Letter,[int]$TimeoutSeconds) return $false }
    $mappedTarget = Join-Path $fixture 'rejected-volume'
    Assert-Throws { New-Workspace $mappedTarget } 'unverified/mapped volume'
    if ([IO.Directory]::Exists($mappedTarget)) { throw 'Rejected volume received a workspace directory.' }
    # Component discovery sorts exact names; fixture source is never executed.
    $discovery = [IO.Directory]::CreateDirectory((Join-Path $fixture 'components')).FullName
    foreach ($name in @('ENV-09.ps1','ENV-01.ps1','COM-02.ps1','misc.ps1','ENV-02.txt')) {
        [IO.File]::WriteAllText((Join-Path $discovery $name),'throw "Fixture must not execute"')
    }
    $names = @(Get-GgdpComponentFiles -Directory $discovery -Prefix ENV | ForEach-Object { [IO.Path]::GetFileName($_) })
    if (($names -join ',') -cne 'ENV-01.ps1,ENV-09.ps1') { throw 'Component order/filter mismatch.' }
    # git check-ignore uses path patterns; no secrets/files are written here.
    foreach ($ignored in @('config/mount-profile.json','config/private.json','rclone.conf','token.json','cache/private','work/build.bin','dist/release.exe')) {
        & git -C $repo check-ignore -q --no-index -- $ignored
        if ($LASTEXITCODE -ne 0) { throw "Runtime path is not ignored: $ignored" }
    }
    foreach ($tracked in @('config/mount-profile.example.json','config/modules-core.json','config/modules-plus.json','config/upstream-lock.json','reports/env/ENV-09.json','work/.gitkeep')) {
        & git -C $repo check-ignore -q --no-index -- $tracked
        if ($LASTEXITCODE -ne 1) { throw "Required tracked path is ignored: $tracked" }
    }
} finally {
    # Only the verified GUID temp fixture created above, never a user path.
    [IO.Directory]::Delete($fixture,$true)
}
Write-Output 'ENV-09 PASS: trusted facade loading, isolated idempotent workspace and ignore patterns.'
