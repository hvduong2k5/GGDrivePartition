#requires -Version 7.2
[CmdletBinding()] param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if (-not $IsWindows) { throw 'BUILD-01 requires a Windows local workspace for real config path validation.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/build.ps1')
foreach ($command in @('Read-BuildProfile','Read-JsonFile','Get-Sha256','Test-PathWithinWorkspace','Test-GgdpWorkspaceLocalVolume','Test-GgdpWorkspaceDirectory')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Build facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Rejected([scriptblock]$Action,[string]$Label) {
    $threw=$false
    try { $null=& $Action } catch {$threw=$true}
    Assert-Case $threw $Label
}
function Write-FixtureConfig([string]$Path,[object]$Record) {
    [IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Record -Depth 20),[Text.UTF8Encoding]::new($false))
}
$trustedLockPath=Join-Path $repo 'config/upstream-lock.json'
$trustedLockText=[IO.File]::ReadAllText($trustedLockPath)
$trustedLock=Read-JsonFile -Path $trustedLockPath
$lockHashBefore=Get-Sha256 -Path $trustedLockPath
$root=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('build01-'+[Guid]::NewGuid().ToString('N')))).FullName
$junction=$null
try {
    $configDir=[IO.Directory]::CreateDirectory((Join-Path $root 'config')).FullName
    $fixturePath=Join-Path $configDir 'build.json'
    $fixtureLock=Join-Path $configDir 'upstream-lock.json'
    [IO.File]::WriteAllText($fixtureLock,$trustedLockText,[Text.UTF8Encoding]::new($false))

    # Valid fixture profiles use the actual accepted immutable lock; synthetic
    # config changes are never presented as actual binary or toolchain tests.
    $stock=[ordered]@{schemaVersion=1;profile='stock';tag=$trustedLock.tag;output='dist/rclone-stock.exe'}
    Write-FixtureConfig -Path $fixturePath -Record $stock
    $actualStock=Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root
    Assert-Case ($actualStock.Profile -ceq 'stock' -and $actualStock.Target -ceq 'windows/amd64' -and
        $actualStock.GOOS -ceq 'windows' -and $actualStock.GOARCH -ceq 'amd64' -and $actualStock.OutputFileName -ceq 'rclone-stock.exe' -and
        $null -eq $actualStock.ModuleManifest -and $actualStock.VersionSuffix -ceq '') 'stock and omitted target default'
    Assert-Case ($actualStock.BuildIntent.TrimPath -and $actualStock.BuildIntent.ModuleMode -ceq 'vendor' -and
        ($actualStock.BuildIntent.Tags -join ',') -ceq 'cmount' -and $actualStock.BuildIntent.GoToolchain -ceq 'local') 'deterministic build intent'

    $coreRecord=[ordered]@{schemaVersion=1;profile='core';tag=$trustedLock.tag;target='windows/amd64';output='dist/rclone-lite-core.exe'}
    Write-FixtureConfig -Path $fixturePath -Record $coreRecord
    $actualCore=Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root
    Assert-Case ($actualCore.Profile -ceq 'core' -and $actualCore.Output -ceq 'dist/rclone-lite-core.exe' -and
        $actualCore.VersionSuffix -ceq '-lite-core' -and $actualCore.ModuleManifest -ceq 'config/modules-core.json' -and
        $actualCore.ModuleManifestSha256 -cmatch '\A[0-9a-f]{64}\z') 'Core fixed output and reviewed manifest'
    $plusRecord=[ordered]@{schemaVersion=1;profile='plus';tag=$trustedLock.tag;target='windows/amd64';output='dist/rclone-lite-plus.exe'}
    Write-FixtureConfig -Path $fixturePath -Record $plusRecord
    $actualPlus=Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root
    Assert-Case ($actualPlus.Profile -ceq 'plus' -and $actualPlus.Output -ceq 'dist/rclone-lite-plus.exe' -and
        $actualPlus.VersionSuffix -ceq '-lite-plus' -and $actualPlus.ModuleManifest -ceq 'config/modules-plus.json' -and
        $actualPlus.ModuleManifestSha256 -cmatch '\A[0-9a-f]{64}\z') 'Plus fixed output and reviewed manifest'
    foreach ($normalized in @($actualStock,$actualCore,$actualPlus)) {
        Assert-Case ($normalized.UpstreamCommit -ceq $trustedLock.commit -and $normalized.SourceArchiveSha256 -ceq $trustedLock.sha256 -and
            $normalized.PinnedGoVersion -ceq $trustedLock.toolchain.goVersion -and -not $normalized.RuntimeVerified -and -not $normalized.BuildExecuted) 'all profiles share exact immutable lock; no build/runtime claim'
    }
    foreach ($badProfile in @('Core','test','../core','plus --tags evil')) {
        $bad=[ordered]@{profile=$badProfile;tag=$trustedLock.tag;output='dist/rclone-lite-plus.exe'}
        Write-FixtureConfig -Path $fixturePath -Record $bad
        Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'reject invalid profile'
    }
    foreach ($badTarget in @('linux/amd64','windows/arm64','Windows/amd64',$null,64)) {
        $bad=[ordered]@{profile='plus';tag=$trustedLock.tag;target=$badTarget;output='dist/rclone-lite-plus.exe'}
        Write-FixtureConfig -Path $fixturePath -Record $bad
        Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'reject unsupported target'
    }
    foreach ($badOutput in @('dist/rclone-lite-core.exe','../escape.exe','C:\unapproved.exe','dist/rclone-lite-plus.exe;evil')) {
        $bad=[ordered]@{profile='plus';tag=$trustedLock.tag;output=$badOutput}
        Write-FixtureConfig -Path $fixturePath -Record $bad
        Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'reject non-exact output'
    }
    foreach ($badTag in @('latest','v1.76.1-beta','v9.9.9','V1.76.1')) {
        $bad=[ordered]@{profile='plus';tag=$badTag;output='dist/rclone-lite-plus.exe'}
        Write-FixtureConfig -Path $fixturePath -Record $bad
        Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'reject unpinned or unstable version'
    }
    $bad=[ordered]@{profile='plus';tag=$trustedLock.tag;output='dist/rclone-lite-plus.exe';extraFlags=@('-toolexec','bad')}
    Write-FixtureConfig -Path $fixturePath -Record $bad
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'no arbitrary build arguments'
    $bad=[ordered]@{profile='plus';tag=$trustedLock.tag;output='dist/rclone-lite-plus.exe';schemaVersion='1'}
    Write-FixtureConfig -Path $fixturePath -Record $bad
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'schema version must be actual integer'
    [IO.File]::WriteAllText($fixturePath,'{"profile":"plus","profile":"stock","tag":"v1.76.1","output":"dist/rclone-stock.exe"}')
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'exact duplicate JSON key'
    [IO.File]::WriteAllText($fixturePath,'{"profile":"plus","Profile":"stock","tag":"v1.76.1","output":"dist/rclone-stock.exe"}')
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'case-aliased JSON key'
    [IO.File]::WriteAllText($fixturePath,'{"profile":')
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'malformed JSON'
    Write-FixtureConfig -Path $fixturePath -Record ([ordered]@{profile='plus';tag=$trustedLock.tag})
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'missing output field'
    Write-FixtureConfig -Path $fixturePath -Record $plusRecord

    # Valid-looking but different source pin cannot substitute reviewed lock.
    $badLock=ConvertFrom-Json -InputObject $trustedLockText -AsHashtable
    $badLock.commit='a'*40
    Write-FixtureConfig -Path $fixtureLock -Record $badLock
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'reject changed lock commit'
    $badLock=ConvertFrom-Json -InputObject $trustedLockText -AsHashtable
    $badLock.toolchain.goToolchain='auto'
    Write-FixtureConfig -Path $fixtureLock -Record $badLock
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'reject auto toolchain switching'
    $badLock=ConvertFrom-Json -InputObject $trustedLockText -AsHashtable
    $badLock.Remove('evidence')
    Write-FixtureConfig -Path $fixtureLock -Record $badLock
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'reject missing accepted provenance'
    [IO.File]::Delete($fixtureLock)
    Assert-Rejected { Read-BuildProfile -Path $fixturePath -WorkspaceRoot $root } 'missing local SRC-11 lock'
    [IO.File]::WriteAllText($fixtureLock,$trustedLockText)
    Assert-Rejected { Read-BuildProfile -Path 'relative\config\build.json' -WorkspaceRoot $root } 'relative path rejected'
    Assert-Rejected { Read-BuildProfile -Path '\\example.invalid\share\config\build.json' -WorkspaceRoot $root } 'UNC rejected before remote query'
    $outside=[IO.Directory]::CreateDirectory((Join-Path $root 'sibling config')).FullName
    [IO.File]::WriteAllText((Join-Path $outside 'build.json'),'protected fixture')
    $linkRoot=[IO.Directory]::CreateDirectory((Join-Path $root 'linked root')).FullName
    $junction=Join-Path $linkRoot 'config'
    $null=New-Item -ItemType Junction -Path $junction -Target $outside -ErrorAction Stop
    Assert-Rejected { Read-BuildProfile -Path (Join-Path $junction 'build.json') -WorkspaceRoot $linkRoot } 'reparse config rejected'
    Assert-Case ([IO.File]::ReadAllText((Join-Path $outside 'build.json')) -ceq 'protected fixture') 'protected fixture unchanged'
    [IO.Directory]::Delete($junction);$junction=$null
    # Use a target with otherwise valid profile and lock so failure must arise
    # from the root or ancestor junction, not malformed metadata.
    $aliasTarget=[IO.Directory]::CreateDirectory((Join-Path $root 'root alias target')).FullName
    $aliasChild=[IO.Directory]::CreateDirectory((Join-Path $aliasTarget 'child')).FullName
    foreach ($ordinaryRoot in @($aliasTarget,$aliasChild)) {
        $ordinaryConfig=[IO.Directory]::CreateDirectory((Join-Path $ordinaryRoot 'config')).FullName
        Write-FixtureConfig -Path (Join-Path $ordinaryConfig 'build.json') -Record $plusRecord
        [IO.File]::WriteAllText((Join-Path $ordinaryConfig 'upstream-lock.json'),$trustedLockText)
    }
    $junction=Join-Path $root 'root alias'
    $null=New-Item -ItemType Junction -Path $junction -Target $aliasTarget -ErrorAction Stop
    Assert-Rejected { Read-BuildProfile -Path (Join-Path $junction 'config/build.json') -WorkspaceRoot $junction } 'root junction rejected before descendant access'
    $aliasedChild=Join-Path $junction 'child'
    Assert-Rejected { Read-BuildProfile -Path (Join-Path $aliasedChild 'config/build.json') -WorkspaceRoot $aliasedChild } 'ancestor junction rejected before descendant access'
    [IO.Directory]::Delete($junction);$junction=$null
    Assert-Case (-not [IO.Directory]::Exists((Join-Path $root 'dist')) -and (Get-Sha256 -Path $trustedLockPath) -ceq $lockHashBefore) 'no build outputs or trusted lock modification'
    Write-Output 'BUILD-01 FIXTURES PASS: schema, exact profiles, pinned lock equality, forbidden flags/targets/output and path guard; no build.'
} finally {
    if ($junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    [IO.Directory]::Delete($root,$true)
}

# Actual accepted tracked build configuration read through the public facade.
# This is proof of deterministic metadata only, not binary/toolchain runtime.
$actual=Read-BuildProfile
Assert-Case ($actual.Profile -ceq 'plus' -and $actual.Tag -ceq $trustedLock.tag -and $actual.Target -ceq 'windows/amd64' -and
    $actual.Output -ceq 'dist/rclone-lite-plus.exe' -and $actual.UpstreamCommit -ceq $trustedLock.commit -and
    $actual.SourceArchiveSha256 -ceq $trustedLock.sha256 -and $actual.PinnedGoVersion -ceq $trustedLock.toolchain.goVersion -and
    -not $actual.BuildExecuted -and -not $actual.RuntimeVerified) 'actual tracked build profile and accepted SRC-11 provenance'
Write-Output ("ACTUAL BUILD-01 PASS: profile={0}; tag={1}; target={2}; output={3}; sourceCommit={4}; sourceSHA256={5}; pinnedGo={6}; cmount=static-only; no build or runtime" -f $actual.Profile,$actual.Tag,$actual.Target,$actual.Output,$actual.UpstreamCommit,$actual.SourceArchiveSha256,$actual.PinnedGoVersion)
'PASS BUILD-01: normalized metadata and reviewed source pin only.'
