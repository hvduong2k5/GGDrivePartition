# Fetch release notes as inert text. Never execute Markdown or apply patches
# based on its contents. Only the fixed public Rclone GitHub API is used.
function Invoke-RcloneChangelogRelease {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Tag,[ValidateRange(5,30)][int]$TimeoutSec=10)
    if ($Tag -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z') {
        throw [ArgumentException]::new('Expected a stable numeric Rclone tag.')
    }
    try {
        return Invoke-RestMethod -Uri "https://api.github.com/repos/rclone/rclone/releases/tags/$Tag" -Method Get -TimeoutSec $TimeoutSec -MaximumRedirection 0 -MaximumRetryCount 0 -Headers @{
            Accept='application/vnd.github+json'
            'X-GitHub-Api-Version'='2022-11-28'
            'User-Agent'='GGDrivePartition-upstream-changelog'
        } -ErrorAction Stop
    } catch {
        $status=0
        $rp=$_.Exception.PSObject.Properties['Response']
        if ($null -ne $rp -and $null -ne $rp.Value) {
            $sp=$rp.Value.PSObject.Properties['StatusCode']
            if ($null -ne $sp) { $status=[int]$sp.Value }
        }
        throw [IO.IOException]::new("Official Rclone release notes unavailable (HTTP $status; 0 means unavailable).")
    }
}

function Get-UpstreamChangelog {
    [CmdletBinding(DefaultParameterSetName='Snapshot')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory,ParameterSetName='Release')][object]$Release,
        [Parameter(ParameterSetName='Snapshot')][ValidateNotNullOrEmpty()][string]$MetadataPath=(Join-Path $PSScriptRoot '../../../reports/upstream/latest-stable.json'),
        [ValidateRange(5,30)][int]$TimeoutSec=10,
        [ValidateNotNullOrEmpty()][string]$ReportPath=(Join-Path $PSScriptRoot '../../../reports/upstream/changelog.json')
    )
    if ($PSCmdlet.ParameterSetName -eq 'Snapshot') {
        $item=Get-Item -LiteralPath $MetadataPath -ErrorAction Stop
        if ($item -isnot [IO.FileInfo] -or $item.Name -cne 'latest-stable.json' -or $item.Length -gt 1MB) {
            throw [IO.InvalidDataException]::new('Use the latest-stable.json produced by Get-LatestStableRelease.')
        }
        $Release=Get-Content -LiteralPath $item.FullName -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    if ($null -eq $Release -or $Release -is [array] -or
        $Release.tag_name -isnot [string] -or $Release.tag_name -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z' -or
        $Release.draft -isnot [bool] -or $Release.prerelease -isnot [bool] -or $Release.draft -or $Release.prerelease -or
        $null -eq $Release.published_at -or $Release.html_url -cne "https://github.com/rclone/rclone/releases/tag/$($Release.tag_name)") {
        throw [IO.InvalidDataException]::new('Expected official stable release metadata from UPD-02.')
    }
    $tag=[string]$Release.tag_name
    $expectedDate=([DateTimeOffset]$Release.published_at).ToUniversalTime()
    $releaseUrl="https://github.com/rclone/rclone/releases/tag/$tag"
    $item=Invoke-RcloneChangelogRelease -Tag $tag -TimeoutSec $TimeoutSec
    if ($null -eq $item -or $item -is [array] -or
        $item.tag_name -cne $tag -or $item.html_url -cne $releaseUrl -or
        $item.draft -isnot [bool] -or $item.prerelease -isnot [bool] -or $item.draft -or $item.prerelease -or
        $null -eq $item.published_at -or ([DateTimeOffset]$item.published_at).ToUniversalTime() -ne $expectedDate) {
        throw [IO.InvalidDataException]::new('Release notes response does not match the selected stable release.')
    }
    $status='PASS'; $reason=$null; $body=$null; $bodyHash=$null
    $bodyProp=$item.PSObject.Properties['body']
    if ($null -eq $bodyProp -or $null -eq $bodyProp.Value -or
        ($bodyProp.Value -is [string] -and [string]::IsNullOrWhiteSpace($bodyProp.Value))) {
        # Missing notes must be explicit; never treat them as no relevant changes.
        $status='BLOCKED'; $reason='Official release body missing; review the official changelog before classification.'
    } elseif ($bodyProp.Value -isnot [string] -or $bodyProp.Value.Length -gt 2MB) {
        throw [IO.InvalidDataException]::new('Unexpected release body type or size.')
    } else {
        $body=[string]$bodyProp.Value
        $bodyHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($body))).ToLowerInvariant()
    }
    $record=[pscustomobject]@{
        status=$status; reason=$reason; tag_name=$tag; published_at=$expectedDate.ToString('o')
        checked_at=[DateTimeOffset]::UtcNow.ToString('o'); release_url=$releaseUrl
        api_url="https://api.github.com/repos/rclone/rclone/releases/tags/$tag"
        changelog_url='https://rclone.org/changelog/'
        body=$body; body_sha256=$bodyHash; body_length=if ($null -eq $body) {0} else {$body.Length}
    }
    $provider=$null; $drive=$null
    $target=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath,[ref]$provider,[ref]$drive)
    if ($null -eq $provider -or $provider.Name -ne 'FileSystem' -or [IO.Path]::GetFileName($target) -cne 'changelog.json') {
        throw [ArgumentException]::new('Report path must be a filesystem path named changelog.json.','ReportPath')
    }
    $dir=[IO.Path]::GetDirectoryName($target)
    [void][IO.Directory]::CreateDirectory($dir)
    $temp=Join-Path $dir ('.changelog-'+[Guid]::NewGuid().ToString('n')+'.tmp')
    $stream=$null; $owned=$false
    try {
        $stream=[IO.File]::Open($temp,'CreateNew','Write','None'); $owned=$true
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $record -Depth 8)+[Environment]::NewLine)
        $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true); $stream.Dispose(); $stream=$null
        [IO.File]::Move($temp,$target,$true);$owned=$false
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
        if ($owned) { [IO.File]::Delete($temp) }
    }
    return $record
}
