#requires -Version 7.2
# Official provenance: https://rclone.org/release_signing/ and https://rclone.org/KEYS.
function Get-Src06TrustedFingerprints {
    @('E3B358DC858FB307F48170B9CB0DBEBC5F32C81D','FBF737ECE9F8AB18604BD2AC93935E02FF3B54FA')
}
function Get-Src06ReleaseTag {
    param([string]$Version)
    if ($Version -cnotmatch '\Av?(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z' -or $Version.Length -gt 40) { throw 'Specify a stable exact release version.' }
    if ($Version.StartsWith('v')) { return $Version }
    return 'v'+$Version
}
function Get-Src06OfficialBytes {
    param([uri]$Uri,[int]$TimeoutSeconds)
    if ($Uri.Scheme -cne 'https' -or !$Uri.IsDefaultPort -or $Uri.UserInfo -or $Uri.Query -or $Uri.Fragment -or
        -not (($Uri.Host -ceq 'rclone.org' -and $Uri.AbsolutePath -ceq '/KEYS') -or
         ($Uri.Host -ceq 'downloads.rclone.org' -and $Uri.AbsolutePath -cmatch '\A/v[0-9]+\.[0-9]+\.[0-9]+/SHA256SUMS\z'))) { throw 'Non-official checksum/key URL rejected.' }
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false; $handler.UseCookies=$false; $handler.UseDefaultCredentials=$false
    $client=[Net.Http.HttpClient]::new($handler); $client.DefaultRequestHeaders.UserAgent.ParseAdd('GGDrivePartition-preflight/1')
    $cts=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($TimeoutSeconds))
    $res=$null; $stream=$null; $out=[IO.MemoryStream]::new()
    try {
        $res=$client.GetAsync($Uri,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$cts.Token).GetAwaiter().GetResult()
        if (!$res.IsSuccessStatusCode -or $res.Content.Headers.ContentLength -gt 256KB) { throw 'Official GET failed or exceeded bound.' }
        $stream=$res.Content.ReadAsStreamAsync($cts.Token).GetAwaiter().GetResult(); $buffer=[byte[]]::new(8192)
        do {
            $n=$stream.ReadAsync($buffer,0,$buffer.Length,$cts.Token).GetAwaiter().GetResult()
            if ($out.Length+$n -gt 256KB) { throw 'Official response exceeds bound.' }
            $out.Write($buffer,0,$n)
        } while ($n -gt 0)
        if ($out.Length -eq 0) { throw 'Empty response.' }
        return ,$out.ToArray()
    } finally {
        if ($stream) { $stream.Dispose() }; if ($res) { $res.Dispose() }
        $out.Dispose(); $cts.Dispose(); $client.Dispose()
    }
}
function Assert-Src06SingleClearSigned {
    param([string]$Text)
    if ($Text -cnotmatch '\A-----BEGIN PGP SIGNED MESSAGE-----\r?\n' -or
        $Text -cnotmatch '-----END PGP SIGNATURE-----\r?\n?\z' -or
        [regex]::Matches($Text,'-----BEGIN PGP SIGNED MESSAGE-----').Count -ne 1 -or
        [regex]::Matches($Text,'-----BEGIN PGP SIGNATURE-----').Count -ne 1 -or
        [regex]::Matches($Text,'-----END PGP SIGNATURE-----').Count -ne 1) { throw 'Expected one complete clear-signed message and no unsigned surrounding data.' }
}
function Invoke-Src06Gpg {
    param([string]$Executable,[string]$GpgHome,[string[]]$Arguments,[int]$TimeoutSeconds)
    $p=[Diagnostics.Process]::new()
    try {
        $psi=$p.StartInfo; $psi.FileName=$Executable; $psi.UseShellExecute=$false
        $psi.CreateNoWindow=$true; $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
        foreach ($opt in (@('--no-options','--homedir',$GpgHome,'--batch','--no-tty','--no-autostart','--no-auto-key-retrieve','--no-auto-key-import','--status-fd','2')+$Arguments)) { $psi.ArgumentList.Add($opt) }
        if (!$p.Start()) { throw 'gpg failed to start.' }
        $stdout=$p.StandardOutput.ReadToEndAsync(); $stderr=$p.StandardError.ReadToEndAsync()
        if (!$p.WaitForExit(1000*$TimeoutSeconds)) { throw 'gpg timed out.' }
        if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),1000*$TimeoutSeconds)) { throw 'gpg streams timed out.' }
        [pscustomobject]@{ExitCode=$p.ExitCode; Plaintext=$stdout.Result; Status=$stderr.Result}
    } finally {
        try { if (!$p.HasExited) { $p.Kill($true) } } catch {}
        $p.Dispose()
    }
}
function Read-Src06SignatureStatus {
    param([int]$ExitCode,[string]$Status)
    if ($ExitCode -ne 0 -or $Status -match '(?m)^\[GNUPG:\] (?:BADSIG|ERRSIG|EXPSIG|EXPKEYSIG|REVKEYSIG|NO_PUBKEY|NODATA|FAILURE)\b') { throw 'GPG verification failed.' }
    $valid = @([regex]::Matches($Status,'(?m)^\[GNUPG:\] VALIDSIG (?<fields>[^\r\n]+)'))
    if ($valid.Count -ne 1) { throw 'Expected exactly one cryptographically valid signature.' }
    $fields=$valid[0].Groups['fields'].Value -split ' '
    if ($fields.Count -lt 9) { throw 'Incomplete GPG status.' }
    $signer=$fields[0]; $primary=if ($fields.Count -ge 10) {$fields[9]} else {$signer}
    if ($signer -cnotmatch '\A[0-9A-F]{40}\z' -or $primary -cnotmatch '\A[0-9A-F]{40}\z' -or $primary -cnotin @(Get-Src06TrustedFingerprints)) { throw 'Signer primary fingerprint not approved.' }
    if ($fields[7] -notin @('8','9','10','11')) { throw 'Signature does not use a SHA-2 digest.' }
    [pscustomobject]@{Fingerprint=$signer;PrimaryFingerprint=$primary;HashAlgorithm=$fields[7]}
}
function Convert-Src06SignedChecksums {
    param([string]$VerifiedPlaintext,[string]$Tag)
    $safeTag=Get-Src06ReleaseTag $Tag
    $result=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($line in ($VerifiedPlaintext -split '\r?\n')) {
        if ($line -eq '') { continue }
        if ($line -cnotmatch '\A([0-9a-fA-F]{64}) [ *]([A-Za-z0-9][A-Za-z0-9._-]{0,199})\z') { throw 'Malformed checksum line or unsafe filename.' }
        $digest=$Matches[1].ToLowerInvariant(); $name=$Matches[2]
        if ($name -cne "rclone-$safeTag.tar.gz" -and !$name.StartsWith("rclone-$safeTag-",[StringComparison]::Ordinal)) { throw 'Checksum filename does not match exact release.' }
        if (!$names.Add($name) -or !$result.TryAdd($name,$digest)) { throw 'Duplicate checksum filename.' }
    }
    if ($result.Count -eq 0 -or !$result.ContainsKey("rclone-$safeTag.tar.gz")) { throw 'Official source tar.gz checksum missing.' }
    return ,$result
}
function Get-ReleaseChecksums {
    [CmdletBinding()] param([Parameter(Mandatory,Position=0)][string]$Version,[ValidateRange(5,20)][int]$TimeoutSeconds=12)
    $tag=Get-Src06ReleaseTag $Version; $url="https://downloads.rclone.org/$tag/SHA256SUMS"
    $r=[ordered]@{Id='SRC-06';Status='BLOCKED';Version=$tag;SourceUrl=$url;KeySource='https://rclone.org/KEYS';SignerFingerprint=$null;PrimaryFingerprint=$null;SignatureHashAlgorithm=$null;Checksums=$null;Reason=$null}
    $gpg=Get-Command gpg -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$gpg) { $r.Reason='GPG missing; install manually in lab and retry. No unsigned fallback.'; return [pscustomobject]$r }
    $dir=$null
    try {
        $keys=Get-Src06OfficialBytes -Uri ([uri]$r.KeySource) -TimeoutSeconds $TimeoutSeconds
        $sums=Get-Src06OfficialBytes -Uri ([uri]$url) -TimeoutSeconds $TimeoutSeconds
        Assert-Src06SingleClearSigned -Text ([Text.UTF8Encoding]::new($false,$true).GetString($sums))
        $dir=[IO.Directory]::CreateDirectory([IO.Path]::Combine([IO.Path]::GetTempPath(),('ggdrive-gpg-'+[guid]::NewGuid().ToString('N'))))
        $gpgHome=[IO.Directory]::CreateDirectory([IO.Path]::Combine($dir.FullName,'home')).FullName
        # Precreate an isolated common.conf without use-keyboxd; GnuPG 2.4+ otherwise
        # may require a daemon on fresh homes, conflicting with --no-autostart.
        [IO.File]::WriteAllText([IO.Path]::Combine($gpgHome,'common.conf'), '# isolated public-key-only home')
        $keyPath=[IO.Path]::Combine($dir.FullName,'KEYS'); $sumPath=[IO.Path]::Combine($dir.FullName,'SHA256SUMS')
        [IO.File]::WriteAllBytes($keyPath,$keys); [IO.File]::WriteAllBytes($sumPath,$sums)
        # Use the downloaded public-key packets as an explicit, isolated keyring
        # without importing into any default key database. Pin VALIDSIG below.
        $keyRing=[IO.Path]::Combine($gpgHome,'release.gpg')
        $dearmor=Invoke-Src06Gpg -Executable $gpg.Source -GpgHome $gpgHome -Arguments @('--output',$keyRing,'--dearmor',$keyPath) -TimeoutSeconds $TimeoutSeconds
        if ($dearmor.ExitCode -ne 0 -or ![IO.File]::Exists($keyRing) -or (Get-Item -LiteralPath $keyRing).Length -le 0) {
            $detail=$dearmor.Status.Replace($dir.FullName,'<isolated-temp>')
            $detail=($detail -replace '[\r\n]+','; ')
            if ($detail.Length -gt 500) {$detail=$detail.Substring(0,500)}
            throw ('GPG public key decoding failed (exit '+$dearmor.ExitCode+'): '+$detail)
        }
        $verify=Invoke-Src06Gpg -Executable $gpg.Source -GpgHome $gpgHome -Arguments @('--no-default-keyring','--keyring','release.gpg','--decrypt',$sumPath) -TimeoutSeconds $TimeoutSeconds
        if ($verify.ExitCode -ne 0) {
            $detail=$verify.Status.Replace($dir.FullName,'<isolated-temp>')
            $detail=($detail -replace '[\r\n]+','; ')
            if ($detail.Length -gt 500) {$detail=$detail.Substring(0,500)}
            throw ('GPG signature verification failed (exit '+$verify.ExitCode+'): '+$detail)
        }
        $sig=Read-Src06SignatureStatus -ExitCode $verify.ExitCode -Status $verify.Status
        # Only the authenticated plaintext returned by GPG is parsed, not raw network bytes.
        $r.Checksums=Convert-Src06SignedChecksums -VerifiedPlaintext $verify.Plaintext -Tag $tag
        $r.SignerFingerprint=$sig.Fingerprint; $r.PrimaryFingerprint=$sig.PrimaryFingerprint; $r.SignatureHashAlgorithm=$sig.HashAlgorithm; $r.Status='PASS'
    } catch { $r.Reason='Official signed checksum unavailable or verification failed: '+$_.Exception.Message }
    finally {
        if ($dir) { try { $dir.Delete($true) } catch { $r.Status='BLOCKED'; $r.Checksums=$null; $r.Reason='Isolated temporary keyring cleanup failed.' } }
    }
    [pscustomobject]$r
}
