# Public and read-only. Do not add repository credentials or accept arbitrary API URLs.
function Invoke-RcloneReleasePage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateRange(1,10)][int]$Page,
        [Parameter(Mandatory)][ValidateRange(5,30)][int]$TimeoutSec
    )
    $uri = "https://api.github.com/repos/rclone/rclone/releases?per_page=100&page=$Page"
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        try {
            $response = Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec $TimeoutSec -MaximumRedirection 0 -MaximumRetryCount 0 -Headers @{
                Accept = 'application/vnd.github+json'
                'X-GitHub-Api-Version' = '2022-11-28'
                'User-Agent' = 'GGDrivePartition-release-metadata'
            } -ErrorAction Stop
            return ,$response
        } catch {
            $status = 0
            $responseProperty = $_.Exception.PSObject.Properties['Response']
            if ($null -ne $responseProperty -and $null -ne $responseProperty.Value) {
                $statusProperty = $responseProperty.Value.PSObject.Properties['StatusCode']
                if ($null -ne $statusProperty) { $status = [int]$statusProperty.Value }
            }
            # Do not hammer authentication/permission/rate-limit/client errors.
            if ($attempt -eq 2 -or ($status -ge 400 -and $status -lt 500)) {
                throw [IO.IOException]::new("Official Rclone Releases API request failed (page $Page, HTTP $status; 0 means unavailable).")
            }
            Start-Sleep -Seconds 1
        }
    }
}

function Get-ReleaseMetadata {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()][string]$ReportPath = (Join-Path $PSScriptRoot '../../../reports/upstream/releases.json'),
        [ValidateRange(1,10)][int]$MaxPages = 10,
        [ValidateRange(5,30)][int]$TimeoutSec = 10
    )
    $records = [Collections.Generic.List[object]]::new()
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $complete = $false
    for ($page = 1; $page -le $MaxPages; $page++) {
        $response = Invoke-RcloneReleasePage -Page $page -TimeoutSec $TimeoutSec
        if ($null -eq $response -or $response -isnot [array]) {
            throw [IO.InvalidDataException]::new('Upstream response was not a release list.')
        }
        $items = @($response)
        if ($items.Count -gt 100) { throw 'Invalid upstream page size.' }
        foreach ($item in $items) {
            if ([string]::IsNullOrWhiteSpace([string]$item.tag_name) -or
                $item.tag_name -match '\p{Cc}' -or
                $item.prerelease -isnot [bool] -or $item.draft -isnot [bool] -or
                [string]$item.html_url -cnotmatch '^https://github\.com/rclone/rclone/releases/tag/[^?#\s]+$' -or
                ($null -eq $item.published_at -and -not $item.draft) -or
                $item.assets -isnot [array]) {
                throw [IO.InvalidDataException]::new('Unexpected Rclone release metadata.')
            }
            if (-not $seen.Add([string]$item.tag_name)) {
                throw [IO.InvalidDataException]::new('Duplicate release tag; retry a fresh listing.')
            }
            $assets = @(
                foreach ($asset in $item.assets) {
                    if ([string]::IsNullOrWhiteSpace([string]$asset.name) -or
                        $asset.name -match '[\\/\p{Cc}]' -or
                        [string]$asset.browser_download_url -cnotmatch '^https://github\.com/rclone/rclone/releases/download/[^?#\s]+$' -or
                        $null -eq $asset.size -or [long]$asset.size -lt 0) {
                        throw [IO.InvalidDataException]::new('Unexpected Rclone release asset metadata.')
                    }
                    $digest = $null
                    if ($asset.PSObject.Properties['digest']) { $digest = $asset.digest }
                    [pscustomobject]@{
                        name = [string]$asset.name
                        browser_download_url = [string]$asset.browser_download_url
                        size = [long]$asset.size
                        digest = $digest
                    }
                }
            )
            $published = $null
            if ($null -ne $item.published_at) {
                $published = ([DateTimeOffset]$item.published_at).ToUniversalTime().ToString('o')
            }
            $records.Add([pscustomobject]@{
                tag_name = [string]$item.tag_name
                prerelease = [bool]$item.prerelease
                draft = [bool]$item.draft
                assets = $assets
                published_at = $published
                html_url = [string]$item.html_url
            })
        }
        if ($items.Count -lt 100) { $complete = $true; break }
    }
    if (-not $complete -or $records.Count -eq 0) {
        throw [IO.InvalidDataException]::new('Empty or incomplete bounded release list; report was not replaced.')
    }

    $target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
    if ([IO.Path]::GetFileName($target) -cne 'releases.json') {
        throw [ArgumentException]::new('Report path must end in releases.json.', 'ReportPath')
    }
    $directory = [IO.Path]::GetDirectoryName($target)
    [void][IO.Directory]::CreateDirectory($directory)
    $temp = Join-Path $directory ('.releases-' + [Guid]::NewGuid().ToString('n') + '.tmp')
    try {
        $json = ConvertTo-Json -InputObject ($records.ToArray()) -Depth 10
        [IO.File]::WriteAllText($temp, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temp,$target,$true)
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
    return $records.ToArray()
}
