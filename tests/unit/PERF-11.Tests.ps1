#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/performance/run.ps1')
function Assert-Perf11Test([bool]$Condition,[string]$Label){if(-not $Condition){throw ('PERF-11 local fixture failed: '+$Label)}}
function Assert-Perf11BlockedReceipt($r){
    Assert-Perf11Test ($r.Status -ceq 'BLOCKED' -and $r.ActualAcceptance -ceq 'BLOCKED' -and -not $r.ActualCacheMeasured -and
        -not $r.ActualRuntimeVerified -and $r.NoRealCacheScan -and $r.NoRcloneExecutableRun -and $r.NoMount -and $r.NoNetwork -and $r.NoWrites) 'No actual cache/runtime authorization.'
}
# Unregistered, unconfirmed, or path-like values fail before any fixture lookup.
foreach($id in @($null,'bad','..\synthetic-cache.sparse',('f'*32),42)){
    $r=Measure-CacheDiskAllocation -FixtureId $id -ConfirmSyntheticFixtureOnly
    Assert-Perf11BlockedReceipt $r
    Assert-Perf11Test (-not $r.LocalFixtureMeasured -and $null -eq $r.LogicalBytes -and $null -eq $r.AllocatedBytes) 'Invalid fixture refused without evidence.'
}
$notCreated=$false
try{$null=New-Perf11SyntheticAllocationFixture}catch{$notCreated=$true}
Assert-Perf11Test ($notCreated -and $script:Perf11FixtureRegistry.Count -eq 0) 'No fixture created without explicit scope.'
# Static regression check against the actual loaded component source: no
# detached Task, thread, or async path in the native create/measure wrapper.
$nativeText=[IO.File]::ReadAllText((Join-Path $repo 'tests/performance/cases/PERF-11.ps1'))
Assert-Perf11Test ($nativeText -cnotmatch '(?i)\b(?:Task\s*\.\s*Run|Task\.Factory|Thread\s*\(|Start-ThreadJob|Start-Job|async\s+|BeginWrite|WriteAsync)') 'No background native fixture write or read.'
Assert-Perf11Test ($nativeText.Contains('Observation result=operation(clock,ms);') -and $nativeText.Contains('CheckDeadline(clock,ms);')) 'Synchronous native elapsed check.'
# Actual materialization only in the owning hosted PR. Other contexts retain
# the pure refusal and source-structure checks and explicitly skip native use.
$owning=$IsWindows -and [string]::Equals($env:GITHUB_ACTIONS,'true',[StringComparison]::Ordinal) -and
    [string]::Equals($env:RUNNER_ENVIRONMENT,'github-hosted',[StringComparison]::Ordinal) -and
    [string]::Equals($env:GITHUB_EVENT_NAME,'pull_request',[StringComparison]::Ordinal) -and
    [string]::Equals($env:GITHUB_REPOSITORY,'hvduong2k5/GGDrivePartition',[StringComparison]::Ordinal) -and
    [string]::Equals($env:GITHUB_BASE_REF,'main',[StringComparison]::Ordinal) -and
    $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-191(?:-[0-9]{3})*\z'
if(-not $owning){
    Write-Host 'PERF-11 LIVE SKIP: non-owning hosted Windows PR; no synthetic sparse file materialized and no actual allocation evidence.'
    return
}
# Only the public fixed-size synthetic helper creates a GUID case under
# the verified process temp volume; the unit test never supplies a cache path.
$new=New-Perf11SyntheticAllocationFixture -ConfirmSyntheticFixtureOnly -TimeoutSeconds 45
if(-not $new.SparseSupportObserved -or -not $new.SyntheticFixtureCreated){
    Write-Host 'PERF-11 ACTUAL LOCAL FIXTURE GATE BLOCKED: native sparse creation/support not observed; no allocation PASS.'
    throw 'Sparse synthetic fixture unavailable; no local allocation PASS.'
}
Assert-Perf11Test ($new.Status -ceq 'BLOCKED' -and -not $new.ActualCacheMeasured -and $new.NoRcloneExecutableRun -and $new.NoMount) 'Creation not actual runtime evidence.'
$record=$script:Perf11FixtureRegistry[$new.FixtureId]
$path=Resolve-Patch02ExactChild -Parent $record.Workspace -Name 'synthetic-cache.sparse' -Directory $false
$sentinel=Resolve-Patch02ExactChild -Parent $record.Protected -Name 'sentinel.txt' -Directory $false
$reader=Get-Patch02ReaderType
# Independent known synthetic byte model and actual bounded hash readback.
$expected=[byte[]]::new(8MB)
$prefix=[Text.Encoding]::ASCII.GetBytes('GGDP-PERF11-SYNTHETIC-v1')
[Buffer]::BlockCopy($prefix,0,$expected,0,$prefix.Length)
$expectedHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($expected)).ToLowerInvariant()
$expected=$null
[byte[]]$before=$reader::ReadBounded($path,8MB,10000)
$beforeHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($before)).ToLowerInvariant()
Assert-Perf11Test ($before.Length -eq 8MB -and $beforeHash -ceq $expectedHash) 'Actual synthetic logical bytes match known marker and zeros.'
$before=$null
[byte[]]$sentinelBefore=$reader::ReadBounded($sentinel,256,3000)
$unconfirmed=Measure-CacheDiskAllocation -FixtureId $new.FixtureId
Assert-Perf11BlockedReceipt $unconfirmed
Assert-Perf11Test (-not $unconfirmed.LocalFixtureMeasured) 'No confirmation, no measurement.'
$first=Measure-CacheDiskAllocation -FixtureId $new.FixtureId -ConfirmSyntheticFixtureOnly -TimeoutSeconds 45
Assert-Perf11BlockedReceipt $first
if(-not $first.LocalFixtureMeasured){
    Write-Host 'PERF-11 ACTUAL LOCAL FIXTURE GATE BLOCKED: native same-handle sparse allocation distinction not observed; no allocation PASS.'
    throw 'Native logical versus allocated measurement not proved.'
}
Assert-Perf11Test ($first.LogicalBytes -eq 8MB -and $first.AllocatedBytes -gt 0 -and $first.AllocatedBytes -lt $first.LogicalBytes -and
    $first.AllocatedRangeBytes -gt 0 -and $first.AllocatedRangeBytes -lt $first.LogicalBytes -and $first.AllocatedRangeCount -ge 1 -and
    $first.SparseAttributeObserved -and $first.IdentityVerified -and $first.AllocationDistinguished) 'Native standard allocation and ranges distinguish logical EOF.'
# The native same-handle check must reject an otherwise valid fixture using
# a mismatched file identity. This calls the helper only on our own fixed leaf.
$wrongIdentity=$false
$native=Get-Perf11NativeAllocationType
try{$null=$native::MeasureBounded($path,[uint32]$record.VolumeSerial,([uint64]$record.FileIndex -bxor [uint64]1),5000)}catch{$wrongIdentity=$true}
Assert-Perf11Test $wrongIdentity 'Wrong identity refused.'
# Test a second link to our own synthetic fixture, not a system or user target.
# Only this exact newly created alias is deleted in the finally block; no tree cleanup.
$alias=[IO.Path]::Combine($record.Workspace,'synthetic-only-link.bin')
Assert-Perf11Test ((Test-PathWithinWorkspace -Path $alias -WorkspaceRoot $record.Workspace) -and -not [IO.File]::Exists($alias)) 'Fresh owned alias path.'
$linkCreated=$false
try{
    $null=New-Item -ItemType HardLink -Path $alias -Target $path -ErrorAction Stop
    $linkCreated=$true
    $hard=Measure-CacheDiskAllocation -FixtureId $new.FixtureId -ConfirmSyntheticFixtureOnly -TimeoutSeconds 45
    Assert-Perf11BlockedReceipt $hard
    Assert-Perf11Test (-not $hard.LocalFixtureMeasured -and $null -eq $hard.AllocatedBytes) 'Native multiple-link fixture refused.'
}finally{
    if($linkCreated){
        $exact=Resolve-Patch02ExactChild -Parent $record.Workspace -Name 'synthetic-only-link.bin' -Directory $false
        Assert-Perf11Test ([string]::Equals($exact,$alias,[StringComparison]::Ordinal)) 'Only remove exact fixture-created link.'
        [IO.File]::Delete($alias)
    }
}
Assert-Perf11Test (-not [IO.File]::Exists($alias)) 'Own fixture link removed.'
$second=Measure-CacheDiskAllocation -FixtureId $new.FixtureId -ConfirmSyntheticFixtureOnly -TimeoutSeconds 45
Assert-Perf11BlockedReceipt $second
Assert-Perf11Test ($second.LocalFixtureMeasured -and $second.AllocatedBytes -eq $first.AllocatedBytes -and
    $second.AllocatedRangeBytes -eq $first.AllocatedRangeBytes -and $second.LogicalBytes -eq $first.LogicalBytes) 'Repeatable same fixture native evidence.'
[byte[]]$after=$reader::ReadBounded($path,8MB,10000)
$afterHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($after)).ToLowerInvariant()
[byte[]]$sentinelAfter=$reader::ReadBounded($sentinel,256,3000)
Assert-Perf11Test ($after.Length -eq 8MB -and $afterHash -ceq $beforeHash -and $afterHash -ceq $expectedHash) 'Source logical bytes unchanged.'
Assert-Perf11Test ([string]::Equals([Convert]::ToHexString($sentinelBefore),[Convert]::ToHexString($sentinelAfter),[StringComparison]::Ordinal)) 'Protected synthetic sentinel unchanged.'
# Numeric evidence only; no private path, fixture ID, raw bytes, or credentials.
$evidence=[ordered]@{Id='PERF-11';Status='BLOCKED';FixtureGateTestStatus='PASS';LocalFixtureMeasured=$first.LocalFixtureMeasured;LogicalBytes=$first.LogicalBytes;AllocatedBytes=$first.AllocatedBytes;AllocatedRangeBytes=$first.AllocatedRangeBytes;AllocatedRangeCount=$first.AllocatedRangeCount;Method=$first.Method;SparseAttributeObserved=$true;WrongIdentityRefused=$true;HardlinkRefused=$true;SourceUnchanged=$true;ProtectedSentinelUnchanged=$true;ActualCacheMeasured=$false;ActualRuntimeVerified=$false;NoRcloneExecutableRun=$true;NoRealCacheScan=$true;NoMount=$true;NoNetwork=$true}
Write-Host ('PERF-11 ACTUAL LOCAL FIXTURE GATE: '+(ConvertTo-Json -InputObject $evidence -Compress))
# Leave all other owned synthetic files for disposable runner teardown.
