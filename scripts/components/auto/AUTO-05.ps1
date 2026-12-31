#requires -Version 7.2
# AUTO-05 synthetic fixture-only durable lease, not a production state backend.
# Accepted AUTO-04 decision plus explicit private, owned fixture directory.
# No build, upstream GET, schedule, release, network storage, remote write or
# real state. Expiry alone never steals a lease from a possibly active owner.
# https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule
. (Join-Path $PSScriptRoot '../patch/PATCH-02.ps1')

function Get-Auto05LeaseKey {
    param([string]$Tag,[string]$Commit,[string]$ProfileName,[string]$PatchDigest)
    if ($Tag.Length -gt 192 -or $Tag -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z' -or
        $Commit -cnotmatch '\A[0-9a-f]{40}\z' -or $Commit -ceq ('0'*40) -or $ProfileName -cnotin @('core','plus') -or
        $PatchDigest -cnotmatch '\A[0-9a-f]{64}\z' -or $PatchDigest -ceq ('0'*64)) { throw 'Invalid candidate identity.' }
    $canonical=($Tag,$Commit,$ProfileName,$PatchDigest) -join [char]10
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.UTF8Encoding]::new($false,$true).GetBytes($canonical))).ToLowerInvariant()
}
function Resolve-Auto05FixtureScope {
    param([string]$WorkspaceRoot,[string]$RunnerInstanceId)
    if (-not $IsWindows -or $RunnerInstanceId -cnotmatch '\A[0-9a-f]{32}\z') { throw 'Explicit disposable Windows runner fixture required.' }
    # Reuse accepted strict physical-local scope preflight without modifying
    # AUTO03 state (the sibling filename is only a path guard).
    $null=Resolve-Auto03StateTarget -Path ([IO.Path]::Combine($WorkspaceRoot,'evaluated-release.json')) -WorkspaceRoot $WorkspaceRoot
    $lease=[IO.Path]::Combine($WorkspaceRoot,'candidate-lease.json')
    $lock=[IO.Path]::Combine($WorkspaceRoot,'candidate-lease.lock')
    $marker=[IO.Path]::Combine($WorkspaceRoot,'.ggdp-auto05-fixture')
    foreach ($target in @($lease,$lock,$marker)) {
        if (-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe synthetic lease path.' }
        try {
            $attrs=[IO.File]::GetAttributes($target)
            if ($attrs -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected fixture lease entry kind.' }
        } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] {}
    }
    $reader=Get-Patch02ReaderType
    $markerBytes=$reader::ReadBounded($marker,128,5000)
    $markerText=[Text.UTF8Encoding]::new($false,$true).GetString($markerBytes)
    if ($markerText -cne ('GGDrivePartition AUTO-05 synthetic fixture v1 '+$RunnerInstanceId)) { throw 'Exact owned synthetic runner marker required.' }
    [pscustomobject]@{Root=$WorkspaceRoot;Lease=$lease;Lock=$lock}
}
function Assert-Auto05SingleLinkLock {
    param([IO.FileStream]$Stream)
    if (-not ('GGDP.Auto05LockIdentity' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace GGDP {
    public static class Auto05LockIdentity {
        [StructLayout(LayoutKind.Sequential)]
        private struct Info {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
            public uint VolumeSerial, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out Info info);
        public static bool IsOrdinarySingleLink(SafeFileHandle handle) {
            Info info;
            if (!GetFileInformationByHandle(handle, out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
            return info.Links == 1 && (info.Attributes & 0x410u) == 0;
        }
    }
}
'@
    }
    if (-not [GGDP.Auto05LockIdentity]::IsOrdinarySingleLink($Stream.SafeFileHandle) -or $Stream.Length -ne 0) { throw 'Unsafe existing lock entry, never truncate.' }
}
function Open-Auto05ExclusiveLock {
    param([string]$Path,[ValidateRange(1,10)][int]$TimeoutSeconds)
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $guard=$null
        try {
            # Existing empty lock identity persists. Exclusive handle is the
            # cross-process mutex, no truncation, delete or lock-file stealing.
            $guard=[IO.File]::Open($Path,'OpenOrCreate','ReadWrite','None')
        } catch [IO.IOException] {
            if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { return $null }
            Start-Sleep -Milliseconds 100
            continue
        }
        try { Assert-Auto05SingleLinkLock -Stream $guard;return $guard }
        catch { $guard.Dispose();throw }
    }
}
function Read-Auto05LeaseRecord {
    param([string]$Path)
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($Path,8192,5000)
    $json=[Text.UTF8Encoding]::new($false,$true).GetString($raw)
    $options=[System.Text.Json.JsonDocumentOptions]::new();$options.MaxDepth=8
    $doc=[System.Text.Json.JsonDocument]::Parse($json,$options)
    try {
        if ($doc.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { throw 'Invalid lease record.' }
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $doc.RootElement.EnumerateObject()) { if (-not $seen.Add($property.Name)) { throw 'Duplicate or case-alias lease property.' } }
    } finally { $doc.Dispose() }
    $params=@{InputObject=$json;AsHashtable=$true;Depth=8;ErrorAction='Stop'}
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $params.DateKind='String' }
    return (ConvertFrom-Json @params)
}
function Convert-Auto05Utc {
    param([object]$Value)
    $parsed=[DateTimeOffset]::MinValue
    if ($Value -is [datetime] -and $Value.Kind -eq [DateTimeKind]::Utc) { $parsed=[DateTimeOffset]$Value }
    elseif ($Value -is [DateTimeOffset] -and $Value.Offset -eq [TimeSpan]::Zero) { $parsed=$Value }
    elseif ($Value -isnot [string] -or $Value.Length -gt 40 -or $Value -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,7})?(?:Z|\+00:00)\z' -or
        -not [DateTimeOffset]::TryParse($Value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$parsed)) { throw 'Invalid lease UTC timestamp.' }
    if ($parsed.Offset -ne [TimeSpan]::Zero) { throw 'Lease timestamp not UTC.' }
    return $parsed
}
function Assert-Auto05LeaseRecord {
    param([object]$Record,[string]$ReleaseKey,[string]$Tag,[string]$Commit,[string]$ProfileName,[string]$PatchDigest)
    $keys=@('schemaVersion','releaseKey','tag','commit','profile','patchDigest','ownerRunId','ownerAttempt','runnerInstanceId','ownerPid','ownerStartedAtUtc','leaseId','generation','acquiredAtUtc','expiresAtUtc','ttlSeconds')
    if ($Record -isnot [Collections.IDictionary] -or @($Record.Keys).Count -ne $keys.Count) { throw 'Malformed durable lease schema.' }
    foreach ($key in $keys) { if (@($Record.Keys) -cnotcontains $key) { throw 'Incomplete durable lease record.' } }
    if (($Record.schemaVersion -isnot [int] -and $Record.schemaVersion -isnot [long]) -or $Record.schemaVersion -ne 1 -or
        $Record.releaseKey -cne $ReleaseKey -or $Record.tag -cne $Tag -or $Record.commit -cne $Commit -or $Record.profile -cne $ProfileName -or $Record.patchDigest -cne $PatchDigest -or
        $Record.ownerRunId -isnot [string] -or $Record.ownerRunId -cnotmatch '\A[1-9][0-9]{0,19}\z' -or
        $Record.ownerAttempt -isnot [string] -or $Record.ownerAttempt -cnotmatch '\A[1-9][0-9]{0,9}\z' -or
        $Record.runnerInstanceId -isnot [string] -or $Record.runnerInstanceId -cnotmatch '\A[0-9a-f]{32}\z' -or
        $Record.leaseId -isnot [string] -or $Record.leaseId -cnotmatch '\A[0-9a-f]{32}\z' -or
        ($Record.ownerPid -isnot [int] -and $Record.ownerPid -isnot [long]) -or $Record.ownerPid -lt 1 -or $Record.ownerPid -gt [int]::MaxValue -or
        ($Record.generation -isnot [int] -and $Record.generation -isnot [long]) -or $Record.generation -lt 1 -or $Record.generation -gt 1000000 -or
        ($Record.ttlSeconds -isnot [int] -and $Record.ttlSeconds -isnot [long]) -or $Record.ttlSeconds -lt 1 -or $Record.ttlSeconds -gt 3600) {
        throw 'Durable lease identity/schema mismatch.'
    }
    $acquired=Convert-Auto05Utc -Value $Record.acquiredAtUtc
    $expires=Convert-Auto05Utc -Value $Record.expiresAtUtc
    $started=Convert-Auto05Utc -Value $Record.ownerStartedAtUtc
    if ($expires -ne $acquired.AddSeconds([int]$Record.ttlSeconds) -or $started -gt $acquired) { throw 'Durable lease timestamp conflict.' }
    [pscustomobject]@{Acquired=$acquired;Expires=$expires;OwnerStarted=$started}
}
function Test-Auto05FixtureOwnerStopped {
    param([object]$Record,[object]$TimeProof,[string]$RunnerInstanceId)
    # TTL is not evidence the owner has exited. Local recovery only when
    # marker proves same synthetic runner instance and exact old PID/start
    # no longer exists. Never kill a process. Foreign CI runner => unknown.
    if ($Record.runnerInstanceId -cne $RunnerInstanceId) { return $false }
    $process=$null
    try {
        try { $process=[Diagnostics.Process]::GetProcessById([int]$Record.ownerPid) }
        catch [ArgumentException] { return $true }
        # PID reuse (different start time) means the original owner ceased.
        # If process metadata is unreadable, fail closed, not "stopped".
        $actualStarted=[DateTimeOffset]($process.StartTime.ToUniversalTime())
        return ($actualStarted -ne $TimeProof.OwnerStarted)
    } catch { return $false }
    finally { if ($null -ne $process) { $process.Dispose() } }
}
function Prevent-DuplicateCandidateBuild {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object]$Decision,[Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$RunnerInstanceId,[Parameter(Mandatory)][string]$OwnerRunId,[Parameter(Mandatory)][string]$OwnerAttempt,
        [ValidateRange(1,3600)][int]$TtlSeconds=60,[ValidateRange(1,10)][int]$LockTimeoutSeconds=5,
        [switch]$FixtureOnly,[switch]$RecoverExpiredLocalFixture)
    $r=[ordered]@{Id='AUTO-05';Status='BLOCKED';Decision='Hold';Reason='UnapprovedSyntheticScope';ReleaseKey=$null;LeaseId=$null;Generation=$null;OwnerRunId=$null
        AcquireGranted=$false;StaleOwnerStoppedVerified=$false;FixtureOnly=$true;NoBuild=$true;NoNetwork=$true;NoScheduling=$true;NoReleasePublication=$true;NoProductionState=$true}
    if (-not $FixtureOnly) { return [pscustomobject]$r }
    # AUTO04 is policy only, no production authority. Test fixture caller
    # supplies actual direct output; no state/lease for already evaluated.
    if ($Decision -isnot [pscustomobject] -or $Decision.Id -cne 'AUTO-04') { $r.Reason='InvalidEvaluationDecision';return [pscustomobject]$r }
    if ($Decision.Status -ceq 'PASS' -and $Decision.Decision -ceq 'AlreadyEvaluated' -and $Decision.AlreadyEvaluated -eq $true -and $Decision.NeedsEvaluation -eq $false) {
        $r.Status='SKIP';$r.Decision='AlreadyEvaluated';$r.Reason='TerminalCandidateNotRetried';return [pscustomobject]$r
    }
    if ($Decision.Status -cne 'PASS' -or $Decision.Decision -cne 'Evaluate' -or $Decision.NeedsEvaluation -isnot [bool] -or -not $Decision.NeedsEvaluation -or
        $Decision.AlreadyEvaluated -ne $false -or $Decision.RetryAuthorized -ne $false) { $r.Reason='NoNewEvaluationAuthorized';return [pscustomobject]$r }
    if ($OwnerRunId -cnotmatch '\A[1-9][0-9]{0,19}\z' -or $OwnerAttempt -cnotmatch '\A[1-9][0-9]{0,9}\z') { $r.Reason='InvalidSyntheticOwner';return [pscustomobject]$r }
    $guard=$null
    try {
        $tag=$Decision.LatestTag;$commit=$Decision.LatestCommit;$profileName=$Decision.Profile;$digest=$Decision.PatchDigest
        if ($tag -isnot [string] -or $commit -isnot [string] -or $profileName -isnot [string] -or $digest -isnot [string]) { throw 'Candidate tuple missing.' }
        $key=Get-Auto05LeaseKey -Tag $tag -Commit $commit -ProfileName $profileName -PatchDigest $digest
        $r.ReleaseKey=$key;$r.Reason='FixtureIsolationUnavailable'
        $scope=Resolve-Auto05FixtureScope -WorkspaceRoot $WorkspaceRoot -RunnerInstanceId $RunnerInstanceId
        $r.Reason='LeaseLockUnavailable'
        $guard=Open-Auto05ExclusiveLock -Path $scope.Lock -TimeoutSeconds $LockTimeoutSeconds
        if ($null -eq $guard) { return [pscustomobject]$r }
        $r.Reason='DurableLeaseUnknown'
        $exists=$true
        try { $null=[IO.File]::GetAttributes($scope.Lease) } catch [IO.FileNotFoundException] { $exists=$false }
        $now=[DateTimeOffset]::UtcNow;[long]$generation=1
        if ($exists) {
            $prior=Read-Auto05LeaseRecord -Path $scope.Lease
            $timeProof=Assert-Auto05LeaseRecord -Record $prior -ReleaseKey $key -Tag $tag -Commit $commit -ProfileName $profileName -PatchDigest $digest
            if ($now -lt $timeProof.Acquired) { $r.Reason='ClockReversal';return [pscustomobject]$r }
            $r.OwnerRunId=$prior.ownerRunId;$r.LeaseId=$prior.leaseId;$r.Generation=$prior.generation
            if ($now -lt $timeProof.Expires) {
                $r.Status='SKIP';$r.Decision='DuplicateActive';$r.Reason='ExactCandidateAlreadyLeased';return [pscustomobject]$r
            }
            $r.Reason='ExpiredLeaseHold'
            if (-not $RecoverExpiredLocalFixture) { return [pscustomobject]$r }
            if (-not (Test-Auto05FixtureOwnerStopped -Record $prior -TimeProof $timeProof -RunnerInstanceId $RunnerInstanceId)) {
                $r.Reason='ExpiredLeaseOwnerNotVerifiedStopped';return [pscustomobject]$r
            }
            if ($prior.generation -ge 1000000) { throw 'Lease generation bound.' }
            $r.StaleOwnerStoppedVerified=$true
            $generation=[long]$prior.generation+1
        }
        $ownerProcess=[Diagnostics.Process]::GetCurrentProcess()
        try { $ownerStarted=$ownerProcess.StartTime.ToUniversalTime().ToString('o') } finally { $ownerProcess.Dispose() }
        $now=[DateTimeOffset]::UtcNow
        $ownerStart=Convert-Auto05Utc -Value $ownerStarted
        if ($ownerStart -gt $now) { throw 'Clock reversal.' }
        $leaseId=[Guid]::NewGuid().ToString('N')
        $new=[ordered]@{schemaVersion=1;releaseKey=$key;tag=$tag;commit=$commit;profile=$profileName;patchDigest=$digest;ownerRunId=$OwnerRunId;ownerAttempt=$OwnerAttempt
            runnerInstanceId=$RunnerInstanceId;ownerPid=[int]$PID;ownerStartedAtUtc=$ownerStarted;leaseId=$leaseId;generation=$generation
            acquiredAtUtc=$now.UtcDateTime.ToString('o');expiresAtUtc=$now.AddSeconds($TtlSeconds).UtcDateTime.ToString('o');ttlSeconds=$TtlSeconds}
        # Under actual OS mutex, verify local scope again and ensure selected
        # record still same expected identity. No production write or deletion.
        $check=Resolve-Auto05FixtureScope -WorkspaceRoot $WorkspaceRoot -RunnerInstanceId $RunnerInstanceId
        if ($check.Lease -cne $scope.Lease -or $check.Lock -cne $scope.Lock) { throw 'Lease scope changed.' }
        Write-JsonFile -Path $scope.Lease -Data $new
        $saved=Read-Auto05LeaseRecord -Path $scope.Lease
        $null=Assert-Auto05LeaseRecord -Record $saved -ReleaseKey $key -Tag $tag -Commit $commit -ProfileName $profileName -PatchDigest $digest
        if ($saved.leaseId -cne $leaseId -or $saved.generation -ne $generation -or $saved.ownerRunId -cne $OwnerRunId) { throw 'Durable lease readback mismatch.' }
        $r.Status='PASS';$r.Decision='Acquired';$r.Reason=if ($generation -eq 1) {'NewSyntheticLease'} else {'ExpiredLocalOwnerVerifiedStopped'}
        $r.LeaseId=$leaseId;$r.Generation=$generation;$r.OwnerRunId=$OwnerRunId;$r.AcquireGranted=$true
    } catch { $r.Reason='LeaseScopeOrDurableRecordRefused' }
    finally { if ($null -ne $guard) { $guard.Dispose() } }
    return [pscustomobject]$r
}
