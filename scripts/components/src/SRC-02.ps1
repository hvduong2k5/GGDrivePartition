# Select a specific stable tag from SRC-01's verified release list. No network
# requests, "latest" fallback, or mutations of the upstream checkout.
function Select-StableRelease {
    [CmdletBinding(DefaultParameterSetName='Snapshot')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Version,
        [Parameter(Mandatory, ParameterSetName='List')][AllowEmptyCollection()][object[]]$Releases,
        [Parameter(ParameterSetName='Snapshot')][ValidateNotNullOrEmpty()][string]$MetadataPath = (Join-Path $PSScriptRoot '../../../reports/upstream/releases.json'),
        [ValidateNotNullOrEmpty()][string]$ReportPath = (Join-Path $PSScriptRoot '../../../reports/upstream/selected-release.json')
    )
    # Rclone has both historical v1.xx and current v1.xx.y stable tags.
    # An explicit numeric tag is required; never normalize a beta/RC to stable.
    if ($Version -cnotmatch '^v?[0-9]+\.[0-9]+(?:\.[0-9]+)?$') {
        throw [ArgumentException]::new('Specify an exact stable numeric version (for example v1.76.1).', 'Version')
    }
    $tag = if ($Version.StartsWith('v',[StringComparison]::Ordinal)) { $Version } else { "v$Version" }

    if ($PSCmdlet.ParameterSetName -eq 'Snapshot') {
        $item = Get-Item -LiteralPath $MetadataPath -ErrorAction Stop
        if ($item -isnot [IO.FileInfo] -or $item.Name -cne 'releases.json' -or $item.Length -gt 64MB) {
            throw [IO.InvalidDataException]::new('Use the release-list report produced by Get-ReleaseMetadata (SRC-01).')
        }
        $data = Get-Content -LiteralPath $item.FullName -Raw -ErrorAction Stop | ConvertFrom-Json -NoEnumerate -ErrorAction Stop
        if ($data -isnot [array]) { throw [IO.InvalidDataException]::new('Release metadata must be a JSON array.') }
        $Releases = $data
    }

    $tagMatches = @($Releases | Where-Object { $null -ne $_ -and $_.tag_name -ceq $tag })
    if ($tagMatches.Count -ne 1) {
        throw [IO.InvalidDataException]::new("Expected exactly one release with tag '$tag'; found $($tagMatches.Count).")
    }
    $candidate = $tagMatches[0]
    if ($candidate.prerelease -isnot [bool] -or $candidate.draft -isnot [bool] -or
        $candidate.prerelease -or $candidate.draft) {
        throw [IO.InvalidDataException]::new("Tag '$tag' is not a published stable release.")
    }
    if ($candidate.html_url -cne "https://github.com/rclone/rclone/releases/tag/$tag" -or
        $null -eq $candidate.published_at -or $candidate.assets -isnot [array]) {
        throw [IO.InvalidDataException]::new('Selected release metadata is not an official published release.')
    }
    $published = ([DateTimeOffset]$candidate.published_at).ToUniversalTime().ToString('o')
    $assets = @(
        foreach ($asset in $candidate.assets) {
            if ([string]::IsNullOrWhiteSpace([string]$asset.name) -or
                $asset.name -match '[\\/\p{Cc}]' -or
                [string]$asset.browser_download_url -cnotmatch "^https://github\.com/rclone/rclone/releases/download/$([regex]::Escape($tag))/[^?#\s]+$" -or
                $null -eq $asset.size -or [long]$asset.size -lt 0) {
                throw [IO.InvalidDataException]::new('Selected release contains invalid or unrelated asset metadata.')
            }
            $digest = $null
            if ($asset.PSObject.Properties['digest']) { $digest = $asset.digest }
            [pscustomobject]@{ name=[string]$asset.name; browser_download_url=[string]$asset.browser_download_url; size=[long]$asset.size; digest=$digest }
        }
    )
    $selected = [pscustomobject]@{
        tag_name = $tag; prerelease = $false; draft = $false; assets = $assets
        published_at = $published; html_url = [string]$candidate.html_url
    }

    $provider = $null; $drive = $null
    $target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath,[ref]$provider,[ref]$drive)
    if ($null -eq $provider -or $provider.Name -ne 'FileSystem' -or
        [IO.Path]::GetFileName($target) -cne 'selected-release.json') {
        throw [ArgumentException]::new('Report path must be a filesystem path named selected-release.json.', 'ReportPath')
    }
    $directory = [IO.Path]::GetDirectoryName($target)
    [void][IO.Directory]::CreateDirectory($directory)
    $temp = Join-Path $directory ('.selected-' + [Guid]::NewGuid().ToString('n') + '.tmp')
    try {
        $json = ConvertTo-Json -InputObject $selected -Depth 10
        [IO.File]::WriteAllText($temp,$json+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temp,$target,$true)
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
    return $selected
}
