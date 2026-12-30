#requires -Version 7.2
# Stage in the destination directory so readers see either the old file or the new one.
function Write-JsonFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory, Position=1)][AllowNull()][AllowEmptyCollection()][object]$Data
    )
    $stream = $null
    $ownedTemp = $null
    try {
        $provider = $null; $drive = $null
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
        if ($provider.Name -ne 'FileSystem') { throw 'Not a file-system path' }
        $parent = [IO.Path]::GetDirectoryName($full)
        if (-not [IO.Directory]::Exists($parent)) { throw 'Parent directory is missing' }
        $json = ConvertTo-Json -InputObject $Data -Depth 100 -ErrorAction Stop -WarningAction Stop
        $bytes = [Text.UTF8Encoding]::new($false, $true).GetBytes($json)
        $temp = [IO.Path]::Combine($parent, ('.liteplus-' + [Guid]::NewGuid().ToString('N') + '.tmp'))
        $stream = [IO.File]::Open($temp, 'CreateNew', 'Write', 'None')
        $ownedTemp = $temp
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
        $stream.Dispose()
        $stream = $null
        if ([IO.File]::Exists($full)) {
            [IO.File]::Replace($temp, $full, [System.Management.Automation.Language.NullString]::Value)
        } else {
            [IO.File]::Move($temp, $full)
        }
        $ownedTemp = $null
    } catch {
        throw [IO.IOException]::new("Could not write JSON to '$Path'.")
    } finally {
        if ($null -ne $stream) { $stream.Dispose() }
        if ($null -ne $ownedTemp) { [IO.File]::Delete($ownedTemp) }
    }
}
