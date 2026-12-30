# Only call with an absolute executable obtained from Get-Command. Arguments are
# literal tokens, never a PowerShell/command-shell expression.
function Invoke-Env02GitProbe {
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

function Test-GitInstalled {
    [CmdletBinding()]
    param([ValidateRange(1,60)][int]$TimeoutSeconds = 8)
    $r = [ordered]@{Id='ENV-02'; Status='BLOCKED'; Command='git --version'; Expected='Git version'; Actual=$null; Reason=$null}
    $cmd = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$cmd) { $r.Reason = 'Git not found. Install manually from https://git-scm.com/downloads'; return [pscustomobject]$r }
    try {
        $v = Invoke-Env02GitProbe -Executable $cmd.Source -Arguments @('--version') -TimeoutSeconds $TimeoutSeconds
        if ($v -notmatch '^git version [0-9]+(?:\.[0-9]+)+(?:[A-Za-z0-9._+-]*)(?: \([^\r\n]{1,80}\))?$') { throw 'Unexpected version format.' }
        $r.Actual = $v; $r.Status = 'PASS'
    } catch {
        $r.Status = 'FAIL'; $r.Reason = $_.Exception.GetType().Name
    }
    [pscustomobject]$r
}

