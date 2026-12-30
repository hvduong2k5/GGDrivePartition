#requires -Version 7.2
# Verified source scan. Publish only after SRC-08 accepted and tested.
# Internal scanner observes the verified, immutable extracted tree; no upstream
# code runs. PATCH-04 invokes its accepted standalone Go AST helper against
# input bytes with network/toolchain downloads disabled, never builds Rclone.
function Get-Mod07BoundedRegistry {
    param([string]$Path,[Diagnostics.Stopwatch]$Clock,[int]$TotalTimeoutSeconds)
    $remaining=[int][Math]::Floor($TotalTimeoutSeconds-$Clock.Elapsed.TotalSeconds)
    if ($remaining -lt 1) { throw 'Command inventory timed out.' }
    Read-RegistryImports -Path $Path -TimeoutSeconds ([Math]::Min(60,$remaining))
}
function Get-Mod07MountComparison {
    param([string]$Root,[string]$WorkspaceRoot,[Diagnostics.Stopwatch]$Clock,[int]$TotalTimeoutSeconds)
    $comparisonPaths=@('cmd/mount/mount.go','cmd/cmount/mount.go')
    $details=[ordered]@{}
    foreach ($relative in $comparisonPaths) {
        $file=Join-Path $Root $relative
        if (-not (Test-PathWithinWorkspace -Path $file -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe mount comparison path.' }
        $info=Get-Item -LiteralPath $file -ErrorAction Stop
        if ($info -isnot [IO.FileInfo] -or $info.Length -gt 4MB) { throw 'Invalid mount comparison file.' }
        $parsed=Get-Mod07BoundedRegistry -Path $file -Clock $Clock -TotalTimeoutSeconds $TotalTimeoutSeconds
        $constraints=@($parsed.Comments | Where-Object { $_.Text -cmatch '\A//go:build ' } | ForEach-Object { $_.Text.TrimEnd([char[]]@(13,10)).Substring(11) })
        if ($constraints.Count -ne 1) { throw 'BLOCKED: mount build constraint missing or changed.' }
        $details[$relative]=[pscustomobject]@{
            Package=$parsed.Package
            BuildConstraint=$constraints[0]
            Imports=@($parsed.Imports | ForEach-Object { $_.Path })
            # Static, pinned source observation. No Go toolchain target selection or build.
            Sha256=Get-Sha256 -Path $file
        }
    }
    $mount=$details['cmd/mount/mount.go']
    $cmount=$details['cmd/cmount/mount.go']
    $expectedCmount='cmount && ((linux && cgo) || (darwin && cgo) || (freebsd && cgo) || (openbsd && cgo) || windows)'
    if ($mount.Package -cne 'mount' -or $cmount.Package -cne 'cmount' -or $mount.BuildConstraint -cne 'linux' -or
        $cmount.BuildConstraint -cne $expectedCmount -or $cmount.Imports -cnotcontains 'github.com/winfsp/cgofuse/fuse') {
        throw 'BLOCKED: pinned mount/cmount Windows source relationship changed.'
    }
    # Confirm exact pinned initialization pattern in the bounded source bytes.
    # This is a source observation, not a substitute for Windows binary tests.
    $mountCode=[IO.File]::ReadAllText((Join-Path $Root 'cmd/mount/mount.go'),[Text.UTF8Encoding]::new($false,$true))
    $cmountCode=[IO.File]::ReadAllText((Join-Path $Root 'cmd/cmount/mount.go'),[Text.UTF8Encoding]::new($false,$true))
    if ($mountCode -cnotmatch '(?m)^\s*mountlib\.NewMountCommand\("mount", false, mount\)\s*$' -or
        $cmountCode -cnotmatch '(?m)^\s*cmountOnly := runtime\.GOOS != "linux"' -or
        $cmountCode -cnotmatch '(?m)^\s*name = "mount"\s*$' -or
        $cmountCode -cnotmatch '(?m)^\s*cmd\.Aliases = append\(cmd\.Aliases, "cmount"\)\s*$') {
        throw 'BLOCKED: mount registration source pattern changed.'
    }
    [pscustomobject]@{
        Mount=$mount
        Cmount=$cmount
        MountEligibleOnWindows=$false
        CmountEligibleWithWindowsCmountTag=$true
        ObservedWindowsPrimaryCommand='mount'
        ObservedWindowsAlias='cmount'
        RuntimeVerified=$false
    }
}
function Get-Mod07CommandInventory {
    param([string]$Source,[string]$WorkspaceRoot,[int]$TimeoutSeconds=90)
    if (-not [IO.Path]::IsPathFullyQualified($Source) -or -not (Test-PathWithinWorkspace -Path $Source -WorkspaceRoot $WorkspaceRoot)) {
        throw 'Command scan requires an extracted source directory strictly inside the selected lab.'
    }
    $sourceRoot=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Source))
    if (-not [IO.Directory]::Exists($sourceRoot)) { throw 'Extracted source directory unavailable.' }
    $cmdRoot=Join-Path $sourceRoot 'cmd'
    $registryPath=Join-Path $cmdRoot 'all/all.go'
    foreach ($itemPath in @($cmdRoot,$registryPath)) {
        if (-not (Test-PathWithinWorkspace -Path $itemPath -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe command registry path.' }
    }
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $parsed=Get-Mod07BoundedRegistry -Path $registryPath -Clock $timer -TotalTimeoutSeconds $TimeoutSeconds
    if ($parsed.Package -cne 'all' -or $parsed.ImportDeclCount -ne 1 -or $parsed.OtherDeclCount -ne 0 -or $parsed.Imports.Count -lt 1 -or $parsed.Imports.Count -gt 256) {
        throw 'Command registry shape changed.'
    }
    $registrySet=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $registryPaths=[Collections.Generic.List[string]]::new()
    foreach ($entry in $parsed.Imports) {
        if ($entry.Alias -cne '_' -or $entry.Path -cnotmatch '\Agithub\.com/rclone/rclone/(cmd(?:/[a-z0-9][a-z0-9_-]*)*)\z') {
            throw 'Unexpected public command registry import.'
        }
        $relative=$Matches[1]
        if (-not $registrySet.Add($relative)) { throw 'Duplicate command registry import.' }
        $registryPaths.Add($relative)
    }
    foreach ($required in @('cmd','cmd/mount','cmd/cmount')) {
        if (-not $registrySet.Contains($required)) { throw 'Required root or mount registry import missing.' }
    }
    $visited=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $packages=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $pending=[Collections.Generic.Stack[string]]::new()
    $pending.Push($cmdRoot)
    $entryCount=0; $directoryCount=0; $goFileCount=0; $totalBytes=[long]0
    while ($pending.Count -gt 0) {
        if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Command inventory timed out.' }
        $directory=$pending.Pop()
        if (-not (Test-PathWithinWorkspace -Path $directory -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe command directory.' }
        $relativeDir=[IO.Path]::GetRelativePath($sourceRoot,$directory).Replace('\','/')
        if (-not $visited.Add($relativeDir)) { throw 'Command path case collision.' }
        $directoryCount++
        if ($directoryCount -gt 1024) { throw 'Command directory limit exceeded.' }
        $fileNames=[Collections.Generic.List[string]]::new()
        $packageNames=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($entryPath in [IO.Directory]::EnumerateFileSystemEntries($directory)) {
            $entryCount++
            if ($entryCount -gt 10000 -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Command inventory limit exceeded.' }
            $attributes=[IO.File]::GetAttributes($entryPath)
            if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Linked command path refused.' }
            $entryName=[IO.Path]::GetFileName($entryPath)
            if ($entryName.StartsWith('.') -or $entryName.StartsWith('_') -or $entryName -cin @('testdata','vendor')) { continue }
            if (($attributes -band [IO.FileAttributes]::Directory) -ne 0) { $pending.Push($entryPath); continue }
            if (-not $entryName.EndsWith('.go',[StringComparison]::Ordinal) -or $entryName.EndsWith('_test.go',[StringComparison]::Ordinal)) { continue }
            if (-not (Test-PathWithinWorkspace -Path $entryPath -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe command file.' }
            $length=([IO.FileInfo]::new($entryPath)).Length
            if ($length -gt 4MB) { throw 'Command Go file too large.' }
            $totalBytes+=$length
            $goFileCount++
            if ($goFileCount -gt 4096 -or $totalBytes -gt 64MB) { throw 'Command Go byte/file cap exceeded.' }
            [void]$packageNames.Add((Read-GoPackageDeclaration -Path $entryPath))
            $fileNames.Add([IO.Path]::GetRelativePath($sourceRoot,$entryPath).Replace('\','/'))
        }
        if ($fileNames.Count -gt 0) {
            [string[]]$files=$fileNames.ToArray()
            [string[]]$names=@($packageNames)
            [Array]::Sort($files,[StringComparer]::Ordinal)
            [Array]::Sort($names,[StringComparer]::Ordinal)
            $registered=$registrySet.Contains($relativeDir)
            $role=if($relativeDir -ceq 'cmd/all'){'registry'}elseif($relativeDir -ceq 'cmd'){'command-root'}elseif($registered){'command'}else{'helper-or-unregistered'}
            $packages.Add($relativeDir,[pscustomobject]@{ RelativePath=$relativeDir; ImportPath="github.com/rclone/rclone/$relativeDir"; PackageNames=$names; GoFiles=$files; RegistryImported=$registered; Role=$role })
        }
    }
    foreach ($registryRelative in $registryPaths) {
        if (-not $packages.ContainsKey($registryRelative)) { throw 'Registry import has no matching Go package path.' }
    }
    [string[]]$orderedPaths=@($packages.Keys)
    [Array]::Sort($orderedPaths,[StringComparer]::Ordinal)
    [string[]]$orderedRegistry=$registryPaths.ToArray()
    [Array]::Sort($orderedRegistry,[StringComparer]::Ordinal)
    $mountComparison=Get-Mod07MountComparison -Root $sourceRoot -WorkspaceRoot $WorkspaceRoot -Clock $timer -TotalTimeoutSeconds $TimeoutSeconds
    if ($timer.Elapsed.TotalSeconds -gt $TimeoutSeconds) { throw 'Command inventory timed out.' }
    [pscustomobject]@{
        RegistryPath='cmd/all/all.go'; RegistryImports=$orderedRegistry
        Packages=@($orderedPaths | ForEach-Object { $packages[$_] })
        WindowsMount=$mountComparison
        GoFileCount=$goFileCount; DirectoryCount=$directoryCount
    }
}
function Find-UpstreamCommandPackages {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Source,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][object]$VerifiedExtraction,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(15,120)][int]$TimeoutSeconds=90
    )
    # Use the direct result of fresh Expand-SourceArchive in the caller-owned
    # isolated lab, with no intervening source mutation; a marker or copied
    # result is not independent authentication of an arbitrary source tree.
    if (-not $IsWindows -or $VerifiedExtraction -isnot [pscustomobject]) { throw 'Verified Windows extraction result required.' }
    foreach ($key in @('Id','Status','Stage','Diagnostic','Reason','Version','Archive','Destination','AuthenticatedDigest','Files','Directories','Bytes')) {
        if (@($VerifiedExtraction.PSObject.Properties.Name) -cnotcontains $key) { throw 'Incomplete verified extraction result.' }
    }
    if ($VerifiedExtraction.Id -cne 'SRC-08' -or $VerifiedExtraction.Status -cne 'PASS' -or $VerifiedExtraction.Stage -cne 'complete' -or
        $null -ne $VerifiedExtraction.Diagnostic -or $null -ne $VerifiedExtraction.Reason -or
        $VerifiedExtraction.Version -isnot [string] -or $VerifiedExtraction.Version -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z' -or
        $VerifiedExtraction.Archive -cne ('rclone-' + $VerifiedExtraction.Version + '.tar.gz') -or
        $VerifiedExtraction.AuthenticatedDigest -isnot [string] -or $VerifiedExtraction.AuthenticatedDigest -cnotmatch '\A[0-9a-fA-F]{64}\z') {
        throw 'Source extraction is not freshly authenticated and complete.'
    }
    foreach ($key in @('Files','Directories','Bytes')) {
        $value=$VerifiedExtraction.$key
        if (($value -isnot [int] -and $value -isnot [long]) -or $value -lt 1) { throw 'Invalid extraction counts.' }
    }
    if ($VerifiedExtraction.Files -gt 50000 -or $VerifiedExtraction.Bytes -gt 512MB) { throw 'Verified extraction exceeds accepted cap.' }

    # Entry point requires accepted env facade before prepare facade. Recheck
    # lab isolation and exact canonical destination rather than trusting paths in
    # the report alone. Only read metadata of protected roots.
    $canonical=$null; $isolationStatus=$null
    if (-not (Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus))) {
        throw 'BLOCKED: verified workspace isolation unavailable.'
    }
    $expected=[IO.Path]::Combine($canonical,'upstream',$VerifiedExtraction.Version)
    if ($VerifiedExtraction.Destination -isnot [string] -or $VerifiedExtraction.Destination -cne $expected -or $Source -cne $expected -or
        -not (Test-PathWithinWorkspace -Path $Source -WorkspaceRoot $canonical)) {
        throw 'Verified extraction does not match exact selected upstream destination.'
    }
    $archivePath=[IO.Path]::Combine($canonical,'upstream','downloads',$VerifiedExtraction.Archive)
    if (-not (Test-PathWithinWorkspace -Path $archivePath -WorkspaceRoot $canonical)) { throw 'Unsafe authenticated archive path.' }
    $archiveInfo=Get-Item -LiteralPath $archivePath -ErrorAction Stop
    if ($archiveInfo -isnot [IO.FileInfo] -or $archiveInfo.Length -lt 1 -or $archiveInfo.Length -gt 256MB -or
        (Get-Sha256 -Path $archivePath) -cne $VerifiedExtraction.AuthenticatedDigest.ToLowerInvariant()) {
        throw 'Signed source archive digest no longer matches extraction result.'
    }
    $goMod=Join-Path $Source 'go.mod'
    if (-not (Test-PathWithinWorkspace -Path $goMod -WorkspaceRoot $canonical)) { throw 'Unsafe module file.' }
    $goInfo=Get-Item -LiteralPath $goMod -ErrorAction Stop
    if ($goInfo -isnot [IO.FileInfo] -or $goInfo.Length -gt 256KB -or
        [IO.File]::ReadAllText($goMod,[Text.UTF8Encoding]::new($false,$true)) -cnotmatch '(?m)^module github\.com/rclone/rclone\s*$') { throw 'Unexpected source module.' }
    $inventory=Get-Mod07CommandInventory -Source $Source -WorkspaceRoot $canonical -TimeoutSeconds $TimeoutSeconds
    $inventory | Add-Member -NotePropertyName Version -NotePropertyValue $VerifiedExtraction.Version
    $inventory | Add-Member -NotePropertyName AuthenticatedDigest -NotePropertyValue ($VerifiedExtraction.AuthenticatedDigest.ToLowerInvariant())
    return $inventory
}
