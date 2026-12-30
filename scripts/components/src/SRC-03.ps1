# Read only the official Rclone Git database; exact tag and SHA inputs are
# constrained so these requests cannot target branches, other repos or hosts.
function Invoke-RcloneGitObject {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ObjectPath,
        [ValidateRange(5,30)][int]$TimeoutSec = 10
    )
    if ($ObjectPath -cnotmatch '^(?:ref/tags/v[0-9]+\.[0-9]+(?:\.[0-9]+)?|tags/[0-9a-f]{40}|commits/[0-9a-f]{40})$') {
        throw [ArgumentException]::new('Unapproved Rclone Git object path.')
    }
    $uri = "https://api.github.com/repos/rclone/rclone/git/$ObjectPath"
    for ($attempt=1; $attempt -le 2; $attempt++) {
        try {
            return Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec $TimeoutSec -MaximumRedirection 0 -MaximumRetryCount 0 -Headers @{
                Accept='application/vnd.github+json'
                'X-GitHub-Api-Version'='2022-11-28'
                'User-Agent'='GGDrivePartition-tag-resolution'
            } -ErrorAction Stop
        } catch {
            $status=0
            $responseProperty=$_.Exception.PSObject.Properties['Response']
            if ($null -ne $responseProperty -and $null -ne $responseProperty.Value) {
                $statusProperty=$responseProperty.Value.PSObject.Properties['StatusCode']
                if ($null -ne $statusProperty) { $status=[int]$statusProperty.Value }
            }
            if ($attempt -eq 2 -or ($status -ge 400 -and $status -lt 500)) {
                throw [IO.IOException]::new("Official Rclone Git object read failed (HTTP $status; 0 means unavailable).")
            }
            Start-Sleep -Seconds 1
        }
    }
}

function Get-UpstreamCommit {
    [CmdletBinding(DefaultParameterSetName='Snapshot')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Version,
        [Parameter(Mandatory,ParameterSetName='Selected')][object]$SelectedRelease,
        [Parameter(ParameterSetName='Snapshot')][ValidateNotNullOrEmpty()][string]$SelectionPath=(Join-Path $PSScriptRoot '../../../reports/upstream/selected-release.json'),
        [ValidateNotNullOrEmpty()][string]$ReportPath=(Join-Path $PSScriptRoot '../../../reports/upstream/upstream-commit.json'),
        [ValidateRange(1,5)][int]$MaxTagDepth=5,
        [ValidateRange(5,30)][int]$TimeoutSec=10
    )
    if ($Version -cnotmatch '^v?[0-9]+\.[0-9]+(?:\.[0-9]+)?$') {
        throw [ArgumentException]::new('Specify the exact stable numeric tag; branches and prereleases are not accepted.','Version')
    }
    $tag=if ($Version.StartsWith('v',[StringComparison]::Ordinal)) {$Version} else {"v$Version"}
    if ($PSCmdlet.ParameterSetName -eq 'Snapshot') {
        $item=Get-Item -LiteralPath $SelectionPath -ErrorAction Stop
        if ($item -isnot [IO.FileInfo] -or $item.Name -cne 'selected-release.json' -or $item.Length -gt 64MB) {
            throw [IO.InvalidDataException]::new('Use the selected-release.json produced by Select-StableRelease.')
        }
        $SelectedRelease=Get-Content -LiteralPath $item.FullName -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    }
    if ($null -eq $SelectedRelease -or $SelectedRelease.tag_name -cne $tag -or
        $SelectedRelease.draft -isnot [bool] -or $SelectedRelease.draft -or
        $SelectedRelease.prerelease -isnot [bool] -or $SelectedRelease.prerelease -or
        $SelectedRelease.html_url -cne "https://github.com/rclone/rclone/releases/tag/$tag") {
        throw [IO.InvalidDataException]::new('Version does not match the selected official stable release.')
    }
    $refPath="ref/tags/$tag"
    $ref=Invoke-RcloneGitObject -ObjectPath $refPath -TimeoutSec $TimeoutSec
    if ($null -eq $ref -or $ref -is [array] -or $ref.ref -cne "refs/tags/$tag") {
        throw [IO.InvalidDataException]::new('Official API did not return the exact requested tag reference.')
    }
    $object=$ref.object
    $initialSha=[string]$object.sha
    $chain=[Collections.Generic.List[string]]::new()
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    while ($true) {
        $sha=[string]$object.sha
        $type=[string]$object.type
        if ($sha -cnotmatch '^[0-9a-f]{40}$' -or -not $seen.Add($sha)) {
            throw [IO.InvalidDataException]::new('Invalid or repeated Git object SHA.')
        }
        if ($type -ceq 'commit') { break }
        if ($type -cne 'tag') { throw [IO.InvalidDataException]::new('Tag did not resolve to a commit.') }
        if ($chain.Count -ge $MaxTagDepth) { throw [IO.InvalidDataException]::new('Annotated tag depth exceeded the configured limit.') }
        $tagObject=Invoke-RcloneGitObject -ObjectPath "tags/$sha" -TimeoutSec $TimeoutSec
        if ($null -eq $tagObject -or $tagObject.sha -cne $sha) {
            throw [IO.InvalidDataException]::new('Annotated Git tag response SHA mismatch.')
        }
        $chain.Add($sha)
        $object=$tagObject.object
    }
    # Verify the peeled commit exists on the same repository's Git database.
    $commit=Invoke-RcloneGitObject -ObjectPath "commits/$sha" -TimeoutSec $TimeoutSec
    if ($null -eq $commit -or $commit.sha -cne $sha) {
        throw [IO.InvalidDataException]::new('Resolved commit SHA verification failed.')
    }
    # Tag refs can be retargeted. Check again before recording a lock candidate.
    $repeat=Invoke-RcloneGitObject -ObjectPath $refPath -TimeoutSec $TimeoutSec
    if ($null -eq $repeat -or $repeat.ref -cne "refs/tags/$tag" -or $repeat.object.sha -cne $initialSha -or
        $repeat.object.type -cne $ref.object.type) {
        throw [IO.InvalidDataException]::new('Tag changed during resolution; retry before pinning.')
    }
    $record=[pscustomobject]@{
        tag_name=$tag; upstreamCommit=$sha; refObjectSha=$initialSha; annotatedTagChain=$chain.ToArray()
        refUrl="https://api.github.com/repos/rclone/rclone/git/$refPath"
        commitUrl="https://github.com/rclone/rclone/commit/$sha"
        releaseUrl=[string]$SelectedRelease.html_url
    }
    $provider=$null; $drive=$null
    $target=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath,[ref]$provider,[ref]$drive)
    if ($null -eq $provider -or $provider.Name -ne 'FileSystem' -or [IO.Path]::GetFileName($target) -cne 'upstream-commit.json') {
        throw [ArgumentException]::new('Report path must be a filesystem path named upstream-commit.json.','ReportPath')
    }
    $dir=[IO.Path]::GetDirectoryName($target)
    [void][IO.Directory]::CreateDirectory($dir)
    $temp=Join-Path $dir ('.commit-'+[Guid]::NewGuid().ToString('n')+'.tmp')
    try {
        [IO.File]::WriteAllText($temp,(ConvertTo-Json -InputObject $record -Depth 8)+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temp,$target,$true)
    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
    return $record
}
