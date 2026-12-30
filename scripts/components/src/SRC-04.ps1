#requires -Version 7.2
# Pure URL selection, no HTTP request, redirect, file write or download.
$script:Src04SelectedReleasePath = Join-Path $PSScriptRoot '../../../reports/upstream/selected-release.json'
. (Join-Path $PSScriptRoot '../com/COM-07.ps1')
function Get-SourceDownloadUrl {
    [CmdletBinding(DefaultParameterSetName='Snapshot')]
    [OutputType([string])]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Version,
        [ValidateSet('Source','Vendor')][string]$ArchiveKind='Source',
        [Parameter(ParameterSetName='Snapshot')][ValidateNotNullOrEmpty()][string]$MetadataPath=$script:Src04SelectedReleasePath,
        [Parameter(Mandatory,ParameterSetName='Release')][object]$Release
    )
    if ($Version -cnotmatch '^v?[0-9]{1,10}\.[0-9]{1,10}(?:\.[0-9]{1,10})?\z') { throw 'Expected an explicit stable numeric release version.' }
    $tag = if ($Version.StartsWith('v',[StringComparison]::Ordinal)) { $Version } else { "v$Version" }
    if ($PSCmdlet.ParameterSetName -eq 'Snapshot') {
        if ([IO.Path]::GetFileName($MetadataPath) -cne 'selected-release.json') { throw 'Use the SRC-02 selected-release.json snapshot.' }
        $Release = Read-JsonFile -Path $MetadataPath
    }
    foreach ($k in @('tag_name','prerelease','draft','published_at','html_url','assets')) {
        if ($null -eq $Release -or ($Release -is [System.Collections.IDictionary] -and @($Release.Keys) -cnotcontains $k) -or
            ($Release -isnot [System.Collections.IDictionary] -and $null -eq $Release.PSObject.Properties[$k])) { throw 'Release metadata is incomplete.' }
    }
    if ($Release.tag_name -cne $tag -or $Release.prerelease -isnot [bool] -or $Release.draft -isnot [bool] -or
        $Release.prerelease -or $Release.draft -or $Release.html_url -cne "https://github.com/rclone/rclone/releases/tag/$tag" -or
        $null -eq $Release.published_at -or [string]::IsNullOrWhiteSpace([string]$Release.published_at) -or $Release.assets -isnot [array]) {
        throw 'Expected the exact published, stable Rclone release selected by SRC-02.'
    }
    $suffix = if ($ArchiveKind -ieq 'Vendor') { '-vendor.tar.gz' } else { '.tar.gz' }
    $name = "rclone-$tag$suffix"
    $matches = @($Release.assets | Where-Object { $null -ne $_ -and $_.name -ceq $name })
    if ($matches.Count -ne 1) { throw "Expected exactly one $ArchiveKind release asset; missing or ambiguous." }
    $asset = $matches[0]
    $url = "https://github.com/rclone/rclone/releases/download/$tag/$name"
    # Exact comparison rejects query, user-info, fragments, traversal, encoded
    # substitutions, alternate origin and ports. Never use caller-supplied URLs.
    if ($asset.browser_download_url -isnot [string] -or $asset.browser_download_url -cne $url -or
        ($asset.size -isnot [int] -and $asset.size -isnot [long]) -or $asset.size -le 0) {
        throw 'Selected source asset metadata is invalid or nonofficial.'
    }
    return $url
}
