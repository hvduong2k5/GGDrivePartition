#requires -Version 7.2
# PERF-05: actual current hosted Windows PowerShell process memory only.
# No process enumeration or arbitrary PID lookup. No executable launch.
function Test-Perf05OwningHostedFixture {
    return ($IsWindows -and
        [string]::Equals($env:GITHUB_ACTIONS,'true',[StringComparison]::Ordinal) -and
        [string]::Equals($env:RUNNER_ENVIRONMENT,'github-hosted',[StringComparison]::Ordinal) -and
        [string]::Equals($env:GITHUB_EVENT_NAME,'pull_request',[StringComparison]::Ordinal) -and
        [string]::Equals($env:GITHUB_REPOSITORY,'hvduong2k5/GGDrivePartition',[StringComparison]::Ordinal) -and
        [string]::Equals($env:GITHUB_BASE_REF,'main',[StringComparison]::Ordinal) -and
        $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-182(?:-[0-9]{3})*\z')
}
function Measure-PrivateBytes {
    [CmdletBinding()]
    param(
        [Alias('PID')][object]$ProcessId,
        [switch]$ConfirmCurrentSyntheticProcessOnly,
        [ValidateRange(1,10000)][int]$TimeoutMilliseconds=5000
    )
    $receipt=[ordered]@{
        Id='PERF-05'; Status='BLOCKED'; ActualAcceptance='BLOCKED'
        Reason='Explicit current hosted fixture confirmation required'
        CurrentFixtureMeasured=$false; CurrentProcessId=$null
        PrivateBytes=$null; PrivateMiB=$null; WorkingSetBytes=$null; WorkingSetMiB=$null
        PrivateBytesMethod='System.Diagnostics.Process.PrivateMemorySize64'
        WorkingSetMethod='System.Diagnostics.Process.WorkingSet64'
        UnitBytesPerMiB=1048576; DistinctCounters=$true
        ActualRcloneRuntimeVerified=$false; ActualBenchmarkMeasured=$false
        NoArbitraryProcessLookup=$true; NoProcessEnumeration=$true; NoChildLaunch=$true
        NoRcloneExecutableRun=$true; NoMount=$true; NoNetwork=$true; NoFilesReadOrWritten=$true
    }
    if(-not $ConfirmCurrentSyntheticProcessOnly){return [pscustomobject]$receipt}
    if(($ProcessId -isnot [int]) -and ($ProcessId -isnot [long])){
        $receipt.Reason='Exact numeric current process ID required'
        return [pscustomobject]$receipt
    }
    $currentId=[Environment]::ProcessId
    if($ProcessId -le 0 -or $ProcessId -ne $currentId){
        $receipt.Reason='Only current process identity permitted'
        return [pscustomobject]$receipt
    }
    if(-not (Test-Perf05OwningHostedFixture)){
        $receipt.Reason='Exact owning hosted Windows fixture required'
        return [pscustomobject]$receipt
    }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $process=$null
    try {
        # Synchronous local observation. OS calls are not forcibly interruptible.
        # The owning CI process-tree timeout is the hard outer bound.
        $process=[Diagnostics.Process]::GetCurrentProcess()
        if($clock.ElapsedMilliseconds -ge $TimeoutMilliseconds -or $process.Id -ne $currentId){throw 'Current fixture identity/deadline refused.'}
        $process.Refresh()
        if($clock.ElapsedMilliseconds -ge $TimeoutMilliseconds){throw 'Current fixture deadline refused.'}
        [long]$private=$process.PrivateMemorySize64
        if($clock.ElapsedMilliseconds -ge $TimeoutMilliseconds){throw 'Current fixture deadline refused.'}
        [long]$working=$process.WorkingSet64
        if($clock.ElapsedMilliseconds -ge $TimeoutMilliseconds -or $private -lt 0 -or $working -lt 0 -or $process.Id -ne $currentId){throw 'Current fixture counter/deadline refused.'}
        $process.Dispose()
        $process=$null
        if($clock.ElapsedMilliseconds -ge $TimeoutMilliseconds){throw 'Current fixture deadline refused.'}
        # Keep raw 64-bit byte counts; decimal conversion is binary MiB, not MB.
        $receipt.CurrentProcessId=$currentId
        $receipt.PrivateBytes=$private
        $receipt.PrivateMiB=[decimal]$private/[decimal]1048576
        $receipt.WorkingSetBytes=$working
        $receipt.WorkingSetMiB=[decimal]$working/[decimal]1048576
        $receipt.CurrentFixtureMeasured=$true
        $receipt.Reason='Current hosted PowerShell fixture counters observed; Rclone benchmark acceptance remains blocked'
    }catch {
        $receipt.Reason='Current hosted fixture counter observation refused'
    }finally {
        if($null -ne $process){$process.Dispose()}
    }
    return [pscustomobject]$receipt
}
