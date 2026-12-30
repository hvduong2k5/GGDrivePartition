#requires -Version 7.2
# Official rclone v1.76.1 Windows deployment explicitly sets cgo: '0'.
# SHA-256 f81ce76968b87b77277bcde1fafa4e42689e1516fb8e41ef5aa8c9abb3eeba51
# matches accepted SRC-09 signed-source workflow evidence. Review on future
# upstream pin changes; this is not a runtime cmount verification.
# https://github.com/rclone/rclone/blob/v1.76.1/.github/workflows/build.yml
function Set-TargetArchitecture {
    <#
    .SYNOPSIS
    Return a fresh child-process environment map for the only approved target.
    Optionally apply it to a caller-owned, non-shell ProcessStartInfo.
    Does not start a process, modify parent environment, or persist settings.
    Downstream build wrappers must use a fresh child-process object per build
    and discard it after success/failure. Ambient restoration is unnecessary
    because this function never writes ambient environment variables.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory,Position=0)][AllowNull()][AllowEmptyString()][AllowEmptyCollection()][object]$Target,
        [Diagnostics.ProcessStartInfo]$ProcessStartInfo
    )
    if ($Target -isnot [string] -or $Target -cne 'windows/amd64') {
        throw [ArgumentException]::new('Only exact Windows amd64 target windows/amd64 is supported.')
    }
    $architectureEnvironment=[ordered]@{GOOS='windows'; GOARCH='amd64'; CGO_ENABLED='0'}
    if ($PSBoundParameters.ContainsKey('ProcessStartInfo')) {
        if ($null -eq $ProcessStartInfo -or $ProcessStartInfo.UseShellExecute) {
            throw [ArgumentException]::new('Use a dedicated non-shell child ProcessStartInfo.')
        }
        # Preserve only child-object state to roll back on setter error.
        $priorChild=[ordered]@{}
        foreach ($envKey in $architectureEnvironment.Keys) {
            $found=$ProcessStartInfo.Environment.ContainsKey($envKey)
            $priorChild[$envKey]=[pscustomobject]@{Present=$found; Value=if ($found) {$ProcessStartInfo.Environment[$envKey]} else {$null}}
        }
        try {
            foreach ($envKey in $architectureEnvironment.Keys) {
                $ProcessStartInfo.Environment[$envKey]=[string]$architectureEnvironment[$envKey]
            }
        } catch {
            foreach ($envKey in $architectureEnvironment.Keys) {
                if ($priorChild[$envKey].Present) { $ProcessStartInfo.Environment[$envKey]=$priorChild[$envKey].Value }
                else { [void]$ProcessStartInfo.Environment.Remove($envKey) }
            }
            throw
        }
    }
    return ,$architectureEnvironment
}
