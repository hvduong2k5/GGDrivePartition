#requires -Version 7.2
# Separate manual #100 synthetic-listremotes execution lab. Exact read-only retained transport bodies
# from accepted BUILD-08 runtime blob da41465ce4551b84ae71a7df2b735346da2443d5.
# Transport copied byte-exact from accepted BUILD-14 VersionLab. No execution is added to BUILD-08/14 or any other workflow.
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
        $env:GGDP_AUTH02_APPROVED -cne 'true' -or $env:GGDP_RUNTIME_LAB_TASK -cne '100' -or
        $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
        $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '-100(?:-|\z)' -or
        $env:GGDP_RUNTIME_LAB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z' -or
        [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64'){
        throw 'BLOCKED: exact approved hosted synthetic-listremotes workflow required.'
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
    . (Join-Path $repo 'scripts/prepare.ps1')
    . (Join-Path $repo 'scripts/build.ps1')
    . (Join-Path $repo 'scripts/mount.ps1')
    if(-not (Test-Auth02ApprovedLab)){throw 'BLOCKED: reviewed synthetic-listremotes gate refused.'}
    $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
    $base=Join-Path $runnerTemp ('ggdp-synthetic-listremotes-'+[Guid]::NewGuid().ToString('N'))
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
    if($before.Status -cne 'PASS' -or $before.Artifacts.Count -ne 3 -or -not $before.NoExecution -or $before.RuntimeVerified){throw 'Actual retained artifact verification failed before synthetic-listremotes execution.'}
    if(Test-Path Env:GGDP_ARTIFACT_READ_TOKEN){throw 'Artifact token remained in environment.'}
    if(-not (Test-Auth02ApprovedLab)){throw 'Runtime lab approval changed.'}
    # Separate explicitly approved execution task, never in #88 read-only job.
    & (Join-Path $repo 'tests/unit/AUTH-02.Tests.ps1') -Live -ArtifactWorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    $actual=Join-Path $workspace 'reports/auth/AUTH-02.actual.json'
    if(-not (Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $workspace)){throw 'Unsafe synthetic listremotes evidence.'}
    $proof=Read-JsonFile -Path $actual
    $after=Test-Build08Artifacts -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    if($proof.Id -cne 'AUTH-02' -or $proof.Status -cne 'PASS' -or $proof.Task -cne '100' -or
        $proof.Head -cne $env:GGDP_RUNTIME_LAB_SHA -or $proof.Branch -cne $env:GGDP_RUNTIME_LAB_BRANCH -or
        $proof.DispatchHead -cne $env:GITHUB_SHA -or $proof.RunId -cne $env:GITHUB_RUN_ID -or $proof.Results.Count -ne 9 -or
        $proof.ActualListRemotesCount -ne 6 -or $proof.MissingConfigNoExecutionCount -ne 3 -or
        -not $proof.SyntheticOnly -or $proof.RawOutputRetained -or -not $proof.NoUserConfig -or -not $proof.NoRemoteCommand -or
        $proof.RemoteAccessAttempted -or $proof.AuthenticationAttempted -or -not $proof.NoInstall -or -not $proof.NoBuild -or $proof.MountRuntimeVerified -or
        $after.Status -cne 'PASS' -or $after.Artifacts.Count -ne 3 -or [IO.File]::ReadAllText($sentinel) -cne 'protected synthetic fixture unchanged'){
        throw 'Synthetic listremotes proof, retained input or protected sentinel check failed.'
    }
    for($index=0;$index -lt 3;$index++){
        $inputRow=$before.Artifacts[$index];$afterRow=$after.Artifacts[$index]
        foreach($kind in @('missing','empty','synthetic')){
            $matching=@($proof.Results | Where-Object { $_.Profile -ceq $inputRow.Profile -and $_.FixtureKind -ceq $kind })
            if($matching.Count -ne 1){throw 'Expected one exact synthetic case per profile.'}
            $resultRow=$matching[0];$fixture=Get-Auth02ExpectedFixture -FixtureKind $kind
            if($inputRow.Artifact -cne $resultRow.Artifact -or $inputRow.Sha256 -cne $resultRow.ArtifactSha256 -or
                $inputRow.Bytes -ne $resultRow.ArtifactBytes -or $inputRow.RunId -cne $resultRow.BuildRunId -or $inputRow.ArtifactId -cne $resultRow.ArtifactId -or
                $resultRow.Status -cne 'PASS' -or -not $resultRow.ExecutableVerified -or -not $resultRow.SyntheticAliasesOnly -or
                -not $resultRow.ConfigUnchanged -or $resultRow.RelativeConfigPath -cne ('config/'+$fixture.FileName) -or
                $resultRow.RawOutputRetained -or -not $resultRow.NoUserConfig -or -not $resultRow.NoRemoteCommand -or
                $resultRow.RemoteAccessAttempted -or $resultRow.AuthenticationAttempted -or -not $resultRow.NoInstall -or -not $resultRow.NoBuild -or $resultRow.MountRuntimeVerified){
                throw 'Synthetic listremotes receipt differs from exact verified retained input or safe scope.'
            }
            if($kind -ceq 'missing'){
                if(-not $resultRow.MissingConfigHandled -or $resultRow.ConfigExists -or $resultRow.ExecutionVerified -or $resultRow.InvocationAttempted -or $resultRow.RemoteCount -ne 0){
                    throw 'Missing-config case must not execute or return aliases.'
                }
            }else{
                $knownDigest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($fixture.Bytes)).ToLowerInvariant()
                if($resultRow.Stage -cne 'complete' -or -not $resultRow.ConfigExists -or -not $resultRow.ExecutionVerified -or -not $resultRow.InvocationAttempted -or
                    -not $resultRow.InputArtifactUnchanged -or $resultRow.ExitCode -ne 0 -or $resultRow.StderrBytes -ne 0 -or
                    $resultRow.ConfigBytes -ne $fixture.Bytes.Length -or $resultRow.ConfigBeforeSha256 -cne $knownDigest -or $resultRow.ConfigAfterSha256 -cne $knownDigest -or
                    $inputRow.Sha256 -cne $resultRow.ArtifactBeforeSha256 -or $inputRow.Sha256 -cne $resultRow.ArtifactAfterSha256 -or
                    $resultRow.RemoteCount -ne $fixture.Names.Count -or ($resultRow.RemoteNames -join '|') -cne ($fixture.Names -join '|')){
                    throw 'Actual synthetic listremotes output or immutable-input proof differs.'
                }
            }
        }
        foreach($field in @('Profile','Artifact','Sha256','Bytes','RunId','ArtifactId','ArchiveSha256','ArchiveBytes','TestedHead','DispatchHead')){
            if($inputRow.$field -cne $afterRow.$field){throw 'Input artifact identity changed during synthetic listremotes probe.'}
        }
    }
    $missingFile=[IO.Path]::Combine($workspace,'config','auth02-missing.conf')
    if([IO.File]::Exists($missingFile) -or [IO.Directory]::Exists($missingFile)){throw 'Missing fixture created.'}
    foreach($kind in @('empty','synthetic')){
        $fixture=Get-Auth02ExpectedFixture -FixtureKind $kind
        $fixtureFile=[IO.Path]::Combine($workspace,'config',$fixture.FileName)
        $guard=Open-Build14ArtifactGuard -Path $fixtureFile
        try{$null=Get-Auth02FixtureFacts -Stream $guard -Expected $fixture}finally{$guard.Dispose()}
    }
    $proof['Transfers']=$transfers
    $proof['InputArtifactsUnchanged']=$true
    $proof['ProtectedSentinelUnchanged']=$true
    $proof['ExactCheckoutVerified']=$true
    $proof['ArtifactReadTokenRemoved']=$true
    $proof['NoExecutableUpload']=$true
    $evidence=Join-Path $base 'AUTH-02.lab.json'
    Write-JsonFile -Path $evidence -Data $proof
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "evidence_path=$evidence" -Encoding utf8
    Write-Output 'ACTUAL AUTH-02 LAB COMPLETE: six real synthetic local listremotes invocations and three missing-config no-execution cases, all input hashes unchanged.'

} finally {
    $token=$null
    Remove-Item Env:GGDP_ARTIFACT_READ_TOKEN -ErrorAction SilentlyContinue
}
# Hosted disposable VM removed by platform. No binary upload or user data.
