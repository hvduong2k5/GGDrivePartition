# Standalone. Real download runs in this task's CI branch or explicitly -Live;
# other branches run bounded stream/redirect and workspace safety controls only.
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/env.ps1')
. (Join-Path $root 'scripts/fetch.ps1')
$tag='v1.76.1'
$name="rclone-$tag.tar.gz"
$url="https://github.com/rclone/rclone/releases/download/$tag/$name"
$expected=17326632
function Expect-Rejected([scriptblock]$action) {
    $failed=$false
    try { $null=& $action } catch { $failed=$true }
    if (-not $failed) { throw 'Unsafe or incomplete archive operation accepted.' }
}
# Unit tests for bounded streaming without opening any network connection.
foreach ($bytes in @(2,3,4)) {
    $inputStream=[IO.MemoryStream]::new([byte[]]::new($bytes))
    $outputStream=[IO.MemoryStream]::new()
    try {
        $action={ Copy-Src05ExactBody -InputStream $inputStream -OutputStream $outputStream -ExpectedBytes 3 -CancellationToken ([Threading.CancellationToken]::None) }
        if ($bytes -ne 3) { Expect-Rejected $action }
        else {
            $result=@(& $action)
            if ($result.Count -ne 1 -or $result[0] -isnot [long] -or $result[0] -ne 3 -or $outputStream.Length -ne 3) {
                $types=@($result | ForEach-Object { if ($null -eq $_) {'null'} else {$_.GetType().FullName} }) -join ','
                throw "Exact-body copy failed: result count=$($result.Count); types=$types; output bytes=$($outputStream.Length)."
            }
        }
    } finally { $inputStream.Dispose(); $outputStream.Dispose() }
}
if (-not (Test-Src05ReleaseRedirect ([uri]'https://release-assets.githubusercontent.com/github-production-release-asset-2e65be/1/fixture?signature=fixture'))) { throw 'Known release CDN origin rejected.' }
foreach ($bad in @('https://evil.invalid/github-production-release-asset/f','http://release-assets.githubusercontent.com/github-production-release-asset/f',
    'https://release-assets.githubusercontent.com.evil.invalid/github-production-release-asset/f','https://release-assets.githubusercontent.com:444/github-production-release-asset/f',
    'https://release-assets.githubusercontent.com/other','https://release-assets.githubusercontent.com/github-production-release-asset/f#fragment',
    'https://attacker@release-assets.githubusercontent.com/github-production-release-asset/f')) {
    if (Test-Src05ReleaseRedirect ([uri]$bad)) { throw 'Unexpected redirect accepted.' }
}
$lab=Join-Path ([IO.Path]::GetTempPath()) ("GGDP-SRC05-"+[guid]::NewGuid().ToString('N'))
$created=$false
try {
    $lab=New-Workspace -Root $lab
    $created=$true
    $snapshot=Join-Path $lab 'reports/selected-release.json'
    $release=[pscustomobject]@{
        tag_name=$tag; prerelease=$false; draft=$false;published_at='2026-12-09T20:24:00Z'
        html_url="https://github.com/rclone/rclone/releases/tag/$tag"
        assets=@([pscustomobject]@{name=$name;browser_download_url=$url;size=$expected;digest=$null})
    }
    $null=Select-StableRelease $tag -Releases @($release) -ReportPath $snapshot
    $chosen=Get-SourceDownloadUrl $tag -MetadataPath $snapshot
    $dir=Join-Path $lab 'upstream/downloads'
    $path=Join-Path $dir $name
    Expect-Rejected { Download-SourceArchive ($url+'?bad=true') $path -MetadataPath $snapshot }
    foreach ($badPart in @('x:stream','bad.','bad ','CON.txt','LPT1.data','TEMP~1','..','a?b')) {
        $badPath="$lab\$badPart\upstream\downloads\$name"
        Expect-Rejected { Download-SourceArchive $chosen $badPath -MetadataPath $snapshot }
    }

    # Denied/mapped volume must fail before ANY marker/metadata Get-Item probe.
    $savedVolume=(Get-Command Test-GgdpWorkspaceLocalVolume -CommandType Function).ScriptBlock
    $script:src05Probed=0
    Set-Item -Path function:Test-GgdpWorkspaceLocalVolume -Value { return $false }
    Set-Item -Path function:Get-Item -Value { $script:src05Probed++; throw 'Unexpected file probe on denied volume.' }
    try {
        Expect-Rejected { Download-SourceArchive $chosen $path -MetadataPath $snapshot }
        if ($script:src05Probed -ne 0) { throw 'Denied volume allowed marker/metadata probe.' }
    } finally {
        Remove-Item -LiteralPath function:Get-Item
        Set-Item -Path function:Test-GgdpWorkspaceLocalVolume -Value $savedVolume
    }

    # Real NTFS junction ancestor in isolated fixture: do not reach its target.
    $nested=New-Workspace -Root (Join-Path $lab 'junction-target')
    $alias=Join-Path $lab 'junction-alias'
    $junctionCreated=$false
    try {
        $null=New-Item -ItemType Junction -Path $alias -Target $nested -ErrorAction Stop
        $junctionCreated=$true
        Expect-Rejected { Download-SourceArchive $chosen (Join-Path $alias "upstream/downloads/$name") -MetadataPath $snapshot }
        if (Test-Path -LiteralPath (Join-Path $nested 'upstream/downloads')) { throw 'Junction target was modified.' }
    } finally {
        if ($junctionCreated) { [IO.Directory]::Delete($alias,$false) }
    }
    Expect-Rejected { Download-SourceArchive $chosen (Join-Path $lab $name) -MetadataPath $snapshot }
    $other=Join-Path $dir 'wrong.tar.gz'
    Expect-Rejected { Download-SourceArchive $chosen $other -MetadataPath $snapshot }
    [void][IO.Directory]::CreateDirectory($dir)
    [IO.File]::WriteAllText($path,'must not overwrite')
    Expect-Rejected { Download-SourceArchive $chosen $path -MetadataPath $snapshot }
    if ([IO.File]::ReadAllText($path) -cne 'must not overwrite') { throw 'Existing target was overwritten.' }
    [IO.File]::Delete($path)
    $isBatch=($env:GITHUB_HEAD_REF -cmatch '^batch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -match '-049(?:-|$)')
    if ($Live -or $isBatch) {
        # Read official current metadata via SRC-01, select exact tag via SRC-02.
        # The pinned fixture is not used as substitute for actual release metadata.
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $real=Select-StableRelease $tag -Releases $page -ReportPath $snapshot
        $realAsset=@($real.assets | Where-Object name -ceq $name)
        if ($realAsset.Count -ne 1 -or $realAsset[0].size -ne $expected) { throw 'Pinned official source metadata changed.' }
        $chosen=Get-SourceDownloadUrl $tag -MetadataPath $snapshot
        $r=Download-SourceArchive $chosen $path -MetadataPath $snapshot -TimeoutSeconds 35 -MaxAttempts 2
        if ($r.Status -ne 'PASS' -or $r.Length -ne $expected -or (Get-Item -LiteralPath $path).Length -ne $expected -or
            $r.HashVerified -ne $false -or @(Get-ChildItem -LiteralPath $dir -Filter '*.partial').Count -ne 0) {
            throw 'Real pinned source archive did not complete exactly.'
        }
        # gzip magic only, never extract or execute and never claim digest verification.
        $in=[IO.File]::OpenRead($path)
        try { if ($in.ReadByte() -ne 0x1f -or $in.ReadByte() -ne 0x8b) { throw 'Unexpected asset magic.' } } finally { $in.Dispose() }
        Write-Output "ACTUAL SRC-05 pinned source download: $($r.Length) bytes, complete rename, no partials. Hash verification deferred to SRC-07."
    } else {
        Write-Output 'LIVE SKIP: run -Live or batch branch containing -049 for actual pinned archive; unit controls executed.'
    }
} finally {
    # Only a unique directory created by this test is eligible for removal.
    if ($created -and (Test-Path -LiteralPath $lab -PathType Container)) { [IO.Directory]::Delete($lab,$true) }
}
Write-Output 'PASS SRC-05: exact stream length, redirect allowlist, selected URL, marked lab destination and existing-file controls'
