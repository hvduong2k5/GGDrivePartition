#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $root 'scripts/update.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'AUTO-03 assertion failed' } }
function Assert-Throws([scriptblock]$Action) {
    try { $null = & $Action } catch { return }
    throw 'Expected terminating state-validation error.'
}
function New-FixtureState {
    [ordered]@{ schemaVersion=1; tag='v1.99.2'; commit=('a'*40); profile='core'; patchDigest=('b'*64); result='PASS'; evaluatedAtUtc='2026-01-01T00:00:00Z' }
}
if (-not $IsWindows) { throw 'BLOCKED: AUTO-03 requires verified local Windows partition metadata.' }
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-AUTO-03-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $path = Join-Path $fixture 'evaluated-release.json'
    # Reject pure aliases/remote/device paths using strings only. No real
    # network path or mapping is created or contacted by these tests.
    foreach ($badPath in @('\\invalid-ggdp-host\no-access\evaluated-release.json','\\?\C:\lab\evaluated-release.json','C:evaluated-release.json',
        ($fixture+'\..\evaluated-release.json'),($fixture+'\.\evaluated-release.json'),($fixture+'\NUL\evaluated-release.json'),
        ($fixture+'\PROGRA~1\evaluated-release.json'),($path+':stream'),($fixture+'\double\\evaluated-release.json'))) {
        Assert-Throws { Read-WriteEvaluatedRelease -Path $badPath -WorkspaceRoot $fixture -State (New-FixtureState) }
    }
    foreach ($badRoot in @([IO.Path]::GetPathRoot($fixture),($fixture+'\.'),($fixture+'\'),('\\invalid-ggdp-host\no-access'))) {
        Assert-Throws { Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $badRoot -State (New-FixtureState) }
    }
    # Use the accepted ENV-09 partition/mapping metadata checks directly with
    # synthetic records; no subst/net commands are run for these cases.
    Assert (-not (Test-GgdpWorkspaceVolumeMetadata -Letter 'X:' -DriveType 4 -ProviderName '\\invalid-ggdp-host\fixture' -PartitionCount 0 -SubstOutput '' -NetOutput ''))
    Assert (-not (Test-GgdpWorkspaceVolumeMetadata -Letter 'X:' -DriveType 3 -ProviderName '' -PartitionCount 1 -SubstOutput 'X:\: => C:\fixture' -NetOutput ''))
    Assert (-not (Test-GgdpWorkspaceVolumeMetadata -Letter 'X:' -DriveType 3 -ProviderName '' -PartitionCount 1 -SubstOutput '' -NetOutput 'OK X: \\invalid-ggdp-host\fixture'))
    # Scoped test overrides only, no opening or touching the mock path.
    # A denial must occur before COM-13 or any directory metadata helper.
    & {
        function Test-GgdpWorkspaceLocalVolume { param([string]$Letter) return $false }
        function Test-GgdpWorkspaceDirectory { param([string]$Path) throw 'unexpected directory metadata query' }
        function Test-PathWithinWorkspace { param([string]$Path,[string]$WorkspaceRoot) throw 'unexpected COM13 path query' }
        try {
            $null=Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture -State (New-FixtureState)
            throw 'unexpected write success'
        } catch {
            Assert ($_.Exception.Message -ceq 'Evaluation state requires a verified local fixed partition.')
        }
    }
    Assert (-not [IO.File]::Exists($path))
    Write-Output 'PASS: malformed/remote/device/aliased paths and network/subst metadata refused; denied physical-volume probe precedes all path metadata'
    Assert ($null -eq (Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture))
    $state = New-FixtureState
    $written = Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture -State $state
    Assert ($written.tag -ceq $state.tag -and [IO.File]::Exists($path))

    # A separate PowerShell process reads persisted state from the same file.
    $child = Join-Path $fixture 'read-state.ps1'
    [IO.File]::WriteAllText($child, @'
param([string]$Repo,[string]$StateFile,[string]$FixtureRoot)
$ErrorActionPreference = 'Stop'
. (Join-Path $Repo 'scripts/update.ps1')
$s = Read-WriteEvaluatedRelease -Path $StateFile -WorkspaceRoot $FixtureRoot
if ($s.tag -cne 'v1.99.2' -or $s.commit -cne ('a'*40) -or $s.profile -cne 'core' -or $s.patchDigest -cne ('b'*64) -or $s.result -cne 'PASS') { exit 3 }
exit 0
'@)
    $psi = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
    $psi.UseShellExecute = $false
    foreach ($arg in @('-NoProfile','-NonInteractive','-File',$child,$root,$path,$fixture)) { $psi.ArgumentList.Add($arg) }
    $p = [Diagnostics.Process]::Start($psi)
    try {
        if (-not $p.WaitForExit(30000)) { $p.Kill($true); throw 'State-read fixture timed out' }
        Assert ($p.ExitCode -eq 0)
    } finally { $p.Dispose() }
    Write-Output 'PASS: missing unknown and versioned state survives a fresh PowerShell process'

    $state.result = 'FAIL'
    $state.patchDigest = 'c'*64
    $null = Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture -State $state
    $read = Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture
    Assert ($read.result -ceq 'FAIL' -and $read.patchDigest -ceq ('c'*64))
    $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($path))
    foreach ($key in @('schemaVersion','tag','commit','profile','patchDigest','result','evaluatedAtUtc')) {
        $bad = New-FixtureState
        $bad.Remove($key)
        Assert-Throws { Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture -State $bad }
    }
    foreach ($case in @('version','prerelease','digest','status','timezone','unknown-field')) {
        $bad = New-FixtureState
        switch ($case) {
            'version' { $bad.schemaVersion = 2 }
            'prerelease' { $bad.tag += '-beta' }
            'digest' { $bad.patchDigest = 'short' }
            'status' { $bad.result = 'Pending' }
            'timezone' { $bad.evaluatedAtUtc = '2026-01-01T00:00:00+07:00' }
            'unknown-field' { $bad.Add('unexpected','fixture') }
        }
        Assert-Throws { Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture -State $bad }
    }
    Assert ([Convert]::ToBase64String([IO.File]::ReadAllBytes($path)) -ceq $before)
    Write-Output 'PASS: atomic replacement and invalid updates preserve last state'

    [IO.File]::WriteAllText($path,'broken-json-fixture')
    Assert-Throws { Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture }
    Assert ([IO.File]::ReadAllText($path) -ceq 'broken-json-fixture')
    Write-Output 'PASS: corrupt storage fails closed instead of treating release as unseen'
    [IO.File]::WriteAllText($path,'{"schemaVersion":1,"schemaVersion":1}')
    Assert-Throws { Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture }
    [IO.File]::WriteAllText($path,('x'*8193))
    Assert-Throws { Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $fixture }
    $sub=[IO.Directory]::CreateDirectory((Join-Path $fixture 'selected')).FullName
    Assert-Throws { Read-WriteEvaluatedRelease -Path $path -WorkspaceRoot $sub -State (New-FixtureState) }
    $link=Join-Path $sub 'linked'
    if ($IsWindows) { [void](New-Item -ItemType Junction -Path $link -Target $fixture -ErrorAction Stop) }
    else { [void][IO.Directory]::CreateSymbolicLink($link,$fixture) }
    try {
        Assert-Throws { Read-WriteEvaluatedRelease -Path (Join-Path $link 'evaluated-release.json') -WorkspaceRoot $sub -State (New-FixtureState) }
        Assert ([IO.File]::ReadAllText($path) -ceq ('x'*8193))
    } finally { [IO.Directory]::Delete($link,$false) }
    Write-Output 'PASS: duplicate properties, oversize, outside-workspace and reparse path refused'
} finally { [IO.Directory]::Delete($fixture,$true) }


# Explicitly approved synthetic TEST branch only, using the existing registered
# manual Windows unit workflow; never runs as part of pull_request/schedule/push.
# The producer writes state only under the runner temp evidence tree. Main is
# the sole authorized operator who may promote the exact bytes + provenance to
# the dedicated test branch, as one non-force commit. CI token stays read-only.
$proofRef='refs/heads/test/auto-03-state'
if ($env:GITHUB_ACTIONS -ceq 'true' -and $env:GITHUB_EVENT_NAME -ceq 'workflow_dispatch' -and
    $env:GITHUB_REF -ceq $proofRef -and $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition') {
    if (-not $IsWindows -or $env:GITHUB_RUN_ID -cnotmatch '\A[0-9]+\z' -or
        $env:GITHUB_RUN_ATTEMPT -cnotmatch '\A[0-9]+\z' -or $env:GITHUB_SHA -cnotmatch '\A[0-9a-f]{40}\z') {
        throw 'Synthetic proof requires an immutable Windows manual-run identity.'
    }
    $proofRoot=[IO.Path]::GetFullPath((Join-Path $root 'tests/fixtures/auto/AUTO-03-proof'))
    $statePath=Join-Path $proofRoot 'evaluated-release.json'
    $provenancePath=Join-Path $proofRoot 'provenance.json'
    # Run identity is fixed; establish local checkout guard before file tests.
    $null=Resolve-Auto03StateTarget -Path $statePath -WorkspaceRoot $root
    $hasState=[IO.File]::Exists($statePath)
    $hasProvenance=[IO.File]::Exists($provenancePath)
    if ($hasState -ne $hasProvenance) { throw 'Incomplete synthetic branch state; hold.' }
    if (-not $hasState) {
        # Both files must be absent. Never overwrite, modify or commit state
        # from CI; exact emitted bytes go into an immutable evidence artifact.
        foreach ($candidate in @($statePath,$provenancePath)) {
            if (Test-Path -LiteralPath $candidate) { throw 'Unexpected proof path entry.' }
        }
        $evidenceRoot=[IO.Path]::GetFullPath((Join-Path $env:RUNNER_TEMP 'ggdrivepartition-evidence'))
        $relative="reports/auto/AUTO-03-proof/$($env:GITHUB_RUN_ID)-$($env:GITHUB_RUN_ATTEMPT)"
        $out=[IO.Path]::GetFullPath((Join-Path $evidenceRoot $relative))
        $stateFile=Join-Path $out 'evaluated-release.json'
        $null=Resolve-Auto03StateTarget -Path $stateFile -WorkspaceRoot $evidenceRoot
        if (Test-Path -LiteralPath $out) { throw 'Proof artifact already exists.' }
        [void][IO.Directory]::CreateDirectory($out)
        $state=[ordered]@{
            schemaVersion=1;tag='v0.0.0';commit=([Guid]::NewGuid().ToString('N')+[Guid]::NewGuid().ToString('N').Substring(0,8))
            profile='core';patchDigest=([Guid]::NewGuid().ToString('N')+[Guid]::NewGuid().ToString('N'))
            result='BLOCKED';evaluatedAtUtc=[DateTime]::UtcNow.ToString('o')
        }
        $null=Read-WriteEvaluatedRelease -Path $stateFile -WorkspaceRoot $out -State $state
        $read=Read-WriteEvaluatedRelease -Path $stateFile -WorkspaceRoot $out
        Assert ($read.tag -ceq 'v0.0.0' -and $read.patchDigest -ceq $state.patchDigest -and $read.commit -ceq $state.commit -and $read.result -ceq 'BLOCKED')
        $digest=Get-Sha256 -Path $stateFile
        $base64=[Convert]::ToBase64String([IO.File]::ReadAllBytes($stateFile))
        Assert ($base64.Length -lt 2048)
        Write-Output ("AUTO-03 PRODUCER PASS: run={0}; attempt={1}; sourceCommit={2}; file={3}; sha256={4}" -f $env:GITHUB_RUN_ID,$env:GITHUB_RUN_ATTEMPT,$env:GITHUB_SHA,($relative+'/evaluated-release.json'),$digest)
        # Synthetic fixture only, no real upstream tag, secrets, config or data.
        # Allows independent exact-byte recovery when connector returns artifact
        # ZIP references instead of decoded bytes. Main must verify artifact/log.
        Write-Output ("AUTO-03 SYNTHETIC STATE BASE64: $base64")
    } else {
        if (-not (Test-PathWithinWorkspace -Path $provenancePath -WorkspaceRoot $root) -or
            ([IO.FileInfo]::new($provenancePath).Length -gt 8192)) { throw 'Unsafe synthetic provenance file.' }
        $provenance=Read-JsonFile -Path $provenancePath
        $expectedKeys=@('schemaVersion','producerRunId','producerRunAttempt','sourceCommit','artifactId','fileSha256')
        if ($provenance -isnot [System.Collections.IDictionary] -or @($provenance.Keys).Count -ne $expectedKeys.Count) { throw 'Invalid provenance shape.' }
        foreach ($key in $expectedKeys) { if (@($provenance.Keys) -cnotcontains $key) { throw 'Missing provenance field.' } }
        if ($provenance.schemaVersion -ne 1 -or $provenance.producerRunId -isnot [string] -or
            $provenance.producerRunId -cnotmatch '\A[0-9]+\z' -or $provenance.producerRunId -ceq $env:GITHUB_RUN_ID -or
            $provenance.producerRunAttempt -isnot [string] -or $provenance.producerRunAttempt -cnotmatch '\A[0-9]+\z' -or
            $provenance.artifactId -isnot [string] -or $provenance.artifactId -cnotmatch '\A[0-9]+\z' -or
            $provenance.sourceCommit -cnotmatch '\A[0-9a-f]{40}\z' -or $provenance.sourceCommit -ceq $env:GITHUB_SHA -or
            $provenance.fileSha256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid or same-run synthetic proof provenance.' }
        $read=Read-WriteEvaluatedRelease -Path $statePath -WorkspaceRoot $root
        Assert ((Get-Sha256 -Path $statePath) -ceq $provenance.fileSha256)
        Assert ($read.tag -ceq 'v0.0.0' -and $read.profile -ceq 'core' -and $read.result -ceq 'BLOCKED')
        Write-Output ("AUTO-03 CONSUMER PASS: run={0}; attempt={1}; commit={2}; producerRun={3}; producerAttempt={4}; sourceCommit={5}; artifact={6}; sha256={7}" -f $env:GITHUB_RUN_ID,$env:GITHUB_RUN_ATTEMPT,$env:GITHUB_SHA,$provenance.producerRunId,$provenance.producerRunAttempt,$provenance.sourceCommit,$provenance.artifactId,$provenance.fileSha256)
    }
} else {
    Write-Output 'LIVE SKIP: synthetic cross-run proof restricted to manual Windows run on dedicated test/auto-03-state branch.'
}
