# Returns a read-only structural view. Offsets are zero-based byte ranges
# [StartOffset, EndOffset), not .NET string indices. Empty Alias means implicit.
$script:Patch04GoHelper = Join-Path $PSScriptRoot 'PATCH-04.go'
function Read-RegistryImports {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Path,
        [ValidateRange(1,120)][int]$TimeoutSeconds = 60
    )
    $item = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or $item.Length -gt 4MB) { throw 'Expected a Go source file <= 4 MiB.' }
    $go = Get-Command go -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $p = [Diagnostics.Process]::new()
    try {
        $i = $p.StartInfo
        $i.FileName = $go.Source
        $i.UseShellExecute = $false
        $i.CreateNoWindow = $true
        $i.RedirectStandardOutput = $true
        $i.RedirectStandardError = $true
        $i.StandardOutputEncoding = [Text.UTF8Encoding]::new($false,$true)
        $i.StandardErrorEncoding = [Text.UTF8Encoding]::new($false,$true)
        foreach ($argValue in @('run',$script:Patch04GoHelper,'-source',$item.FullName)) { $i.ArgumentList.Add($argValue) }
        # No module fetches, toolchain selection/download, or user Go flags.
        $envOverrides = @{GO111MODULE='off';GOPROXY='off';GOSUMDB='off';GOTOOLCHAIN='local';GOWORK='off';GOFLAGS='';GOENV='off';GOTELEMETRY='off';CGO_ENABLED='0'}
        foreach ($k in $envOverrides.Keys) { $i.Environment[$k]=$envOverrides[$k] }
        foreach ($k in @('GOOS','GOARCH','GOEXPERIMENT')) { [void]$i.Environment.Remove($k) }
        if (-not $p.Start()) { throw 'Go parser did not start.' }
        $out = $p.StandardOutput.ReadToEndAsync()
        $err = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutSeconds*1000)) { throw 'Go parser timed out.' }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out,$err),5000)) { throw 'Go parser streams timed out.' }
        if ($p.ExitCode -ne 0) {
            # Diagnostic text is opt-in via -Verbose; only used on public/fixture files in tests.
            $detail = $err.Result.Replace($item.FullName,'<source>').Replace($script:Patch04GoHelper,'<helper>')
            Write-Verbose ($detail.Substring(0,[Math]::Min(2000,$detail.Length)))
            throw "Go parser failed (exit $($p.ExitCode))."
        }
        return (ConvertFrom-Json -InputObject ($out.Result) -ErrorAction Stop)
    } finally {
        try { if (-not $p.HasExited) { $p.Kill($true) } } catch { }
        $p.Dispose()
    }
}
