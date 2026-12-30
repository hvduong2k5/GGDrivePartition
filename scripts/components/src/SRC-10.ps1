#requires -Version 7.2
# See https://go.dev/doc/toolchain: GOTOOLCHAIN=local always runs the bundled Go.
# Read-only version check only: no compiler invocation, build, download or install.
function Compare-Src10PinnedVersion {
    param([string]$RequiredVersion,[string]$PinnedVersion,[string]$VersionOutput)
    $result=[ordered]@{MatchesPin=$false;ActualVersion=$null;Platform=$null;Reason=$null}
    try {
        $required=Convert-Src09GoVersion -Value $RequiredVersion -AllowMinorOnly
        $pin=Convert-Src09GoVersion -Value $PinnedVersion
        if ($pin -lt $required) { $result.Reason='Selected pin is below required minimum.'; return [pscustomobject]$result }
        if ($VersionOutput -cnotmatch '\Ago version go((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)) (windows/(?:amd64|arm64|386))\z') {
            $result.Reason='Installed probe is not an exact stable Windows Go version.'; return [pscustomobject]$result
        }
        $reported=$Matches[1]; $platformName=$Matches[2]
        $actual=Convert-Src09GoVersion -Value $reported
        $result.ActualVersion=$reported; $result.Platform=$platformName
        if ($actual -lt $required) { $result.Reason='Installed Go is below the required minimum.' }
        elseif ($actual -ne $pin -or $reported -cne $PinnedVersion) { $result.Reason='Installed Go does not exactly match the selected pin.' }
        else { $result.MatchesPin=$true }
    } catch { $result.Reason='Invalid required, pinned or installed stable Go version.' }
    [pscustomobject]$result
}
function Get-Src10LocalBuildSettings {
    # New dictionary for child process only. Future build wrappers must apply
    # these to ProcessStartInfo.Environment and use the verified executable.
    # No go env -w or parent $env changes.
    @{GOTOOLCHAIN='local';GOENV='off';GOWORK='off';GOTELEMETRY='off'}
}
function Get-Src10VersionProbeSettings {
    $settings=Get-Src10LocalBuildSettings
    $settings.GOPROXY='off'; $settings.GONOPROXY='none'
    $settings.GOSUMDB='off'; $settings.GOFLAGS=''
    return $settings
}
function ConvertTo-Src10VerifiedExecutable {
    param([string]$Path)
    $candidate=ConvertTo-Src05LocalPath -RawPath $Path
    if ([IO.Path]::GetFileName($candidate) -ine 'go.exe') { throw 'Expected an installed Windows go.exe, not another launcher.' }
    if (!(Test-GgdpWorkspaceLocalVolume -Letter ([IO.Path]::GetPathRoot($candidate).Substring(0,2).ToUpperInvariant()))) {
        throw 'Go executable must be on a verified local fixed partition.'
    }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($candidate)))
    $item=Get-Item -LiteralPath $candidate -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -le 0) {
        throw 'Installed Go executable missing or unsafe.'
    }
    return $item.FullName
}
function Invoke-Src10BundledGoVersion {
    param([string]$Executable,[ValidateRange(1,20)][int]$TimeoutSeconds)
    # Executable is selected and checked by Test-PinnedToolchain. Literal
    # command and argument only; no arbitrary arguments or shell commands.
    $proc=[Diagnostics.Process]::new()
    try {
        $psi=$proc.StartInfo; $psi.FileName=$Executable
        $psi.WorkingDirectory=[IO.Path]::GetDirectoryName($Executable)
        $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
        $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
        $psi.ArgumentList.Add('version')
        $settings=Get-Src10VersionProbeSettings
        foreach ($keyName in $settings.Keys) { $psi.Environment[$keyName]=[string]$settings[$keyName] }
        # Do not let inherited architecture/root/debug overrides mask the
        # executable's bundled version or redirect to a workspace.
        foreach ($keyName in @('GOROOT','GOOS','GOARCH','GOEXPERIMENT','GODEBUG')) { [void]$psi.Environment.Remove($keyName) }
        if (!$proc.Start()) { throw 'Go version probe failed to start.' }
        $watch=[Diagnostics.Stopwatch]::StartNew()
        # Bound even a malformed executable's output before accumulation. The
        # expected Go response is one short ASCII line, with no stderr.
        $stderrByte=[byte[]]::new(1)
        $stderrTask=$proc.StandardError.BaseStream.ReadAsync($stderrByte,0,1)
        $captured=[IO.MemoryStream]::new()
        try {
            $buffer=[byte[]]::new(513)
            while ($true) {
                if ($stderrTask.IsCompleted -and $stderrTask.GetAwaiter().GetResult() -gt 0) { throw 'Unexpected Go version stderr.' }
                $remaining=[int]($TimeoutSeconds*1000-$watch.ElapsedMilliseconds)
                if ($remaining -le 0) { throw [TimeoutException]::new('Go version probe timed out.') }
                $readTask=$proc.StandardOutput.BaseStream.ReadAsync($buffer,0,$buffer.Length)
                if (!$readTask.Wait($remaining)) { throw [TimeoutException]::new('Go version probe timed out.') }
                $count=$readTask.GetAwaiter().GetResult()
                if ($count -eq 0) { break }
                if ($captured.Length+$count -gt 512) { throw 'Go version output exceeds bound.' }
                $captured.Write($buffer,0,$count)
            }
            $remaining=[int]($TimeoutSeconds*1000-$watch.ElapsedMilliseconds)
            if ($remaining -le 0 -or !$stderrTask.Wait($remaining) -or $stderrTask.GetAwaiter().GetResult() -gt 0) { throw 'Unexpected or timed-out Go version stderr.' }
            $remaining=[int]($TimeoutSeconds*1000-$watch.ElapsedMilliseconds)
            if ($remaining -le 0 -or !$proc.WaitForExit($remaining)) { throw [TimeoutException]::new('Go version probe timed out.') }
            if ($proc.ExitCode -ne 0) { throw 'Go version probe returned failure.' }
            return ([Text.UTF8Encoding]::new($false,$true).GetString($captured.ToArray()) -replace '\r?\n\z','')
        } finally { $captured.Dispose() }
    } finally {
        try { if (!$proc.HasExited) { $proc.Kill($true) } } catch {}
        $proc.Dispose()
    }
}
function Test-PinnedToolchain {
    [CmdletBinding()] param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$RequiredVersion,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$PinnedVersion,
        [ValidateRange(1,20)][int]$TimeoutSeconds=8
    )
    $r=[ordered]@{Id='SRC-10';Status='BLOCKED';Command='GOTOOLCHAIN=local go version';RequiredVersion=$RequiredVersion;PinnedVersion=$PinnedVersion;ActualVersion=$null;Platform=$null;ProbeToolchain='local';Executable=$null;CanBuild=$false;Reason=$null}
    if (!$IsWindows) { $r.Reason='Windows lab required.'; return [pscustomobject]$r }
    try {
        # Reject nonsensical pins before invoking a local executable.
        $minimum=Convert-Src09GoVersion -Value $RequiredVersion -AllowMinorOnly
        $pin=Convert-Src09GoVersion -Value $PinnedVersion
        if ($pin -lt $minimum) { $r.Reason='Selected pin is below required minimum.'; return [pscustomobject]$r }
        $command=Get-Command go -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (!$command) { $r.Reason='Go missing; authorized lab operator must provide the pinned executable.'; return [pscustomobject]$r }
        $exePath=ConvertTo-Src10VerifiedExecutable -Path $command.Source
        $answer=Invoke-Src10BundledGoVersion -Executable $exePath -TimeoutSeconds $TimeoutSeconds
        $comparison=Compare-Src10PinnedVersion -RequiredVersion $RequiredVersion -PinnedVersion $PinnedVersion -VersionOutput $answer
        $r.ActualVersion=$comparison.ActualVersion; $r.Platform=$comparison.Platform; $r.Reason=$comparison.Reason
        if ($comparison.MatchesPin) { $r.Status='PASS'; $r.CanBuild=$true; $r.Executable=$exePath }
    } catch { $r.Reason='Installed toolchain preflight blocked ('+$_.Exception.GetType().Name+').' }
    [pscustomobject]$r
}
function Get-PinnedToolchainEnvironment {
    [CmdletBinding()] param([Parameter(Mandatory)][pscustomobject]$Receipt)
    # Build consumers must call Test-PinnedToolchain immediately before use,
    # require a PASS, and use exactly Receipt.Executable. Receipt is an
    # in-process readiness result, not persistent authentication of a binary.
    if ($Receipt.Id -cne 'SRC-10' -or $Receipt.Status -cne 'PASS' -or !$Receipt.CanBuild -or
        $Receipt.ProbeToolchain -cne 'local' -or !$Receipt.Executable -or !$Receipt.ActualVersion -or !$Receipt.Platform) { throw 'Pinned toolchain did not pass; do not build.' }
    $matched=Compare-Src10PinnedVersion -RequiredVersion $Receipt.RequiredVersion -PinnedVersion $Receipt.PinnedVersion -VersionOutput ("go version go"+$Receipt.ActualVersion+' '+$Receipt.Platform)
    if (!$matched.MatchesPin) { throw 'Pinned toolchain receipt inconsistent; do not build.' }
    Get-Src10LocalBuildSettings
}
