# Create only directories. Never expand wildcards, delete a collision, or alter
# existing directory contents. Handles a competing directory creation as success.
function New-DirectoryIfMissing {
    [CmdletBinding()]
    [OutputType([IO.DirectoryInfo])]
    param([Parameter(Mandatory, Position = 0)][ValidateNotNullOrEmpty()][string]$Path)

    $provider = $null
    $drive = $null
    $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
        $Path, [ref]$provider, [ref]$drive)
    if ($null -eq $provider -or $provider.Name -ne 'FileSystem') {
        throw [ArgumentException]::new('Expected a filesystem path.', 'Path')
    }
    # Directory.CreateDirectory uses the native literal path, creates parents,
    # and throws IOException if an existing file blocks any part of the path.
    $directory = [IO.Directory]::CreateDirectory($fullPath)
    $directory.Refresh()
    if (-not $directory.Exists) {
        throw [IO.IOException]::new("Directory not available after creation: '$Path'.")
    }
    return $directory
}
