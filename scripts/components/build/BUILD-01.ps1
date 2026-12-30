#requires -Version 7.2
# Build-profile metadata only: no build, installation, subprocess, Go module
# fetch, output deletion, environment mutation or arbitrary flags. BUILD-02
# and BUILD-04 consume the normalized intent separately.
# https://github.com/rclone/rclone/releases
. (Join-Path $PSScriptRoot '../com/COM-13.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
. (Join-Path $PSScriptRoot '../mod/MOD-04.ps1')
. (Join-Path $PSScriptRoot '../mod/MOD-05.ps1')
$script:Build01RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))

function Assert-Build01PathSyntax {
    param([string]$Value)
    if ($Value -cnotmatch '\A[A-Za-z]:[\\/]' -or $Value.Substring(2) -match '[:<>"|?*\p{Cc}]|(^|[\\/])\.\.?([\\/]|$)|~[0-9]+') { throw 'Expected ordinary absolute local build-config path.' }
    foreach ($part in ($Value.Substring(2) -split '[\\/]')) {
        if ($part -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') { throw 'Unsafe local path component.' }
    }
}
function Resolve-Build01Root {
    param([string]$Root)
    if (-not $IsWindows) { throw 'Build profile validation requires a Windows fixed-local workspace.' }
    Assert-Build01PathSyntax -Value $Root
    $full=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Root))
    if ($full -ceq [IO.Path]::GetPathRoot($full) -or
        -not (Test-GgdpWorkspaceLocalVolume -Letter $full.Substring(0,2).ToUpperInvariant())) { throw 'Build-config root must be a non-volume-root local fixed partition.' }
    # Walk from the verified physical volume toward the requested root. Never
    # probe a descendant until its parent has been confirmed as a directory
    # without a reparse point; even a local fixed volume may contain junctions.
    $volumeRoot=[IO.Path]::GetPathRoot($full)
    $currentDirectory=$volumeRoot
    if (-not (Test-GgdpWorkspaceDirectory -Path $currentDirectory)) { throw 'Build-config volume root unavailable.' }
    foreach ($directoryPart in ($full.Substring($volumeRoot.Length) -split '[\\/]')) {
        if ([string]::IsNullOrEmpty($directoryPart)) { throw 'Invalid build-config directory component.' }
        $currentDirectory=[IO.Path]::Combine($currentDirectory,$directoryPart)
        if (-not (Test-GgdpWorkspaceDirectory -Path $currentDirectory)) { throw 'Build-config root or ancestor unavailable.' }
    }
    $provider=$null;$resolvedDrive=$null
    $resolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root,[ref]$provider,[ref]$resolvedDrive)
    if ($null -eq $provider -or $provider.Name -cne 'FileSystem' -or
        [IO.Path]::TrimEndingDirectorySeparator($resolved) -cne $full) { throw 'Build-config root unavailable or aliased.' }
    return $full
}
function Resolve-Build01InputPath {
    param([string]$Root,[ValidateSet('config/build.json','config/upstream-lock.json','config/modules-core.json','config/modules-plus.json','reports/mod/MOD-07.json','reports/mod/MOD-08.json')][string]$Relative)
    $target=[IO.Path]::GetFullPath((Join-Path $Root $Relative))
    if (-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $Root)) { throw 'Build-config input escaped the approved local non-reparse root.' }
    $item=Get-Item -LiteralPath $target -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Expected ordinary local build metadata file.' }
    return $target
}
function Read-Build01ExactJson {
    param([string]$Path,[long]$MaxBytes=65536)
    # Hold a read-share lock during duplicate-key preflight and COM-07 read.
    # COM-07 owns strict UTF-8/schema parsing; JSON DOM additionally detects
    # exact and case-alias duplicate properties before conversion can collapse.
    $stream=$null;$document=$null
    try {
        $stream=[IO.File]::Open($Path,'Open','Read','Read')
        if ($stream.Length -lt 1 -or $stream.Length -gt $MaxBytes) { throw 'Build metadata exceeds byte bound.' }
        $bytes=[byte[]]::new([int]$stream.Length)
        $position=0
        while ($position -lt $bytes.Length) {
            $readCount=$stream.Read($bytes,$position,$bytes.Length-$position)
            if ($readCount -eq 0) { throw 'Unexpected build metadata EOF.' }
            $position+=$readCount
        }
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text=$text.Substring(1) }
        $options=[System.Text.Json.JsonDocumentOptions]::new();$options.MaxDepth=40
        $document=[System.Text.Json.JsonDocument]::Parse([string]$text,$options)
        $pending=[Collections.Generic.Stack[System.Text.Json.JsonElement]]::new()
        $pending.Push($document.RootElement)
        $nodes=0
        while ($pending.Count -gt 0) {
            $element=$pending.Pop();$nodes++
            if ($nodes -gt 30000) { throw 'Build metadata node bound exceeded.' }
            if ($element.ValueKind -eq [System.Text.Json.JsonValueKind]::Object) {
                $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                foreach ($property in $element.EnumerateObject()) {
                    if (-not $seen.Add($property.Name)) { throw 'Duplicate or case-aliased build metadata property.' }
                    $pending.Push($property.Value)
                }
            } elseif ($element.ValueKind -eq [System.Text.Json.JsonValueKind]::Array) {
                foreach ($child in $element.EnumerateArray()) { $pending.Push($child) }
            }
        }
        return ,(Read-JsonFile -Path $Path)
    } catch {
        throw [IO.InvalidDataException]::new('Could not read exact bounded build metadata JSON. No payload disclosed.')
    } finally {
        if ($null -ne $document) { $document.Dispose() }
        if ($null -ne $stream) { $stream.Dispose() }
    }
}
function Assert-Build01ObjectFields {
    param([object]$Record,[string[]]$Required,[string[]]$Allowed)
    if ($Record -isnot [Collections.IDictionary]) { throw 'Build metadata must be a JSON object.' }
    foreach ($keyName in $Required) {
        if (@($Record.Keys) -cnotcontains $keyName) { throw 'Required build metadata field missing.' }
    }
    foreach ($keyName in $Record.Keys) {
        if ($keyName -isnot [string] -or $Allowed -cnotcontains $keyName) { throw 'Unknown or case-aliased build metadata field.' }
    }
}
function Test-Build01Integer {
    param([object]$Value)
    return ($Value -is [int] -or $Value -is [long])
}
function Assert-Build01Lock {
    param([object]$Lock)
    $fields=@('schemaVersion','repository','tag','commit','refObjectSha','sourceArchive','sourceArchiveUrl','sourceArchiveBytes','sha256','checksumSource',
        'signerFingerprint','primaryFingerprint','signatureHashAlgorithm','toolchain','target','evidence')
    Assert-Build01ObjectFields -Record $Lock -Required $fields -Allowed $fields
    if (-not (Test-Build01Integer -Value $Lock.schemaVersion) -or $Lock.schemaVersion -ne 1 -or
        $Lock.repository -cne 'https://github.com/rclone/rclone' -or $Lock.target -cne 'windows/amd64' -or
        $Lock.tag -isnot [string] -or $Lock.tag -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z' -or
        $Lock.commit -isnot [string] -or $Lock.commit -cnotmatch '\A[0-9a-f]{40}\z' -or
        $Lock.refObjectSha -isnot [string] -or $Lock.refObjectSha -cnotmatch '\A[0-9a-f]{40}\z' -or
        $Lock.sha256 -isnot [string] -or $Lock.sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        $Lock.sourceArchive -cne "rclone-$($Lock.tag).tar.gz" -or
        $Lock.sourceArchiveUrl -cne "https://github.com/rclone/rclone/releases/download/$($Lock.tag)/$($Lock.sourceArchive)" -or
        -not (Test-Build01Integer -Value $Lock.sourceArchiveBytes) -or $Lock.sourceArchiveBytes -lt 1 -or $Lock.sourceArchiveBytes -gt 256MB -or
        $Lock.checksumSource -cne "https://downloads.rclone.org/$($Lock.tag)/SHA256SUMS" -or
        $Lock.signerFingerprint -isnot [string] -or $Lock.signerFingerprint -cnotmatch '\A[0-9A-F]{40}\z' -or
        $Lock.primaryFingerprint -isnot [string] -or $Lock.primaryFingerprint -cnotmatch '\A[0-9A-F]{40}\z' -or
        $Lock.signatureHashAlgorithm -isnot [string] -or $Lock.signatureHashAlgorithm -cnotin @('8','9','10','11')) { throw 'Invalid reviewed SRC-11 lock identity.' }
    $toolchainFields=@('requiredGoVersion','goVersion','archive','url','sha256','goToolchain')
    Assert-Build01ObjectFields -Record $Lock.toolchain -Required $toolchainFields -Allowed $toolchainFields
    $chain=$Lock.toolchain
    foreach ($value in @($chain.requiredGoVersion,$chain.goVersion)) {
        if ($value -isnot [string] -or $value -cnotmatch '\A(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z') { throw 'Invalid pinned Go version.' }
    }
    if ([version]$chain.goVersion -lt [version]$chain.requiredGoVersion -or
        $chain.goToolchain -cne 'local' -or $chain.archive -cne "go$($chain.goVersion).windows-amd64.zip" -or
        $chain.url -cne "https://go.dev/dl/$($chain.archive)" -or $chain.sha256 -isnot [string] -or
        $chain.sha256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid pinned Go provenance.' }
    $refs=@('src03','src07','src09','src10','com08')
    Assert-Build01ObjectFields -Record $Lock.evidence -Required $refs -Allowed $refs
    $paths=@{src03='reports/src/SRC-03.json';src07='reports/src/SRC-07.json';src09='reports/src/SRC-09.json';src10='reports/src/SRC-10.json';com08='reports/com/COM-08.json'}
    foreach ($refName in $refs) {
        $linkName=if ($refName -ceq 'com08') {'jobUrl'} else {'runUrl'}
        $refFields=@('report','testedHead',$linkName)
        $record=$Lock.evidence[$refName]
        Assert-Build01ObjectFields -Record $record -Required $refFields -Allowed $refFields
        $linkPattern=if ($refName -ceq 'com08') {'\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*/job/[1-9][0-9]*\z'} else {'\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z'}
        if ($record.report -cne $paths[$refName] -or $record.testedHead -isnot [string] -or
            $record.testedHead -cnotmatch '\A[0-9a-f]{40}\z' -or $record[$linkName] -isnot [string] -or $record[$linkName] -cnotmatch $linkPattern) {
            throw 'Invalid accepted SRC-11 evidence reference.'
        }
    }
}

function Read-BuildProfile {
    <#
    .SYNOPSIS
    Read normalized build intent from exact config/build.json in an existing
    chosen local root (default trusted project checkout). The sibling SRC-11
    lock must agree with the reviewed committed lock. No build is run.
    BUILD-04 owns actual argv construction; BUILD-02 owns process environment.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position=0)][ValidateNotNullOrEmpty()][string]$Path=(Join-Path $script:Build01RepositoryRoot 'config/build.json'),
        [ValidateNotNullOrEmpty()][string]$WorkspaceRoot=$script:Build01RepositoryRoot
    )
    Assert-Build01PathSyntax -Value $Path
    $workspace=Resolve-Build01Root -Root $WorkspaceRoot
    $expectedConfig=[IO.Path]::GetFullPath((Join-Path $workspace 'config/build.json'))
    $provider=$null;$resolvedDrive=$null
    $resolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path,[ref]$provider,[ref]$resolvedDrive)
    if ($null -eq $provider -or $provider.Name -cne 'FileSystem' -or
        [IO.Path]::GetFullPath($Path) -cne $expectedConfig -or $resolved -cne $expectedConfig) { throw 'Use exact workspace config/build.json.' }
    $configPath=Resolve-Build01InputPath -Root $workspace -Relative 'config/build.json'
    $data=Read-Build01ExactJson -Path $configPath
    Assert-Build01ObjectFields -Record $data -Required @('profile','tag','output') -Allowed @('schemaVersion','profile','tag','target','output')
    if (@($data.Keys) -ccontains 'schemaVersion' -and (-not (Test-Build01Integer -Value $data.schemaVersion) -or $data.schemaVersion -ne 1)) { throw 'Unsupported build profile schema.' }
    $profileName=$data.profile
    if ($profileName -isnot [string] -or $profileName -cnotin @('stock','core','plus') -or
        $data.tag -isnot [string] -or $data.tag -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z') { throw 'Invalid build profile or exact stable tag.' }
    $targetName=if (@($data.Keys) -ccontains 'target') {$data.target} else {'windows/amd64'}
    if ($targetName -isnot [string] -or $targetName -cne 'windows/amd64') { throw 'Only Windows amd64 target is supported.' }
    $outputNames=@{stock='dist/rclone-stock.exe';core='dist/rclone-lite-core.exe';plus='dist/rclone-lite-plus.exe'}
    if ($data.output -isnot [string] -or $data.output -cne $outputNames[$profileName]) { throw 'Output must be the exact profile-specific dist executable name.' }

    # Trusted package root is the reviewed checkout, not an arbitrary upstream
    # source tree. Local workspace lock must reproduce the same immutable
    # SRC-11 state (including evidence), not invent a matching-looking hash.
    $repoRoot=if ($workspace -ceq $script:Build01RepositoryRoot) {$workspace} else {Resolve-Build01Root -Root $script:Build01RepositoryRoot}
    $trustedLockPath=Resolve-Build01InputPath -Root $repoRoot -Relative 'config/upstream-lock.json'
    $trustedLock=Read-Build01ExactJson -Path $trustedLockPath
    Assert-Build01Lock -Lock $trustedLock
    $workspaceLockPath=Resolve-Build01InputPath -Root $workspace -Relative 'config/upstream-lock.json'
    $workspaceLock=if ($workspaceLockPath -ceq $trustedLockPath) {$trustedLock} else {Read-Build01ExactJson -Path $workspaceLockPath}
    Assert-Build01Lock -Lock $workspaceLock
    if ($data.tag -cne $trustedLock.tag -or
        (ConvertTo-Json -InputObject $workspaceLock -Depth 20 -Compress) -cne (ConvertTo-Json -InputObject $trustedLock -Depth 20 -Compress)) { throw 'Build profile or workspace lock disagrees with reviewed SRC-11 pin.' }

    # cmount tag is justified by accepted static MOD-07 official extracted
    # registry evidence for the exact same signed archive. Never call this a
    # runtime mount verification or infer eligibility from a name alone.
    $mountProofPath=Resolve-Build01InputPath -Root $repoRoot -Relative 'reports/mod/MOD-07.json'
    $mountProof=Read-Build01ExactJson -Path $mountProofPath -MaxBytes 1MB
    $staticRecord=$mountProof.actualRegistryInventory
    if ($mountProof.id -cne 'MOD-07' -or $mountProof.issue -ne 64 -or $mountProof.status -cne 'PASS' -or
        $mountProof.tested_head -isnot [string] -or $mountProof.tested_head -cnotmatch '\A[0-9a-f]{40}\z' -or
        $mountProof.run_url -isnot [string] -or $mountProof.run_url -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z' -or
        $staticRecord.sha -cne $trustedLock.sha256 -or $staticRecord.mountBuild -cne 'linux' -or
        $staticRecord.cmountBuild -cne 'cmount && ((linux && cgo) || (darwin && cgo) || (freebsd && cgo) || (openbsd && cgo) || windows)' -or
        $staticRecord.runtimeVerified -isnot [bool] -or $staticRecord.runtimeVerified) { throw 'Static cmount tag evidence for pinned source unavailable.' }
    $moduleManifest=$null;$moduleManifestSha=$null
    if ($profileName -cne 'stock') {
        $moduleManifest="config/modules-$profileName.json"
        $manifestPath=Resolve-Build01InputPath -Root $repoRoot -Relative $moduleManifest
        $moduleData=Read-Build01ExactJson -Path $manifestPath
        Assert-Build01ObjectFields -Record $moduleData -Required @('profile','backends','commands') -Allowed @('profile','backends','commands')
        if ($moduleData.profile -cne $profileName -or -not (Test-NoDuplicateModules -Manifest $moduleData) -or -not (Test-RequiredModules -Manifest $moduleData) -or
            $moduleData.backends -isnot [array] -or $moduleData.commands -isnot [array] -or
            $moduleData.backends -cnotcontains 'drive' -or $moduleData.backends -cnotcontains 'local' -or
            $moduleData.commands -cnotcontains 'mount' -or $moduleData.commands -cnotcontains 'cmount' -or $moduleData.commands -cnotcontains 'config') { throw 'Reviewed profile manifest unavailable.' }
        $pathProof=Read-Build01ExactJson -Path (Resolve-Build01InputPath -Root $repoRoot -Relative 'reports/mod/MOD-08.json') -MaxBytes 1MB
        $metadata=$pathProof.actualVerifiedMetadata
        $countField=if ($profileName -ceq 'core') {'coreMatches'} else {'plusMatches'}
        if ($pathProof.id -cne 'MOD-08' -or $pathProof.issue -ne 65 -or $pathProof.status -cne 'PASS' -or
            $metadata.tag -cne $trustedLock.tag -or $metadata.signedSHA256 -cne $trustedLock.sha256 -or
            $metadata.missing -ne 0 -or $metadata.changed -ne 0 -or
            $metadata[$countField] -ne ($moduleData.backends.Count+$moduleData.commands.Count)) { throw 'Selected profile lacks matching accepted module path evidence.' }
        $moduleManifestSha=Get-Sha256 -Path $manifestPath
    }
    $versionSuffix=switch ($profileName) {'stock' {''};'core' {'-lite-core'};'plus' {'-lite-plus'}}
    return [pscustomobject][ordered]@{
        SchemaVersion=1;Profile=$profileName;Tag=$trustedLock.tag;Target='windows/amd64';GOOS='windows';GOARCH='amd64'
        Output=$outputNames[$profileName];OutputFileName=[IO.Path]::GetFileName($outputNames[$profileName])
        Version=$trustedLock.tag;VersionSuffix=$versionSuffix;ModuleManifest=$moduleManifest;ModuleManifestSha256=$moduleManifestSha
        UpstreamCommit=$trustedLock.commit;SourceArchiveSha256=$trustedLock.sha256;PinnedGoVersion=$trustedLock.toolchain.goVersion
        BuildIntent=[pscustomobject]@{TrimPath=$true;ModuleMode='vendor';Tags=[string[]]@('cmount');GoToolchain='local';CmountStaticEvidence=$mountProof.run_url}
        Lock=$trustedLock;RuntimeVerified=$false;BuildExecuted=$false
    }
}
