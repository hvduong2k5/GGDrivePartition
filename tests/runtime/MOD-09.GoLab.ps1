#requires -Version 7.2
[CmdletBinding()] param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
# This script is only the operator-approved GitHub-hosted manual MOD-09 dependency-list lab.
# No MSI, no user PC, no global PATH, no Go build, no auto toolchain download.
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or
    $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
    $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_DEPS_LAB_APPROVED -cne 'true' -or
    $env:GGDP_DEPS_LAB_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
    $env:GGDP_DEPS_LAB_BRANCH -cnotmatch '-078(?:-|\z)' -or $env:GGDP_DEPS_LAB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
    [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne [Runtime.InteropServices.Architecture]::X64) {
    throw 'BLOCKED: only the explicitly approved GitHub-hosted Windows x64 manual batch lab may provision Go.'
}
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
# Independently recheck reviewed local branch+HEAD before loading task code,
# reading dependency reports, downloading or creating a lab.
$actualHead=& git -C $repo rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or ([string]$actualHead).Trim() -cne $env:GGDP_DEPS_LAB_SHA) { throw 'Reviewed task HEAD changed.' }
$actualBranch=& git -C $repo symbolic-ref --short HEAD
if ($LASTEXITCODE -ne 0 -or ([string]$actualBranch).Trim() -cne $env:GGDP_DEPS_LAB_BRANCH) { throw 'Reviewed task branch changed.' }
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
if (!(Test-Mod09Approval)) { throw 'BLOCKED: MOD-09 explicit manual scope mismatch.' }
$required='1.26.0'; $pin='1.27.5'
$assetName='go1.27.5.windows-amd64.zip'
$officialUrl='https://go.dev/dl/go1.27.5.windows-amd64.zip'
$redirectUrl='https://dl.google.com/go/go1.27.5.windows-amd64.zip'
$expectedSha='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847'
# Validate dependency evidence before network or directory creation.
$receiptFile=Get-Item -LiteralPath (Join-Path $repo 'reports/src/SRC-09.json') -Force -ErrorAction Stop
if ($receiptFile -isnot [IO.FileInfo] -or ($receiptFile.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
    $receiptFile.Length -lt 1 -or $receiptFile.Length -gt 1MB) { throw 'BLOCKED: accepted SRC-09 receipt missing or unsafe.' }
$upstreamReport=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($receiptFile.FullName))
$metadata=$upstreamReport.actualUpstreamGoMetadata
if ($upstreamReport.id -cne 'SRC-09' -or $upstreamReport.status -cne 'PASS' -or $metadata.Id -cne 'SRC-09' -or
    $metadata.Status -cne 'PASS' -or $metadata.Stage -cne 'complete' -or $metadata.Reason -ne $null -or
    $metadata.Version -cne 'v1.76.1' -or $metadata.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z' -or
    $metadata.RequiredGoVersion -cne $required -or $metadata.PinnedGoVersion -cne $pin) {
    throw 'BLOCKED: accepted SRC-09 provenance or exact pin mismatch.'
}
# Both dependencies must already be accepted on main before dispatch; the
# coordinator verifies raw issue closure separately. These bounded reports
# are context, not a substitute for fresh actual source/toolchain checks.
foreach ($dep in @(@{Path='reports/src/SRC-10.json';Id='SRC-10';Issue=54},@{Path='reports/patch/PATCH-12.json';Id='PATCH-12';Issue=77})) {
    $reportPath=Join-Path $repo $dep.Path
    $file=Get-Item -LiteralPath $reportPath -Force -ErrorAction Stop
    if ($file -isnot [IO.FileInfo] -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -lt 1 -or $file.Length -gt 1MB) { throw 'Accepted dependency report unavailable.' }
    $accepted=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file.FullName))
    if ($accepted.id -cne $dep.Id -or $accepted.issue -ne $dep.Issue -or $accepted.status -cne 'PASS' -or
        $accepted.tested_head -cnotmatch '\A[0-9a-f]{40}\z' -or $accepted.run_url -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z') { throw 'Dependency actual evidence not accepted.' }
}
$unit=Join-Path $repo 'tests/unit/MOD-09.Tests.ps1'
& $unit  # fixtures first, no live provision yet

$tempParent=ConvertTo-Src05LocalPath -RawPath $env:RUNNER_TEMP
if (!(Test-GgdpWorkspaceLocalVolume -Letter $tempParent.Substring(0,2).ToUpperInvariant())) { throw 'BLOCKED: runner temp is not a verified fixed local partition.' }
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($tempParent))
$labRoot=Join-Path $tempParent ('ggdp-mod09-'+[guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $labRoot) { throw 'BLOCKED: unexpected existing private lab path.' }
[void][IO.Directory]::CreateDirectory($labRoot)
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($labRoot))
$toolRoot=[IO.Directory]::CreateDirectory((Join-Path $labRoot 'toolchain')).FullName
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($toolRoot))
$protectedRoot=Join-Path $tempParent ('ggdp-mod09-protected-'+[guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $protectedRoot) { throw 'Unexpected existing protected fixture path.' }
[void][IO.Directory]::CreateDirectory($protectedRoot)
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($protectedRoot))
[IO.File]::WriteAllText((Join-Path $protectedRoot 'sentinel.txt'),'unchanged')
$evidencePath=Join-Path $labRoot 'MOD-09.GoLab.json'
# Output only this exact bounded evidence file, never the ZIP, toolchain or user files.
if (!$env:GITHUB_OUTPUT) { throw 'BLOCKED: workflow step output unavailable.' }
[IO.File]::AppendAllText($env:GITHUB_OUTPUT,('evidence_path='+$evidencePath+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
$archivePath=Join-Path $toolRoot $assetName
$targetRoot=Join-Path $toolRoot 'extracted'
$proof=[ordered]@{
    Id='MOD-09'; Status='BLOCKED'; Stage='download'; Expected='Verified portable Go 1.27.5 windows/amd64; fresh authenticated stock/Core/Plus metadata-only dependency inventories'; 
    Asset=$assetName; OfficialUrl=$officialUrl; PublishedDigestSource='https://go.dev/dl/'; ExpectedSha256=$expectedSha; ActualSha256=$null; Bytes=$null
    RequiredVersion=$required; PinnedVersion=$pin; SourceDigest=$metadata.AuthenticatedDigest; ActualVersion=$null; Platform=$null
    VerifiedArchive=$false; ExtractedEntries=$null; ExtractedBytes=$null; SelectedVerifiedExecutable=$false; ParentPathRestored=$false
    ProbeToolchain=$null; CanBuild=$false; UnitLiveExit=$null; Head=([string]$actualHead).Trim(); Branch=([string]$actualBranch).Trim(); ExactCheckoutVerified=$true; RunId=$env:GITHUB_RUN_ID
    GoSHA256=$null; GofmtSHA256=$null; GofmtBytes=$null; Profiles=[ordered]@{}; ProfileComparison=$null; OriginalBefore=$null; OriginalAfter=$null; ProtectedSentinelUnchanged=$false; HelperEnvironmentRestored=$false; DependencyFilesValidated=$false; CanonicalPackageLogValidated=$false; CanonicalPackageLogBytes=$null
    NoRcloneBuild=$true; NoRcloneExecution=$true; PrivateRegistryPatchOnly=$true; NoMachineInstall=$true; NoMachinePathChange=$true; Reason=$null
}
$savedPath=$env:Path
$savedHelperEnvironment=[ordered]@{}
$changedPath=$false
try {
    # Fixed URLs only, HTTPS default cert validation, no credentials/cookies,
    # exactly one allowed published redirect, bounded streaming + deadline.
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false; $handler.UseCookies=$false; $handler.UseDefaultCredentials=$false
    $handler.AutomaticDecompression=[Net.DecompressionMethods]::None
    $client=[Net.Http.HttpClient]::new($handler)
    $client.Timeout=[Threading.Timeout]::InfiniteTimeSpan
    $client.DefaultRequestHeaders.UserAgent.ParseAdd('GGDrivePartition-disposable-gofmt-lab/1')
    $deadline=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(180))
    $response=$null; $body=$null; $archiveOut=$null
    try {
        $response=$client.GetAsync([uri]$officialUrl,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$deadline.Token).GetAwaiter().GetResult()
        if ([int]$response.StatusCode -in @(301,302,303,307,308)) {
            if ($null -eq $response.Headers.Location -or !$response.Headers.Location.IsAbsoluteUri -or
                $response.Headers.Location.OriginalString -cne $redirectUrl) { throw 'Unexpected Go download redirect.' }
            $response.Dispose(); $response=$null
            $response=$client.GetAsync([uri]$redirectUrl,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$deadline.Token).GetAwaiter().GetResult()
        }
        if ([int]$response.StatusCode -ne 200 -or $response.Content.Headers.ContentEncoding.Count -ne 0) { throw 'Go download response rejected.' }
        $declared=$response.Content.Headers.ContentLength
        if ($null -ne $declared -and ($declared -lt 1 -or $declared -gt 256MB)) { throw 'Go download exceeds bounded archive size.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($labRoot))
        $archiveOut=[IO.File]::Open($archivePath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $body=$response.Content.ReadAsStreamAsync($deadline.Token).GetAwaiter().GetResult()
        $buffer=[byte[]]::new(65536); [long]$received=0
        while (($readCount=$body.ReadAsync($buffer,0,$buffer.Length,$deadline.Token).GetAwaiter().GetResult()) -gt 0) {
            if ($received+$readCount -gt 256MB) { throw 'Go download exceeded size cap.' }
            [void]$archiveOut.WriteAsync($buffer,0,$readCount,$deadline.Token).GetAwaiter().GetResult()
            $received+=$readCount
        }
        if ($received -ne 79174232 -or ($null -ne $declared -and $received -ne $declared)) { throw 'Go download truncated.' }
        $archiveOut.Flush($true); $proof.Bytes=$received
    } finally {
        if ($null -ne $archiveOut) {$archiveOut.Dispose()}
        if ($null -ne $body) {$body.Dispose()}
        if ($null -ne $response) {$response.Dispose()}
        $deadline.Dispose(); $client.Dispose()
    }

    $proof.Stage='authenticate'
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($labRoot))
    $zipFile=Get-Item -LiteralPath $archivePath -Force
    if ($zipFile -isnot [IO.FileInfo] -or ($zipFile.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $zipFile.Length -ne $proof.Bytes) {
        throw 'Downloaded archive changed or unsafe.'
    }
    $zipStream=[IO.File]::Open($archivePath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $zip=$null
    try {
        $digest=(Get-FileHash -InputStream $zipStream -Algorithm SHA256).Hash.ToLowerInvariant()
        $proof.ActualSha256=$digest
        if ($digest -cne $expectedSha) { throw 'Go ZIP SHA256 did not match the exact official published digest.' }
        $proof.VerifiedArchive=$true
        $zipStream.Position=0
        $proof.Stage='extract'
        # Validate every path/type/collision and total bytes before extraction.
        $zip=[IO.Compression.ZipArchive]::new($zipStream,[IO.Compression.ZipArchiveMode]::Read,$true)
        if ($zip.Entries.Count -lt 1 -or $zip.Entries.Count -gt 50000) { throw 'Go ZIP entry count outside bound.' }
        $kinds=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
        $spellings=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
        $explicit=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $planned=[Collections.Generic.List[object]]::new()
        [long]$totalLength=0
        $extractClock=[Diagnostics.Stopwatch]::StartNew()
        foreach ($entry in $zip.Entries) {
            if ($extractClock.Elapsed.TotalSeconds -gt 150) { throw 'Go ZIP validation deadline.' }
            $raw=$entry.FullName
            if ($raw -cnotmatch '\Ago(?:/[^/\\]+)*/?\z' -or $raw.Length -gt 220) { throw 'Go ZIP contains unsafe/non-go path.' }
            $directory=$raw.EndsWith('/',[StringComparison]::Ordinal)
            $relative=$raw.TrimEnd('/')
            if ($relative -ceq 'go' -and !$directory) { throw 'Go ZIP root must be a directory.' }
            $mode=($entry.ExternalAttributes -shr 16) -band 0xF000
            $dos=$entry.ExternalAttributes -band 0xFFFF
            if (($dos -band 0x440) -ne 0 -or $mode -notin @(0,0x4000,0x8000) -or
                ($mode -eq 0x4000 -and !$directory) -or ($mode -eq 0x8000 -and $directory) -or
                (($dos -band 0x10) -ne 0 -and !$directory)) { throw 'Go ZIP link, device, reparse or incompatible type rejected.' }
            $safe=ConvertTo-Src05LocalPath -RawPath (Join-Path $targetRoot ($relative.Replace('/','\')))
            if (!$safe.StartsWith(($targetRoot+'\'),[StringComparison]::OrdinalIgnoreCase)) { throw 'Go ZIP destination escapes root.' }
            if (!$explicit.Add($relative)) { throw 'Go ZIP duplicate path.' }
            $segments=$relative.Split('/')
            for ($i=0;$i -lt $segments.Length;$i++) {
                $part=($segments[0..$i] -join '/')
                $kind=if ($i -eq $segments.Length-1 -and !$directory) {'file'} else {'directory'}
                if ($kinds.ContainsKey($part)) {
                    if ($kinds[$part] -cne $kind -or $spellings[$part] -cne $part) { throw 'Go ZIP path/type/case collision.' }
                } else { $kinds.Add($part,$kind); $spellings.Add($part,$part) }
            }
            if ($entry.Length -lt 0 -or $entry.Length -gt 256MB -or ($directory -and $entry.Length -ne 0)) { throw 'Go ZIP entry exceeds bounds.' }
            $totalLength+=$entry.Length
            if ($totalLength -gt 1GB) { throw 'Go ZIP uncompressed total exceeds cap.' }
            $planned.Add([pscustomobject]@{Entry=$entry;Path=$safe;Directory=$directory})
        }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($labRoot))
        if (Test-Path -LiteralPath $targetRoot) { throw 'Go extraction refuses existing destination.' }
        [void][IO.Directory]::CreateDirectory($targetRoot)
        [long]$actualTotal=0
        foreach ($plan in $planned) {
            if ($extractClock.Elapsed.TotalSeconds -gt 150) { throw 'Go ZIP extraction deadline.' }
            if ($plan.Directory) { [void][IO.Directory]::CreateDirectory($plan.Path); continue }
            $directoryPath=[IO.Path]::GetDirectoryName($plan.Path)
            [void][IO.Directory]::CreateDirectory($directoryPath)
            # Fresh private lab only, no external path or preexisting file reuse.
            $output=[IO.File]::Open($plan.Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            $inputStream=$null
            try {
                $inputStream=$plan.Entry.Open()
                [long]$written=0
                while (($readCount=$inputStream.Read($buffer,0,$buffer.Length)) -gt 0) {
                    if ($extractClock.Elapsed.TotalSeconds -gt 150 -or $written+$readCount -gt $plan.Entry.Length -or $actualTotal+$readCount -gt 1GB) { throw 'Go ZIP extraction exceeded limits.' }
                    $output.Write($buffer,0,$readCount); $written+=$readCount; $actualTotal+=$readCount
                }
                if ($written -ne $plan.Entry.Length) { throw 'Go ZIP entry truncated.' }
            } finally { if ($null -ne $inputStream) {$inputStream.Dispose()}; $output.Dispose() }
        }
        if ($actualTotal -ne $totalLength) { throw 'Go ZIP extracted bytes mismatch.' }
        $proof.ExtractedEntries=$planned.Count; $proof.ExtractedBytes=$actualTotal
    } finally { if ($null -ne $zip) {$zip.Dispose()}; $zipStream.Dispose() }
    $proof.Stage='probe'
    $verifiedExe=ConvertTo-Src10VerifiedExecutable -Path (Join-Path $targetRoot 'go/bin/go.exe')
    $env:Path=[IO.Path]::GetDirectoryName($verifiedExe)+';'+$savedPath
    $changedPath=$true
    $selectedCommand=Get-Command go -CommandType Application -ErrorAction Stop | Select-Object -First 1
    if (![string]::Equals($selectedCommand.Source,$verifiedExe,[StringComparison]::OrdinalIgnoreCase)) { throw 'PATH did not select verified portable Go.' }
    $verified=Get-Patch09VerifiedToolchain -LabRoot $labRoot -GoArchivePath $archivePath -GoRoot (Join-Path $targetRoot 'go')
    try {
        $proof.ActualVersion=$verified.Version;$proof.Platform=$verified.Platform
        $proof.GoSHA256=$verified.GoMember.SHA256;$proof.GofmtSHA256=$verified.FormatMember.SHA256;$proof.GofmtBytes=$verified.FormatMember.Bytes
        if ($verified.GoExe -cne $verifiedExe -or $verified.ArchiveSHA256 -cne $expectedSha -or $verified.Version -cne $pin -or $verified.Platform -cne 'windows/amd64') { throw 'Verified portable gofmt provenance mismatch.' }
        $proof.ProbeToolchain='local';$proof.CanBuild=$true;$proof.SelectedVerifiedExecutable=$true
    } finally { Close-Patch09Toolchain -Tools $verified }
    $proof.Stage='private-inputs'
    # Older accepted trusted source/registry helpers inherit the lab process
    # cache settings, even though each sets offline Go flags on its child.
    # Redirect just those variables into private disposable cache dirs; the
    # actual go list child has its own cleared allowlisted environment.
    $helperPrivate=Join-Path $labRoot 'helper-private'
    [void][IO.Directory]::CreateDirectory($helperPrivate)
    foreach ($name in @('gocache','gomodcache','gopath','tmp')) { [void][IO.Directory]::CreateDirectory((Join-Path $helperPrivate $name)) }
    $helperSettings=[ordered]@{GOCACHE=(Join-Path $helperPrivate 'gocache');GOMODCACHE=(Join-Path $helperPrivate 'gomodcache');GOPATH=(Join-Path $helperPrivate 'gopath');GOTMPDIR=(Join-Path $helperPrivate 'tmp');GOTOOLCHAIN='local';GOPROXY='off';GOSUMDB='off';GOVCS='*:off';GOENV='off';GOTELEMETRY='off';GOWORK='off'}
    foreach ($keyName in $helperSettings.Keys) {
        $savedHelperEnvironment[$keyName]=[Environment]::GetEnvironmentVariable($keyName,[EnvironmentVariableTarget]::Process)
        [Environment]::SetEnvironmentVariable($keyName,[string]$helperSettings[$keyName],[EnvironmentVariableTarget]::Process)
    }
    $workspace=New-Workspace -Root (Join-Path $labRoot 'workspace')
    $savedLock=Save-UpstreamLockFile -WorkspaceRoot $workspace
    if ($savedLock.Status -cne 'PASS' -or $savedLock.Lock.tag -cne 'v1.76.1' -or $savedLock.Lock.sha256 -cne $metadata.AuthenticatedDigest) { throw 'MOD-09 actual accepted source lock unavailable.' }
    $null=Read-Mod09CoreProof -Lock $savedLock.Lock
    $tag=$savedLock.Lock.tag;$ordinaryAsset=$savedLock.Lock.sourceArchive;$vendorAsset="rclone-$tag-vendor.tar.gz"
    $downloads=Join-Path $workspace 'upstream/downloads'
    [void][IO.Directory]::CreateDirectory($downloads)
    $snapshot=Join-Path $workspace 'reports/selected-release.json'
    $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
    $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
    $ordinaryMeta=@($selected.assets | Where-Object name -ceq $ordinaryAsset);$vendorMeta=@($selected.assets | Where-Object name -ceq $vendorAsset)
    if ($ordinaryMeta.Count -ne 1 -or $ordinaryMeta[0].size -ne $savedLock.Lock.sourceArchiveBytes -or $vendorMeta.Count -ne 1 -or $vendorMeta[0].size -ne 17562899) { throw 'MOD-09 exact release assets unavailable.' }
    $sourceUrl=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
    $vendorUrl=Get-SourceDownloadUrl -Version $tag -ArchiveKind Vendor -MetadataPath $snapshot
    $ordinaryDownload=Download-SourceArchive -Url $sourceUrl -Path (Join-Path $downloads $ordinaryAsset) -MetadataPath $snapshot -TimeoutSeconds 90 -MaxAttempts 1
    $vendorDownload=Download-SourceArchive -Url $vendorUrl -Path (Join-Path $downloads $vendorAsset) -MetadataPath $snapshot -TimeoutSeconds 90 -MaxAttempts 1
    if ($ordinaryDownload.Status -cne 'PASS' -or $vendorDownload.Status -cne 'PASS' -or $ordinaryDownload.Length -ne $ordinaryMeta[0].size -or $vendorDownload.Length -ne $vendorMeta[0].size) { throw 'MOD-09 source/vendor downloads incomplete.' }
    $original=Join-Path $workspace "upstream/$tag"
    $expanded=Expand-SourceArchive -Path $ordinaryDownload.Path -Destination $original -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VerificationTimeoutSeconds 15 -ExtractionTimeoutSeconds 100
    if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $savedLock.Lock.sha256 -or $expanded.Stage -cne 'complete') { throw 'MOD-09 actual signed source extraction unavailable.' }
    $proof.OriginalBefore=Get-Build05TreeDigest -Root $original
    $proof.Stage='dependency-lists'
    $actualLists=[ordered]@{}
    foreach ($profileName in @('stock','core','plus')) {
        $actual=Get-DependencyList -Profile $profileName -Target 'windows/amd64' -WorkspaceRoot $workspace -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VerifiedExtraction $expanded -GoArchivePath $archivePath -GoRoot (Join-Path $targetRoot 'go')
        # Exclude package array from JSON/log; the exact canonical text files
        # are uploaded separately after all observed profile proofs pass.
        $summary=[ordered]@{}
        foreach ($property in $actual.PSObject.Properties) {
            if ($property.Name -cne 'Dependencies') { $summary[$property.Name]=$property.Value }
        }
        $proof.Profiles[$profileName]=$summary
        if ($actual.Id -cne 'MOD-09' -or $actual.Profile -cne $profileName -or $actual.Status -cne 'PASS' -or $actual.Stage -cne 'complete' -or
            $actual.ListExitCode -ne 0 -or $actual.Report.Count -ne $actual.Dependencies.Count -or !$actual.ArchivesUnchanged -or
            !$actual.NoRcloneBuild -or !$actual.NoRcloneExecution -or $actual.RuntimeVerified) { throw "Actual $profileName dependency inventory blocked." }
        $actualLists[$profileName]=$actual.Dependencies
        Write-Output ("ACTUAL MOD-09 PROFILE: {0}; packages={1}; SHA256={2}; go list exit={3}" -f $profileName,$actual.Report.Count,$actual.Report.SHA256,$actual.ListExitCode)
    }
    $proof.ProfileComparison=Compare-Mod09PackageLists -Stock $actualLists.stock -Core $actualLists.core -Plus $actualLists.plus
    $proof.OriginalAfter=Get-Build05TreeDigest -Root $original
    if ($proof.OriginalAfter.Sha256 -cne $proof.OriginalBefore.Sha256 -or $proof.OriginalAfter.Files -ne $proof.OriginalBefore.Files -or
        $proof.OriginalAfter.Directories -ne $proof.OriginalBefore.Directories -or $proof.OriginalAfter.Bytes -ne $proof.OriginalBefore.Bytes) { throw 'MOD-09 immutable source changed.' }
    $proof.ProtectedSentinelUnchanged=([IO.File]::ReadAllText((Join-Path $protectedRoot 'sentinel.txt')) -ceq 'unchanged')
    if (!$proof.ProtectedSentinelUnchanged) { throw 'MOD-09 protected fixture changed.' }
    $depsDir=Join-Path $workspace 'reports/deps'
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($depsDir))
    if (!(Test-PathWithinWorkspace -Path $depsDir -WorkspaceRoot $workspace) -or @([IO.Directory]::EnumerateFileSystemEntries($depsDir)).Count -ne 3) { throw 'MOD-09 unexpected dependency report directory.' }
    $packageLog=[Collections.Generic.List[string]]::new()
    [long]$totalLoggedBytes=0
    foreach ($profileName in @('stock','core','plus')) {
        $filePath=Join-Path $depsDir "$profileName.txt"
        if (!(Test-PathWithinWorkspace -Path $filePath -WorkspaceRoot $workspace)) { throw 'MOD-09 unsafe report path.' }
        $file=Get-Item -LiteralPath $filePath -Force -ErrorAction Stop
        $record=$proof.Profiles[$profileName].Report
        if ($file -isnot [IO.FileInfo] -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -ne $record.Bytes -or $file.Length -gt 1MB -or
            (Get-Build05FileHash -Path $filePath) -cne $record.SHA256) { throw 'MOD-09 report changed before artifact publication.' }
        $totalLoggedBytes+=$file.Length
        if ($totalLoggedBytes -gt 768KB) { throw 'MOD-09 aggregate public canonical log byte cap exceeded.' }
        $bytes=[IO.File]::ReadAllBytes($filePath)
        foreach ($line in (Get-Mod09PackageLog -Profile $profileName -Content $bytes -Report $record)) { $packageLog.Add($line) }
    }
    # All three files validated before any canonical package-list log is emitted.
    foreach ($line in $packageLog) { Write-Output $line }
    $proof.CanonicalPackageLogValidated=$true;$proof.CanonicalPackageLogBytes=$totalLoggedBytes
    $proof.DependencyFilesValidated=$true
    [IO.File]::AppendAllText($env:GITHUB_OUTPUT,('deps_path='+$depsDir+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
    $proof.UnitLiveExit=0
    $proof.Stage='complete'; $proof.Status='PASS'
} catch {
    $proof.Reason='Dependency lab blocked at '+$proof.Stage+' ('+$_.Exception.GetType().Name+').'
    Write-Warning $proof.Reason
} finally {
    foreach ($keyName in $savedHelperEnvironment.Keys) { [Environment]::SetEnvironmentVariable($keyName,$savedHelperEnvironment[$keyName],[EnvironmentVariableTarget]::Process) }
    $envRestored=$true
    foreach ($keyName in $savedHelperEnvironment.Keys) { if (![string]::Equals([Environment]::GetEnvironmentVariable($keyName,[EnvironmentVariableTarget]::Process),$savedHelperEnvironment[$keyName],[StringComparison]::Ordinal)) { $envRestored=$false } }
    $proof.HelperEnvironmentRestored=$envRestored
    if (!$envRestored) {$proof.Status='BLOCKED';$proof.Reason='Private helper process environment restoration failed.'}
    if ($changedPath) { $env:Path=$savedPath }
    $proof.ParentPathRestored=($env:Path -ceq $savedPath)
    if (!$proof.ParentPathRestored) { $proof.Status='BLOCKED'; $proof.Reason='Process PATH restoration check failed.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($labRoot))
    $json=[pscustomobject]$proof | ConvertTo-Json -Depth 12 -WarningAction Stop
    $evidenceStream=[IO.File]::Open($evidencePath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $evidenceBytes=[Text.UTF8Encoding]::new($false).GetBytes($json)
        $evidenceStream.Write($evidenceBytes,0,$evidenceBytes.Length)
    } finally { $evidenceStream.Dispose() }
    [pscustomobject]$proof | ConvertTo-Json -Depth 12 -Compress -WarningAction Stop
    # No deletion, no persistent path: the private lab disappears with hosted VM.
}
if ($proof.Status -cne 'PASS') { throw 'BLOCKED: manual MOD-09 lab did not prove all actual profile dependencies.' }
