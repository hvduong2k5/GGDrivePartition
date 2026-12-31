#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
if (-not $IsWindows) { throw 'BLOCKED: AUTO-05 Windows physical-local fixture required.' }
function Assert([bool]$Condition,[string]$Label) { if (-not $Condition) { throw ('AUTO-05 assertion failed: '+$Label) } }
function New-Auto05Decision([string]$Result='PASS',[string]$PriorTag='v0.0.0',[string]$LatestTag='v0.0.1',[string]$Digest=('b'*64)) {
    $latest=[pscustomobject]@{tag_name=$LatestTag;html_url="https://github.com/rclone/rclone/releases/tag/$LatestTag";prerelease=$false;draft=$false;published_at='2026-02-01T00:00:00Z';checked_at='2026-02-01T00:05:00Z'}
    $prior=[pscustomobject]@{schemaVersion=1;tag=$PriorTag;commit=('a'*40);profile='core';patchDigest=('b'*64);result=$Result;evaluatedAtUtc='2026-01-31T00:00:00Z'}
    Test-UnseenUpstreamRelease -Latest $latest -State $prior -LatestCommit ('a'*40) -PatchDigest $Digest -Profile core
}
function New-Auto05Fixture([string]$Parent,[string]$Name) {
    $root=[IO.Directory]::CreateDirectory((Join-Path $Parent $Name)).FullName
    $runner=[Guid]::NewGuid().ToString('N')
    [IO.File]::WriteAllText((Join-Path $root '.ggdp-auto05-fixture'),('GGDrivePartition AUTO-05 synthetic fixture v1 '+$runner))
    [pscustomobject]@{Root=$root;Runner=$runner;Lease=(Join-Path $root 'candidate-lease.json');Lock=(Join-Path $root 'candidate-lease.lock')}
}
function Start-Auto05Worker([object]$Fixture,[string]$Id,[int]$TTL,[string]$Gate,[string]$ScriptPath) {
    $ready=Join-Path $Fixture.Root "ready-$Id"
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=(Get-Command pwsh -CommandType Application | Select-Object -First 1).Source
    $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    foreach ($arg in @('-NoProfile','-NonInteractive','-File',$ScriptPath,'-Repo',$repo,'-Scope',$Fixture.Root,'-Runner',$Fixture.Runner,'-Run',$Id,'-TTL',([string]$TTL),'-Gate',$Gate,'-Ready',$ready)) { $psi.ArgumentList.Add($arg) }
    $proc=[Diagnostics.Process]::Start($psi)
    if ($null -eq $proc) { throw 'Synthetic child process unavailable.' }
    [pscustomobject]@{Proc=$proc;StdOut=$proc.StandardOutput.ReadToEndAsync();StdErr=$proc.StandardError.ReadToEndAsync();Ready=$ready;Run=$Id}
}
function Wait-Auto05Ready([object[]]$Children,[string]$Gate) {
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while (@($Children | Where-Object {-not [IO.File]::Exists($_.Ready)}).Count -gt 0) {
        if ($timer.Elapsed.TotalSeconds -ge 20 -or @($Children | Where-Object {$_.Proc.HasExited}).Count -gt 0) { throw 'Synthetic two-trigger barrier unavailable.' }
        Start-Sleep -Milliseconds 50
    }
    # Release barrier only after both independent child processes ready.
    [IO.File]::WriteAllText($Gate,'go')
}
function Get-Auto05WorkerResult([object]$Child) {
    if (-not $Child.Proc.WaitForExit(30000)) { throw 'Synthetic worker did not exit within deadline.' }
    if ($Child.Proc.ExitCode -ne 0 -or -not $Child.StdOut.Wait(1000) -or -not $Child.StdErr.Wait(1000)) { throw 'Synthetic worker failed.' }
    $raw=$Child.StdOut.GetAwaiter().GetResult()
    if ($raw.Length -gt 16384) { throw 'Synthetic worker output bound exceeded.' }
    return (ConvertFrom-Json -InputObject $raw -ErrorAction Stop)
}
# Exact accepted AUTO01 inert concurrency policy, verified read-only.
. (Join-Path $repo 'scripts/components/patch/PATCH-10.ps1')
$null=Resolve-Auto03StateTarget -Path ([IO.Path]::Combine($repo,'evaluated-release.json')) -WorkspaceRoot $repo
$github=Resolve-Patch02ExactChild -Parent $repo -Name '.github' -Directory $true
$workflowDir=Resolve-Patch02ExactChild -Parent $github -Name 'workflows' -Directory $true
$workflowPath=Resolve-Patch02ExactChild -Parent $workflowDir -Name 'upstream.yml' -Directory $false
if (-not (Test-PathWithinWorkspace -Path $workflowPath -WorkspaceRoot $repo)) { throw 'Unsafe accepted workflow source path.' }
$reader=Get-Patch02ReaderType
$workflowRaw=$reader::ReadBounded($workflowPath,65536,5000)
$workflowBytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $workflowRaw -ExpectedBytes 584 -Newlines 26 -ExpectedBlob '420e7a4f6749a6c732bf9820e60649da68035a72' -ExpectedSHA256 '89c8f196f5f44c4391d069943392f3ae59dc8a96ea6d3626b9eb788e151711e1' -Kind 'AUTO-01-upstream'
$workflow=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($workflowBytes)) -AsHashtable -Depth 12
Assert ($workflow.concurrency.group -ceq 'rclone-upstream-evaluation' -and $workflow.concurrency['cancel-in-progress'] -eq $false -and
    @($workflow.on.Keys).Count -eq 1 -and @($workflow.on.Keys) -ccontains 'workflow_dispatch' -and $workflow.permissions.contents -ceq 'read' -and
    $workflow.jobs.poll.steps[0].run -ceq "throw 'BLOCKED: upstream evaluation and durable state are not enabled.'") 'accepted inert group policy, no activation'
Write-Output 'PASS read-only: accepted AUTO01 exact workflow concurrency group and cancel-in-progress=false, manual-only inert placeholder unchanged; no dispatch.'
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-auto05-'+[Guid]::NewGuid().ToString('N')))).FullName
$children=[Collections.Generic.List[object]]::new()
try {
    $worker=Join-Path $base 'worker.ps1'
    # Parent-owned synthetic subprocesses only. No Rclone/build/network.
    [IO.File]::WriteAllText($worker,@'
param([string]$Repo,[string]$Scope,[string]$Runner,[string]$Run,[int]$TTL,[string]$Gate,[string]$Ready)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
. (Join-Path $Repo 'scripts/update.ps1')
$latest=[pscustomobject]@{tag_name='v0.0.1';html_url='https://github.com/rclone/rclone/releases/tag/v0.0.1';draft=$false;prerelease=$false;published_at='2026-02-01T00:00:00Z';checked_at='2026-02-01T00:05:00Z'}
$state=[pscustomobject]@{schemaVersion=1;tag='v0.0.0';commit=('a'*40);profile='core';patchDigest=('b'*64);result='PASS';evaluatedAtUtc='2026-01-31T00:00:00Z'}
$decision=Test-UnseenUpstreamRelease -Latest $latest -State $state -LatestCommit ('a'*40) -Profile core -PatchDigest ('b'*64)
if($decision.Decision -cne 'Evaluate'){throw 'Synthetic candidate decision unavailable.'}
[IO.File]::WriteAllText($Ready,'ready')
$timer=[Diagnostics.Stopwatch]::StartNew()
while(-not [IO.File]::Exists($Gate)){
    if($timer.Elapsed.TotalSeconds -ge 25){throw 'Synthetic barrier timeout.'}
    Start-Sleep -Milliseconds 25
}
$result=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $Scope -RunnerInstanceId $Runner -OwnerRunId $Run -OwnerAttempt '1' -TtlSeconds $TTL -LockTimeoutSeconds 10 -FixtureOnly
Write-Output (ConvertTo-Json -InputObject $result -Compress)
'@)
    $decision=New-Auto05Decision
    Assert ($decision.Decision -ceq 'Evaluate') 'accepted AUTO04 fixture'
    $race=New-Auto05Fixture -Parent $base -Name 'race'
    $gate=Join-Path $race.Root 'start.signal'
    foreach ($run in @('101','102')) { $children.Add((Start-Auto05Worker -Fixture $race -Id $run -TTL 60 -Gate $gate -ScriptPath $worker)) }
    Wait-Auto05Ready -Children $children.ToArray() -Gate $gate
    $results=@(foreach ($child in $children) { Get-Auto05WorkerResult -Child $child })
    $won=@($results | Where-Object AcquireGranted -eq $true)
    $lost=@($results | Where-Object Decision -ceq 'DuplicateActive')
    Assert ($results.Count -eq 2 -and $won.Count -eq 1 -and $lost.Count -eq 1 -and $won[0].Status -ceq 'PASS' -and $lost[0].Status -ceq 'SKIP' -and $won[0].ReleaseKey -ceq $lost[0].ReleaseKey -and $won[0].LeaseId -ceq $lost[0].LeaseId) 'two real OS processes, one actual grant'
    $record=Read-Auto05LeaseRecord -Path $race.Lease
    Assert ($record.generation -eq 1 -and $record.ownerRunId -ceq $won[0].OwnerRunId -and $record.leaseId -ceq $won[0].LeaseId) 'one persisted lease'
    $raceHash=Get-Sha256 -Path $race.Lease
    $repeat=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $race.Root -RunnerInstanceId $race.Runner -OwnerRunId '103' -OwnerAttempt '1' -FixtureOnly
    Assert ($repeat.Decision -ceq 'DuplicateActive' -and -not $repeat.AcquireGranted -and (Get-Sha256 -Path $race.Lease) -ceq $raceHash) 'duplicate unchanged'
    $summary=[ordered]@{Id='AUTO-05';Fixture='real independent Windows child trigger race';Pids=@($children | ForEach-Object {$_.Proc.Id});RunIds=@('101','102');Results=$results;DistinctProcessCount=2;GrantedCount=$won.Count;PersistedGeneration=$record.generation;LeaseSha256=$raceHash;NoBuild=$true}
    Write-Output ('ACTUAL AUTO-05 LOCAL CONCURRENCY: '+(ConvertTo-Json -InputObject $summary -Depth 8 -Compress))

    # Terminal exact AUTO04 state is not retried, no lease file created.
    $terminal=New-Auto05Fixture -Parent $base -Name 'terminal'
    $same=New-Auto05Decision -PriorTag 'v0.0.1' -LatestTag 'v0.0.1'
    $skip=Prevent-DuplicateCandidateBuild -Decision $same -WorkspaceRoot $terminal.Root -RunnerInstanceId $terminal.Runner -OwnerRunId '104' -OwnerAttempt '1' -FixtureOnly
    Assert ($skip.Status -ceq 'SKIP' -and $skip.Decision -ceq 'AlreadyEvaluated' -and -not [IO.File]::Exists($terminal.Lease)) 'terminal not retried'
    $changed=New-Auto05Decision -Digest ('c'*64)
    $mismatch=Prevent-DuplicateCandidateBuild -Decision $changed -WorkspaceRoot $race.Root -RunnerInstanceId $race.Runner -OwnerRunId '105' -OwnerAttempt '1' -FixtureOnly
    Assert ($mismatch.Status -ceq 'BLOCKED' -and (Get-Sha256 -Path $race.Lease) -ceq $raceHash) 'mismatched key refused'
    $unapproved=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $terminal.Root -RunnerInstanceId $terminal.Runner -OwnerRunId '106' -OwnerAttempt '1'
    Assert ($unapproved.Status -ceq 'BLOCKED' -and -not [IO.File]::Exists($terminal.Lease)) 'no production state'
    Write-Output 'PASS: terminal, different-key state and unapproved scope not reused.'

    # Same synthetic runner but expired LOCAL owner still running: cannot
    # recover/steal simply because TTL elapsed.
    $active=New-Auto05Fixture -Parent $base -Name 'active'
    $first=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $active.Root -RunnerInstanceId $active.Runner -OwnerRunId '107' -OwnerAttempt '1' -TtlSeconds 1 -FixtureOnly
    Assert ($first.AcquireGranted) 'own active lease'
    Start-Sleep -Milliseconds 1500
    $activeHash=Get-Sha256 -Path $active.Lease
    $hold=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $active.Root -RunnerInstanceId $active.Runner -OwnerRunId '108' -OwnerAttempt '1' -FixtureOnly -RecoverExpiredLocalFixture
    Assert ($hold.Status -ceq 'BLOCKED' -and $hold.Reason -ceq 'ExpiredLeaseOwnerNotVerifiedStopped' -and (Get-Sha256 -Path $active.Lease) -ceq $activeHash) 'TTL alone cannot steal live owner'

    # Naturally exited independent child, expired lease, same local runner.
    $stale=New-Auto05Fixture -Parent $base -Name 'stale'
    $staleGate=Join-Path $stale.Root 'start.signal'
    $child=Start-Auto05Worker -Fixture $stale -Id '109' -TTL 1 -Gate $staleGate -ScriptPath $worker
    $children.Add($child);Wait-Auto05Ready -Children @($child) -Gate $staleGate
    $previous=Get-Auto05WorkerResult -Child $child
    Assert ($previous.AcquireGranted -and $child.Proc.HasExited) 'old synthetic owner naturally stopped'
    Start-Sleep -Milliseconds 1500
    $staleHash=Get-Sha256 -Path $stale.Lease
    $defaultHold=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $stale.Root -RunnerInstanceId $stale.Runner -OwnerRunId '110' -OwnerAttempt '1' -FixtureOnly
    Assert ($defaultHold.Reason -ceq 'ExpiredLeaseHold' -and -not $defaultHold.AcquireGranted -and (Get-Sha256 -Path $stale.Lease) -ceq $staleHash) 'expired default hold'
    # Foreign runner simulation: exact prior bytes, separate local marker.
    $foreign=New-Auto05Fixture -Parent $base -Name 'foreign'
    [IO.File]::Copy($stale.Lease,$foreign.Lease,$false)
    $foreignHold=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $foreign.Root -RunnerInstanceId $foreign.Runner -OwnerRunId '111' -OwnerAttempt '1' -FixtureOnly -RecoverExpiredLocalFixture
    Assert ($foreignHold.Reason -ceq 'ExpiredLeaseOwnerNotVerifiedStopped' -and -not $foreignHold.AcquireGranted -and (Get-Sha256 -Path $foreign.Lease) -ceq $staleHash) 'foreign CI owner cannot be assumed stopped'
    $recovered=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $stale.Root -RunnerInstanceId $stale.Runner -OwnerRunId '112' -OwnerAttempt '1' -FixtureOnly -RecoverExpiredLocalFixture
    Assert ($recovered.Status -ceq 'PASS' -and $recovered.AcquireGranted -and $recovered.StaleOwnerStoppedVerified -and $recovered.Generation -eq 2 -and $recovered.LeaseId -cne $previous.LeaseId) 'safe explicit local stale recovery'
    Write-Output ('ACTUAL AUTO-05 LOCAL TTL: '+(ConvertTo-Json -InputObject ([ordered]@{LiveOwnerHold=$hold.Reason;ExpiredDefaultHold=$defaultHold.Reason;ForeignRunnerHold=$foreignHold.Reason;Recovered=$recovered;OldNaturallyExited=$true;NoBuild=$true}) -Depth 6 -Compress))

    $malformed=New-Auto05Fixture -Parent $base -Name 'malformed'
    [IO.File]::WriteAllText($malformed.Lease,'{"schemaVersion":1,"schemaVersion":1}')
    $before=Get-Sha256 -Path $malformed.Lease
    $bad=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $malformed.Root -RunnerInstanceId $malformed.Runner -OwnerRunId '113' -OwnerAttempt '1' -FixtureOnly
    Assert ($bad.Status -ceq 'BLOCKED' -and (Get-Sha256 -Path $malformed.Lease) -ceq $before) 'corrupt duplicate JSON preserved'
    $bad=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot ($terminal.Root+'\..') -RunnerInstanceId $terminal.Runner -OwnerRunId '114' -OwnerAttempt '1' -FixtureOnly
    Assert ($bad.Status -ceq 'BLOCKED') 'workspace traversal rejected'
    $bad=Prevent-DuplicateCandidateBuild -Decision $decision -WorkspaceRoot $terminal.Root -RunnerInstanceId ('a'*32) -OwnerRunId '115' -OwnerAttempt '1' -FixtureOnly
    Assert ($bad.Status -ceq 'BLOCKED' -and -not [IO.File]::Exists($terminal.Lease)) 'wrong fixture marker rejected'
    Write-Output 'PASS: corrupt lease, unsafe path/wrong fixture ownership rejected without overwrite.'
    Write-Output 'LOCAL SYNTHETIC PASS: local actual process race/TTL only; independent cross-run gate required separately; not production or cross-run proof.'
} finally {
    # Only parent-created synthetic child processes, no user/foreign PID.
    foreach ($child in $children) {
        try { if (-not $child.Proc.HasExited) { $child.Proc.Kill($true);[void]$child.Proc.WaitForExit(5000) } } catch {}
        $child.Proc.Dispose()
    }
    [IO.Directory]::Delete($base,$true)
}
