#requires -Version 7.2
# MOD-06 verified extraction consumer. A trusted caller must pass the actual,
# fresh successful Expand-SourceArchive receipt from its owned, immutable lab;
# this function is not an independent signature/tree verification primitive.
# Never go list/build/test the upstream repository. Read-GoPackageDeclaration
# and Read-RegistryImports are accepted readers; the latter runs only its own
# trusted standard-library parser helper (not upstream source code).
# https://github.com/rclone/rclone/blob/v1.76.1/backend/all/all.go

function Get-Mod06BackendInventory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Source,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [ValidateRange(1,120)][int]$TimeoutSeconds=80
    )
    # This scanner is pure read-only and independently fixture-testable. The
    # public Find-UpstreamBackendPackages wrapper adds verified extraction provenance.
    if (-not [IO.Path]::IsPathFullyQualified($Source) -or
        -not (Test-PathWithinWorkspace -Path $Source -WorkspaceRoot $WorkspaceRoot)) {
        throw [ArgumentException]::new('Source must be an existing, verified workspace descendant.')
    }
    $sourceRoot=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Source))
    if (-not [IO.Directory]::Exists($sourceRoot)) { throw [IO.DirectoryNotFoundException]::new('Source directory unavailable.') }
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $backendRoot=Join-Path $sourceRoot 'backend'
    $modulePath=Join-Path $sourceRoot 'go.mod'
    $registryPath=Join-Path $backendRoot 'all/all.go'
    foreach ($safePath in @($backendRoot,$modulePath,$registryPath)) {
        if (-not (Test-PathWithinWorkspace -Path $safePath -WorkspaceRoot $sourceRoot)) { throw 'Unsafe source anchor.' }
    }
    $moduleItem=Get-Item -LiteralPath $modulePath -ErrorAction Stop
    if ($moduleItem -isnot [IO.FileInfo] -or $moduleItem.Length -gt 1MB) { throw 'Expected bounded Rclone go.mod.' }
    $reader=[IO.BinaryReader]::new([IO.File]::OpenRead($moduleItem.FullName))
    try { $moduleBytes=$reader.ReadBytes(1MB+1) } finally { $reader.Dispose() }
    if ($moduleBytes.Length -gt 1MB) { throw 'Source go.mod exceeds limit.' }
    $moduleText=[Text.UTF8Encoding]::new($false,$true).GetString($moduleBytes)
    if ($moduleText -cnotmatch '(?m)^\s*module[ \t]+github\.com/rclone/rclone[ \t]*(?:\r)?$') { throw 'Source module is not Rclone.' }
    if (-not [IO.Directory]::Exists($backendRoot) -or -not [IO.File]::Exists($registryPath)) { throw 'Expected backend registry is missing.' }

    $registryPkg=Read-GoPackageDeclaration -Path $registryPath
    $left=[int][Math]::Floor($TimeoutSeconds-$timer.Elapsed.TotalSeconds)
    if ($left -lt 1) { throw 'Backend inventory deadline exceeded.' }
    $parsed=Read-RegistryImports -Path $registryPath -TimeoutSeconds ([Math]::Min(60,$left))
    if ($registryPkg -cne 'all' -or $parsed.Package -cne 'all' -or $parsed.OtherDeclCount -ne 0 -or
        $parsed.ImportDeclCount -lt 1 -or @($parsed.Imports).Count -lt 1) { throw 'Unexpected backend registry structure.' }
    $registered=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $registeredFolded=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $prefix='github.com/rclone/rclone/backend/'
    foreach ($entry in $parsed.Imports) {
        if ($entry.Alias -cne '_' -or $entry.Path -cnotmatch '\Agithub\.com/rclone/rclone/backend/[A-Za-z0-9_-]+(?:/[A-Za-z0-9_.-]+)*\z') { throw 'Unexpected backend registry import.' }
        $relative=$entry.Path.Substring($prefix.Length)
        if ($relative -match '(?:^|/)\.{1,2}(?:/|$)' -or $relative -ceq 'all' -or
            -not $registered.Add($relative) -or -not $registeredFolded.Add($relative)) {
            throw 'Ambiguous or duplicate backend registry import.'
        }
    }

    $todo=[Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    $todo.Push([IO.DirectoryInfo]::new($backendRoot))
    $knownPaths=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $inventory=[Collections.Generic.SortedDictionary[string,object]]::new([StringComparer]::Ordinal)
    $directoryCount=0; $entryCount=0; $goCount=0; $totalGoBytes=0L
    while ($todo.Count -gt 0) {
        if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Backend inventory deadline exceeded.' }
        $currentDir=$todo.Pop()
        $directoryCount++
        if ($directoryCount -gt 1500 -or ($currentDir.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe or overlarge backend directory tree.' }
        $relativeDir=[IO.Path]::GetRelativePath($backendRoot,$currentDir.FullName).Replace('\','/')
        $packageNames=[Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
        $goFiles=[Collections.Generic.SortedSet[string]]::new([StringComparer]::Ordinal)
        foreach ($child in $currentDir.EnumerateFileSystemInfos()) {
            $entryCount++
            if ($entryCount -gt 30000 -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Backend inventory entry/time limit exceeded.' }
            if (-not $knownPaths.Add($child.FullName) -or ($child.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Backend tree has a reparse point or case-colliding path.' }
            if ($child -is [IO.DirectoryInfo]) {
                # Follow Go package discovery convention: no hidden, underscore,
                # vendor or testdata subtrees. Links still rejected before skip.
                if ($child.Name -cnotmatch '^[._]' -and $child.Name -cnotin @('testdata','vendor')) { $todo.Push($child) }
                continue
            }
            if ($child -isnot [IO.FileInfo] -or -not $child.Name.EndsWith('.go',[StringComparison]::Ordinal) -or
                $child.Name.EndsWith('_test.go',[StringComparison]::Ordinal) -or $child.Name -cmatch '^[._]') { continue }
            $goCount++; $totalGoBytes += $child.Length
            if ($goCount -gt 10000 -or $totalGoBytes -gt 512MB -or $child.Length -gt 4MB) { throw 'Backend Go source scan exceeds byte/file budget.' }
            $packageName=Read-GoPackageDeclaration -Path $child.FullName
            [void]$packageNames.Add($packageName)
            [void]$goFiles.Add([IO.Path]::GetRelativePath($sourceRoot,$child.FullName).Replace('\','/'))
        }
        if ($goFiles.Count -gt 0) {
            if ($relativeDir -ceq '.') { $relativeDir='' }
            $importPath=if ($relativeDir) {$prefix+$relativeDir} else {$prefix.TrimEnd('/')}
            $role=if ($relativeDir -ceq 'all') {'registry'} elseif ($registered.Contains($relativeDir)) {'backend'} else {'helper-or-unregistered'}
            $inventory.Add($relativeDir,[pscustomobject]@{
                RelativePath=if ($relativeDir) {"backend/$relativeDir"} else {'backend'}
                ImportPath=$importPath
                PackageNames=[string[]]@($packageNames)
                GoFiles=[string[]]@($goFiles)
                RegistryImported=$registered.Contains($relativeDir)
                Role=$role
            })
        }
    }
    foreach ($imported in $registered) {
        if (-not $inventory.ContainsKey($imported) -or @($inventory[$imported].PackageNames | Where-Object {$_ -cne 'main'}).Count -eq 0) {
            throw 'Registry import lacks an existing non-test Go package.'
        }
    }
    foreach ($required in @('drive','local','crypt','union')) {
        if (-not $registered.Contains($required) -or -not $inventory.ContainsKey($required) -or
            $inventory[$required].PackageNames -cnotcontains $required) {
            throw "Expected exact registered backend '$required' is missing or mismatched."
        }
    }
    if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Backend inventory deadline exceeded.' }
    [string[]]$registryNames=@($registered)
    [Array]::Sort($registryNames,[StringComparer]::Ordinal)
    return [pscustomobject]@{
        RegistryPath='backend/all/all.go'
        RegistryImports=$registryNames
        Packages=[object[]]@($inventory.Values)
        CoreBackends=[string[]]@('drive','local')
        OptionalPlusBackends=[string[]]@('crypt','union')
        GoFileCount=$goCount
        DirectoryCount=$directoryCount
        SourceReadOnly=$true
    }
}

function Find-UpstreamBackendPackages {
    <#
    .SYNOPSIS
    Inspect the actual freshly extracted official source returned by SRC-08.
    No upstream build, source generation, or modifications. Load the accepted
    scripts/env.ps1 and scripts/prepare.ps1 facades before calling this function.
    .PARAMETER VerifiedExtraction
    The actual in-process receipt from Expand-SourceArchive, not hand-written
    metadata or unverified checkout. It carries the authenticated archive SHA.
    This consumer validates receipt and path, rehashes the archive and requires
    the owned workspace. The caller must keep its source and archive immutable;
    receipt shape and the owner marker are not themselves cryptographic proof
    against an adversary that can rewrite the whole workspace.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Source,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [Parameter(Mandatory)][AllowNull()][object]$VerifiedExtraction,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(1,120)][int]$TimeoutSeconds=60
    )
    $timer=[Diagnostics.Stopwatch]::StartNew()
    if (-not $IsWindows) { throw [PlatformNotSupportedException]::new('Verified source scan requires the Windows extraction lab.') }
    if ($null -eq $VerifiedExtraction -or $VerifiedExtraction -is [array]) { throw 'Missing SRC-08 extraction receipt.' }
    $fields=@('Id','Status','Stage','Diagnostic','Reason','Version','Archive','Destination','AuthenticatedDigest','Files','Directories','Bytes')
    foreach ($keyName in $fields) {
        if (@($VerifiedExtraction.PSObject.Properties.Name) -cnotcontains $keyName) { throw 'Incomplete SRC-08 extraction receipt.' }
    }
    if ($VerifiedExtraction.Id -cne 'SRC-08' -or $VerifiedExtraction.Status -cne 'PASS' -or
        $VerifiedExtraction.Stage -cne 'complete' -or $null -ne $VerifiedExtraction.Diagnostic -or $null -ne $VerifiedExtraction.Reason -or
        $VerifiedExtraction.Version -isnot [string] -or $VerifiedExtraction.Version -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z' -or
        $VerifiedExtraction.Archive -cne "rclone-$($VerifiedExtraction.Version).tar.gz" -or
        $VerifiedExtraction.AuthenticatedDigest -isnot [string] -or $VerifiedExtraction.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z') {
        throw [IO.InvalidDataException]::new('SRC-08 receipt is not an authenticated ordinary-source extraction PASS.')
    }
    foreach ($keyName in @('Files','Directories','Bytes')) {
        $value=$VerifiedExtraction.$keyName
        if (($value -isnot [int] -and $value -isnot [long]) -or $value -lt 1) { throw 'Invalid SRC-08 extraction counts.' }
    }
    if ($VerifiedExtraction.Files -gt 50000 -or $VerifiedExtraction.Directories -gt 50000 -or $VerifiedExtraction.Bytes -gt 512MB) { throw 'SRC-08 receipt exceeds extraction bounds.' }
    if (-not [IO.Path]::IsPathFullyQualified($WorkspaceRoot) -or -not [IO.Path]::IsPathFullyQualified($Source)) { throw 'Expected canonical owned workspace paths.' }
    $workspaceCanonical=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($WorkspaceRoot))
    $canonicalSource=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Source))
    $expectedSource=[IO.Path]::Combine($workspaceCanonical,'upstream',[string]$VerifiedExtraction.Version)
    if ($canonicalSource -cne $expectedSource -or $VerifiedExtraction.Destination -cne $expectedSource) { throw 'Source does not match the verified extraction destination.' }
    $verifiedWorkspace=$null; $isolationStatus=$null
    if (-not (Test-WorkspaceIsolation -Workspace $workspaceCanonical -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$verifiedWorkspace) -Status ([ref]$isolationStatus)) -or
        $verifiedWorkspace -cne $workspaceCanonical -or $isolationStatus -cne 'Isolated') { throw 'Workspace isolation preflight did not pass.' }
    if (-not (Test-PathWithinWorkspace -Path $canonicalSource -WorkspaceRoot $workspaceCanonical)) { throw 'Source path is unsafe after local workspace preflight.' }
    $markerPath=Join-Path $workspaceCanonical '.ggdrivepartition-workspace'
    $markerText='GGDrivePartition dedicated workspace v1'
    if (-not (Test-PathWithinWorkspace -Path $markerPath -WorkspaceRoot $workspaceCanonical)) { throw 'Workspace marker is unsafe.' }
    $markerItem=Get-Item -LiteralPath $markerPath -Force -ErrorAction Stop
    if ($markerItem -isnot [IO.FileInfo] -or $markerItem.Length -ne $markerText.Length -or [IO.File]::ReadAllText($markerPath) -cne $markerText) { throw 'Workspace owner marker mismatch.' }
    $archivePath=[IO.Path]::Combine($workspaceCanonical,'upstream','downloads',[string]$VerifiedExtraction.Archive)
    if (-not (Test-PathWithinWorkspace -Path $archivePath -WorkspaceRoot $workspaceCanonical)) { throw 'Source archive path is unsafe.' }
    $archiveItem=Get-Item -LiteralPath $archivePath -ErrorAction Stop
    if ($archiveItem -isnot [IO.FileInfo] -or $archiveItem.Length -lt 1 -or $archiveItem.Length -gt 256MB) { throw 'Source archive size is invalid.' }
    if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Backend inventory deadline exceeded.' }
    $digest=Get-Sha256 -Path $archivePath
    if ($digest -cne $VerifiedExtraction.AuthenticatedDigest) { throw 'Archive no longer matches the authenticated extraction digest.' }
    $registryPath=Join-Path $canonicalSource 'backend/all/all.go'
    if (-not (Test-PathWithinWorkspace -Path $registryPath -WorkspaceRoot $canonicalSource)) { throw 'Unsafe registry path.' }
    $before=Get-Sha256 -Path $registryPath
    $remaining=[int][Math]::Floor($TimeoutSeconds-$timer.Elapsed.TotalSeconds)
    if ($remaining -lt 1) { throw 'Backend inventory deadline exceeded.' }
    $result=Get-Mod06BackendInventory -Source $canonicalSource -WorkspaceRoot $workspaceCanonical -TimeoutSeconds $remaining
    $after=Get-Sha256 -Path $registryPath
    if ($after -cne $before -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Backend registry changed or inventory deadline exceeded.' }
    $result | Add-Member -NotePropertyName Version -NotePropertyValue ([string]$VerifiedExtraction.Version)
    $result | Add-Member -NotePropertyName AuthenticatedDigest -NotePropertyValue $digest
    $result | Add-Member -NotePropertyName RegistrySha256 -NotePropertyValue $after
    $result | Add-Member -NotePropertyName ExtractedFileCount -NotePropertyValue ([long]$VerifiedExtraction.Files)
    $result | Add-Member -NotePropertyName ExtractedDirectoryCount -NotePropertyValue ([long]$VerifiedExtraction.Directories)
    $result | Add-Member -NotePropertyName Archive -NotePropertyValue ([string]$VerifiedExtraction.Archive)
    return $result
}
