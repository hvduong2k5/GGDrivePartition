#requires -Version 7.2
# Public read-only endpoint; never use cached metadata as proof of a fresh check.
# https://docs.github.com/en/rest/releases/releases#get-the-latest-release
# https://github.com/rclone/rclone/releases
function Get-LatestStableRelease {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(5,30)][int]$TimeoutSec = 10,
        [ValidateNotNullOrEmpty()][string]$ReportPath = (Join-Path $PSScriptRoot '../../../reports/upstream/latest-stable.json')
    )
    $uri = 'https://api.github.com/repos/rclone/rclone/releases/latest'
    try {
        $item = Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec $TimeoutSec -MaximumRedirection 0 -MaximumRetryCount 0 -Headers @{
            Accept = 'application/vnd.github+json'
            'X-GitHub-Api-Version' = '2022-11-28'
            'User-Agent' = 'GGDrivePartition-latest-stable'
        } -ErrorAction Stop
    } catch {
        $status = 0
        $responseProp = $_.Exception.PSObject.Properties['Response']
        if ($null -ne $responseProp -and $null -ne $responseProp.Value) {
            $statusProp = $responseProp.Value.PSObject.Properties['StatusCode']
            if ($null -ne $statusProp) { $status = [int]$statusProp.Value }
        }
        # No rate-limit retry or exception body disclosure.
        throw [IO.IOException]::new("Latest stable Rclone release unknown (HTTP $status; 0 means unavailable).")
    }
    if ($null -eq $item -or $item -is [array]) { throw [IO.InvalidDataException]::new('Invalid latest release response.') }
    foreach ($key in @('tag_name','html_url','draft','prerelease','published_at')) {
        if ($null -eq $item.PSObject.Properties[$key]) { throw [IO.InvalidDataException]::new('Latest release response has missing fields.') }
    }
    $tag = $item.tag_name
    if ($item.draft -isnot [bool] -or $item.prerelease -isnot [bool] -or $item.draft -or $item.prerelease -or
        $tag -isnot [string] -or $tag -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z' -or
        $item.html_url -isnot [string] -or $item.html_url -cne "https://github.com/rclone/rclone/releases/tag/$tag") {
        throw [IO.InvalidDataException]::new('Latest release response does not identify an official stable Rclone tag.')
    }
    $published = [DateTimeOffset]::MinValue
    if ($item.published_at -is [datetime] -or $item.published_at -is [DateTimeOffset]) {
        $published = [DateTimeOffset]$item.published_at
    } elseif ($item.published_at -isnot [string] -or
        -not [DateTimeOffset]::TryParse($item.published_at, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$published)) {
        throw [IO.InvalidDataException]::new('Latest release publication time is invalid.')
    }
    $record = [pscustomobject][ordered]@{
        tag_name = $tag
        html_url = $item.html_url
        prerelease = $false
        draft = $false
        published_at = $published.ToUniversalTime().ToString('o')
        checked_at = [DateTimeOffset]::UtcNow.ToString('o')
    }

    # Write only the dedicated metadata report; replace prior report only on success.
    $target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
    if ([IO.Path]::GetFileName($target) -cne 'latest-stable.json') {
        throw [ArgumentException]::new('Report path must end in latest-stable.json.', 'ReportPath')
    }
    $dir = [IO.Path]::GetDirectoryName($target)
    [void][IO.Directory]::CreateDirectory($dir)
    $temp = Join-Path $dir ('.latest-stable-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $stream = $null
    $ownedTemp = $false
    try {
        $stream = [IO.File]::Open($temp, 'CreateNew', 'Write', 'None')
        $ownedTemp = $true
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $record -Depth 5) + [Environment]::NewLine)
        $stream.Write($bytes,0,$bytes.Length)
        $stream.Flush($true)
        $stream.Dispose()
        $stream = $null
        [IO.File]::Move($temp,$target,$true)
        $ownedTemp = $false
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
        if ($ownedTemp) { [IO.File]::Delete($temp) }
    }
    return $record
}
