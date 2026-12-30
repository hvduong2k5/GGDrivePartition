#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live,[string]$LabRoot,[string]$ProtectedRoot,[string]$GoArchivePath,[string]$GoRoot)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($name in @('Format-GoSource','Replace-RegistryImportBlock','Test-PinnedToolchain','Test-OriginalSourceUnchanged','Generate-BackendImportBlock','Generate-CommandImportBlock')) {
    if (-not (Get-Command -Name $name -CommandType Function -ErrorAction SilentlyContinue)) { throw "Facade missing $name." }
}
function Assert-Patch09([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "PATCH-09 assertion failed: $Label" } }
function Expect-Patch09Refusal([scriptblock]$Action) {
    $refused=$false;try {$null=& $Action} catch {$refused=$true}
    Assert-Patch09 $refused 'unsafe fixture refused'
}
function Test-Patch09MemberFixture([string[]]$Names,[bool]$ShouldPass) {
    # Synthetic ZIP only, no execution; verify member selection ambiguity
    # independently from the production exact official archive hash gate.
    $memory=[IO.MemoryStream]::new()
    try {
        $writer=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Create,$true)
        $sample=[Text.Encoding]::ASCII.GetBytes('synthetic non-executable')
        try {
            foreach ($name in $Names) {
                $entry=$writer.CreateEntry($name);$entry.ExternalAttributes=0
                $stream=$entry.Open()
                try {$stream.Write($sample,0,$sample.Length)} finally {$stream.Dispose()}
            }
        } finally {$writer.Dispose()}
        $memory.Position=0
        $reader=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$true)
        try {
            if ($ShouldPass) {
                $member=Get-Patch09ZipMember -Zip $reader -Name 'go/bin/gofmt.exe'
                Assert-Patch09 ($member.Bytes -eq $sample.Length -and $member.SHA256 -ceq [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($sample)).ToLowerInvariant()) 'exact ZIP member digest'
            } else { Expect-Patch09Refusal { Get-Patch09ZipMember -Zip $reader -Name 'go/bin/gofmt.exe' } }
        } finally {$reader.Dispose()}
    } finally {$memory.Dispose()}
}
Test-Patch09MemberFixture -Names @('go/bin/gofmt.exe','go/bin/go.exe') -ShouldPass $true
Test-Patch09MemberFixture -Names @('go/bin/go.exe') -ShouldPass $false
Test-Patch09MemberFixture -Names @('go/bin/GOFMT.exe') -ShouldPass $false
Test-Patch09MemberFixture -Names @('go/bin/gofmt.exe','go/bin/GOFMT.exe') -ShouldPass $false
Test-Patch09MemberFixture -Names @('go/bin/gofmt.exe','go/bin/gofmt.exe') -ShouldPass $false
$sampleBytes=[Text.Encoding]::ASCII.GetBytes('abc')
$memory=[IO.MemoryStream]::new($sampleBytes)
try {
    Assert-Patch09 ((Get-Patch09StreamHash -Stream $memory -ExactBytes 3 -Cap 3) -ceq 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad') 'bounded stream hash'
    $memory.Position=0
    Expect-Patch09Refusal { Get-Patch09StreamHash -Stream $memory -ExactBytes 2 -Cap 2 }
    $memory.Position=0
    Expect-Patch09Refusal { Get-Patch09StreamHash -Stream $memory -ExactBytes 4 -Cap 4 }
} finally {$memory.Dispose()}
if ($IsWindows) {
    $fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-patch09-fixture-'+[guid]::NewGuid().ToString('N')))).FullName
    try {
        $plain=Join-Path $fixture 'plain.bin';$link=Join-Path $fixture 'hardlink.bin'
        [IO.File]::WriteAllBytes($plain,$sampleBytes)
        $native=Get-Patch09NativeType
        # Build the exact allowlisted map applied after Clear() by the child
        # process. Parent variables are not copied; no real tokens are read.
        $child=$native::GetChildEnvironment($fixture)
        $expectedKeys=@('SystemRoot','WINDIR','PATH','HOME','USERPROFILE','APPDATA','LOCALAPPDATA','TEMP','TMP','GOTOOLCHAIN','GOENV','GOWORK','GO111MODULE','GOPROXY','GOSUMDB','GONOPROXY','GONOSUMDB','GOFLAGS','GOTELEMETRY')
        Assert-Patch09 ($child.Count -eq $expectedKeys.Count -and @($child.Keys | Where-Object { $expectedKeys -cnotcontains $_ }).Count -eq 0) 'child environment exact allowlist only'
        $systemDir=[Environment]::SystemDirectory
        Assert-Patch09 ($child['SystemRoot'] -ceq [IO.Path]::GetDirectoryName($systemDir) -and $child['WINDIR'] -ceq $child['SystemRoot'] -and $child['PATH'] -ceq $systemDir) 'child uses native Windows system root/path only'
        foreach ($name in @('HOME','USERPROFILE','APPDATA','LOCALAPPDATA','TEMP','TMP')) { Assert-Patch09 ($child[$name] -ceq $fixture) 'child config/temp paths private lab only' }
        Assert-Patch09 ($child['GOTOOLCHAIN'] -ceq 'local' -and $child['GOENV'] -ceq 'off' -and $child['GOWORK'] -ceq 'off' -and $child['GO111MODULE'] -ceq 'off' -and $child['GOPROXY'] -ceq 'off' -and $child['GOSUMDB'] -ceq 'off') 'child Go policy local/offline'
        foreach ($name in @('GITHUB_TOKEN','GH_TOKEN','HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY','GITHUB_ENV','GITHUB_OUTPUT','ACTIONS_RUNTIME_TOKEN','SSH_AUTH_SOCK','GOROOT')) { Assert-Patch09 (-not $child.ContainsKey($name)) 'no inherited credentials, config or proxy variables' }
        $guard=$native::OpenReadGuard($plain,16)
        try { Assert-Patch09 ($guard.Length -eq 3) 'native exact regular file guard' }
        finally {$guard.Dispose()}
        $null=New-Item -ItemType HardLink -Path $link -Target $plain -ErrorAction Stop
        try { Expect-Patch09Refusal { $native::OpenReadGuard($link,16) } }
        finally { [IO.File]::Delete($link) }
        Assert-Patch09 ((Get-Sha256 -Path $plain) -ceq 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad') 'hardlink fixture unchanged'
    } finally { [IO.Directory]::Delete($fixture,$true) }
}
$manifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$fake=[pscustomobject]@{Id='forged';Status='BLOCKED'}
$denied=Format-GoSource -Path @('untrusted') -Manifest $manifest -PatchEvidence $fake -VerifiedCopy $fake -WorkspaceRoot 'untrusted' -LabRoot 'untrusted' -ProtectedRoots @('untrusted') -GoArchivePath 'untrusted' -GoRoot 'untrusted'
Assert-Patch09 ($denied.Status -ceq 'BLOCKED' -and $denied.Stage -ceq 'input' -and $denied.FormattedCount -eq 0 -and $denied.NoRegistryWrite) 'invalid public scope before filesystem/process'
Write-Output 'FIXTURE PATCH-09 PASS: exact ZIP-member digest, missing/case/duplicate and stream bounds, native hardlink guard, exact cleared-child environment allowlist, invalid public scope. No actual gofmt/toolchain claim from fixtures.'
if (-not $Live) {
    Write-Output 'LIVE SKIP PATCH-09: requires explicitly approved hosted Windows manual disposable Go lab; ordinary fixture CI is not actual acceptance.'
    return
}
# No automatic live run on ordinary PR branches. Reviewed manual workflow
# independently verifies exact branch HEAD before provision and unit invoke.
if (-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or
    $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
    $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_GOFMT_LAB_APPROVED -cne 'true' -or
    $env:GGDP_GOFMT_LAB_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_GOFMT_LAB_BRANCH -cnotmatch '-074(?:-|\z)' -or
    $env:GGDP_GOFMT_LAB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
    [string]::IsNullOrWhiteSpace($LabRoot) -or [string]::IsNullOrWhiteSpace($ProtectedRoot) -or [string]::IsNullOrWhiteSpace($GoArchivePath) -or [string]::IsNullOrWhiteSpace($GoRoot)) {
    throw 'BLOCKED: actual verified formatter needs approved hosted Windows portable Go manual lab.'
}
$workspace=New-Workspace -Root (Join-Path $LabRoot 'workspace')
$canonical=$null;$isolationStatus=$null
Assert-Patch09 (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots @($ProtectedRoot) -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) 'authorized private live lab'
$sentinel=Join-Path $ProtectedRoot 'sentinel.txt'
Assert-Patch09 ([IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'protected fixture sentinel'
# Actual exact executable failure/success fixtures, never a host formatter.
$tools=Get-Patch09VerifiedToolchain -LabRoot $LabRoot -GoArchivePath $GoArchivePath -GoRoot $GoRoot
try {
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    $syntaxError=$encoding.GetBytes("package all"+[char]10+'func {')
    $failure=Invoke-Patch09GofmtBytes -Tools $tools -Bytes $syntaxError -TimeoutSeconds 10
    Assert-Patch09 ($failure.ExitCode -ne 0 -and $failure.StderrBytes -gt 0) 'actual malformed Go source nonzero exit'
    $unformatted=$encoding.GetBytes('package fixture;func x( ){ }')
    $success=Invoke-Patch09GofmtBytes -Tools $tools -Bytes $unformatted -TimeoutSeconds 10
    Assert-Patch09 ($success.ExitCode -eq 0 -and $success.StderrBytes -eq 0 -and $encoding.GetString($success.Stdout) -ceq ("package fixture"+[char]10+[char]10+"func x() {}"+[char]10)) 'actual verified gofmt formats fixture via stdin/stdout'
    Write-Output ("ACTUAL PATCH-09 TOOL CHECKS: go={0}; platform={1}; archiveSHA256={2}; goSHA256={3}; gofmtSHA256={4}; validExit=0; malformedExit={5}" -f $tools.Version,$tools.Platform,$tools.ArchiveSHA256,$tools.GoMember.SHA256,$tools.FormatMember.SHA256,$failure.ExitCode)
} finally { Close-Patch09Toolchain -Tools $tools }

$saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
Assert-Patch09 ($saved.Status -ceq 'PASS') 'upstream lock'
$locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
$snapshot=Join-Path $workspace 'reports/selected-release.json'
$page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
$null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
$url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
$download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
Assert-Patch09 ($download.Status -ceq 'PASS' -and $download.Length -eq $locked['sourceArchiveBytes']) 'official locked source download'
$sourceRoot=Join-Path $workspace "upstream/$tag"
$expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $LabRoot -ProtectedRoots @($ProtectedRoot) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 60
Assert-Patch09 ($expanded.Status -ceq 'PASS' -and $expanded.AuthenticatedDigest -ceq $locked['sha256']) 'actual signed source extraction'
$copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName core -LabRoot $LabRoot -ProtectedRoots @($ProtectedRoot) -VerificationTimeoutSeconds 12 -HelperTimeoutSeconds 60
Write-Output ("ACTUAL PATCH-09 COPY CHECKS: status={0}; stage={1}" -f $copied.Status,$copied.Stage)
Assert-Patch09 ($copied.Status -ceq 'PASS') 'actual pristine source copy'
$backend=Generate-BackendImportBlock -Manifest $manifest;$command=Generate-CommandImportBlock -Manifest $manifest
$workBackend=[IO.Path]::Combine($copied.Destination,'backend','all','all.go')
$workCommand=[IO.Path]::Combine($copied.Destination,'cmd','all','all.go')
$srcBackend=[IO.Path]::Combine($sourceRoot,'backend','all','all.go')
$srcCommand=[IO.Path]::Combine($sourceRoot,'cmd','all','all.go')
$patch=Replace-RegistryImportBlock -Path @($workBackend,$workCommand) -Block @($backend,$command) -Manifest $manifest -WorkspaceRoot $workspace -VerifiedCopy $copied -VerifiedExtraction $expanded -LabRoot $LabRoot -ProtectedRoots @($ProtectedRoot) -VerificationTimeoutSeconds 12 -HelperTimeoutSeconds 60 -ParserTimeoutSeconds 30 -TotalTimeoutSeconds 180
Write-Output ("ACTUAL PATCH-09 PATCH CHECKS: status={0}; stage={1}; published={2}; attempts={3}" -f $patch.Status,$patch.Stage,$patch.PublishedCount,$patch.CommitAttempts)
Assert-Patch09 ($patch.Status -ceq 'PASS' -and $patch.PublishedCount -eq 2 -and $patch.OnlyImportBlocksChanged -and $patch.OriginalUnchanged) 'actual PATCH-08 exact work pair'
$common=@{Manifest=$manifest;PatchEvidence=$patch;VerifiedCopy=$copied;WorkspaceRoot=$workspace;LabRoot=$LabRoot;ProtectedRoots=@($ProtectedRoot);GoArchivePath=$GoArchivePath;GoRoot=$GoRoot}
$before=@(foreach ($registryPath in @($workBackend,$workCommand,$srcBackend,$srcCommand)) { Get-Sha256 -Path $registryPath })
foreach ($paths in @(@($srcBackend,$workCommand),@($sentinel,$workCommand),@($workBackend,$workBackend),@($workBackend))) {
    $blocked=Format-GoSource @common -Path $paths
    Assert-Patch09 ($blocked.Status -ceq 'BLOCKED' -and $blocked.FormattedCount -eq 0 -and $blocked.NoRegistryWrite) 'actual outside/immutable/duplicate/single registry refused'
}
$badCommon=$common.Clone();$badCommon.GoArchivePath=$sentinel
$blocked=Format-GoSource @badCommon -Path @($workBackend,$workCommand)
Assert-Patch09 ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'toolchain' -and $blocked.FormattedCount -eq 0) 'non-official toolchain path refused without fallback'
$savedPath=$env:PATH
$actual=Format-GoSource @common -Path @($workBackend,$workCommand) -VerificationTimeoutSeconds 12 -HelperTimeoutSeconds 60 -ParserTimeoutSeconds 30 -FormatterTimeoutSeconds 10 -TotalTimeoutSeconds 180
Write-Output ("ACTUAL PATCH-09 FORMAT CHECKS: status={0}; stage={1}; count={2}" -f $actual.Status,$actual.Stage,$actual.FormattedCount)
$after=@(foreach ($registryPath in @($workBackend,$workCommand,$srcBackend,$srcCommand)) { Get-Sha256 -Path $registryPath })
Assert-Patch09 ($actual.Status -ceq 'PASS' -and $actual.Stage -ceq 'complete' -and $actual.FormattedCount -eq 2 -and $actual.Files.Count -eq 2 -and
    $actual.ToolchainVersion -ceq '1.27.5' -and $actual.ToolchainPlatform -ceq 'windows/amd64' -and $actual.GoArchiveSHA256 -ceq 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847' -and
    $actual.GofmtSHA256 -cmatch '\A[0-9a-f]{64}\z' -and $actual.SourceCommit -ceq $locked['commit'] -and $actual.AuthenticatedDigest -ceq $locked['sha256'] -and
    $actual.OriginalUnchanged -and $actual.ScopeUnchanged -and $actual.NoRegistryWrite -and $actual.NoBuild -and $actual.DoNotBuild -and
    ($before -join '|') -ceq ($after -join '|') -and $env:PATH -ceq $savedPath -and [IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'actual gofmt exact bytes, whole scope, protected fixture and PATH unchanged'
foreach ($one in $actual.Files) {
    Assert-Patch09 ($one.ExitCode -eq 0 -and $one.StderrBytes -eq 0 -and $one.ByteIdentical -and $one.AstUnchanged -and $one.InputSHA256 -ceq $one.OutputSHA256) 'each exact registry formatter success and semantic AST unchanged'
}
$public=[ordered]@{Id=$actual.Id;Status=$actual.Status;Stage=$actual.Stage;Profile=$actual.Profile;Version=$actual.Version;SourceCommit=$actual.SourceCommit;AuthenticatedDigest=$actual.AuthenticatedDigest
    ToolchainVersion=$actual.ToolchainVersion;ToolchainPlatform=$actual.ToolchainPlatform;GoArchiveSHA256=$actual.GoArchiveSHA256;GoSHA256=$actual.GoSHA256;GofmtSHA256=$actual.GofmtSHA256;GofmtBytes=$actual.GofmtBytes
    Files=$actual.Files;FormattedCount=2;MalformedFixtureExit=$failure.ExitCode;OriginalUnchanged=$true;ScopeUnchanged=$true;NoRegistryWrite=$true;NoBuild=$true;RuntimeVerified=$false;ParentPathUnchanged=$true}
Write-Output ('ACTUAL PATCH-09 PASS: '+(ConvertTo-Json -InputObject $public -Depth 10 -Compress))
