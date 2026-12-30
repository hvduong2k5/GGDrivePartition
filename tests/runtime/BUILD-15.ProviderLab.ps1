#requires -Version 7.2
# Separate manual #095 provider-list-only execution lab. Exact read-only retained transport bodies
# from accepted BUILD-08 runtime blob da41465ce4551b84ae71a7df2b735346da2443d5.
# Transport copied byte-exact from accepted BUILD-14 VersionLab. No execution is added to the original BUILD-08 or BUILD-14 workflows.
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
function New-Build08ApiRequest {
    param([uri]$Uri,[string]$Token)
    if ($Uri.Scheme -cne 'https' -or $Uri.Host -cne 'api.github.com' -or $Uri.Port -ne 443 -or
        $Uri.AbsolutePath -cnotmatch '\A/repos/hvduong2k5/GGDrivePartition/actions/artifacts/[1-9][0-9]*(?:/zip)?\z' -or
        $Uri.Query -ne '' -or $Uri.UserInfo -ne '' -or $Uri.Fragment -ne '') { throw 'Unapproved artifact API endpoint.' }
    $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,$Uri)
    $request.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer',$Token)
    $request.Headers.Accept.Add([Net.Http.Headers.MediaTypeWithQualityHeaderValue]::new('application/vnd.github+json'))
    $request.Headers.UserAgent.ParseAdd('GGDrivePartition-artifact-lab')
    [void]$request.Headers.TryAddWithoutValidation('X-GitHub-Api-Version','2022-11-28')
    return $request
}
function Read-Build08ApiMetadata {
    param([Net.Http.HttpResponseMessage]$Response,[Threading.CancellationToken]$CancellationToken)
    if ($Response.StatusCode -ne [Net.HttpStatusCode]::OK) { throw 'Metadata request did not return 200.' }
    $stream=$Response.Content.ReadAsStreamAsync($CancellationToken).GetAwaiter().GetResult()
    $memory=[IO.MemoryStream]::new()
    try {
        $buffer=[byte[]]::new(4096)
        while ($true) {
            $count=$stream.ReadAsync($buffer,0,$buffer.Length,$CancellationToken).GetAwaiter().GetResult()
            if ($count -eq 0) { break }
            if ($memory.Length+$count -gt 65536) { throw 'Metadata byte bound.' }
            $memory.Write($buffer,0,$count)
        }
        $json=[Text.UTF8Encoding]::new($false,$true).GetString($memory.ToArray())
        return (ConvertFrom-Json -InputObject $json -AsHashtable -Depth 12 -ErrorAction Stop)
    } finally { $memory.Dispose();$stream.Dispose() }
}
function Invoke-Build08RetainedZip {
    param([object]$Pin,[string]$ZipPath,[string]$WorkspaceRoot,[string]$Token)
    if ($Pin.ArtifactId -cnotmatch '\A[1-9][0-9]*\z' -or
        $ZipPath -cne [IO.Path]::GetFullPath((Join-Path $WorkspaceRoot "work/artifact-zips/$($Pin.Profile).zip")) -or
        -not (Test-PathWithinWorkspace -Path $ZipPath -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe ZIP destination.' }
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false;$handler.UseCookies=$false;$handler.UseDefaultCredentials=$false
    $handler.AutomaticDecompression=[Net.DecompressionMethods]::None
    $client=[Net.Http.HttpClient]::new($handler,$true)
    $deadline=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(90))
    $response=$null;$request=$null;$output=$null;$networkStream=$null;$stage='metadata'
    try {
        $api=[uri]"https://api.github.com/repos/hvduong2k5/GGDrivePartition/actions/artifacts/$($Pin.ArtifactId)"
        $request=New-Build08ApiRequest -Uri $api -Token $Token
        $response=$client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$deadline.Token).GetAwaiter().GetResult()
        $metadata=Read-Build08ApiMetadata -Response $response -CancellationToken $deadline.Token
        $response.Dispose();$response=$null;$request.Dispose();$request=$null
        $stage='metadata-compare';$expiry=[DateTimeOffset]::MinValue
        if ($metadata -isnot [Collections.IDictionary] -or [string]$metadata.id -cne $Pin.ArtifactId -or
            $metadata.name -cne $Pin.ArtifactName -or $metadata.size_in_bytes -ne $Pin.ArchiveBytes -or
            $metadata.digest -cne ('sha256:'+$Pin.ArchiveSha256) -or $metadata.expired -isnot [bool] -or $metadata.expired -or
            -not [DateTimeOffset]::TryParse([string]$metadata.expires_at,[ref]$expiry) -or $expiry -le [DateTimeOffset]::UtcNow -or
            $metadata.archive_download_url -cne ($api.AbsoluteUri+'/zip') -or $metadata.workflow_run -isnot [Collections.IDictionary] -or
            [string]$metadata.workflow_run.id -cne $Pin.RunId -or $metadata.workflow_run.repository_id -ne 1517744024 -or
            $metadata.workflow_run.head_repository_id -ne 1517744024 -or $metadata.workflow_run.head_branch -cne 'main' -or
            $metadata.workflow_run.head_sha -cne $Pin.DispatchHead) { throw 'Retained artifact metadata mismatch.' }
        $stage='api-redirect'
        $request=New-Build08ApiRequest -Uri ([uri]($api.AbsoluteUri+'/zip')) -Token $Token
        $response=$client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$deadline.Token).GetAwaiter().GetResult()
        if ($response.StatusCode -ne [Net.HttpStatusCode]::Found) { throw 'Expected official download redirect.' }
        $location=$response.Headers.Location
        $response.Dispose();$response=$null;$request.Dispose();$request=$null
        # Official GitHub artifact domain allowlist. Never forward auth/cookie.
        if ($null -eq $location -or -not $location.IsAbsoluteUri -or $location.Scheme -cne 'https' -or
            $location.Port -ne 443 -or $location.UserInfo -ne '' -or $location.Fragment -ne '' -or
            ($location.Host -cne 'results-receiver.actions.githubusercontent.com' -and $location.Host -cnotmatch '\A[a-z0-9-]+\.blob\.core\.windows\.net\z')) { throw 'Unapproved CDN redirect.' }
        $stage='cdn-download'
        $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,$location)
        $response=$client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$deadline.Token).GetAwaiter().GetResult()
        if ($response.StatusCode -ne [Net.HttpStatusCode]::OK -or
            ($null -ne $response.Content.Headers.ContentLength -and $response.Content.Headers.ContentLength -ne $Pin.ArchiveBytes)) { throw 'Artifact archive response mismatch.' }
        $networkStream=$response.Content.ReadAsStreamAsync($deadline.Token).GetAwaiter().GetResult()
        $output=[IO.File]::Open($ZipPath,'CreateNew','Write','None')
        Assert-Build08SingleLinkHandle -Stream $output
        $stage='archive-copy'
        $facts=Copy-Build08ExactStream -InputStream $networkStream -OutputStream $output -ExpectedBytes $Pin.ArchiveBytes -ExpectedSha256 $Pin.ArchiveSha256 -CancellationToken $deadline.Token
        $stage='archive-receipt'
        if (@($facts).Count -ne 1 -or $facts -isnot [pscustomobject] -or $facts.Bytes -ne $Pin.ArchiveBytes -or $facts.Sha256 -cne $Pin.ArchiveSha256) { throw 'Invalid exact archive copy receipt.' }
        $stage='archive-flush'
        $output.Flush($true)
        return [pscustomobject]@{Profile=$Pin.Profile;ArtifactId=$Pin.ArtifactId;RunId=$Pin.RunId;DispatchHead=$Pin.DispatchHead;TestedHead=$Pin.TestedHead;ExpiresAtUtc=$expiry.UtcDateTime.ToString('o');ArchiveBytes=$facts.Bytes;ArchiveSha256=$facts.Sha256}
    } catch {
        # Fixed-label diagnostics only. Never expose original exception,
        # token, signed URI, response body, paths or request headers.
        $profileName=if ($Pin.Profile -cin @('stock','core','plus')) {$Pin.Profile} else {'unknown'}
        $httpStatus=$null
        if ($null -ne $response) { $httpStatus=[int]$response.StatusCode }
        $fileBytes=$null
        if ($null -ne $output) { try { $fileBytes=$output.Length } catch {} }
        $copy=Get-Build08CopyDiagnostic -Exception $_.Exception
        $diagnostic=[ordered]@{Profile=$profileName;Stage=$stage;Kind=(Get-Build08SafeExceptionClass -Exception $_.Exception);HttpStatus=$httpStatus;ExpectedBytes=$Pin.ArchiveBytes;ExpectedSha256=$Pin.ArchiveSha256;ObservedFileBytes=$fileBytes;Copy=$copy}
        Write-Host ('BUILD-08 COPY DIAGNOSTIC: '+(ConvertTo-Json -InputObject $diagnostic -Depth 4 -Compress))
        throw "BLOCKED: retained artifact unavailable at $stage; no retry or rebuild."
    } finally {
        if ($null -ne $output) { $output.Dispose() }
        if ($null -ne $networkStream) { $networkStream.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
        if ($null -ne $request) { $request.Dispose() }
        $deadline.Dispose();$client.Dispose()
    }
}
$token=$null
try {
    # Fail closed on manual scope before receiving token, remove token before
    # loading any facade or spawning a process. Match accepted checkout checks.
    if(-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or
        $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or
        $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or
        $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
        $env:GGDP_BUILD15_APPROVED -cne 'true' -or $env:GGDP_RUNTIME_LAB_TASK -cne '095' -or
        $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
        $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '-095(?:-|\z)' -or
        $env:GGDP_RUNTIME_LAB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z' -or
        [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64'){
        throw 'BLOCKED: exact approved hosted provider-list-only workflow required.'
    }
    $token=$env:GGDP_ARTIFACT_READ_TOKEN
    if([string]::IsNullOrWhiteSpace($token)){throw 'BLOCKED: exact retained artifact read token unavailable.'}
    Remove-Item Env:GGDP_ARTIFACT_READ_TOKEN -ErrorAction Stop
    $git=Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $actualHead=& $git.Source -C $repo rev-parse HEAD
    if($LASTEXITCODE -ne 0 -or @($actualHead).Count -ne 1 -or ([string]$actualHead).Trim() -cne $env:GGDP_RUNTIME_LAB_SHA){throw 'Reviewed task HEAD changed.'}
    $actualBranch=& $git.Source -C $repo symbolic-ref --quiet --short HEAD
    if($LASTEXITCODE -ne 0 -or @($actualBranch).Count -ne 1 -or ([string]$actualBranch).Trim() -cne $env:GGDP_RUNTIME_LAB_BRANCH){throw 'Reviewed task symbolic branch changed.'}
    . (Join-Path $repo 'scripts/env.ps1')
    . (Join-Path $repo 'scripts/build.ps1')
    if(-not (Test-Build15ApprovedLab)){throw 'BLOCKED: reviewed provider-list-only gate refused.'}
    $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
    $base=Join-Path $runnerTemp ('ggdp-provider-list-only-'+[Guid]::NewGuid().ToString('N'))
    if(-not (Test-PathWithinWorkspace -Path $base -WorkspaceRoot $runnerTemp) -or (Test-Path -LiteralPath $base)){
        throw 'Fresh disposable runtime lab required.'
    }
    [void][IO.Directory]::CreateDirectory($base)
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt'
    [IO.File]::WriteAllText($sentinel,'protected synthetic fixture unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $null=Resolve-Build08Scope -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    $zipRoot=Join-Path $workspace 'work/artifact-zips'
    if(-not (Test-PathWithinWorkspace -Path $zipRoot -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $zipRoot)){throw 'Fresh private archive stage required.'}
    [void][IO.Directory]::CreateDirectory($zipRoot)
    $transfers=@()
    try{
        foreach($name in @('stock','core','plus')){
            $pin=Get-Build08AcceptedArtifact -Profile $name
            $zipPath=Join-Path $zipRoot "$name.zip"
            $download=Invoke-Build08RetainedZip -Pin $pin -ZipPath $zipPath -WorkspaceRoot $workspace -Token $token
            $materialized=Expand-Build08VerifiedZip -ZipPath $zipPath -WorkspaceRoot $workspace -Pin $pin
            $transfers += [pscustomobject]@{Download=$download;Materialized=$materialized}
        }
    }finally{$token=$null}
    $before=Test-Build08Artifacts -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    if($before.Status -cne 'PASS' -or $before.Artifacts.Count -ne 3 -or -not $before.NoExecution -or $before.RuntimeVerified){throw 'Actual retained artifact verification failed before provider-list-only execution.'}
    if(Test-Path Env:GGDP_ARTIFACT_READ_TOKEN){throw 'Artifact token remained in environment.'}
    if(-not (Test-Build15ApprovedLab)){throw 'Runtime lab approval changed.'}
    # Separate explicitly approved execution task, never in #88 read-only job.
    & (Join-Path $repo 'tests/unit/BUILD-15.Tests.ps1') -Live -ArtifactWorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    $actual=Join-Path $workspace 'reports/build/BUILD-15.actual.json'
    if(-not (Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $workspace)){throw 'Unsafe provider evidence.'}
    $proof=Read-JsonFile -Path $actual
    $after=Test-Build08Artifacts -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    if($proof.Id -cne 'BUILD-15' -or $proof.Status -cne 'PASS' -or $proof.Task -cne '095' -or
        $proof.Head -cne $env:GGDP_RUNTIME_LAB_SHA -or $proof.Branch -cne $env:GGDP_RUNTIME_LAB_BRANCH -or
        $proof.DispatchHead -cne $env:GITHUB_SHA -or $proof.RunId -cne $env:GITHUB_RUN_ID -or $proof.Results.Count -ne 3 -or
        -not $proof.ProviderRegistryVerified -or -not $proof.ProviderListOnly -or -not $proof.NoRemoteCommand -or
        $proof.RemoteProviderConnectionAttempted -or $proof.UserConfigUsed -or -not $proof.NoInstall -or -not $proof.NoBuild -or
        $proof.DriveRuntimeVerified -or $proof.MountRuntimeVerified -or
        $after.Status -cne 'PASS' -or $after.Artifacts.Count -ne 3 -or [IO.File]::ReadAllText($sentinel) -cne 'protected synthetic fixture unchanged'){
        throw 'Provider-list-only evidence, input artifact or protected sentinel check failed.'
    }
    for($index=0;$index -lt 3;$index++){
        $inputRow=$before.Artifacts[$index];$afterRow=$after.Artifacts[$index];$resultRow=$proof.Results[$index]
        if($inputRow.Profile -cne $resultRow.Profile -or $inputRow.Artifact -cne $resultRow.Artifact -or
            $inputRow.Sha256 -cne $resultRow.ArtifactSha256 -or $inputRow.Bytes -ne $resultRow.ArtifactBytes -or
            $inputRow.RunId -cne $resultRow.BuildRunId -or $inputRow.ArtifactId -cne $resultRow.ArtifactId -or
            $inputRow.TestedHead -cne $resultRow.BuildTestedHead -or $inputRow.DispatchHead -cne $resultRow.BuildDispatchHead -or
            $inputRow.ArchiveSha256 -cne $resultRow.ArchiveSha256 -or
            $inputRow.Sha256 -cne $resultRow.BeforeSHA256 -or $inputRow.Sha256 -cne $resultRow.AfterSHA256 -or
            $resultRow.Status -cne 'PASS' -or $resultRow.Stage -cne 'complete' -or -not $resultRow.Valid -or
            $resultRow.ExitCode -ne 0 -or $resultRow.StderrBytes -ne 0 -or $resultRow.StdoutBytes -lt 1 -or
            $resultRow.StdoutBytes -gt 8MB -or $resultRow.StdoutSHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or
            $resultRow.PriorVersionRunId -cne '52813905748' -or $resultRow.PriorVersionReportGitBlob -cne '5182025a926665bb4f2e19120a73edf14f7b7aa6' -or
            -not $resultRow.ExecutionVerified -or -not $resultRow.ProviderRegistryVerified -or -not $resultRow.VerifiedInputUnchanged -or
            -not $resultRow.PrivateConfigUnchanged -or -not $resultRow.NoRemoteCommand -or $resultRow.RemoteProviderConnectionAttempted -or
            $resultRow.UserConfigUsed -or $resultRow.DriveRuntimeVerified -or $resultRow.MountRuntimeVerified -or
            $resultRow.Missing.Count -ne 0 -or $resultRow.Unexpected.Count -ne 0 -or $resultRow.UnexpectedAliases.Count -ne 0 -or $resultRow.HiddenRequired.Count -ne 0){
            throw 'Provider registry result differs from exact verified retained input or expected provider scope.'
        }
        foreach($field in @('Profile','Artifact','Sha256','Bytes','RunId','ArtifactId','ArchiveSha256','ArchiveBytes','TestedHead','DispatchHead')){
            if($inputRow.$field -cne $afterRow.$field){throw 'Input artifact identity changed during provider-list-only probe.'}
        }
    }
    $proof['Transfers']=$transfers
    $proof['InputArtifactsUnchanged']=$true
    $proof['ProtectedSentinelUnchanged']=$true
    $proof['ExactCheckoutVerified']=$true
    $proof['ArtifactReadTokenRemoved']=$true
    $proof['NoExecutableUpload']=$true
    $evidence=Join-Path $base 'BUILD-15.lab.json'
    Write-JsonFile -Path $evidence -Data $proof
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "evidence_path=$evidence" -Encoding utf8
    Write-Output 'ACTUAL BUILD-15 LAB COMPLETE: three accepted real artifacts, exact local provider-list-only execution, all input hashes unchanged.'

} finally {
    $token=$null
    Remove-Item Env:GGDP_ARTIFACT_READ_TOKEN -ErrorAction SilentlyContinue
}
# Hosted disposable VM removed by platform. No binary upload or user data.
