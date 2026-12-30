#requires -Version 7.2
# NOT a unit test. No normal pull_request CI invocation.
# Run only on an explicitly approved disposable GitHub-hosted Windows runner
# with verified WinFsp Developer files already installed. Never on a user PC.
[CmdletBinding()]
param([switch]$ApprovedDisposableLab,[string]$ExpectedSampleSha256)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (!$ApprovedDisposableLab -or $env:GGDP_APPROVED_WINFSP_LAB -cne 'ENV-08' -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows') {
    throw 'BLOCKED: explicit disposable Windows CI lab approval required. No driver action performed.'
}
if ($ExpectedSampleSha256 -cnotmatch '\A[0-9a-fA-F]{64}\z') { throw 'BLOCKED: independently reviewed MEMFS executable digest required.' }
. (Join-Path $PSScriptRoot '../../scripts/components/env/ENV-08.ps1')
$r = Test-WinFspInstalled
if (!$r.ReadyForLab -or !$r.MemfsPath) {
    $r | Select-Object Id,Status,Actual,Reason | ConvertTo-Json -Depth 6 -Compress
    throw 'BLOCKED: WinFsp Developer files and a free drive must already be available.'
}
$signature = Get-AuthenticodeSignature -LiteralPath $r.MemfsPath
$hash = (Get-FileHash -LiteralPath $r.MemfsPath -Algorithm SHA256).Hash
if ($signature.Status -ne 'Valid' -or $hash -ine $ExpectedSampleSha256) { throw 'BLOCKED: executable identity not verified.' }
$letter = $r.Actual.CandidateDrive
if ($letter -cnotmatch '^[D-Y]:$' -or $letter -ne (Get-Env08FreeDriveLetter -Occupied @(Get-Env08OccupiedDriveLetter))) {
    throw 'BLOCKED: candidate drive changed; do not mount.'
}
$process = $null
$seenDrive = $false
$removedAfterExit=$false
$failure=$null
try {
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=$r.MemfsPath
    $psi.UseShellExecute=$false
    $psi.WorkingDirectory=[IO.Path]::GetDirectoryName($r.MemfsPath)
    $psi.ArgumentList.Add('-m')
    $psi.ArgumentList.Add($letter)
    $process=[Diagnostics.Process]::Start($psi)
    $deadline=[DateTime]::UtcNow.AddSeconds(20)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ($process.HasExited) { throw 'MEMFS process exited unexpectedly.' }
        $seenDrive = @((Get-Env08OccupiedDriveLetter) | ForEach-Object { $_.TrimEnd('\',':') }) -contains $letter.TrimEnd(':')
        if ($seenDrive) { break }
        Start-Sleep -Milliseconds 300
    }
    if (!$seenDrive) { throw 'MEMFS mount not visible within deadline.' }
    # Read-only directory enumeration under a dedicated child process deadline.
    # No writes to the volume, no entries are output or retained.
    $read = [Diagnostics.ProcessStartInfo]::new()
    $read.FileName=(Get-Command pwsh -CommandType Application | Select-Object -First 1).Source
    $read.UseShellExecute=$false
    $read.Environment['GGDP_MEMFS_ROOT'] = $letter+'\'
    foreach ($argValue in @('-NoProfile','-NonInteractive','-Command','try { $null=[IO.Directory]::GetFileSystemEntries($env:GGDP_MEMFS_ROOT); exit 0 } catch { exit 1 }')) { $read.ArgumentList.Add($argValue) }
    $reader=[Diagnostics.Process]::Start($read)
    try {
        if (!$reader.WaitForExit(10*1000)) { $reader.Kill($true); throw 'MEMFS directory read timed out.' }
        if ($reader.ExitCode -ne 0) { throw 'MEMFS root unreadable.' }
    } finally { $reader.Dispose() }
    if ($process.HasExited) { throw 'MEMFS process exited before verification completed.' }
} catch { $failure=$_.Exception.Message }
finally {
    # Stop only the child we started. Never use drive-removal commands or stop
    # existing WinFsp services; unexpected retained mount requires runner disposal.
    if ($null -ne $process) {
        try { if (!$process.HasExited) { $process.Kill($true) }; if (!$process.WaitForExit(5000)) { throw 'Process cleanup timeout.' } }
        catch { $failure='MEMFS process cleanup failed; dispose runner.' }
        finally { $process.Dispose() }
        $end=[DateTime]::UtcNow.AddSeconds(15)
        while ([DateTime]::UtcNow -lt $end) {
            $used=@((Get-Env08OccupiedDriveLetter) | ForEach-Object { $_.TrimEnd('\',':') })
            if ($letter.TrimEnd(':') -notin $used) { $removedAfterExit=$true; break }
            Start-Sleep -Milliseconds 300
        }
    }
}
if (!$removedAfterExit) { $failure='Mount cleanup could not be verified; dispose runner.' }
$result=[ordered]@{Id='ENV-08';Status=if (!$failure -and $seenDrive -and $removedAfterExit) {'PASS'} else {'FAIL'};MountVisible=$seenDrive;UnmountVerified=$removedAfterExit;LabOnly=$true;SampleSHA256=$hash;Reason=$failure}
$result | ConvertTo-Json -Compress
if ($result.Status -ne 'PASS') { throw 'ENV-08 lab acceptance failed.' }
