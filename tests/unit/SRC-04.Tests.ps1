# Standalone no HTTP/download. Fixture names/URLs from official expanded
# release assets; sizes cross-referenced at downloads.rclone.org/v1.76.1/.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/components/src/SRC-02.ps1')
. (Join-Path $root 'scripts/components/src/SRC-04.ps1')
$tag='v1.76.1'
$prefix="https://github.com/rclone/rclone/releases/download/$tag"
$source="$prefix/rclone-$tag.tar.gz"
$vendor="$prefix/rclone-$tag-vendor.tar.gz"
function Make-Release {
    [pscustomobject]@{
        tag_name='v1.76.1'; prerelease=$false; draft=$false
        published_at='2026-12-09T20:24:00Z'
        html_url='https://github.com/rclone/rclone/releases/tag/v1.76.1'
        assets=@(
            [pscustomobject]@{name='rclone-v1.76.1.tar.gz';browser_download_url=$source;size=17326632;digest=$null},
            [pscustomobject]@{name='rclone-v1.76.1-vendor.tar.gz';browser_download_url=$vendor;size=17562899;digest=$null},
            [pscustomobject]@{name='rclone-v1.76.1-windows-amd64.zip';browser_download_url="$prefix/rclone-$tag-windows-amd64.zip";size=31728496;digest=$null}
        )
    }
}
function Expect-Rejected([scriptblock]$action) {
    $failed=$false
    try { $null=& $action } catch { $failed=$true }
    if (-not $failed) { throw 'Nonofficial or malformed release/asset was accepted.' }
}
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ("GGDP-SRC04-"+[guid]::NewGuid().ToString('N'))))
try {
    $snapshot=Join-Path $fixture.FullName 'selected-release.json'
    $release=Make-Release
    $selected=Select-StableRelease '1.76.1' -Releases @($release) -ReportPath $snapshot
    $before=(Get-FileHash -LiteralPath $snapshot -Algorithm SHA256).Hash
    if ((Get-SourceDownloadUrl '1.76.1' -MetadataPath $snapshot) -cne $source -or
        (Get-SourceDownloadUrl $tag -Release $selected -ArchiveKind Vendor) -cne $vendor) {
        throw 'Wrong pinned official source/vendor URL.'
    }
    if ((Get-FileHash -LiteralPath $snapshot -Algorithm SHA256).Hash -ne $before) { throw 'Selection modified upstream metadata.' }
    foreach ($url in @(
        "http://github.com/rclone/rclone/releases/download/$tag/rclone-$tag.tar.gz",
        "https://github.com.evil.invalid/rclone/rclone/releases/download/$tag/rclone-$tag.tar.gz",
        "https://github.com@evil.invalid/rclone/rclone/releases/download/$tag/rclone-$tag.tar.gz",
        "https://github.com:443/rclone/rclone/releases/download/$tag/rclone-$tag.tar.gz",
        "$($source)?download=1","$source#fragment",
        "$prefix/extra/../rclone-$tag.tar.gz","$prefix/%2erclone-$tag.tar.gz",
        "$prefix/rclone-$tag-vendor.tar.gz",
        'https://codeload.github.com/rclone/rclone/tar.gz/refs/tags/v1.76.1'
    )) {
        $bad=Make-Release; $bad.assets[0].browser_download_url=$url
        Expect-Rejected { Get-SourceDownloadUrl $tag -Release $bad }
    }
    foreach ($wrong in @('latest','v1.76.1-beta','v1.76.1/../','v1.76.2',('v1.76.1'+[char]10))) {
        Expect-Rejected { Get-SourceDownloadUrl $wrong -Release $release }
    }
    Expect-Rejected { Get-SourceDownloadUrl $tag -Release $release -ArchiveKind Zip }
    $bad=Make-Release; $bad.assets=@($bad.assets[1])
    Expect-Rejected { Get-SourceDownloadUrl $tag -Release $bad }
    $bad=Make-Release; $bad.assets=@($bad.assets[0])
    Expect-Rejected { Get-SourceDownloadUrl $tag -Release $bad -ArchiveKind Vendor }
    $bad=Make-Release; $bad.assets+=@($bad.assets[0])
    Expect-Rejected { Get-SourceDownloadUrl $tag -Release $bad }
    $bad=Make-Release; $bad.assets[0].size=0
    Expect-Rejected { Get-SourceDownloadUrl $tag -Release $bad }
    $bad=Make-Release; $bad.prerelease=$true
    Expect-Rejected { Get-SourceDownloadUrl $tag -Release $bad }
    $bad=Make-Release; $bad.draft=$true
    Expect-Rejected { Get-SourceDownloadUrl $tag -Release $bad }
} finally {
    $fixture.Delete($true)
}
Write-Output 'PASS SRC-04: exact official source/vendor asset URLs via SRC-02, unsafe/missing/duplicate asset controls'
