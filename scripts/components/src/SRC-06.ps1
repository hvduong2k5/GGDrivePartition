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
# All local pathname arguments are translated according to the selected GPG build;
# no shell expansion, PATH-based cygpath lookup, or conversion outside our lab root.

function Test-Src06WindowsSegments {
    param([string]$Path)
    if ($Path -cnotmatch '\A[A-Za-z]:[\\/][^:*?"<>|\x00-\x1f]*\z') { return $false }
    $segments=@($Path.Substring(3) -split '[\\/]')
    foreach ($part in $segments) {
        if ($part -eq '') { continue }
        if ($part -match '\A[.]{1,2}\z|[. ]\z|\A |~|\A(?:CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(?:\.|\z)') { return $false }
    }
    return $true
}

function Assert-Src06LocalPath {
    param([Parameter(Mandatory)][string]$Path,[switch]$VerifyPhysicalVolume)
    if (![IO.Path]::IsPathFullyQualified($Path) -or $Path -match '[\x00-\x1f]' -or
        $Path -match '(?:\A|[\\/])\.{1,2}(?:[\\/]|\z)') { throw 'Non-canonical local pathname rejected.' }
    if ($IsWindows) {
        if (!(Test-Src06WindowsSegments $Path)) { throw 'Non-local, reserved or aliased Windows pathname rejected.' }
        $full=[IO.Path]::GetFullPath($Path)
        if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($full)).DriveType -ne [IO.DriveType]::Fixed) {
            throw 'A fixed local volume is required.'
        }
    } else { $full=[IO.Path]::GetFullPath($Path) }
    # Reject reparse points from target through every existing ancestor. Check even
    # missing destination parents; the destination itself need not exist yet.
    $chain=[Collections.Generic.List[string]]::new()
    $at=$full
    while ($at) {
        $chain.Add($at)
        $parent=[IO.Path]::GetDirectoryName($at)
        if (!$parent -or $parent -eq $at) { break }
        $at=$parent
    }
    $chain.Reverse()
    foreach ($part in $chain) {
        try {
            if (([IO.File]::GetAttributes($part) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Reparse pathname rejected.' }
        } catch [IO.FileNotFoundException] { break } catch [IO.DirectoryNotFoundException] { break }
    }
    if ($VerifyPhysicalVolume -and $IsWindows) { Assert-Src06PhysicalVolume -Path $full }
    return $full
}
function Assert-Src06PhysicalVolume {
    param([string]$Path)
    if (!$IsWindows) { return }
    # Use the already-accepted ENV-09 physical-partition guard, not a weaker
    # DriveInfo-only check. The fixed repo-relative path is validated before load.
    $component=Assert-Src06LocalPath ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../env/ENV-09.ps1')))
    if (![IO.File]::Exists($component)) { throw 'BLOCKED: accepted ENV-09 volume guard must be integrated.' }
    . $component
    $letter=[IO.Path]::GetPathRoot($Path).Substring(0,2).ToUpperInvariant()
    if (!(Test-GgdpWorkspaceLocalVolume -Letter $letter)) { throw 'Verified physical fixed local partition required; no network/SUBST/mount-only volume.' }
}
function Get-Src06OwnedPath {
    param([string]$Path,[string]$OwnedRoot)
    $root=Assert-Src06LocalPath $OwnedRoot
    if (![IO.Directory]::Exists($root)) { throw 'Owned isolated directory missing.' }
    # Reject lexical escape before touching the candidate or any of its ancestors.
    if (![IO.Path]::IsPathFullyQualified($Path)) { throw 'GPG pathname must be absolute.' }
    $candidate=[IO.Path]::GetFullPath($Path)
    $comparison=if ($IsWindows) {[StringComparison]::OrdinalIgnoreCase} else {[StringComparison]::Ordinal}
    $prefix=[IO.Path]::TrimEndingDirectorySeparator($root)+[IO.Path]::DirectorySeparatorChar
    if (!$candidate.StartsWith($prefix,$comparison)) { throw 'GPG pathname escaped the owned isolated directory.' }
    return Assert-Src06LocalPath $Path
}

# Own exactly one unique, marked directory under an already-validated private
# local temp parent. No writes occur before full parent-chain/volume preflight.
function New-Src06OwnedTemp {
    param([Parameter(Mandatory)][string]$Parent)
    $parentPath=Assert-Src06LocalPath -Path $Parent -VerifyPhysicalVolume
    if (![IO.Directory]::Exists($parentPath)) { throw 'Temporary parent must already exist.' }
    $nonce=[guid]::NewGuid().ToString('N')
    $path=[IO.Path]::Combine($parentPath,'ggdrive-gpg-'+$nonce)
    $null=Assert-Src06LocalPath $path
    if ([IO.Directory]::Exists($path) -or [IO.File]::Exists($path)) { throw 'Temporary candidate already exists.' }
    $dir=[IO.Directory]::CreateDirectory($path)
    $markerPath=[IO.Path]::Combine($dir.FullName,'.ggdp-owner')
    # Validate freshly created root and marker destination before first file write.
    $null=Assert-Src06LocalPath -Path $dir.FullName -VerifyPhysicalVolume
    $null=Get-Src06OwnedPath $markerPath $dir.FullName
    $marker='GGDrivePartition isolated GPG '+$nonce
    $stream=[IO.File]::Open($markerPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $bytes=[Text.Encoding]::ASCII.GetBytes($marker)
        $stream.Write($bytes,0,$bytes.Length)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
    [pscustomobject]@{Root=$dir.FullName;Parent=$parentPath;Nonce=$nonce;Marker=$marker}
}
function Assert-Src06Ownership {
    param([Parameter(Mandatory)][pscustomobject]$Owned)
    if ($Owned.Nonce -cnotmatch '\A[0-9a-f]{32}\z') { throw 'Invalid temp ownership token.' }
    $parent=Assert-Src06LocalPath -Path $Owned.Parent -VerifyPhysicalVolume
    if (![IO.Directory]::Exists($parent)) { throw 'Owned parent missing.' }
    $expected=[IO.Path]::Combine($parent,'ggdrive-gpg-'+$Owned.Nonce)
    $root=Get-Src06OwnedPath $Owned.Root $parent
    if ($root -cne $expected -or ![IO.Directory]::Exists($root)) { throw 'Owned temp root mismatch.' }
    $marker=Get-Src06OwnedPath ([IO.Path]::Combine($root,'.ggdp-owner')) $root
    $expectedMarker='GGDrivePartition isolated GPG '+$Owned.Nonce
    if ($Owned.Marker -cne $expectedMarker -or ![IO.File]::Exists($marker)) { throw 'Missing ownership marker.' }
    $markerInfo=[IO.FileInfo]::new($marker)
    if ($markerInfo.Length -ne $expectedMarker.Length -or [IO.File]::ReadAllText($marker) -cne $expectedMarker) { throw 'Invalid ownership marker.' }
    return $root
}

function Write-Src06OwnedBytes {
    param([pscustomobject]$Owned,[string]$Path,[byte[]]$Bytes)
    $root=Assert-Src06Ownership $Owned
    $target=Get-Src06OwnedPath $Path $root
    $stream=[IO.File]::Open($target,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($Bytes,0,$Bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
}

function Remove-Src06OwnedTemp {
    param([Parameter(Mandatory)][pscustomobject]$Owned)
    $root=Assert-Src06Ownership $Owned
    $todo=[Collections.Generic.Queue[string]]::new(); $todo.Enqueue($root)
    $count=0
    # Inspect each entry before descending. Never follow a reparse point, never
    # recurse through an unbounded/unexpected directory tree. Recheck owner immediately
    # before delete; private lab parent required, not protection against malicious races.
    while ($todo.Count) {
        $current=$todo.Dequeue()
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($current)) {
            $count++
            if ($count -gt 256) { throw 'Unexpected temporary directory contents; refusing cleanup.' }
            $safe=Get-Src06OwnedPath $entry $root
            $attributes=[IO.File]::GetAttributes($safe)
            if (($attributes -band [IO.FileAttributes]::Directory) -ne 0) { $todo.Enqueue($safe) }
        }
    }
    $root=Assert-Src06Ownership $Owned
    [IO.Directory]::Delete($root,$true)
}

function Convert-Src06NativePath {
    param([string]$LocalPath)
    # Native Windows GnuPG recognizes drive-qualified forward-slash paths.
    if ($IsWindows) { return $LocalPath.Replace('\','/') }
    return $LocalPath
}
function Assert-Src06CygpathOutput {
    param([string]$LocalPath,[string]$Output)
    if ($LocalPath -cnotmatch '\A([A-Za-z]):[\\/](.*)\z') { throw 'Expected canonical Windows drive path.' }
    $drive=$Matches[1].ToLowerInvariant(); $tail=$Matches[2].Replace('\','/')
    # Trim only the one program newline, never whitespace inside a pathname.
    $converted=$Output -replace '\r?\n\z',''
    if ($converted -match '[\x00-\x1f]' -or
        ($converted -cne "/$drive/$tail" -and $converted -cne "/cygdrive/$drive/$tail")) {
        throw 'cygpath did not produce the expected absolute path.'
    }
    return $converted
}
function Get-Src06GpgTool {
    $cmd=Get-Command gpg -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$cmd) { throw 'GPG missing; install manually in lab and retry. No unsigned fallback.' }
    $exe=Assert-Src06LocalPath -Path $cmd.Source -VerifyPhysicalVolume
    if (![IO.File]::Exists($exe)) { throw 'GPG executable missing.' }
    if (!$IsWindows) { return [pscustomobject]@{Executable=$exe;Mode='Posix';Cygpath=$null} }
    # Official default Windows install locations. Custom or shim paths are not
    # auto-trusted; request the lab operator to select/install a verified tool.
    $programRoots=@([Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles),
                    [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)) | Where-Object {$_}
    foreach ($programRoot in @($programRoots | Select-Object -Unique)) {
        $gitBin=[IO.Path]::Combine($programRoot,'Git','usr','bin')
        if ([string]::Equals($exe,[IO.Path]::Combine($gitBin,'gpg.exe'),[StringComparison]::OrdinalIgnoreCase)) {
            $cygpath=Assert-Src06LocalPath ([IO.Path]::Combine($gitBin,'cygpath.exe'))
            $msys=Assert-Src06LocalPath ([IO.Path]::Combine($gitBin,'msys-2.0.dll'))
            if (![IO.File]::Exists($cygpath) -or ![IO.File]::Exists($msys)) { throw 'Git/MSYS GPG sibling tools missing.' }
            if (![string]::Equals([IO.Path]::GetDirectoryName($exe),[IO.Path]::GetDirectoryName($cygpath),[StringComparison]::OrdinalIgnoreCase)) { throw 'cygpath not in selected GPG installation.' }
            return [pscustomobject]@{Executable=$exe;Mode='MSYS';Cygpath=$cygpath}
        }
        foreach ($bin in @('GnuPG\bin','Gpg4win\bin')) {
            if ([string]::Equals($exe,[IO.Path]::Combine($programRoot,$bin,'gpg.exe'),[StringComparison]::OrdinalIgnoreCase)) {
                return [pscustomobject]@{Executable=$exe;Mode='Native';Cygpath=$null}
            }
        }
    }
    throw 'Unrecognized Windows GPG installation; confirm a trusted GPG/cygpath pair.'
}
function Invoke-Src06Process {
    param([string]$Executable,[string[]]$Arguments,[int]$TimeoutSeconds)
    $p=[Diagnostics.Process]::new()
    try {
        $psi=$p.StartInfo; $psi.FileName=$Executable; $psi.UseShellExecute=$false
        $psi.CreateNoWindow=$true; $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
        foreach ($argValue in $Arguments) { $psi.ArgumentList.Add($argValue) }
        if (!$p.Start()) { throw 'Public metadata child process failed to start.' }
        $stdout=$p.StandardOutput.ReadToEndAsync(); $stderr=$p.StandardError.ReadToEndAsync()
        if (!$p.WaitForExit(1000*$TimeoutSeconds)) { throw 'Public metadata child process timed out.' }
        if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),1000*$TimeoutSeconds)) { throw 'Public metadata process streams timed out.' }
        [pscustomobject]@{ExitCode=$p.ExitCode; Plaintext=$stdout.Result; Status=$stderr.Result}
    } finally {
        try { if (!$p.HasExited) { $p.Kill($true) } } catch {}
        $p.Dispose()
    }
}
function Convert-Src06GpgPath {
    param([string]$Path,[string]$OwnedRoot,[pscustomobject]$Tool,[int]$TimeoutSeconds)
    $local=Get-Src06OwnedPath $Path $OwnedRoot
    if ($Tool.Mode -eq 'MSYS') {
        # Revalidate selected installation immediately; never discover cygpath on PATH.
        $current=Get-Src06GpgTool
        if ($current.Mode -ne 'MSYS' -or $current.Executable -cne $Tool.Executable -or $current.Cygpath -cne $Tool.Cygpath) {
            throw 'Selected GPG installation changed.'
        }
        $result=Invoke-Src06Process -Executable $current.Cygpath -Arguments @('-u','--',$local) -TimeoutSeconds $TimeoutSeconds
        if ($result.ExitCode -ne 0) { throw 'Trusted sibling cygpath failed.' }
        return Assert-Src06CygpathOutput -LocalPath $local -Output $result.Plaintext
    }
    if ($Tool.Mode -notin @('Native','Posix')) { throw 'Unrecognized GPG path mode.' }
    return Convert-Src06NativePath $local
}
function Invoke-Src06Gpg {
    param([string]$Executable,[string]$GpgHome,[string[]]$Arguments,[int]$TimeoutSeconds)
    Invoke-Src06Process -Executable $Executable -Arguments (@('--no-options','--homedir',$GpgHome,'--batch','--no-tty','--no-autostart','--no-auto-key-retrieve','--no-auto-key-import','--status-fd','2')+$Arguments) -TimeoutSeconds $TimeoutSeconds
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
    $r=[ordered]@{Id='SRC-06';Status='BLOCKED';Version=$tag;SourceUrl=$url;KeySource='https://rclone.org/KEYS';SignerFingerprint=$null;PrimaryFingerprint=$null;SignatureHashAlgorithm=$null;Checksums=$null;GpgPathMode=$null;Reason=$null}
    $gpg=$null
    $dir=$null; $owned=$null
    try {
        $gpg=Get-Src06GpgTool; $r.GpgPathMode=$gpg.Mode
        $keys=Get-Src06OfficialBytes -Uri ([uri]$r.KeySource) -TimeoutSeconds $TimeoutSeconds
        $sums=Get-Src06OfficialBytes -Uri ([uri]$url) -TimeoutSeconds $TimeoutSeconds
        Assert-Src06SingleClearSigned -Text ([Text.UTF8Encoding]::new($false,$true).GetString($sums))
        $owned=New-Src06OwnedTemp -Parent ([IO.Path]::GetTempPath())
        $dir=[IO.DirectoryInfo]::new((Assert-Src06Ownership $owned))
        $homePath=Get-Src06OwnedPath ([IO.Path]::Combine($dir.FullName,'home')) $dir.FullName
        $gpgHome=[IO.Directory]::CreateDirectory($homePath).FullName
        # Precreate an isolated common.conf without use-keyboxd; GnuPG 2.4+ otherwise
        # may require a daemon on fresh homes, conflicting with --no-autostart.
        $confPath=Get-Src06OwnedPath ([IO.Path]::Combine($gpgHome,'common.conf')) $dir.FullName
        Write-Src06OwnedBytes -Owned $owned -Path $confPath -Bytes ([Text.Encoding]::ASCII.GetBytes('# isolated public-key-only home'))
        $keyPath=Get-Src06OwnedPath ([IO.Path]::Combine($dir.FullName,'KEYS')) $dir.FullName; $sumPath=Get-Src06OwnedPath ([IO.Path]::Combine($dir.FullName,'SHA256SUMS')) $dir.FullName
        Write-Src06OwnedBytes -Owned $owned -Path $keyPath -Bytes $keys; Write-Src06OwnedBytes -Owned $owned -Path $sumPath -Bytes $sums
        # Use the downloaded public-key packets as an explicit, isolated keyring
        # without importing into any default key database. Pin VALIDSIG below.
        $keyRing=[IO.Path]::Combine($gpgHome,'release.gpg')
        # Inputs and output paths all originate inside this job-owned directory.
        $homeArg=Convert-Src06GpgPath $gpgHome $dir.FullName $gpg $TimeoutSeconds
        $keyArg=Convert-Src06GpgPath $keyPath $dir.FullName $gpg $TimeoutSeconds
        $sumArg=Convert-Src06GpgPath $sumPath $dir.FullName $gpg $TimeoutSeconds
        $ringArg=Convert-Src06GpgPath $keyRing $dir.FullName $gpg $TimeoutSeconds
        $null=Assert-Src06Ownership $owned
        $dearmor=Invoke-Src06Gpg -Executable $gpg.Executable -GpgHome $homeArg -Arguments @('--output',$ringArg,'--dearmor',$keyArg) -TimeoutSeconds $TimeoutSeconds
        if ($dearmor.ExitCode -ne 0 -or ![IO.File]::Exists($keyRing) -or (Get-Item -LiteralPath $keyRing).Length -le 0) {
            $detail=$dearmor.Status.Replace($dir.FullName,'<isolated-temp>').Replace($homeArg,'<isolated-home>').Replace($keyArg,'<public-key-file>').Replace($ringArg,'<isolated-keyring>')
            $detail=($detail -replace '[\r\n]+','; ')
            if ($detail.Length -gt 500) {$detail=$detail.Substring(0,500)}
            throw ('GPG public key decoding failed (exit '+$dearmor.ExitCode+'): '+$detail)
        }
        $null=Assert-Src06Ownership $owned
        $null=Get-Src06OwnedPath $keyRing $dir.FullName
        $verify=Invoke-Src06Gpg -Executable $gpg.Executable -GpgHome $homeArg -Arguments @('--no-default-keyring','--keyring',$ringArg,'--decrypt',$sumArg) -TimeoutSeconds $TimeoutSeconds
        if ($verify.ExitCode -ne 0) {
            $detail=$verify.Status.Replace($dir.FullName,'<isolated-temp>').Replace($homeArg,'<isolated-home>').Replace($sumArg,'<signed-checksum-file>').Replace($ringArg,'<isolated-keyring>')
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
        if ($owned) { try { Remove-Src06OwnedTemp $owned } catch { $r.Status='BLOCKED'; $r.Checksums=$null; $r.Reason='Isolated temporary keyring ownership/cleanup failed; lab review required.' } }
    }
    [pscustomobject]$r
}
