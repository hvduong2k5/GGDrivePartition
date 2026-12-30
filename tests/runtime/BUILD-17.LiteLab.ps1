#requires -Version 7.2
[CmdletBinding()] param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
# BUILD-17 dedicated Lite runtime derived from accepted BUILD-06/07 compile lab.
# No MSI, no user PC, no global PATH, no auto toolchain download; only selected actual Lite compile.
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
    $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
    $env:GITHUB_WORKFLOW_REF -cne 'hvduong2k5/GGDrivePartition/.github/workflows/build17-rebuild-lab.yml@refs/heads/main' -or
    $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_BUILD17_APPROVED -cne 'true' -or $env:GGDP_BUILD17_PROFILE -cnotin @('core','plus') -or
    $env:GGDP_BUILD17_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_BUILD17_BRANCH -cnotmatch '-098(?:-|\z)' -or
    $env:GGDP_BUILD17_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne [Runtime.InteropServices.Architecture]::X64) {throw 'BLOCKED: exact approved BUILD-17 Lite rebuild required.'}
$selectedProfile=$env:GGDP_BUILD17_PROFILE;$reviewedBranch=$env:GGDP_BUILD17_BRANCH;$reviewedSha=$env:GGDP_BUILD17_SHA
$expectedId=if ($selectedProfile -ceq 'core') {'BUILD-06'} else {'BUILD-07'}
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
# Independently recheck reviewed local branch+HEAD before loading task code,
# reading dependency reports, downloading or creating a lab.
$actualHead=& git -C $repo rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or ([string]$actualHead).Trim() -cne $reviewedSha) { throw 'Reviewed task HEAD changed.' }
$actualBranch=& git -C $repo symbolic-ref --short HEAD
if ($LASTEXITCODE -ne 0 -or ([string]$actualBranch).Trim() -cne $reviewedBranch) { throw 'Reviewed task branch changed.' }
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
$identity=Get-Build06Identity -ProfileName $selectedProfile
if (!(Test-Build17ApprovedLab -ProfileName $identity.Profile) -or $identity.Id -cne $expectedId) {throw 'BLOCKED: BUILD-17 Lite guard mismatch.'}
$null=Read-Build17Baseline
# Fixed task-owned declarations, not numeric component loader.
$enginePath=Join-Path $repo 'scripts/components/build/BUILD-17.LiteEngine.ps1'
if (!(Test-PathWithinWorkspace -Path $enginePath -WorkspaceRoot $repo)) {throw 'BLOCKED: unsafe BUILD-17 Lite engine source.'}
$engine=Get-Item -LiteralPath $enginePath -Force -ErrorAction Stop
if ($engine -isnot [IO.FileInfo] -or $engine.Length -lt 1 -or $engine.Length -gt 64KB -or ($engine.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'BLOCKED: invalid dedicated Lite engine source.'}
. $enginePath
if (!(Get-Command Invoke-Build17Lite -CommandType Function -ErrorAction SilentlyContinue) -or !(Get-Command Invoke-Build17Plus -CommandType Function -ErrorAction SilentlyContinue)) {throw 'BLOCKED: missing dedicated Lite engine.'}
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
foreach ($dep in @(@{Path='reports/src/SRC-10.json';Id='SRC-10';Issue=54},@{Path='reports/patch/PATCH-14.json';Id='PATCH-14';Issue=80},@{Path='reports/build/BUILD-04.json';Id='BUILD-04';Issue=84})) {
    $reportPath=Join-Path $repo $dep.Path
    $file=Get-Item -LiteralPath $reportPath -Force -ErrorAction Stop
    if ($file -isnot [IO.FileInfo] -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -lt 1 -or $file.Length -gt 1MB) { throw 'Accepted dependency report unavailable.' }
    $accepted=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file.FullName))
    if ($accepted.id -cne $dep.Id -or $accepted.issue -ne $dep.Issue -or $accepted.status -cne 'PASS' -or
        $accepted.tested_head -cnotmatch '\A[0-9a-f]{40}\z' -or $accepted.run_url -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z') { throw 'Dependency actual evidence not accepted.' }
}
$unit=Join-Path $repo ('tests/unit/'+$identity.Id+'.Tests.ps1')
& $unit  # fixtures first, no live provision yet

$tempParent=ConvertTo-Src05LocalPath -RawPath $env:RUNNER_TEMP
if (!(Test-GgdpWorkspaceLocalVolume -Letter $tempParent.Substring(0,2).ToUpperInvariant())) { throw 'BLOCKED: runner temp is not a verified fixed local partition.' }
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($tempParent))
$labRoot=Join-Path $tempParent ('ggdp-lite-'+[guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $labRoot) { throw 'BLOCKED: unexpected existing private lab path.' }
[void][IO.Directory]::CreateDirectory($labRoot)
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($labRoot))
$toolRoot=[IO.Directory]::CreateDirectory((Join-Path $labRoot 'toolchain')).FullName
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($toolRoot))
$protectedRoot=Join-Path $tempParent ('ggdp-lite-protected-'+[guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $protectedRoot) { throw 'Unexpected existing protected fixture path.' }
[void][IO.Directory]::CreateDirectory($protectedRoot)
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($protectedRoot))
[IO.File]::WriteAllText((Join-Path $protectedRoot 'sentinel.txt'),'unchanged')
$evidencePath=Join-Path $labRoot 'Lite.BuildLab.json'
# Output only this exact bounded evidence file, never the ZIP, toolchain or user files.
if (!$env:GITHUB_OUTPUT) { throw 'BLOCKED: workflow step output unavailable.' }
[IO.File]::AppendAllText($env:GITHUB_OUTPUT,('evidence_path='+$evidencePath+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
$archivePath=Join-Path $toolRoot $assetName
$targetRoot=Join-Path $toolRoot 'extracted'
$proof=[ordered]@{
    Id=$identity.Id; Profile=$identity.Profile; Status='BLOCKED'; Stage='download'; Expected='Verified portable Go 1.27.5, exact signed private Lite registry patch/vendor and actual Windows amd64 build'; 
    Asset=$assetName; OfficialUrl=$officialUrl; PublishedDigestSource='https://go.dev/dl/'; ExpectedSha256=$expectedSha; ActualSha256=$null; Bytes=$null
    RequiredVersion=$required; PinnedVersion=$pin; SourceDigest=$metadata.AuthenticatedDigest; ActualVersion=$null; Platform=$null
    VerifiedArchive=$false; ExtractedEntries=$null; ExtractedBytes=$null; SelectedVerifiedExecutable=$false; ParentPathRestored=$false
    ProbeToolchain=$null; CanBuild=$false; UnitLiveExit=$null; Head=([string]$actualHead).Trim(); Branch=([string]$actualBranch).Trim(); ExactCheckoutVerified=$true; RunId=$env:GITHUB_RUN_ID
    GoSHA256=$null; GofmtSHA256=$null; GofmtBytes=$null; LiteBuild=$null; BuildAttempted=$false; BuildExecuted=$false; ProtectedSentinelUnchanged=$false; HelperEnvironmentRestored=$false
    PrivateRegistryPatchOnly=$true; NoRuntimeMountOrDrive=$true; NoMachineInstall=$true; NoMachinePathChange=$true; Reason=$null
}
$proof['RebuildProof']=$null;$proof['RebuildMode']='BUILD-17'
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
    if ($savedLock.Status -cne 'PASS' -or $savedLock.Lock.tag -cne 'v1.76.1' -or $savedLock.Lock.sha256 -cne $metadata.AuthenticatedDigest) { throw 'Actual accepted source lock unavailable.' }
    $null=Read-Build06RepeatabilityGate -Lock $savedLock.Lock
    $null=Read-Build06PriorStock -Lock $savedLock.Lock
    Write-JsonFile -Path (Join-Path $workspace 'config/build.json') -Data ([ordered]@{schemaVersion=1;profile=$identity.Profile;tag=$savedLock.Lock.tag;target='windows/amd64';output=$identity.Output})
    $tag=$savedLock.Lock.tag;$ordinaryAsset=$savedLock.Lock.sourceArchive;$vendorAsset="rclone-$tag-vendor.tar.gz"
    $downloads=Join-Path $workspace 'upstream/downloads';[void][IO.Directory]::CreateDirectory($downloads)
    $snapshot=Join-Path $workspace 'reports/selected-release.json'
    $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
    $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
    $ordinaryMeta=@($selected.assets | Where-Object name -ceq $ordinaryAsset);$vendorMeta=@($selected.assets | Where-Object name -ceq $vendorAsset)
    if ($ordinaryMeta.Count -ne 1 -or $ordinaryMeta[0].size -ne $savedLock.Lock.sourceArchiveBytes -or $vendorMeta.Count -ne 1 -or $vendorMeta[0].size -ne 17562899) { throw 'Exact Lite release inputs unavailable.' }
    $sourceUrl=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
    $vendorUrl=Get-SourceDownloadUrl -Version $tag -ArchiveKind Vendor -MetadataPath $snapshot
    $ordinaryDownload=Download-SourceArchive -Url $sourceUrl -Path (Join-Path $downloads $ordinaryAsset) -MetadataPath $snapshot -TimeoutSeconds 90 -MaxAttempts 1
    $vendorDownload=Download-SourceArchive -Url $vendorUrl -Path (Join-Path $downloads $vendorAsset) -MetadataPath $snapshot -TimeoutSeconds 90 -MaxAttempts 1
    if ($ordinaryDownload.Status -cne 'PASS' -or $vendorDownload.Status -cne 'PASS' -or $ordinaryDownload.Length -ne $ordinaryMeta[0].size -or $vendorDownload.Length -ne $vendorMeta[0].size) { throw 'Lite source/vendor inputs download incomplete.' }
    $original=Join-Path $workspace "upstream/$tag"
    $expanded=Expand-SourceArchive -Path $ordinaryDownload.Path -Destination $original -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VerificationTimeoutSeconds 15 -ExtractionTimeoutSeconds 100
    if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $savedLock.Lock.sha256 -or $expanded.Stage -cne 'complete') { throw 'Actual signed Lite source extraction refused.' }
    $proof.Stage='lite-build'
    $buildParams=@{Source=$ordinaryDownload.Path;WorkspaceRoot=$workspace;LabRoot=$labRoot;ProtectedRoots=@($protectedRoot);GoArchivePath=$archivePath;GoRoot=(Join-Path $targetRoot 'go');VerifiedExtraction=$expanded}
    if ($identity.Profile -ceq 'core') { $actual=Invoke-Build17Lite -ProfileName core @buildParams }
    else { $actual=Invoke-Build17Plus @buildParams }
    # A denied wrapper can return a compact receipt by design. Validate
    # its base fields before any property access; never infer success or
    # expose runner paths for a compact refusal.
    $baseFields=@('Id','Profile','Status','Stage','Reason','BuildAttempted','BuildExecuted','RuntimeVerified')
    $successFields=@('Artifact','LogPath','BuildExitCode','VersionExitCode','OriginalUnchanged','ArchivesUnchanged','ProfileSourceScopeVerified','ProtectedCount')
    if ($identity.Profile -ceq 'plus') { $successFields+=@('PlusWrapperValidated') }
    if ($null -eq $actual -or $actual -is [array]) {
        $proof.BuildAttempted=$null;$proof.BuildExecuted=$null;$proof.Stage='lite-receipt-invalid'
        throw 'Missing or ambiguous Lite receipt.'
    }
    $actualFields=@($actual.PSObject.Properties.Name)
    $missingBase=@($baseFields | Where-Object {$actualFields -cnotcontains $_})
    if ($missingBase.Count -ne 0) {
        $proof.BuildAttempted=$null;$proof.BuildExecuted=$null;$proof.Stage='lite-receipt-invalid'
        $proof.LiteBuild=[ordered]@{Id=$identity.Id;Profile=$identity.Profile;Status='BLOCKED';Stage='receipt-shape';MissingRequiredFields=$missingBase;ArtifactPathValidated=$false;LogPathValidated=$false}
        throw 'Incomplete Lite receipt base fields.'
    }
    if (![string]::Equals([string]$actual.Id,$identity.Id,[StringComparison]::Ordinal) -or
        ![string]::Equals([string]$actual.Profile,$identity.Profile,[StringComparison]::Ordinal) -or
        $actual.Status -cnotin @('PASS','BLOCKED') -or $actual.BuildAttempted -isnot [bool] -or $actual.BuildExecuted -isnot [bool] -or
        ($actual.BuildExecuted -and !$actual.BuildAttempted) -or $actual.RuntimeVerified -isnot [bool] -or $actual.RuntimeVerified) {
        $proof.BuildAttempted=$null;$proof.BuildExecuted=$null;$proof.Stage='lite-receipt-invalid'
        throw 'Malformed or mismatched Lite receipt.'
    }
    $missingSuccess=@($successFields | Where-Object {$actualFields -cnotcontains $_})
    $redacted=[ordered]@{}
    if ($missingSuccess.Count -ne 0) {
        # Compact denied wrapper receipt: copy only defined safe scalar
        # fields; intentionally omit Artifact and LogPath even if supplied.
        # Diagnostic values are wrapper-controlled labels, bounded and
        # stripped of control characters or absolute paths.
        $safeFields=@('Id','Profile','Status','Stage','Reason','BuildAttempted','BuildExecuted','PlusWrapperValidated','RuntimeVerified',
            'WrapperFailureStage','WrapperFailureField','WrapperFailureCode','FailureStage','FailureField','FailureCode','FailureKind')
        foreach ($name in $safeFields) {
            if ($actualFields -cnotcontains $name) { continue }
            $value=$actual.PSObject.Properties[$name].Value
            if ($null -eq $value -or $value -is [bool]) { $redacted[$name]=$value }
            elseif ($value -is [string] -and $value.Length -le 256 -and $value -notmatch '[\p{Cc}]|[A-Za-z]:[\\/]|\\\\') { $redacted[$name]=$value }
            else { $redacted[$name]='withheld-invalid-diagnostic' }
        }
        $redacted['ReceiptShape']='compact-or-incomplete';$redacted['MissingSuccessFields']=$missingSuccess
        $redacted['ArtifactPathValidated']=$false;$redacted['LogPathValidated']=$false
        $proof.LiteBuild=$redacted;$proof.BuildAttempted=$actual.BuildAttempted;$proof.BuildExecuted=$actual.BuildExecuted
        $proof.ProtectedSentinelUnchanged=([IO.File]::ReadAllText((Join-Path $protectedRoot 'sentinel.txt')) -ceq 'unchanged')
        $proof.Stage='lite-receipt-refused'
        throw 'Selected Lite wrapper returned a compact or incomplete receipt; no artifact or log advertised.'
    }
    # Preserve the complete actual receipt proof but not private runner
    # paths. Validated step outputs alone carry the temporary paths.
    foreach ($property in $actual.PSObject.Properties) {
        if ($property.Name -cin @('Artifact','LogPath')) { $redacted[$property.Name]=$null }
        else {$redacted[$property.Name]=$property.Value}
    }
    $redacted['ArtifactPathValidated']=$false;$redacted['LogPathValidated']=$false
    $proof.LiteBuild=$redacted;$proof.BuildAttempted=$actual.BuildAttempted;$proof.BuildExecuted=$actual.BuildExecuted
    $proof.ProtectedSentinelUnchanged=([IO.File]::ReadAllText((Join-Path $protectedRoot 'sentinel.txt')) -ceq 'unchanged')
    $expectedLog=Join-Path $workspace "reports/build/$($identity.Id).native.json"
    if ($actual.LogPath -and $actual.LogPath -ceq $expectedLog -and (Test-PathWithinWorkspace -Path $actual.LogPath -WorkspaceRoot $workspace)) {
        $logItem=Get-Item -LiteralPath $actual.LogPath -Force
        if ($logItem -is [IO.FileInfo] -and !($logItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $logItem.Length -gt 0 -and $logItem.Length -le 16MB) {
            $redacted['LogPath']="reports/build/$($identity.Id).native.json";$redacted['LogPathValidated']=$true
        }
    }
    if ($actual.Id -cne $identity.Id -or $actual.Profile -cne $identity.Profile -or $actual.Status -cne 'PASS' -or $actual.Stage -cne 'complete' -or
        !$actual.BuildExecuted -or $actual.BuildExitCode -ne 0 -or $actual.VersionExitCode -ne 0 -or !$actual.OriginalUnchanged -or !$actual.ArchivesUnchanged -or
        !$actual.ProfileSourceScopeVerified -or $actual.ProtectedCount -ne 11 -or !$proof.ProtectedSentinelUnchanged -or !$redacted['LogPathValidated'] -or
        $actual.Artifact -cne (Join-Path $workspace $identity.Output) -or !(Test-PathWithinWorkspace -Path $actual.Artifact -WorkspaceRoot $workspace)) {
        throw 'Actual selected Lite compile or integrity proof blocked.'
    }
    if ($identity.Profile -ceq 'plus' -and (!$actual.PlusWrapperValidated)) { throw 'Actual Plus wrapper proof incomplete.' }
    $redacted['Artifact']=$identity.Output;$redacted['ArtifactPathValidated']=$true
    $proof.UnitLiveExit=0
    $proof.Stage='rebuild-consistency'
    $proof.RebuildProof=Test-RebuildConsistency -ProfileName $identity.Profile -BuildReceipt $actual -WorkspaceRoot $workspace -LabRoot $labRoot -ProtectedRoots @($protectedRoot)
    if ($proof.RebuildProof.Status -cne 'PASS') {$proof.Status=$proof.RebuildProof.Status;$proof.Reason=$proof.RebuildProof.Reason;throw 'Actual independent Lite consistency comparison did not pass.'}
    $proof.Stage='complete';$proof.Status='PASS'
} catch {
    if ($proof.Status -cne 'FAIL') {$proof.Reason='Lite build lab blocked at '+$proof.Stage+' ('+$_.Exception.GetType().Name+').'}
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
    $rebuildFinal=[ordered]@{Id='BUILD-17';Status=$proof.Status;Stage=$proof.Stage;Profile=$identity.Profile;RunId=$env:GITHUB_RUN_ID;Head=$proof.Head;Branch=$proof.Branch;Comparison=$proof.RebuildProof;BuildAttempted=$proof.BuildAttempted;BuildExecuted=$proof.BuildExecuted;ParentPathRestored=$proof.ParentPathRestored;HelperEnvironmentRestored=$proof.HelperEnvironmentRestored;ProtectedSentinelUnchanged=$proof.ProtectedSentinelUnchanged;NoBinaryUpload=$true;NoRelease=$true;NoRuntimeMountOrDrive=$true}
    Write-Output ('ACTUAL BUILD-17 RESULT: '+(ConvertTo-Json -InputObject $rebuildFinal -Depth 12 -Compress -WarningAction Stop))
    # No deletion, no persistent path: the private lab disappears with hosted VM.
}
if ($proof.Status -ceq 'FAIL') {throw 'FAIL: BUILD-17 fresh Lite rebuild differs; see recorded comparison.'}
if ($proof.Status -cne 'PASS') { throw 'BLOCKED: dedicated BUILD-17 Lite rebuild did not prove consistency.' }
