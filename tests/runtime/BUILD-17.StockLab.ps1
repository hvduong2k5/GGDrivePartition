#requires -Version 7.2
[CmdletBinding()] param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
# BUILD-17 dedicated Stock runtime derived from accepted stock BUILD-05 lab.
# The portable Go provisioning block is the reviewed SRC-10 exact ZIP path;
# original SRC-10 scope is untouched.
# No MSI, no user PC, no global PATH, no auto toolchain download; stock-only build.
# Dedicated rebuild admission: separate exact workflow and real -098
# branch/SHA. Do not set or rewrite old BUILD-05 environment tokens.
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
    $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
    $env:GITHUB_WORKFLOW_REF -cne 'hvduong2k5/GGDrivePartition/.github/workflows/build17-rebuild-lab.yml@refs/heads/main' -or
    $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_BUILD17_APPROVED -cne 'true' -or $env:GGDP_BUILD17_PROFILE -cne 'stock' -or
    $env:GGDP_BUILD17_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_BUILD17_BRANCH -cnotmatch '-098(?:-|\z)' -or
    $env:GGDP_BUILD17_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne [Runtime.InteropServices.Architecture]::X64) {throw 'BLOCKED: exact approved BUILD-17 stock rebuild required.'}
$reviewedBranch=$env:GGDP_BUILD17_BRANCH;$reviewedSha=$env:GGDP_BUILD17_SHA
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
# Verify the reviewed exact local checkout again in the task script itself,
# before any task component is loaded or provisioning takes place.
$actualHead=(& git -C $repo rev-parse HEAD | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $actualHead -cne $reviewedSha) { throw 'BLOCKED: exact reviewed checkout HEAD mismatch.' }
$actualBranch=(& git -C $repo rev-parse --abbrev-ref HEAD | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $actualBranch -cne $reviewedBranch) { throw 'BLOCKED: exact reviewed checkout branch mismatch.' }
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
if (!(Test-Build17ApprovedLab -ProfileName stock)) {throw 'BLOCKED: BUILD-17 guard mismatch.'}
$null=Read-Build17Baseline
# Fixed task-owned declaration file, not numeric component loader.
$enginePath=Join-Path $repo 'scripts/components/build/BUILD-17.StockEngine.ps1'
if (!(Test-PathWithinWorkspace -Path $enginePath -WorkspaceRoot $repo)) {throw 'BLOCKED: unsafe BUILD-17 Stock engine source.'}
$engine=Get-Item -LiteralPath $enginePath -Force -ErrorAction Stop
if ($engine -isnot [IO.FileInfo] -or $engine.Length -lt 1 -or $engine.Length -gt 64KB -or ($engine.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'BLOCKED: invalid dedicated Stock engine source.'}
. $enginePath
if (!(Get-Command Invoke-Build17Stock -CommandType Function -ErrorAction SilentlyContinue)) {throw 'BLOCKED: missing dedicated Stock engine.'}
$reviewedRoot=Resolve-Build01Root -Root $repo
$flagsReportPath=Join-Path $reviewedRoot 'reports/build/BUILD-04.json'
if (!(Test-PathWithinWorkspace -Path $flagsReportPath -WorkspaceRoot $reviewedRoot)) { throw 'BLOCKED: unsafe BUILD-04 report.' }
$flagsReport=Read-Build01ExactJson -Path $flagsReportPath -MaxBytes 1MB
if ($flagsReport.id -cne 'BUILD-04' -or $flagsReport.issue -ne 84 -or $flagsReport.status -cne 'PASS') { throw 'BLOCKED: accepted BUILD-04 evidence required.' }
& (Join-Path $repo 'tests/unit/BUILD-05.Tests.ps1')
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
$unit=Join-Path $repo 'tests/unit/SRC-10.Tests.ps1'
& $unit  # fixtures first, no live provision yet

$tempParent=ConvertTo-Src05LocalPath -RawPath $env:RUNNER_TEMP
if (!(Test-GgdpWorkspaceLocalVolume -Letter $tempParent.Substring(0,2).ToUpperInvariant())) { throw 'BLOCKED: runner temp is not a verified fixed local partition.' }
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($tempParent))
$labRoot=Join-Path $tempParent ('ggdp-build05-'+[guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $labRoot) { throw 'BLOCKED: unexpected existing private lab path.' }
[void][IO.Directory]::CreateDirectory($labRoot)
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($labRoot))
$evidencePath=Join-Path $labRoot 'BUILD-05.StockLab.json'
# Output only bounded evidence and exact successful stock artifact; never ZIP, toolchain or user files.
if (!$env:GITHUB_OUTPUT) { throw 'BLOCKED: workflow step output unavailable.' }
[IO.File]::AppendAllText($env:GITHUB_OUTPUT,('evidence_path='+$evidencePath+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
$archivePath=Join-Path $labRoot $assetName
$targetRoot=Join-Path $labRoot 'extracted'
$proof=[ordered]@{
    Id='BUILD-05'; Status='BLOCKED'; Stage='download'; Expected='Verified portable Go 1.27.5 and signed stock rclone v1.76.1 Windows amd64 compile, PE and version'; 
    Asset=$assetName; OfficialUrl=$officialUrl; PublishedDigestSource='https://go.dev/dl/'; ExpectedSha256=$expectedSha; ActualSha256=$null; Bytes=$null
    RequiredVersion=$required; PinnedVersion=$pin; SourceDigest=$metadata.AuthenticatedDigest; ActualVersion=$null; Platform=$null
    VerifiedArchive=$false; ExtractedEntries=$null; ExtractedBytes=$null; SelectedVerifiedExecutable=$false; ParentPathRestored=$false
    ProbeToolchain=$null; CanBuild=$false; UnitLiveExit=$null; Head=$actualHead; Branch=$actualBranch; ExactCheckoutVerified=$true; RunId=$env:GITHUB_RUN_ID
    BuildAttempted=$false; BuildExecuted=$false; StockBuild=$null; ProtectedSentinelUnchanged=$false; NoMachineInstall=$true; NoMachinePathChange=$true; Reason=$null
}
$proof['RebuildProof']=$null;$proof['RebuildMode']='BUILD-17'
$savedPath=$env:Path
$changedPath=$false
try {
    # Fixed URLs only, HTTPS default cert validation, no credentials/cookies,
    # exactly one allowed published redirect, bounded streaming + deadline.
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false; $handler.UseCookies=$false; $handler.UseDefaultCredentials=$false
    $handler.AutomaticDecompression=[Net.DecompressionMethods]::None
    $client=[Net.Http.HttpClient]::new($handler)
    $client.Timeout=[Threading.Timeout]::InfiniteTimeSpan
    $client.DefaultRequestHeaders.UserAgent.ParseAdd('GGDrivePartition-disposable-stock-build/1')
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
            $archiveOut.WriteAsync($buffer,0,$readCount,$deadline.Token).GetAwaiter().GetResult()
            $received+=$readCount
        }
        if ($received -lt 1 -or ($null -ne $declared -and $received -ne $declared)) { throw 'Go download truncated.' }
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
    $actual=Test-PinnedToolchain -RequiredVersion $required -PinnedVersion $pin -TimeoutSeconds 8
    $proof.ActualVersion=$actual.ActualVersion; $proof.Platform=$actual.Platform
    $proof.ProbeToolchain=$actual.ProbeToolchain; $proof.CanBuild=$actual.CanBuild
    if ($actual.Status -cne 'PASS' -or $actual.ActualVersion -cne $pin -or $actual.Platform -cne 'windows/amd64' -or
        !$actual.CanBuild -or $actual.ProbeToolchain -cne 'local' -or
        ![string]::Equals($actual.Executable,$verifiedExe,[StringComparison]::OrdinalIgnoreCase)) { throw 'Verified ZIP toolchain probe did not match exact approved pin.' }
    $proof.SelectedVerifiedExecutable=$true
    $proof.Stage='unit-live'
    # Same process, exact selected portable Go; fixture and live check must pass.
    & $unit -Live
    $proof.UnitLiveExit=0
    $proof.Stage='stock-inputs'
    $buildLab=Join-Path $labRoot 'build-lab'
    $protected=Join-Path $labRoot 'protected-fixture'
    [void][IO.Directory]::CreateDirectory($buildLab)
    [void][IO.Directory]::CreateDirectory($protected)
    $sentinel=Join-Path $protected 'keep.txt'
    [IO.File]::WriteAllText($sentinel,'protected synthetic sentinel')
    $workspace=New-Workspace -Root (Join-Path $buildLab 'workspace')
    $savedLock=Save-UpstreamLockFile -WorkspaceRoot $workspace
    if ($savedLock.Status -cne 'PASS' -or $savedLock.Lock.tag -cne 'v1.76.1' -or $savedLock.Lock.sha256 -cne $metadata.AuthenticatedDigest) { throw 'Fresh source lock not accepted.' }
    Write-JsonFile -Path (Join-Path $workspace 'config/build.json') -Data ([ordered]@{schemaVersion=1;profile='stock';tag=$savedLock.Lock.tag;target='windows/amd64';output='dist/rclone-stock.exe'})
    $tag=$savedLock.Lock.tag
    $sourceAsset=$savedLock.Lock.sourceArchive
    $vendorAsset="rclone-$tag-vendor.tar.gz"
    $downloads=Join-Path $workspace 'upstream/downloads'
    [void][IO.Directory]::CreateDirectory($downloads)
    $snapshot=Join-Path $workspace 'reports/selected-release.json'
    $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
    $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
    $sourceMeta=@($selected.assets | Where-Object name -ceq $sourceAsset)
    $vendorMeta=@($selected.assets | Where-Object name -ceq $vendorAsset)
    if ($sourceMeta.Count -ne 1 -or $sourceMeta[0].size -ne $savedLock.Lock.sourceArchiveBytes -or $vendorMeta.Count -ne 1 -or $vendorMeta[0].size -ne 17562899) { throw 'Published exact stock inputs not found.' }
    $sourceUrl=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
    $vendorUrl=Get-SourceDownloadUrl -Version $tag -ArchiveKind Vendor -MetadataPath $snapshot
    $sourceDownload=Download-SourceArchive -Url $sourceUrl -Path (Join-Path $downloads $sourceAsset) -MetadataPath $snapshot -TimeoutSeconds 90 -MaxAttempts 1
    $vendorDownload=Download-SourceArchive -Url $vendorUrl -Path (Join-Path $downloads $vendorAsset) -MetadataPath $snapshot -TimeoutSeconds 90 -MaxAttempts 1
    if ($sourceDownload.Status -cne 'PASS' -or $vendorDownload.Status -cne 'PASS' -or $sourceDownload.HashVerified -or $vendorDownload.HashVerified -or
        $sourceDownload.Length -ne $sourceMeta[0].size -or $vendorDownload.Length -ne $vendorMeta[0].size) { throw 'Stock inputs download incomplete.' }
    $proof.Stage='stock-build'
    $stockResult=Invoke-Build17Stock -Source $sourceDownload.Path -WorkspaceRoot $workspace -LabRoot $buildLab -ProtectedRoots @($protected) -ToolchainRoot $labRoot
    # Public receipt must contain relative placeholders, never runner paths.
    # Workflow outputs alone carry the already guarded temporary paths.
    $redacted=[ordered]@{}
    foreach ($property in $stockResult.PSObject.Properties) {
        if ($property.Name -cin @('Artifact','LogPath')) { $redacted[$property.Name]=$null }
        else { $redacted[$property.Name]=$property.Value }
    }
    $redacted['ArtifactPathValidated']=$false; $redacted['LogPathValidated']=$false
    $proof.StockBuild=$redacted
    $proof.BuildAttempted=$stockResult.BuildAttempted;$proof.BuildExecuted=$stockResult.BuildExecuted
    $proof.ProtectedSentinelUnchanged=([IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic sentinel')
    if ($stockResult.LogPath -and (Test-PathWithinWorkspace -Path $stockResult.LogPath -WorkspaceRoot $workspace) -and $stockResult.LogPath -ceq (Join-Path $workspace 'reports/build/BUILD-05.native.json')) {
        $logItem=Get-Item -LiteralPath $stockResult.LogPath -Force
        if ($logItem -is [IO.FileInfo] -and !($logItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $logItem.Length -gt 0 -and $logItem.Length -le 16MB) {
            $redacted['LogPath']='reports/build/BUILD-05.native.json'; $redacted['LogPathValidated']=$true
        }
    }
    if ($stockResult.Status -cne 'PASS' -or $stockResult.Stage -cne 'complete' -or !$proof.ProtectedSentinelUnchanged -or !$stockResult.BuildExecuted -or
        $stockResult.BuildExitCode -ne 0 -or $stockResult.VersionExitCode -ne 0 -or !$stockResult.ArchivesUnchanged -or !$redacted['LogPathValidated'] -or
        $stockResult.Artifact -cne (Join-Path $workspace 'dist/rclone-stock.exe') -or !(Test-PathWithinWorkspace -Path $stockResult.Artifact -WorkspaceRoot $workspace)) {
        throw 'Actual stock compile or integrity check blocked.'
    }
    $redacted['Artifact']='dist/rclone-stock.exe';$redacted['ArtifactPathValidated']=$true
    $proof.Stage='rebuild-consistency'
    $proof.RebuildProof=Test-RebuildConsistency -ProfileName stock -BuildReceipt $stockResult -WorkspaceRoot $workspace -LabRoot $buildLab -ProtectedRoots @($protected)
    if ($proof.RebuildProof.Status -cne 'PASS') {$proof.Status=$proof.RebuildProof.Status;$proof.Reason=$proof.RebuildProof.Reason;throw 'Actual independent stock consistency comparison did not pass.'}
    $proof.Stage='complete'; $proof.Status='PASS'
} catch {
    if ($proof.Status -cne 'FAIL') {$proof.Reason='Stock lab blocked at '+$proof.Stage+' ('+$_.Exception.GetType().Name+').'}
    Write-Warning $proof.Reason
} finally {
    if ($changedPath) { $env:Path=$savedPath }
    $proof.ParentPathRestored=($env:Path -ceq $savedPath)
    if (!$proof.ParentPathRestored) { $proof.Status='BLOCKED'; $proof.Reason='Process PATH restoration check failed.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($labRoot))
    $json=[pscustomobject]$proof | ConvertTo-Json -Depth 8
    $evidenceStream=[IO.File]::Open($evidencePath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $evidenceBytes=[Text.UTF8Encoding]::new($false).GetBytes($json)
        $evidenceStream.Write($evidenceBytes,0,$evidenceBytes.Length)
    } finally { $evidenceStream.Dispose() }
    [pscustomobject]$proof | ConvertTo-Json -Depth 8 -Compress
    $rebuildFinal=[ordered]@{Id='BUILD-17';Status=$proof.Status;Stage=$proof.Stage;Profile='stock';RunId=$env:GITHUB_RUN_ID;Head=$actualHead;Branch=$actualBranch;Comparison=$proof.RebuildProof;BuildAttempted=$proof.BuildAttempted;BuildExecuted=$proof.BuildExecuted;ParentPathRestored=$proof.ParentPathRestored;ProtectedSentinelUnchanged=$proof.ProtectedSentinelUnchanged;NoBinaryUpload=$true;NoRelease=$true;NoRuntimeMountOrDrive=$true}
    Write-Output ('ACTUAL BUILD-17 RESULT: '+(ConvertTo-Json -InputObject $rebuildFinal -Depth 12 -Compress -WarningAction Stop))
    # No deletion, no persistent path: the private lab disappears with hosted VM.
}
if ($proof.Status -ceq 'FAIL') {throw 'FAIL: BUILD-17 fresh stock rebuild differs; see recorded comparison.'}
if ($proof.Status -cne 'PASS') { throw 'BLOCKED: dedicated BUILD-17 Stock rebuild did not prove consistency.' }
