# Only call with an absolute executable obtained from Get-Command. Arguments are
# literal tokens, never a PowerShell/command-shell expression.
function Invoke-Env03GoProbe {
    param([string]$Executable, [string[]]$Arguments, [int]$TimeoutSeconds, [hashtable]$EnvironmentOverride = @{})
    $p = [Diagnostics.Process]::new()
    try {
        $p.StartInfo.FileName = $Executable
        $p.StartInfo.UseShellExecute = $false
        $p.StartInfo.CreateNoWindow = $true
        $p.StartInfo.RedirectStandardOutput = $true
        $p.StartInfo.RedirectStandardError = $true
        foreach ($argValue in $Arguments) { $p.StartInfo.ArgumentList.Add($argValue) }
        foreach ($key in $EnvironmentOverride.Keys) { $p.StartInfo.Environment[$key] = [string]$EnvironmentOverride[$key] }
        if (-not $p.Start()) { throw 'Probe did not start.' }
        $stdout = $p.StandardOutput.ReadToEndAsync()
        $stderr = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit(1000 * $TimeoutSeconds)) { throw [TimeoutException]::new('Version probe timed out.') }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr), 1000 * $TimeoutSeconds)) { throw [TimeoutException]::new('Probe streams did not close.') }
        if ($p.ExitCode -ne 0) { throw "Probe failed with exit code $($p.ExitCode)." }
        return $stdout.Result.Trim()
    } finally {
        try { if (-not $p.HasExited) { $p.Kill($true) } } catch { }
        $p.Dispose()
    }
}

function Test-GoInstalled {
    [CmdletBinding()]
    param([ValidateRange(1,60)][int]$TimeoutSeconds = 8)
    $r = [ordered]@{Id='ENV-03'; Status='BLOCKED'; Command='go env GOTOOLCHAIN; GOTOOLCHAIN=local go version'; Expected='Configured selection and bundled Go version'; Actual=$null; Reason=$null}
    $cmd = Get-Command go -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$cmd) { $r.Reason='Go not found. Install manually from https://go.dev/dl/'; return [pscustomobject]$r }
    try {
        # go env GOTOOLCHAIN reports configuration without toolchain switching.
        # Prevent module downloads and telemetry in both child processes.
        $settings = @{GOPROXY='off'; GONOPROXY='none'; GOSUMDB='off'; GOWORK='off'; GOTELEMETRY='off'; GOFLAGS=''}
        $configured = Invoke-Env03GoProbe -Executable $cmd.Source -Arguments @('env','GOTOOLCHAIN') -TimeoutSeconds $TimeoutSeconds -EnvironmentOverride $settings
        $settings['GOTOOLCHAIN'] = 'local'
        $v = Invoke-Env03GoProbe -Executable $cmd.Source -Arguments @('version') -TimeoutSeconds $TimeoutSeconds -EnvironmentOverride $settings
        if ($v -notmatch '^go version go[0-9][A-Za-z0-9._+-]* [A-Za-z0-9]+/[A-Za-z0-9]+$') { throw 'Unexpected Go version response.' }
        if ($configured -and $configured -notmatch '^(?:local|auto|path|(?:local|go[0-9][A-Za-z0-9._-]*)(?:\+(?:auto|path))?)$') { throw 'Unexpected toolchain setting.' }
        $r.Actual = [ordered]@{Version=$v; ConfiguredToolchain=$configured; ProbeToolchain='local'}
        $r.Status='PASS'
    } catch {
        $r.Status='FAIL'; $r.Reason=$_.Exception.GetType().Name
    }
    [pscustomobject]$r
}

