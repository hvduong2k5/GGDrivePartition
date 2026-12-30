#requires -Version 7.2
# Dedicated manual task132 synthetic config metadata only. Reviewed retained
# transport functions from BUILD14 VersionLab accepted blob
# 693887c7e261e6432ffa82bf7eee2d4066a67b11 with private names only.
# No execution added to original BUILD08 read-only artifact workflow.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
function New-Rest01ApiRequest {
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
function Read-Rest01ApiMetadata {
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
function Invoke-Rest01RetainedZip {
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
        $request=New-Rest01ApiRequest -Uri $api -Token $Token
        $response=$client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$deadline.Token).GetAwaiter().GetResult()
        $metadata=Read-Rest01ApiMetadata -Response $response -CancellationToken $deadline.Token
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
        $request=New-Rest01ApiRequest -Uri ([uri]($api.AbsoluteUri+'/zip')) -Token $Token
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
    # Explicit separated hosted task132 gate before token receive and
    # any repository loading. Actual HEAD/branch independent verification.
    if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
        $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GITHUB_WORKFLOW_REF -cne 'hvduong2k5/GGDrivePartition/.github/workflows/rest01-config-path-lab.yml@refs/heads/main' -or
        $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
        $env:GGDP_REST01_APPROVED -cne 'true' -or $env:GGDP_REST01_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
        $env:GGDP_REST01_BRANCH -cnotmatch '-132(?:-|\z)' -or $env:GGDP_REST01_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z' -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64') {throw 'BLOCKED: exact task132 approved hosted local-only metadata lab required.'}
    $token=$env:GGDP_ARTIFACT_READ_TOKEN
    if ([string]::IsNullOrWhiteSpace($token)) {throw 'BLOCKED: retained artifact read token unavailable.'}
    Remove-Item Env:GGDP_ARTIFACT_READ_TOKEN -ErrorAction Stop
    $git=Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $actualHead=& $git.Source -C $repo rev-parse HEAD
    if ($LASTEXITCODE -ne 0 -or @($actualHead).Count -ne 1 -or ([string]$actualHead).Trim() -cne $env:GGDP_REST01_SHA) {throw 'Reviewed task HEAD changed.'}
    $actualBranch=& $git.Source -C $repo symbolic-ref --short HEAD
    if ($LASTEXITCODE -ne 0 -or @($actualBranch).Count -ne 1 -or ([string]$actualBranch).Trim() -cne $env:GGDP_REST01_BRANCH) {throw 'Reviewed task branch changed.'}
    . (Join-Path $repo 'scripts/env.ps1')
    . (Join-Path $repo 'scripts/prepare.ps1')
    . (Join-Path $repo 'scripts/build.ps1')
    . (Join-Path $repo 'scripts/mount.ps1')
    . (Join-Path $repo 'scripts/backup-config.ps1')
    if (!(Test-Rest01ApprovedLab)) {throw 'BLOCKED: dedicated config metadata gate refused.'}
    $null=Get-Rest01AuthEvidence
    $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
    $base=Join-Path $runnerTemp ('ggdp-rest01-metadata-'+[Guid]::NewGuid().ToString('N'))
    if (!(Test-PathWithinWorkspace -Path $base -WorkspaceRoot $runnerTemp) -or (Test-Path -LiteralPath $base)) {throw 'Fresh disposable task132 lab required.'}
    [void][IO.Directory]::CreateDirectory($base)
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'protected synthetic fixture unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $null=Resolve-Build08Scope -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    $zipRoot=Join-Path $workspace 'work/artifact-zips'
    if (!(Test-PathWithinWorkspace -Path $zipRoot -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $zipRoot)) {throw 'Fresh private archive stage required.'}
    [void][IO.Directory]::CreateDirectory($zipRoot)
    $transfers=@()
    try {
        foreach ($name in @('stock','plus')) {
            $pin=Get-Build08AcceptedArtifact -Profile $name
            $zipPath=Join-Path $zipRoot "$name.zip"
            $download=Invoke-Rest01RetainedZip -Pin $pin -ZipPath $zipPath -WorkspaceRoot $workspace -Token $token
            $materialized=Expand-Build08VerifiedZip -ZipPath $zipPath -WorkspaceRoot $workspace -Pin $pin
            $transfers += [pscustomobject]@{Download=$download;Materialized=$materialized}
        }
    } finally {$token=$null}
    if ((Test-Path Env:GGDP_ARTIFACT_READ_TOKEN) -or !(Test-Rest01ApprovedLab)) {throw 'Task132 runtime scope/token changed.'}
    $before=@(foreach ($name in @('stock','plus')) {
        $path=[IO.Path]::GetFullPath((Join-Path $workspace (Get-Build08ProfilePath -Profile $name)))
        Test-ExecutableExists -Path $path -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    })
    if ($before.Count -ne 2 -or @($before | Where-Object {$_.Status -cne 'PASS' -or !$_.NoExecution -or $_.RuntimeVerified}).Count) {throw 'Actual retained Stock/Plus precheck failed.'}
    & (Join-Path $repo 'tests/unit/REST-01.Tests.ps1') -Live -ArtifactWorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    $actual=Join-Path $workspace 'reports/rest/REST-01.actual.json'
    if (!(Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $workspace)) {throw 'Unsafe private task132 evidence.'}
    $proof=Read-JsonFile -Path $actual
    $after=@(foreach ($name in @('stock','plus')) {
        $path=[IO.Path]::GetFullPath((Join-Path $workspace (Get-Build08ProfilePath -Profile $name)))
        Test-ExecutableExists -Path $path -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    })
    if ($proof.Id -cne 'REST-01' -or $proof.Status -cne 'PASS' -or $proof.Stage -cne 'complete' -or
        $proof.Head -cne $env:GGDP_REST01_SHA -or $proof.Branch -cne $env:GGDP_REST01_BRANCH -or $proof.RunId -cne $env:GITHUB_RUN_ID -or
        $proof.Results.Count -ne 4 -or !$proof.ActualPathAndAliasVerified -or !$proof.TrueDefaultAndExplicitVerified -or !$proof.NoUserConfig -or !$proof.NoRemoteConnection -or
        $proof.RunningMountObserved -or $after.Count -ne 2 -or [IO.File]::ReadAllText($sentinel) -cne 'protected synthetic fixture unchanged') {throw 'Local config proof/input/sentinel postcheck failed.'}
    for ($i=0;$i -lt 2;$i++) {
        $first=$before[$i];$last=$after[$i]
        if ($last.Status -cne 'PASS' -or !$last.NoExecution -or $last.RuntimeVerified) {throw 'Retained artifact postcheck failed.'}
        foreach ($field in @('Profile','Artifact','Sha256','Bytes','RunId','ArtifactId','ArchiveSha256','ArchiveBytes','TestedHead','DispatchHead')) {
            if ($first.$field -cne $last.$field) {throw 'Retained artifact identity changed.'}
        }
        foreach ($j in @(($i*2),($i*2+1))) {
            $row=$proof.Results[$j]
            if ($row.Status -cne 'PASS' -or $row.Profile -cne $first.Profile -or $row.Artifact -cne $first.Artifact -or
                $row.ArtifactSha256 -cne $first.Sha256 -or $row.ArtifactBytes -ne $first.Bytes -or $row.BuildRunId -cne $first.RunId -or $row.ArtifactId -cne $first.ArtifactId -or
                !$row.RuntimePathObserved -or !$row.ConfiguredAliasVerified -or !$row.SyntheticConfigsUnchanged -or !$row.InputArtifactUnchanged -or
                !$row.NoUserConfig -or !$row.NoRemoteConnection -or !$row.NoOAuth -or !$row.NoMount -or $row.RunningMountObserved) {throw 'Actual config receipt differs from exact retained input.'}
        }
    }
    $proof['Transfers']=$transfers;$proof['InputArtifactsUnchanged']=$true;$proof['ProtectedSentinelUnchanged']=$true;$proof['ExactCheckoutVerified']=$true
    $proof['ArtifactReadTokenRemoved']=$true;$proof['NoExecutableUpload']=$true;$proof['NoConfigUpload']=$true
    $evidence=Join-Path $base 'REST-01.lab.json'
    Write-JsonFile -Path $evidence -Data $proof
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "evidence_path=$evidence" -Encoding utf8
    Write-Output 'ACTUAL REST-01 LAB COMPLETE: two real retained EXEs, four exact local synthetic config metadata cases, no real remote or user config; inputs and sentinel unchanged.'
} finally {$token=$null;Remove-Item Env:GGDP_ARTIFACT_READ_TOKEN -ErrorAction SilentlyContinue}
