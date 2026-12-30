# Fixed upstream release pages. Never sends credentials or follows redirects.
function Get-Env06FailureKind {
    param([Parameter(Mandatory)][Exception]$Exception)
    $e = $Exception
    while ($null -ne $e) {
        if ($e -is [OperationCanceledException] -or $e -is [TimeoutException]) { return 'Timeout' }
        if ($e -is [Security.Authentication.AuthenticationException]) { return 'TLS' }
        if ($e -is [Net.Sockets.SocketException]) {
            if ($e.SocketErrorCode -in @('HostNotFound','NoData','TryAgain','NoRecovery')) { return 'DNS' }
            if ($e.SocketErrorCode -eq 'TimedOut') { return 'Timeout' }
        }
        if ($e.PSObject.Properties['HttpRequestError']) {
            switch ([string]$e.HttpRequestError) {
                'NameResolutionError' { return 'DNS' }
                'SecureConnectionError' { return 'TLS' }
            }
        }
        $e = $e.InnerException
    }
    return 'Transport'
}
function Test-InternetConnection {
    [CmdletBinding()]
    param([ValidateRange(1,60)][int]$TimeoutSeconds = 12)
    $r = [ordered]@{Id='ENV-06'; Status='BLOCKED'; Command='HTTPS GET official rclone release pages'; Expected='2xx and non-empty body on both allowed sources'; Actual=@(); Reason=$null}
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseCookies = $false
    $handler.UseDefaultCredentials = $false
    $client = [Net.Http.HttpClient]::new($handler)
    $client.DefaultRequestHeaders.UserAgent.ParseAdd('GGDrivePartition-preflight/1')
    try {
        foreach ($url in @('https://github.com/rclone/rclone/releases','https://rclone.org/downloads/')) {
            $result = [ordered]@{Url=$url; Kind=$null; HttpStatus=$null}
            $cts = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($TimeoutSeconds))
            $response = $null; $stream = $null
            try {
                $response = $client.GetAsync($url,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$cts.Token).GetAwaiter().GetResult()
                $result.HttpStatus = [int]$response.StatusCode
                if ($response.IsSuccessStatusCode) {
                    $stream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                    $b = [byte[]]::new(1)
                    $n = $stream.ReadAsync($b,0,1,$cts.Token).GetAwaiter().GetResult()
                    $result.Kind = if ($n -gt 0) { 'OK' } else { 'EmptyBody' }
                } else { $result.Kind = 'HTTP' }
            } catch { $result.Kind = Get-Env06FailureKind -Exception $_.Exception }
            finally {
                if ($null -ne $stream) { $stream.Dispose() }
                if ($null -ne $response) { $response.Dispose() }
                $cts.Dispose()
            }
            $r.Actual += [pscustomobject]$result
        }
    } finally { $client.Dispose() }
    if (@($r.Actual | Where-Object Kind -ne 'OK').Count -eq 0) { $r.Status='PASS' }
    else { $r.Reason='Source not reachable; inspect HTTP status or transport kind. Proxy settings unchanged.' }
    [pscustomobject]$r
}
