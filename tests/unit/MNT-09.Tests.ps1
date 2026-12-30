#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'MNT-09 assertion failed' } }
if (-not $IsWindows) { throw 'BLOCKED: MNT-09 actual fixture requires Windows.' }

$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp MNT09-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $selected=[IO.Directory]::CreateDirectory((Join-Path $fixture 'selected')).FullName
    $cache=[IO.Directory]::CreateDirectory((Join-Path $selected 'cache directory')).FullName
    $otherCache=[IO.Directory]::CreateDirectory((Join-Path $selected 'different cache')).FullName
    $configDir=[IO.Directory]::CreateDirectory((Join-Path $fixture 'configs')).FullName
    $config=Join-Path $configDir 'fixture.conf'
    $otherConfig=Join-Path $configDir 'another.conf'
    [IO.File]::WriteAllText($config,'synthetic')
    [IO.File]::WriteAllText($otherConfig,'synthetic')
    $p=Read-MountProfile (Join-Path $repo 'config/mount-profile.example.json')
    $p.remote='fixture-drive:folder with spaces'
    $p.config=$config
    $p.cacheDir=$cache
    $p.letter=if($cache.Substring(0,2) -ieq 'X:'){'Y:'}else{'X:'}
    $status=$null

    # Real Windows read-only MNT04 checks and bounded CIM process discovery on the isolated runner.
    $rows=@(Get-Mnt09MountProcesses -TimeoutSeconds 5)
    if ($rows.Count -ne 0) { throw 'BLOCKED: runner has a pre-existing rclone process; nothing stopped.' }
    Assert (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status))
    Assert ($status -ceq 'Clear')
    Write-Output 'PASS: actual Windows process inventory and accepted mount facade preflight on disposable paths'

    # Keep later fixture cases bounded: actual local/cache preflight already passed above.
    # Only the known fixture path may use this isolated test double.
    $script:fixtureCache=$cache
    $script:fixtureRoot=$selected
    function Test-CacheDirectory {
        param($Path,$Profile,$WorkspaceRoot,$TimeoutSeconds,[ref]$CanonicalPath)
        if ($Path -cne $script:fixtureCache -or $WorkspaceRoot -cne $script:fixtureRoot) { return $false }
        $CanonicalPath.Value=$script:fixtureCache
        return $true
    }
    $script:rows=@()
    function Get-Mnt09MountProcesses { param([int]$TimeoutSeconds) $script:rows }
    $lock=Join-Path $cache '.ggdp-mount-lock.json'
    $proc=Get-Process -Id $PID
    try {
        $data=[ordered]@{schemaVersion=1;pid=$PID;startedAtUtc=$proc.StartTime.ToUniversalTime().ToString('o');remote=$p.remote;config=$config;cacheDir=$cache}
        [IO.File]::WriteAllText($lock,(ConvertTo-Json $data))
        Assert (-not (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status)))
        Assert ($status -ceq 'LockAmbiguous' -and -not $proc.HasExited -and [IO.File]::Exists($lock))
        $data.remote='other-remote:'
        [IO.File]::WriteAllText($lock,(ConvertTo-Json $data))
        Assert (-not (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status)))
        Assert ($status -ceq 'LockConflict')
        $data.remote=$p.remote
        $data.pid=[int]::MaxValue
        [IO.File]::WriteAllText($lock,(ConvertTo-Json $data))
        Assert (-not (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status)))
        Assert ($status -cin @('LockUnverified','LockAmbiguous'))
        [IO.File]::WriteAllText($lock,'invalid-json')
        Assert (-not (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status)))
        Assert ($status -ceq 'LockAmbiguous' -and [IO.File]::ReadAllText($lock) -ceq 'invalid-json')
    } finally {
        $proc.Dispose()
        [IO.File]::Delete($lock)
    }
    Write-Output 'PASS: real disposable process PID, identity conflict, stale/unverified and corrupt lock all block without deleting lock or stopping process'
    [void](New-Item -ItemType Junction -Path $lock -Target $configDir -ErrorAction Stop)
    try {
        Assert (-not (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status)))
        Assert ($status -ceq 'LockAmbiguous' -and [IO.File]::Exists($config))
    } finally { [IO.Directory]::Delete($lock,$false) }
    Write-Output 'PASS: actual Windows junction lock refused without following target'

    $otherLetter=if($p.letter -ceq 'Z:'){'W:'}else{'Z:'}
    # Synthetic command lines only; no rclone/WinFsp process launched. Actual shell32 parser is used.
    $script:rows=@([pscustomobject]@{CommandLine=('"C:\fixture path\rclone-lite.exe" mount "unrelated:other" {0} --config "{1}" "--cache-dir={2}" --vfs-cache-mode full' -f $otherLetter,$otherConfig,$cache)})
    Assert (-not (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status)))
    Assert ($status -ceq 'Duplicate')
    $script:rows=@([pscustomobject]@{CommandLine=('"C:\fixture path\rclone-lite.exe" mount "fixture-drive:different folder" {0} "--config={1}" --cache-dir "{2}"' -f $otherLetter,$config,$otherCache)})
    Assert (-not (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status)))
    Assert ($status -ceq 'Duplicate')
    $script:rows=@([pscustomobject]@{CommandLine=('"C:\fixture path\rclone-lite.exe" mount "unrelated:other" {0} --config "{1}" --cache-dir "{2}"' -f $otherLetter,$otherConfig,$otherCache)})
    Assert (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status))
    Assert ($status -ceq 'Clear')
    Write-Output 'PASS: quoted Windows arguments, same cache or same config/remote blocked; independent verified paths clear'

    foreach ($line in @($null,'rclone.exe mount fixture-drive: Z:',('rclone.exe mount other: Z: --config "{0}" --config "{1}" --cache-dir "{2}"' -f $config,$otherConfig,$otherCache),'rclone.exe copy fixture-drive: other:')) {
        $script:rows=@([pscustomobject]@{CommandLine=$line})
        Assert (-not (Test-ExistingMountProcess -Profile $p -WorkspaceRoot $selected -Status ([ref]$status)))
        Assert ($status -ceq 'Ambiguous')
    }
    Assert ([IO.File]::ReadAllText($config) -ceq 'synthetic' -and [IO.File]::ReadAllText($otherConfig) -ceq 'synthetic')
    Write-Output 'PASS: missing/unreadable/duplicate flags and unfamiliar invocations fail closed'
} finally { [IO.Directory]::Delete($fixture,$true) }
