#requires -Version 7.2
# Policy allowlists intentionally match accepted MOD-01 core/MOD-02 plus manifests.
# Validate requested public import modules, not transitive Go package dependencies.
# https://github.com/rclone/rclone/blob/v1.76.1/backend/all/all.go
# https://github.com/rclone/rclone/blob/v1.76.1/cmd/all/all.go
function Test-RequiredModules {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory, Position=0)][AllowNull()][object]$Manifest)

    # Read-ModuleManifest emits PSCustomObject with string[] arrays.
    if ($null -eq $Manifest) { return $false }
    if ($Manifest -is [System.Collections.IDictionary]) {
        foreach ($key in @('profile','backends','commands')) {
            if (@($Manifest.Keys) -cnotcontains $key) { return $false }
        }
        $profile = $Manifest['profile']
        $backends = $Manifest['backends']
        $commands = $Manifest['commands']
    } elseif ($Manifest -is [pscustomobject]) {
        foreach ($key in @('profile','backends','commands')) {
            if (@($Manifest.PSObject.Properties.Name) -cnotcontains $key) { return $false }
        }
        $profile = $Manifest.profile
        $backends = $Manifest.backends
        $commands = $Manifest.commands
    } else { return $false }
    if ($profile -isnot [string] -or $profile -cnotin @('core','plus') -or
        $backends -isnot [array] -or $commands -isnot [array]) {
        Write-Verbose 'Invalid manifest profile or module arrays.'
        return $false
    }

    $requiredBackends = @('drive','local')
    $requiredCommands = @('mount','config')
    $allowedBackends = $requiredBackends
    $allowedCommands = @('about','authorize','backend','cat','check','checksum','cmount','config',
        'copy','copyto','delete','deletefile','listremotes','ls','lsd','lsf','lsjson','mkdir',
        'mount','move','moveto','obscure','rc','rmdir','rmdirs','size','version')
    if ($profile -ceq 'plus') {
        $allowedBackends += @('crypt','union')
        $allowedCommands += @('cryptcheck','dedupe')
    }
    foreach ($value in $backends) {
        if ($value -isnot [string] -or $allowedBackends -cnotcontains $value) {
            Write-Verbose 'Manifest requests a backend outside the selected profile allowlist.'
            return $false
        }
    }
    foreach ($value in $commands) {
        if ($value -isnot [string] -or $allowedCommands -cnotcontains $value) {
            Write-Verbose 'Manifest requests a command outside the selected profile allowlist.'
            return $false
        }
    }
    foreach ($value in $requiredBackends) {
        if ($backends -cnotcontains $value) { Write-Verbose 'A required backend is missing.'; return $false }
    }
    foreach ($value in $requiredCommands) {
        if ($commands -cnotcontains $value) { Write-Verbose 'A required command is missing.'; return $false }
    }
    if ($commands -ccontains 'cryptcheck' -and $backends -cnotcontains 'crypt') {
        Write-Verbose 'cryptcheck requires the optional crypt backend.'
        return $false
    }
    # Plus backends are optional; duplicate detection remains the separate MOD-04 gate.
    return $true
}
