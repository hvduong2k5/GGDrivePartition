#requires -Version 7.2
# Creates only a dedicated workspace and its known skeleton. Never deletes,
# moves or overwrites anything in an existing directory.
function Test-GgdpWorkspaceDirectory {
    param([Parameter(Mandatory)][string]$Path)
    try {
        $attributes = [IO.File]::GetAttributes($Path)
    } catch [IO.FileNotFoundException] { return $false }
      catch [IO.DirectoryNotFoundException] { return $false }
    if ($attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Workspace path cannot be a reparse point.' }
    if (-not ($attributes -band [IO.FileAttributes]::Directory)) { throw 'Workspace path cannot be a file.' }
    return $true
}

# Query fixed-volume evidence without installing tools or opening user files.
function Invoke-GgdpWorkspaceMappingList {
    param([ValidateSet('subst','net')][string]$Kind, [int]$TimeoutSeconds)
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = [IO.Path]::Combine([Environment]::SystemDirectory, ($Kind + '.exe'))
    if ($Kind -eq 'net') { $psi.ArgumentList.Add('use') }
    $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
    $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
    $p=[Diagnostics.Process]::Start($psi)
    if ($null -eq $p) { throw 'Local-volume mapping query could not start.' }
    try {
        $out=$p.StandardOutput.ReadToEndAsync(); $err=$p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutSeconds*1000)) {
            try { $p.Kill($true) } catch {}
            throw 'Local-volume mapping query timed out.'
        }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out,$err),$TimeoutSeconds*1000) -or $p.ExitCode -ne 0) {
            throw 'Local-volume mapping query failed.'
        }
        return $out.GetAwaiter().GetResult()
    } finally { $p.Dispose() }
}
function Test-GgdpWorkspaceVolumeMetadata {
    param([string]$Letter,[int]$DriveType,[AllowNull()][string]$ProviderName,
          [int]$PartitionCount,[AllowEmptyString()][string]$SubstOutput,[AllowEmptyString()][string]$NetOutput)
    if ($DriveType -ne 3 -or -not [string]::IsNullOrEmpty($ProviderName) -or $PartitionCount -lt 1) { return $false }
    foreach ($m in [regex]::Matches($SubstOutput,'(?m)^[ \t]*([A-Za-z]):\\:\s*=>')) {
        if (($m.Groups[1].Value + ':') -eq $Letter) { return $false }
    }
    foreach ($m in [regex]::Matches($NetOutput,'(?m)(?:^|[ \t])([A-Za-z]):(?=[ \t]|\r?$)')) {
        if (($m.Groups[1].Value + ':') -eq $Letter) { return $false }
    }
    return $true
}
function Test-GgdpWorkspaceLocalVolume {
    param([string]$Letter,[ValidateRange(1,15)][int]$TimeoutSeconds=5)
    if (-not $IsWindows -or $Letter -cnotmatch '\A[A-Za-z]:\z') { return $false }
    try {
        $drive = [IO.DriveInfo]::new($Letter)
        if ($drive.DriveType -ne [IO.DriveType]::Fixed -or -not $drive.IsReady) { return $false }
        $disk = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$Letter'" -Property DeviceID,DriveType,ProviderName -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
        if ($disk.Count -ne 1 -or $disk[0].DeviceID -ne $Letter -or $disk[0].DriveType -ne 3 -or $disk[0].ProviderName) { return $false }
        # Require Windows to associate the logical disk with a disk partition.
        # This conservatively rejects mount-only volumes presenting as "fixed".
        # It does not prove every possible virtual storage backend is local.
        $partitions = @(Get-CimAssociatedInstance -InputObject $disk[0] -Association Win32_LogicalDiskToPartition -ResultClassName Win32_DiskPartition -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
        $subst = Invoke-GgdpWorkspaceMappingList -Kind subst -TimeoutSeconds $TimeoutSeconds
        $net = Invoke-GgdpWorkspaceMappingList -Kind net -TimeoutSeconds $TimeoutSeconds
        return Test-GgdpWorkspaceVolumeMetadata -Letter $Letter -DriveType $disk[0].DriveType -ProviderName $disk[0].ProviderName -PartitionCount $partitions.Count -SubstOutput $subst -NetOutput $net
    } catch { return $false }
}

function New-Workspace {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Root)
    if (-not [IO.Path]::IsPathFullyQualified($Root) -or $Root -cnotmatch '\A[A-Za-z]:[\\/]') {
        throw 'Select a fully qualified local lab directory.'
    }
    $path = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Root))
    $volumeRoot = [IO.Path]::GetPathRoot($path)
    if ([string]::Equals($path,$volumeRoot,[StringComparison]::OrdinalIgnoreCase)) {
        throw 'A volume root cannot be a workspace.'
    }

    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $path.Substring(0,2).ToUpperInvariant())) {
        throw 'Workspace volume is not a verified local fixed partition.'
    }

    # Check every existing ancestor before creating the root. Require an
    # existing local parent so a typo cannot create unrelated ancestor folders.
    $parent = [IO.Directory]::GetParent($path)
    if ($null -eq $parent -or -not (Test-GgdpWorkspaceDirectory $parent.FullName)) {
        throw 'Workspace parent must already exist.'
    }
    $ancestor = $parent
    while ($null -ne $ancestor) {
        if (-not (Test-GgdpWorkspaceDirectory $ancestor.FullName)) { throw 'Missing workspace ancestor.' }
        $ancestor = $ancestor.Parent
    }
    $exists = Test-GgdpWorkspaceDirectory $path
    $marker = [IO.Path]::Combine($path, '.ggdrivepartition-workspace')
    $signature = 'GGDrivePartition dedicated workspace v1'
    $owned = $false
    if ($exists) {
        if ([IO.File]::Exists($marker)) {
            $markerInfo = Get-Item -LiteralPath $marker -Force -ErrorAction Stop
            if (($markerInfo.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $markerInfo.Length -ne $signature.Length) {
                throw 'Invalid workspace marker.'
            }
            $owned = [IO.File]::ReadAllText($marker) -ceq $signature
            if (-not $owned) { throw 'Invalid workspace marker.' }
        } else {
            $children = [IO.Directory]::EnumerateFileSystemEntries($path).GetEnumerator()
            try { if ($children.MoveNext()) { throw 'Refusing to populate a nonempty unmarked directory.' } }
            finally { $children.Dispose() }
        }
    }

    $directories = @(
        'config',
        'scripts',
        'scripts/components',
        'scripts/components/env',
        'scripts/components/com',
        'scripts/components/src',
        'scripts/components/mod',
        'scripts/components/patch',
        'scripts/components/build',
        'scripts/components/auth',
        'scripts/components/mnt',
        'scripts/components/rest',
        'scripts/components/pkg',
        'scripts/components/upd',
        'scripts/components/auto',
        'scripts/components/inst',
        'tests',
        'tests/unit',
        'tests/fixtures',
        'tests/integration',
        'tests/integration/cases',
        'tests/recovery',
        'tests/recovery/cases',
        'tests/performance',
        'tests/performance/cases',
        'tests/performance/tuning',
        'upstream',
        'work',
        'dist',
        'docs',
        'reports',
        'reports/env',
        'reports/com',
        'reports/src',
        'reports/mod',
        'reports/patch',
        'reports/build',
        'reports/auth',
        'reports/mnt',
        'reports/rest',
        'reports/pkg',
        'reports/upd',
        'reports/auto',
        'reports/inst',
        'reports/test',
        'reports/fs',
        'reports/rec',
        'reports/perf',
        'reports/tune',
        'reports/environment'
    )
    # Validate all existing pieces before the first mutation. No deletion on
    # failure; the marker and partial skeleton let an interrupted setup resume.
    foreach ($relative in $directories) {
        $candidate = [IO.Path]::Combine($path, $relative)
        $null = Test-GgdpWorkspaceDirectory $candidate
    }
    [void][IO.Directory]::CreateDirectory($path)
    if (-not $owned) {
        $markerStream = [IO.File]::Open($marker, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $bytes = [Text.Encoding]::ASCII.GetBytes($signature)
            $markerStream.Write($bytes,0,$bytes.Length)
            $markerStream.Flush($true)
        } finally { $markerStream.Dispose() }
    }
    foreach ($relative in $directories) {
        $candidate = [IO.Path]::Combine($path,$relative)
        # Recheck immediately before creation. This is not a security lock
        # against concurrent untrusted rename; only use a private lab parent.
        $null = Test-GgdpWorkspaceDirectory $candidate
        [void][IO.Directory]::CreateDirectory($candidate)
    }
    return $path
}
