# Official release allowlist: deliberately no "latest", arbitrary URL or caller-supplied hash.
# Review new releases and hashes at https://github.com/winfsp/winfsp/releases/tag/v2.2
function Get-Env07ReleasePin {
    param([string]$Version = '2.2.26323')
    if ($Version -cne '2.2.26323') { return $null }
    [pscustomobject]@{
        Version = $Version
        FileName = 'winfsp-2.2.26323.msi'
        Release = 'https://github.com/winfsp/winfsp/releases/tag/v2.2'
        Url = 'https://github.com/winfsp/winfsp/releases/download/v2.2/winfsp-2.2.26323.msi'
        SHA256 = '36CE01F9EEDBBE6842B7FB4BEDC79D7D4F71983E8ACEB6877B46A07B331C7E19'
    }
}
function Test-Env07Redirect {
    param([uri]$Uri)
    if (!$Uri.IsAbsoluteUri) { return $false }
    return ($Uri.Scheme -ceq 'https' -and $Uri.IsDefaultPort -and !$Uri.UserInfo -and
        $Uri.Host -in @('release-assets.githubusercontent.com', 'objects.githubusercontent.com'))
}
function Test-Env07OfficialInstaller {
    param([string]$Path, [string]$Version = '2.2.26323')
    $pin = Get-Env07ReleasePin -Version $Version
    $result = [ordered]@{ Status = 'FAIL'; Hash = $null; Signature = $null; Signer = $null; Reason = $null }
    if (!$pin) { $result.Reason = 'Version is not pinned.'; return [pscustomobject]$result }
    try {
        $result.Hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
        if ($result.Hash -cne $pin.SHA256) { $result.Reason = 'SHA-256 mismatch.'; return [pscustomobject]$result }
        $sig = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
        $result.Signature = [string]$sig.Status
        if ($sig.Status -ne 'Valid' -or !$sig.SignerCertificate) {
            $result.Reason = 'Windows Authenticode signature is not valid.'
            return [pscustomobject]$result
        }
        $result.Signer = $sig.SignerCertificate.Subject
        $result.Status = 'PASS'
    } catch { $result.Reason = $_.Exception.GetType().Name }
    [pscustomobject]$result
}
function Get-OfficialWinFspInstaller {
    [CmdletBinding()]
    param([string]$Version = '2.2.26323', [ValidateRange(5,75)][int]$TimeoutSeconds = 45)
    $pin = Get-Env07ReleasePin -Version $Version
    $r = [ordered]@{ Id='ENV-07'; Status='BLOCKED'; Command='HTTPS GET pinned MSI; Get-FileHash SHA256; Get-AuthenticodeSignature'; Expected='Official MSI with a pinned SHA-256 and Valid Authenticode'; Actual=$null; Path=$null; Reason=$null }
    if (!$pin) { $r.Reason = 'Version is not pinned; review official release and hash before use.'; return [pscustomobject]$r }
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { $r.Reason='Windows Authenticode required.'; return [pscustomobject]$r }
    $dir = $null; $file = $null
    $handler = $null; $client = $null; $cts = $null; $response = $null; $stream = $null; $out = $null
    try {
        # No caller path argument. Unique lab folder under temp; no overwrite.
        $dir = [IO.Directory]::CreateDirectory([IO.Path]::Combine([IO.Path]::GetTempPath(),('ggdrive-winfsp-'+[guid]::NewGuid().ToString('N'))))
        $file = [IO.Path]::Combine($dir.FullName,$pin.FileName)
        $handler = [Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $handler.UseCookies = $false
        $handler.UseDefaultCredentials = $false
        $client = [Net.Http.HttpClient]::new($handler)
        $client.DefaultRequestHeaders.UserAgent.ParseAdd('GGDrivePartition-preflight/1')
        $cts = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($TimeoutSeconds))
        $u = [uri]$pin.Url
        for ($hop=0; $hop -lt 4; $hop++) {
            $response = $client.GetAsync($u,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$cts.Token).GetAwaiter().GetResult()
            if ($response.IsSuccessStatusCode) { break }
            if ([int]$response.StatusCode -notin @(301,302,303,307,308)) { throw 'Official MSI GET failed.' }
            $location = $response.Headers.Location
            $response.Dispose(); $response = $null
            if (!$location -or !(Test-Env07Redirect -Uri $location)) { throw 'Untrusted redirect.' }
            $u = $location
        }
        if (!$response -or !$response.IsSuccessStatusCode) { throw 'Download unavailable after bounded redirects.' }
        $cap = 64MB
        if ($response.Content.Headers.ContentLength -gt $cap) { throw 'MSI exceeds size limit.' }
        $stream = $response.Content.ReadAsStreamAsync($cts.Token).GetAwaiter().GetResult()
        $out = [IO.FileStream]::new($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $buffer = [byte[]]::new(65536)
        $total = 0L
        do {
            $count = $stream.ReadAsync($buffer,0,$buffer.Length,$cts.Token).GetAwaiter().GetResult()
            $total += $count
            if ($total -gt $cap) { throw 'MSI exceeds size limit.' }
            $out.Write($buffer,0,$count)
        } while ($count -gt 0)
        $out.Dispose(); $out = $null
        $verified = Test-Env07OfficialInstaller -Path $file -Version $Version
        $r.Actual = [ordered]@{Version=$Version; FileName=$pin.FileName; Release=$pin.Release; Url=$pin.Url; ExpectedSHA256=$pin.SHA256; SHA256=$verified.Hash; Authenticode=$verified.Signature; Signer=$verified.Signer; Bytes=$total}
        if ($verified.Status -ne 'PASS') { $r.Status='FAIL'; $r.Reason=$verified.Reason }
        else { $r.Status='PASS'; $r.Path=$file }
    } catch { $r.Reason=$_.Exception.GetType().Name }
    finally {
        if ($out) { $out.Dispose() }
        if ($stream) { $stream.Dispose() }
        if ($response) { $response.Dispose() }
        if ($cts) { $cts.Dispose() }
        if ($client) { $client.Dispose() } elseif ($handler) { $handler.Dispose() }
        # On a failed verification, never return or leave a usable installer.
        if ($r.Status -ne 'PASS' -and $dir) {
            try {
                if ($file -and [IO.File]::Exists($file)) { [IO.File]::Delete($file) }
                $dir.Delete($false)
            } catch { $r.Reason = 'Verification failed; own temp file cleanup failed, do not use it.' }
        }
    }
    [pscustomobject]$r
}
