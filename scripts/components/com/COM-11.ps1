#requires -Version 7.2
# For short-lived native tools with bounded output; do not use for interactive auth or mounts.
function Invoke-CheckedCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Exe,
        [Parameter(Position=1)][Alias('Args')][AllowEmptyCollection()][string[]]$Arguments=@(),
        [ValidateRange(1,3600)][int]$TimeoutSeconds=60
    )
    $process = [Diagnostics.Process]::new()
    $started = $false
    try {
        if ([IO.Path]::IsPathFullyQualified($Exe)) {
            $item = Get-Item -LiteralPath $Exe -ErrorAction Stop
            if ($item -isnot [IO.FileInfo]) { throw 'Not a native executable' }
            $file = $item.FullName
        } else {
            if ($Exe -notmatch '^[A-Za-z0-9_.-]+$') { throw 'Use a simple executable name or absolute path' }
            $file = (Get-Command -Name $Exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
        }
        if ($IsWindows -and [IO.Path]::GetExtension($file) -ine '.exe') { throw 'Expected native .exe' }
        $info = $process.StartInfo
        $info.FileName = $file
        $info.UseShellExecute = $false
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.RedirectStandardInput = $true
        $info.CreateNoWindow = $true
        foreach ($arg in $Arguments) { $info.ArgumentList.Add($arg) }
        $started = $process.Start()
        if (-not $started) { throw 'Start failed' }
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $exited = $process.WaitForExitAsync()
        $tasks = [Threading.Tasks.Task[]]@($stdout, $stderr, $exited)
        if (-not [Threading.Tasks.Task]::WaitAll($tasks, $TimeoutSeconds*1000)) {
            throw [TimeoutException]::new("Command timed out after $TimeoutSeconds seconds.")
        }
        $code = $process.ExitCode
        if ($code -ne 0) {
            $failure = [InvalidOperationException]::new("Native command exited with code $code.")
            $failure.Data['ExitCode'] = $code
            throw $failure
        }
        return [pscustomobject]@{ ExitCode=$code; StdOut=$stdout.Result; StdErr=$stderr.Result }
    } catch {
        if ($_.Exception -is [TimeoutException] -or $_.Exception.Data.Contains('ExitCode')) { throw }
        throw [InvalidOperationException]::new('Could not execute the native command.')
    } finally {
        if ($started -and -not $process.HasExited) {
            try { $process.Kill($true); [void]$process.WaitForExit(5000) } catch {
                if (-not $process.HasExited) { Write-Warning 'Timed-out process may require manual cleanup.' }
            }
        }
        $process.Dispose()
    }
}
