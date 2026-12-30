#requires -Version 7.2
# Locate only exact, unchanged backend/all/all.go in a fresh SRC-12 work copy.
# The private lab caller must exclude concurrent writers and renames.
# Official reviewed reference: https://github.com/rclone/rclone/blob/v1.76.1/backend/all/all.go
. (Join-Path $PSScriptRoot '../src/SRC-12.ps1')
. (Join-Path $PSScriptRoot 'PATCH-03.ps1')
. (Join-Path $PSScriptRoot '../com/COM-09.ps1')

function Assert-Patch01Deadline {
    param([Diagnostics.Stopwatch]$Timer,[int]$TimeoutSeconds)
    if ($Timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Backend registry location deadline exceeded.' }
}
function Get-Patch01ExactChild {
    param([string]$Directory,[string]$Name,[bool]$RequireDirectory,[Diagnostics.Stopwatch]$Timer,[int]$TimeoutSeconds)
    # Parent is an already verified ordinary directory. Do not follow a
    # guessed case-insensitive path; enumerate bounded direct entries only.
    $found=$null;$count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Directory)) {
        $count++
        if ($count -gt 4096) { throw 'Registry parent entry bound exceeded.' }
        Assert-Patch01Deadline -Timer $Timer -TimeoutSeconds $TimeoutSeconds
        $entryName=[IO.Path]::GetFileName($entry)
        if ($entryName -ieq $Name) {
            if ($null -ne $found -or $entryName -cne $Name) { throw 'Registry path is ambiguous or has changed casing.' }
            $found=$entry
        }
    }
    if ($null -eq $found) { throw 'Exact upstream registry path missing; refresh reviewed pin instead of guessing.' }
    $attributes=[IO.File]::GetAttributes($found)
    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -or
        ([bool]($attributes -band [IO.FileAttributes]::Directory) -ne $RequireDirectory)) { throw 'Registry path is not an ordinary expected entry.' }
    return $found
}
function Get-Patch01RegistryObservation {
    param([string]$Root,[string]$ExpectedDigest,[Diagnostics.Stopwatch]$Timer,[int]$TimeoutSeconds)
    # Internal structural helper called only after root scope verification;
    # tests may use small isolated fixtures with their own expected digest.
    $backendRoot=Get-Patch01ExactChild -Directory $Root -Name 'backend' -RequireDirectory $true -Timer $Timer -TimeoutSeconds $TimeoutSeconds
    $registryRoot=Get-Patch01ExactChild -Directory $backendRoot -Name 'all' -RequireDirectory $true -Timer $Timer -TimeoutSeconds $TimeoutSeconds
    $registryPath=Get-Patch01ExactChild -Directory $registryRoot -Name 'all.go' -RequireDirectory $false -Timer $Timer -TimeoutSeconds $TimeoutSeconds
    $count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($registryRoot)) {
        $count++
        if ($count -gt 4096) { throw 'Registry directory entry bound exceeded.' }
        Assert-Patch01Deadline -Timer $Timer -TimeoutSeconds $TimeoutSeconds
        if ([IO.Path]::GetExtension($entry) -ieq '.go' -and $entry -cne $registryPath) { throw 'Registry structure has an additional Go file; review upstream before proceeding.' }
    }
    $item=Get-Item -LiteralPath $registryPath -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $item.Length -lt 1 -or $item.Length -gt 4MB -or $item.LinkType) { throw 'Registry must be a bounded ordinary single-link Go source file.' }
    # Share reads only so ordinary concurrent writes cannot change bytes
    # between package declaration and SHA checks. Caller owns private lab.
    $stream=[IO.File]::Open($registryPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
        if ($stream.Length -ne $item.Length) { throw 'Registry length changed.' }
        $digest=Get-Sha256 -Path $registryPath
        if ($digest -cne $ExpectedDigest) { throw 'Registry digest differs from reviewed upstream source.' }
        if ((Read-GoPackageDeclaration -Path $registryPath) -cne 'all') { throw 'Registry package declaration changed.' }
        Assert-Patch01Deadline -Timer $Timer -TimeoutSeconds $TimeoutSeconds
        return [pscustomobject]@{Path=$registryPath;RegistrySha256=$digest;Bytes=$stream.Length;PackageName='all'}
    } finally { $stream.Dispose() }
}
function Locate-BackendRegistry {
    <#
    .SYNOPSIS
    Read-only location of pristine backend registry inside an authenticated
    private SRC-12 work copy. Returns the exact path and provenance.
    Refuses changed layouts/bytes rather than guessing. A receipt belongs to
    the immediately preceding successful copy; it is not an authorization
    token against someone who can rewrite the entire lab. No patch occurs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Source,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [Parameter(Mandatory)][AllowNull()][object]$VerifiedCopy,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(1,60)][int]$TimeoutSeconds=30
    )
    $timer=[Diagnostics.Stopwatch]::StartNew()
    if (-not $IsWindows) { throw 'Verified registry location requires Windows fixed-local lab.' }
    if ($null -eq $VerifiedCopy -or $VerifiedCopy -is [array]) { throw 'Fresh SRC-12 copy receipt required.' }
    $fields=@('Id','Status','Stage','Reason','Profile','Version','Archive','Commit','AuthenticatedDigest','Source','Destination','Files','Directories','Bytes',
        'ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','DestinationContentHash',
        'SourceBeforeMetadataHash','SourceAfterMetadataHash','DestinationMetadataHash')
    foreach ($keyName in $fields) {
        if (@($VerifiedCopy.PSObject.Properties.Name) -cnotcontains $keyName) { throw 'Incomplete SRC-12 copy receipt.' }
    }
    if ($VerifiedCopy.Id -cne 'SRC-12' -or $VerifiedCopy.Status -cne 'PASS' -or $VerifiedCopy.Stage -cne 'complete' -or
        $null -ne $VerifiedCopy.Reason -or $VerifiedCopy.Profile -isnot [string] -or $VerifiedCopy.Profile -cnotin @('core','plus') -or
        $VerifiedCopy.Version -isnot [string] -or $VerifiedCopy.Version -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z' -or
        $VerifiedCopy.Archive -cne "rclone-$($VerifiedCopy.Version).tar.gz" -or
        $VerifiedCopy.Commit -isnot [string] -or $VerifiedCopy.Commit -cnotmatch '\A[0-9a-f]{40}\z' -or
        $VerifiedCopy.AuthenticatedDigest -isnot [string] -or $VerifiedCopy.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z') { throw 'SRC-12 receipt is not a successful authenticated ordinary-source copy.' }
    foreach ($keyName in @('Files','Directories','Bytes')) {
        $value=$VerifiedCopy.$keyName
        if (($value -isnot [int] -and $value -isnot [long]) -or $value -lt 1) { throw 'Invalid SRC-12 copy counts.' }
    }
    if ($VerifiedCopy.Files -gt 50000 -or $VerifiedCopy.Directories -gt 50000 -or $VerifiedCopy.Bytes -gt 512MB) { throw 'SRC-12 copy counts exceed safe bounds.' }
    $contentFields=@('ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','DestinationContentHash')
    $metadataFields=@('SourceBeforeMetadataHash','SourceAfterMetadataHash','DestinationMetadataHash')
    foreach ($keyName in ($contentFields+$metadataFields)) {
        if ($VerifiedCopy.$keyName -isnot [string] -or $VerifiedCopy.$keyName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid SRC-12 manifest receipt.' }
    }
    if (@($contentFields | ForEach-Object {$VerifiedCopy.$_} | Select-Object -Unique).Count -ne 1 -or
        @($metadataFields | ForEach-Object {$VerifiedCopy.$_} | Select-Object -Unique).Count -ne 1) { throw 'SRC-12 before/after/reference/copy manifest mismatch.' }

    # Pure lexical checks before any path metadata, including no UNC, ADS,
    # provider aliases, traversal, reserved or 8.3 names.
    $workspace=ConvertTo-Src05LocalPath -RawPath $WorkspaceRoot
    $canonicalSource=ConvertTo-Src05LocalPath -RawPath $Source
    $original=[IO.Path]::Combine($workspace,'upstream',[string]$VerifiedCopy.Version)
    $expectedWork=[IO.Path]::Combine($workspace,'work',[string]$VerifiedCopy.Profile,[string]$VerifiedCopy.Version)
    if ($canonicalSource -cne $expectedWork -or $VerifiedCopy.Source -cne $original -or $VerifiedCopy.Destination -cne $expectedWork) { throw 'Input must be the exact fresh work-copy path, never upstream or unrelated source.' }
    $verifiedWorkspace=$null;$isolationStatus=$null
    if (-not (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$verifiedWorkspace) -Status ([ref]$isolationStatus)) -or
        $verifiedWorkspace -cne $workspace -or $isolationStatus -cne 'Isolated') { throw 'Dedicated local workspace isolation did not pass.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($workspace))
    $workRoot=Get-Patch01ExactChild -Directory $workspace -Name 'work' -RequireDirectory $true -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $profileRoot=Get-Patch01ExactChild -Directory $workRoot -Name $VerifiedCopy.Profile -RequireDirectory $true -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $workCopy=Get-Patch01ExactChild -Directory $profileRoot -Name $VerifiedCopy.Version -RequireDirectory $true -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $upstreamRoot=Get-Patch01ExactChild -Directory $workspace -Name 'upstream' -RequireDirectory $true -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $pristineCopy=Get-Patch01ExactChild -Directory $upstreamRoot -Name $VerifiedCopy.Version -RequireDirectory $true -Timer $timer -TimeoutSeconds $TimeoutSeconds
    if ($workCopy -cne $canonicalSource -or $pristineCopy -cne $original) { throw 'Work or upstream directory name changed.' }
    $markerPath=Join-Path $workspace '.ggdrivepartition-workspace'
    if (-not (Test-PathWithinWorkspace -Path $markerPath -WorkspaceRoot $workspace)) { throw 'Unsafe workspace marker.' }
    $marker=Get-Item -LiteralPath $markerPath -Force -ErrorAction Stop
    $markerText='GGDrivePartition dedicated workspace v1'
    if ($marker -isnot [IO.FileInfo] -or $marker.Length -ne $markerText.Length -or [IO.File]::ReadAllText($markerPath) -cne $markerText) { throw 'Workspace marker mismatch.' }
    Assert-Patch01Deadline -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $locked=Get-Src12VerifiedLock -WorkspaceRoot $workspace
    # Exact v1.76.1 registry digest independently verified in accepted MOD-06
    # from signed SRC-08 extraction. On a future upstream release, review and
    # update this pin after the corresponding accepted inventory, never guess.
    if ($locked['tag'] -cne 'v1.76.1' -or $locked['commit'] -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -or
        $locked['sha256'] -cne '94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2' -or
        $VerifiedCopy.Version -cne $locked['tag'] -or $VerifiedCopy.Commit -cne $locked['commit'] -or
        $VerifiedCopy.Archive -cne $locked['sourceArchive'] -or $VerifiedCopy.AuthenticatedDigest -cne $locked['sha256']) { throw 'Copy receipt/lock disagrees with reviewed registry pin.' }
    # Rehash the exact local archive against the accepted signed SHA-256.
    # SRC-12 performed the independent fresh signature verification; this
    # check does not substitute for or repeat that network operation.
    $downloadsRoot=Get-Patch01ExactChild -Directory $upstreamRoot -Name 'downloads' -RequireDirectory $true -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $archivePath=Get-Patch01ExactChild -Directory $downloadsRoot -Name $VerifiedCopy.Archive -RequireDirectory $false -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $archiveItem=Get-Item -LiteralPath $archivePath -Force -ErrorAction Stop
    if ($archiveItem -isnot [IO.FileInfo] -or $archiveItem.Length -ne $locked['sourceArchiveBytes'] -or $archiveItem.Length -lt 1 -or $archiveItem.Length -gt 256MB) { throw 'Locked archive length changed.' }
    if ((Get-Sha256 -Path $archivePath) -cne $locked['sha256']) { throw 'Locked signed archive digest changed.' }
    Assert-Patch01Deadline -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $expectedDigest='e059ee8a99fb77e9a7f8dfbe48a3baf8e2f183c7c81df53877179193a93dfd35'
    $originalRecord=Get-Patch01RegistryObservation -Root $original -ExpectedDigest $expectedDigest -Timer $timer -TimeoutSeconds $TimeoutSeconds
    $workRecord=Get-Patch01RegistryObservation -Root $canonicalSource -ExpectedDigest $expectedDigest -Timer $timer -TimeoutSeconds $TimeoutSeconds
    if ($originalRecord.RegistrySha256 -cne $workRecord.RegistrySha256 -or $originalRecord.Bytes -ne $workRecord.Bytes) { throw 'Work registry no longer matches authenticated original.' }
    if (-not (Test-PathWithinWorkspace -Path $workRecord.Path -WorkspaceRoot $canonicalSource)) { throw 'Registry path escaped work copy.' }
    Assert-Patch01Deadline -Timer $timer -TimeoutSeconds $TimeoutSeconds
    return [pscustomobject]@{Id='PATCH-01';Status='PASS';Stage='complete';Path=$workRecord.Path;RelativePath='backend/all/all.go';
            RegistrySha256=$workRecord.RegistrySha256;Bytes=$workRecord.Bytes;PackageName=$workRecord.PackageName;
            Profile=$VerifiedCopy.Profile;Version=$VerifiedCopy.Version;SourceCommit=$VerifiedCopy.Commit;
            AuthenticatedDigest=$VerifiedCopy.AuthenticatedDigest;NoPatch=$true;Reason=$null}
}
