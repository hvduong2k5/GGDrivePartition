#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/performance/run.ps1')
function Assert-Perf05Test([bool]$Condition,[string]$Label){if(-not $Condition){throw ('PERF-05 fixture: '+$Label)}}
function Assert-Perf05Scope($r){
    Assert-Perf05Test ($r.Id -ceq 'PERF-05' -and $r.Status -ceq 'BLOCKED' -and $r.ActualAcceptance -ceq 'BLOCKED' -and
        $r.NoArbitraryProcessLookup -and $r.NoProcessEnumeration -and $r.NoChildLaunch -and $r.NoRcloneExecutableRun -and
        $r.NoMount -and $r.NoNetwork -and $r.NoFilesReadOrWritten -and -not $r.ActualRcloneRuntimeVerified -and -not $r.ActualBenchmarkMeasured) 'Acceptance and scope.'
}
function Assert-Perf05Refused($r){
    Assert-Perf05Scope $r
    Assert-Perf05Test (-not $r.CurrentFixtureMeasured -and $null -eq $r.CurrentProcessId -and
        $null -eq $r.PrivateBytes -and $null -eq $r.PrivateMiB -and $null -eq $r.WorkingSetBytes -and $null -eq $r.WorkingSetMiB) 'Refusal has no observed data.'
}
$current=[Environment]::ProcessId
# A forged PID is deliberately distinct, never resolved or launched. There is
# no reason to start a child simply to prove the pre-lookup identity refusal.
$other=[long]$current+1
foreach($value in @($null,0,-1,$other,[string]$current,[double]$current,[bool]$true)){
    $r=Measure-PrivateBytes -ProcessId $value -ConfirmCurrentSyntheticProcessOnly
    Assert-Perf05Refused $r
}
Assert-Perf05Refused (Measure-PrivateBytes -ProcessId @($current,$other) -ConfirmCurrentSyntheticProcessOnly)
Assert-Perf05Refused (Measure-PrivateBytes -ProcessId $current)
$source=[IO.File]::ReadAllText((Join-Path $repo 'tests/performance/cases/PERF-05.ps1'))
Assert-Perf05Test ($source -cnotmatch '(?i)\b(?:Get-Process|GetProcesses|GetProcessById|Start-Process|Process\s*\]\s*::\s*Start|Start-Job|Start-ThreadJob|Task\s*\.\s*Run)\b') 'No arbitrary enumeration lookup or child/background launch.'
Assert-Perf05Test ($source.Contains('::GetCurrentProcess()') -and $source.Contains('$process.Refresh()') -and
    $source.Contains('$process.PrivateMemorySize64') -and $source.Contains('$process.WorkingSet64')) 'Actual independent counter properties and refresh.'
if(-not (Test-Perf05OwningHostedFixture)){
    Assert-Perf05Refused (Measure-PrivateBytes -ProcessId $current -ConfirmCurrentSyntheticProcessOnly)
    Write-Host 'PERF-05 LIVE SKIP: non-owning hosted Windows PR; no process memory evidence.'
    return
}
# Real measurement through the public facade, not values mocked or supplied by caller.
$r=Measure-PrivateBytes -ProcessId $current -ConfirmCurrentSyntheticProcessOnly -TimeoutMilliseconds 5000
Assert-Perf05Scope $r
if(-not $r.CurrentFixtureMeasured){
    Write-Host 'PERF-05 ACTUAL LOCAL FIXTURE GATE BLOCKED: current process counters not observed.'
    throw 'Actual Windows current process counter observation missing.'
}
Assert-Perf05Test ($r.CurrentProcessId -eq $current -and $current -eq $PID -and $r.PrivateBytes -is [long] -and
    $r.WorkingSetBytes -is [long] -and $r.PrivateBytes -gt 0 -and $r.WorkingSetBytes -gt 0) 'Current actual PowerShell PID and nonzero counters.'
Assert-Perf05Test ($r.PrivateMiB -is [decimal] -and $r.WorkingSetMiB -is [decimal] -and $r.UnitBytesPerMiB -eq 1MB -and
    $r.PrivateMiB -eq ([decimal]$r.PrivateBytes/[decimal]1MB) -and
    $r.WorkingSetMiB -eq ([decimal]$r.WorkingSetBytes/[decimal]1MB)) 'Both binary MiB conversions match actual bytes.'
Assert-Perf05Test ($r.DistinctCounters -and $r.PrivateBytesMethod -ceq 'System.Diagnostics.Process.PrivateMemorySize64' -and
    $r.WorkingSetMethod -ceq 'System.Diagnostics.Process.WorkingSet64') 'Counter semantics separate; no assumption numeric ordering/difference.'
# A second independent actual observation may differ; no equality or
# claimed benchmark stability because PowerShell/GC activity can change memory.
$second=Measure-PrivateBytes -ProcessId $current -ConfirmCurrentSyntheticProcessOnly -TimeoutMilliseconds 5000
Assert-Perf05Scope $second
Assert-Perf05Test ($second.CurrentFixtureMeasured -and $second.CurrentProcessId -eq $current -and $second.PrivateBytes -gt 0 -and
    $second.WorkingSetBytes -gt 0 -and $second.PrivateMiB -eq ([decimal]$second.PrivateBytes/[decimal]1MB) -and
    $second.WorkingSetMiB -eq ([decimal]$second.WorkingSetBytes/[decimal]1MB)) 'Second real sample and unit conversions.'
$evidence=[ordered]@{
    Id='PERF-05';Status='BLOCKED';FixtureGateTestStatus='PASS';CurrentFixtureMeasured=$r.CurrentFixtureMeasured
    CurrentPowerShellPidVerified=$true;PrivateBytes=$r.PrivateBytes;PrivateMiB=$r.PrivateMiB
    WorkingSetBytes=$r.WorkingSetBytes;WorkingSetMiB=$r.WorkingSetMiB;UnitBytesPerMiB=$r.UnitBytesPerMiB
    PrivateBytesMethod=$r.PrivateBytesMethod;WorkingSetMethod=$r.WorkingSetMethod
    SecondPrivateBytes=$second.PrivateBytes;SecondWorkingSetBytes=$second.WorkingSetBytes
    SecondPrivateMiB=$second.PrivateMiB;SecondWorkingSetMiB=$second.WorkingSetMiB
    NumericOrderingNotAssumed=$true;ForgedAndUnconfirmedPidRefused=$true
    ActualRcloneRuntimeVerified=$false;ActualBenchmarkMeasured=$false
    NoArbitraryProcessLookup=$true;NoProcessEnumeration=$true;NoChildLaunch=$true
    NoRcloneExecutableRun=$true;NoMount=$true;NoNetwork=$true;NoFilesReadOrWritten=$true
}
Write-Host ('PERF-05 ACTUAL LOCAL FIXTURE GATE: '+(ConvertTo-Json -InputObject $evidence -Compress))
