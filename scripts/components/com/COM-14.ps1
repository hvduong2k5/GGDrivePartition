#requires -Version 7.2
# Use only in a caller-owned lab workspace, with no concurrent writers or renames.
# A creator must use a direct child of work/tmp named ggdp-generated-<32 lowercase hex>[.ext]
# and write the exact UTF-8 ownership marker:
#   directory: <child>/.ggdp-generated
#   file:      <child>.ggdp-generated
#   contents:  GGDrivePartition-generated-temp-v1:<child name>
# Do not call this function on cache, config, user data, mounted drives or shared directories.
function Remove-GeneratedTemp {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact='Medium')]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory, Position=1)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot
    )
    $err = 'Refused to remove a path outside the owned generated-temp scope.'
    try {
        if (-not (Test-PathWithinWorkspace -Path 'work/tmp' -WorkspaceRoot $WorkspaceRoot)) { throw $err }
        if (-not (Test-PathWithinWorkspace -Path $Path -WorkspaceRoot $WorkspaceRoot)) { throw $err }
        $root = [IO.Path]::GetFullPath($WorkspaceRoot)
        $tmp = [IO.Path]::GetFullPath('work/tmp', $root)
        $target = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Path, $root))
        if (-not [IO.Directory]::Exists($tmp) -or [IO.Path]::GetDirectoryName($target) -cne $tmp) { throw $err }
        $name = [IO.Path]::GetFileName($target)
        if ($name -cnotmatch '\Aggdp-generated-[0-9a-f]{32}(?:\.[A-Za-z0-9_-]{1,12})?\z') { throw $err }
        $attributes = [IO.File]::GetAttributes($target)
        $isDir = ($attributes -band [IO.FileAttributes]::Directory) -ne 0
        $marker = if ($isDir) { [IO.Path]::Combine($target,'.ggdp-generated') } else { "$target.ggdp-generated" }
        if (-not (Test-PathWithinWorkspace $marker $root)) { throw $err }
        $markerInfo = Get-Item -LiteralPath $marker -Force -ErrorAction Stop
        if ($markerInfo -isnot [IO.FileInfo] -or $markerInfo.Length -gt 512) { throw $err }
        $owner = [IO.File]::ReadAllText($marker,[Text.UTF8Encoding]::new($false,$true)).TrimEnd([char[]]@(13,10))
        if ($owner -cne ('GGDrivePartition-generated-temp-v1:' + $name)) { throw $err }

        # Preflight the entire tree before deleting any entry, following no reparse points.
        # Bound the in-memory manifest and avoid recursive removal.
        $entries = [Collections.Generic.List[object]]::new()
        $pending = [Collections.Generic.Stack[string]]::new()
        $pending.Push($target)
        while ($pending.Count -gt 0) {
            $entry = $pending.Pop()
            if (-not (Test-PathWithinWorkspace $entry $root)) { throw $err }
            $attr = [IO.File]::GetAttributes($entry)
            $dir = ($attr -band [IO.FileAttributes]::Directory) -ne 0
            $entries.Add([pscustomobject]@{ Path=$entry; Directory=$dir })
            if ($entries.Count + $pending.Count -gt 10000) { throw 'Generated fixture exceeds cleanup scope.' }
            if ($dir) {
                foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($entry)) {
                    $pending.Push($child)
                    if ($entries.Count + $pending.Count -gt 10000) { throw 'Generated fixture exceeds cleanup scope.' }
                }
            }
        }
        if (-not $PSCmdlet.ShouldProcess($target, 'Remove owned generated temporary item')) { return $false }

        # The exclusive-private-workspace precondition matters: repeated checks reduce
        # error windows but do not provide race-free authorization against hostile writers.
        for ($i=$entries.Count-1; $i -ge 0; $i--) {
            $entry = $entries[$i]
            if ($entry.Path -ceq $marker) { continue } # Keep ownership marker until payload removed.
            if (-not (Test-PathWithinWorkspace $entry.Path $root)) { throw $err }
            if ($entry.Directory) {
                if ($entry.Path -ceq $target) {
                    if (-not (Test-PathWithinWorkspace $marker $root)) { throw $err }
                    [IO.File]::Delete($marker)
                }
                [IO.Directory]::Delete($entry.Path,$false)
            } else {
                [IO.File]::Delete($entry.Path)
            }
        }
        if (-not $isDir) {
            if (-not (Test-PathWithinWorkspace $marker $root)) { throw $err }
            [IO.File]::Delete($marker)
        }
        return $true
    } catch {
        throw [InvalidOperationException]::new("Generated-temp cleanup refused or failed for '$Path'. Verify the lab path, marker and contents.")
    }
}
