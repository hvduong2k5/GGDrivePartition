#requires -Version 7.2
# Download only selected, published official source assets into a dedicated lab workspace.
. (Join-Path $PSScriptRoot 'SRC-04.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
$script:Src05MetadataPath=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../reports/upstream/selected-release.json'))
# Validate Windows local path syntax with no I/O; reject ADS, aliases,
# reserved device names and ambiguous path segments.
function ConvertTo-Src05LocalPath([string]$RawPath) {
    if ($RawPath -cnotmatch '\A[A-Za-z]:[\\/]' -or -not [IO.Path]::IsPathFullyQualified($RawPath)) { throw 'Expected an absolute local Windows lab path.' }
    $tail=$RawPath.Substring(3)
    if ($tail -match '[\p{Cc}:*?<>"|~]') { throw 'Unsafe local lab path syntax.' }
    foreach ($part in ($tail -split '[\\/]')) {
        if ([string]::IsNullOrWhiteSpace($part) -or $part -in @('.','..') -or $part -match '[. ]$' -or $part.Trim() -cne $part -or
            $part -match '^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(?:[ .]|$)') { throw 'Unsafe or ambiguous local lab path segment.' }
    }
    return [IO.Path]::GetFullPath($RawPath)
}
function Assert-Src05DirectoryChain([IO.DirectoryInfo]$Directory) {
    # Inspect top-down, before probing descendants of a reparse ancestor.
    $chain=[Collections.Generic.Stack[string]]::new()
    for ($ancestor=$Directory;$null -ne $ancestor;$ancestor=$ancestor.Parent) { $chain.Push($ancestor.FullName) }
    while ($chain.Count -gt 0) {
        if (-not (Test-GgdpWorkspaceDirectory -Path ($chain.Pop()))) { throw 'Missing or unsafe local lab ancestor.' }
    }
}
function Test-Src05ReleaseRedirect([uri]$Location) {
    return ($null -ne $Location -and $Location.IsAbsoluteUri -and
        $Location.Scheme -ceq 'https' -and $Location.Port -eq 443 -and
        [string]::IsNullOrEmpty($Location.UserInfo) -and [string]::IsNullOrEmpty($Location.Fragment) -and
        $Location.IdnHost -cin @('release-assets.githubusercontent.com','objects.githubusercontent.com') -and
        $Location.AbsolutePath.StartsWith('/github-production-release-asset',[StringComparison]::Ordinal))
}
function Copy-Src05ExactBody {
    param([IO.Stream]$InputStream,[IO.Stream]$OutputStream,[long]$ExpectedBytes,[Threading.CancellationToken]$CancellationToken)
    $buffer=[byte[]]::new(65536)
    [long]$total=0
    while (($n=$InputStream.ReadAsync($buffer,0,$buffer.Length,$CancellationToken).GetAwaiter().GetResult()) -gt 0) {
        if ($total+$n -gt $ExpectedBytes) { throw [IO.InvalidDataException]::new('Archive body exceeds expected length.') }
        [void]$OutputStream.WriteAsync($buffer,0,$n,$CancellationToken).GetAwaiter().GetResult()
        $total+=$n
    }
    if ($total -ne $ExpectedBytes) { throw [IO.InvalidDataException]::new('Archive body is truncated.') }
    return [long]$total
}
function Invoke-Src05ArchiveAttempt {
    param([uri]$Url,[IO.Stream]$Target,[long]$ExpectedBytes,[int]$TimeoutSeconds)
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false
    $handler.UseCookies=$false
    $handler.UseDefaultCredentials=$false
    $handler.AutomaticDecompression=[Net.DecompressionMethods]::None
    $client=[Net.Http.HttpClient]::new($handler)
    $client.Timeout=[Threading.Timeout]::InfiniteTimeSpan
    $client.DefaultRequestHeaders.UserAgent.ParseAdd('GGDrivePartition-source-download/1')
    $cts=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($TimeoutSeconds))
    $response=$null
    $stream=$null
    try {
        $response=$client.GetAsync($Url,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$cts.Token).GetAwaiter().GetResult()
        if ([int]$response.StatusCode -in @(301,302,303,307,308)) {
            $next=$response.Headers.Location
            if (-not (Test-Src05ReleaseRedirect $next)) { throw [IO.InvalidDataException]::new('Unexpected release asset redirect destination.') }
            $response.Dispose()
            $response=$null
            $response=$client.GetAsync($next,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$cts.Token).GetAwaiter().GetResult()
        }
        $status=[int]$response.StatusCode
        if ($status -in @(408,500,502,503,504)) { throw [Net.Http.HttpRequestException]::new("Transient release asset HTTP $status.") }
        if ($status -ne 200) { throw [IO.InvalidDataException]::new("Unexpected release asset HTTP $status.") }
        if ($response.Content.Headers.ContentEncoding.Count -gt 0 -or
            ($null -ne $response.Content.Headers.ContentLength -and $response.Content.Headers.ContentLength -ne $ExpectedBytes)) {
            throw [IO.InvalidDataException]::new('Archive response has unexpected encoding or content length.')
        }
        $stream=$response.Content.ReadAsStreamAsync($cts.Token).GetAwaiter().GetResult()
        return (Copy-Src05ExactBody -InputStream $stream -OutputStream $Target -ExpectedBytes $ExpectedBytes -CancellationToken $cts.Token)
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
        $cts.Dispose(); $client.Dispose()
    }
}
function Download-SourceArchive {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Url,
        [Parameter(Mandatory,Position=1)][string]$Path,
        [ValidateNotNullOrEmpty()][string]$MetadataPath=$script:Src05MetadataPath,
        [ValidateRange(5,90)][int]$TimeoutSeconds=45,
        [ValidateRange(1,2)][int]$MaxAttempts=2
    )
    if ($Url -cnotmatch '\Ahttps://github\.com/rclone/rclone/releases/download/(v[0-9]{1,10}\.[0-9]{1,10}(?:\.[0-9]{1,10})?)/(rclone-\1(-vendor)?\.tar\.gz)\z') {
        throw 'Expected an exact SRC-04 official release URL.'
    }
    $tag=$Matches[1]; $name=$Matches[2]; $kind=if ($name.EndsWith('-vendor.tar.gz',[StringComparison]::Ordinal)) {'Vendor'} else {'Source'}
    # Validate the destination volume and every ancestor BEFORE marker or
    # metadata reads, then verify that the dedicated workspace owns this path.
    $target=ConvertTo-Src05LocalPath $Path
    if ([IO.Path]::GetFileName($target) -cne $name) { throw 'Expected exact archive filename.' }
    $dir=[IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($target))
    if ($dir.Name -cne 'downloads' -or $null -eq $dir.Parent -or $dir.Parent.Name -cne 'upstream' -or
        $null -eq $dir.Parent.Parent) { throw 'Expected workspace upstream/downloads directory.' }
    $workspace=$dir.Parent.Parent
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $target.Substring(0,2).ToUpperInvariant())) { throw 'Expected a verified local fixed lab volume.' }
    function Assert-Src05ParentChain([switch]$RequireDownloads) {
        Assert-Src05DirectoryChain -Directory $dir.Parent
        $exists=Test-GgdpWorkspaceDirectory -Path $dir.FullName
        if ($RequireDownloads -and -not $exists) { throw 'Downloads directory missing or unsafe.' }
    }
    Assert-Src05ParentChain
    $marker=Join-Path $workspace.FullName '.ggdrivepartition-workspace'
    $sig='GGDrivePartition dedicated workspace v1'
    $mi=Get-Item -LiteralPath $marker -Force -ErrorAction Stop
    if ($mi -isnot [IO.FileInfo] -or ($mi.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $mi.Length -ne $sig.Length -or [IO.File]::ReadAllText($marker) -cne $sig) { throw 'A valid dedicated workspace marker is required.' }

    # Metadata is read-only; also reject remote/aliased paths and unsafe ancestors.
    $meta=ConvertTo-Src05LocalPath $MetadataPath
    if ([IO.Path]::GetFileName($meta) -cne 'selected-release.json') { throw 'Expected SRC-02 selected-release.json.' }
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $meta.Substring(0,2).ToUpperInvariant())) { throw 'Expected local metadata path.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($meta)))
    $metadataItem=Get-Item -LiteralPath $meta -Force -ErrorAction Stop
    if ($metadataItem -isnot [IO.FileInfo] -or ($metadataItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe metadata file.' }
    $selected=Read-JsonFile $meta
    if ((Get-SourceDownloadUrl -Version $tag -ArchiveKind $kind -Release $selected) -cne $Url) { throw 'URL does not match selected-release metadata.' }
    $asset=@($selected.assets | Where-Object name -ceq $name)[0]
    [long]$expected=$asset.size
    if ($expected -le 0 -or $expected -gt 256MB) { throw 'Asset size outside approved download cap (256 MiB).' }

    [void][IO.Directory]::CreateDirectory($dir.FullName)
    Assert-Src05ParentChain -RequireDownloads
    for ($attempt=1; $attempt -le $MaxAttempts; $attempt++) {
        Assert-Src05ParentChain -RequireDownloads
        if (Test-Path -LiteralPath $target) { throw 'Existing archive will not be replaced.' }
        $partial="$target.$([guid]::NewGuid().ToString('N')).partial"
        $file=$null; $owned=$false; $retry=$false
        try {
            $file=[IO.File]::Open($partial,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            $owned=$true
            $bytes=Invoke-Src05ArchiveAttempt -Url ([uri]$Url) -Target $file -ExpectedBytes $expected -TimeoutSeconds $TimeoutSeconds
            [void]$file.Flush($true); [void]$file.Dispose(); $file=$null
            Assert-Src05ParentChain -RequireDownloads
            $pi=Get-Item -LiteralPath $partial -Force -ErrorAction Stop
            if ($pi -isnot [IO.FileInfo] -or ($pi.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $pi.Length -ne $bytes) { throw 'Partial file no longer matches completed download.' }
            [IO.File]::Move($partial,$target,$false)
            $owned=$false
            return [pscustomobject]@{Path=$target;Length=$bytes;Status='PASS';ExpectedBytes=$expected;HashVerified=$false;Url=$Url}
        } catch {
            $e=$_.Exception
            while ($null -ne $e.InnerException -and $e -isnot [Net.Http.HttpRequestException] -and $e -isnot [OperationCanceledException] -and $e -isnot [IO.InvalidDataException]) { $e=$e.InnerException }
            $retry=($attempt -lt $MaxAttempts -and ($e -is [Net.Http.HttpRequestException] -or $e -is [OperationCanceledException]))
            if (-not $retry) { throw 'Source archive download failed; no existing archive was replaced. See SRC-04 and connection preflight.' }
        } finally {
            if ($null -ne $file) { $file.Dispose() }
            if ($owned) {
                Assert-Src05ParentChain -RequireDownloads
                $pi=Get-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
                if ($pi -is [IO.FileInfo] -and -not ($pi.Attributes -band [IO.FileAttributes]::ReparsePoint)) { [IO.File]::Delete($partial) }
            }
        }
        if ($retry) { Start-Sleep -Seconds 1 }
    }
}
