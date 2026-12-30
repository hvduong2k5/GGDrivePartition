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

function New-Workspace {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Root)
    if (-not [IO.Path]::IsPathFullyQualified($Root) -or $Root.StartsWith('\\')) {
        throw 'Select a fully qualified local lab directory.'
    }
    $path = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Root))
    $volumeRoot = [IO.Path]::GetPathRoot($path)
    if ([string]::Equals($path,$volumeRoot,[StringComparison]::OrdinalIgnoreCase)) {
        throw 'A volume root cannot be a workspace.'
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
