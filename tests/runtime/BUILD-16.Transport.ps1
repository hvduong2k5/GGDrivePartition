#requires -Version 7.2
# Exact accepted BUILD-08 helper bodies, runtime blob da41465ce4551b84ae71a7df2b735346da2443d5.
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
