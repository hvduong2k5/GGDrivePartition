#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
if (-not $IsWindows) { throw 'BLOCKED: AUTO-06 requires verified local Windows lab.' }
function Assert([bool]$Condition) { if (-not $Condition) { throw 'AUTO-06 assertion failed.' } }
function Assert-Throws([scriptblock]$Action,[string]$ExactMessage='') {
    try { $null=& $Action } catch {
        if ($ExactMessage -ne '' -and $_.Exception.Message -cne $ExactMessage) { throw }
        return
    }
    throw 'Expected terminating AUTO-06 rejection.'
}
function New-TestCandidate([string]$RunId='1') {
    return [ordered]@{tag='v0.0.0';commit=('a'*40);profile='core';patchDigest=('b'*64);runId=$RunId}
}
function New-TestScope([string]$Parent,[string]$Name) {
    $scope=[IO.Directory]::CreateDirectory((Join-Path $Parent $Name)).FullName
    [IO.File]::WriteAllText((Join-Path $scope '.ggdp-auto06-fixture'),'GGDrivePartition AUTO-06 disposable fixture v1')
    return $scope
}
function New-TestOutcome([string]$Scope,[Collections.IDictionary]$Candidate,[string]$Terminal,[string]$Reason) {
    $value=[ordered]@{schemaVersion=1;id='AUTO-06-fixture-outcome';tag=$Candidate.tag;commit=$Candidate.commit;profile=$Candidate.profile;patchDigest=$Candidate.patchDigest;runId=$Candidate.runId;status=$Terminal;reason=$Reason}
    $target=Join-Path $Scope 'candidate-evidence.json'
    Write-JsonFile -Path $target -Data $value
    return $target
}
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-AUTO06-'+[Guid]::NewGuid().ToString('N')))).FullName
try {
    $candidate=New-TestCandidate
    $failedScope=New-TestScope -Parent $fixture -Name 'failed'
    $path=Join-Path $failedScope 'candidate-state.json'
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status Pending -Reason Queued } 'Production candidate state is not authorized.'
    $badCandidate=New-TestCandidate;$badCandidate.patchDigest='short'
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $badCandidate -Status Pending -Reason Queued -FixtureOnly }
    $badCandidate=New-TestCandidate;$badCandidate.tag='v0.0.0-beta'
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $badCandidate -Status Pending -Reason Queued -FixtureOnly }
    $badCandidate=New-TestCandidate;$badCandidate.commit=('0'*40)
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $badCandidate -Status Pending -Reason Queued -FixtureOnly }
    $badCandidate=New-TestCandidate;$badCandidate.patchDigest=('0'*64)
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $badCandidate -Status Pending -Reason Queued -FixtureOnly }
    $badCandidate=[ordered]@{Tag='v0.0.0';commit=('a'*40);profile='core';patchDigest=('b'*64);runId='1'}
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $badCandidate -Status Pending -Reason Queued -FixtureOnly }
    $badCandidate=New-TestCandidate;$badCandidate.profile='core'+[char]0
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $badCandidate -Status Pending -Reason Queued -FixtureOnly }
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status ('Pending'+[char]0) -Reason Queued -FixtureOnly }
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status Pending -Reason ('Queued'+[char]0) -FixtureOnly }
    Assert-Throws { Set-CandidateState -Path ($path+[char]0) -WorkspaceRoot $failedScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly }
    Assert-Throws { Set-CandidateState -Path ($path+':ads') -WorkspaceRoot $failedScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly }
    Assert (-not [IO.File]::Exists($path))
    Write-Output 'PASS fixture: invalid identities, unsafe path and production mode denied without creating state.'

    # Terminal transition must start from an actual Pending record.
    $evidence=New-TestOutcome -Scope $failedScope -Candidate $candidate -Terminal FAIL -Reason TestFailed
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status FAIL -Reason TestFailed -FixtureOnly -EvidencePath $evidence } 'Candidate must start Pending.'
    Assert (-not [IO.File]::Exists($path))
    $pending=Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly
    Assert ($pending.status -ceq 'Pending' -and $pending.reason -ceq 'Queued' -and $null -eq $pending.evidenceSha256)
    $pendingSha=Get-Sha256 -Path $path
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly }
    # Real exclusive handle held by fixture simulates another writer; no
    # arbitrary process termination or lock deletion.
    $handle=[IO.File]::Open((Join-Path $failedScope 'candidate-state.lock'),'Open','ReadWrite','None')
    try {
        Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status FAIL -Reason TestFailed -FixtureOnly -EvidencePath $evidence -LockTimeoutSeconds 1 }
    } finally { $handle.Dispose() }
    Assert ((Get-Sha256 -Path $path) -ceq $pendingSha)
    Write-Output 'PASS fixture: new Pending persisted, duplicate Pending rejected, real exclusive lock contention leaves bytes unchanged.'

    # A plausible PASS-shaped fixture outcome is not an accepted gate.
    $fakePass=New-TestOutcome -Scope $failedScope -Candidate $candidate -Terminal PASS -Reason TestFailed
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status PASS -Reason TestFailed -FixtureOnly -EvidencePath $fakePass } 'BLOCKED: accepted UPD-20 Test-ReleaseGate evidence is unavailable.'
    Assert ((Get-Sha256 -Path $path) -ceq $pendingSha)
    $other=New-TestCandidate -RunId '2'
    $evidence=New-TestOutcome -Scope $failedScope -Candidate $other -Terminal FAIL -Reason TestFailed
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status FAIL -Reason TestFailed -FixtureOnly -EvidencePath $evidence }
    Assert ((Get-Sha256 -Path $path) -ceq $pendingSha)
    $evidence=New-TestOutcome -Scope $failedScope -Candidate $candidate -Terminal ('FAIL'+[char]0) -Reason TestFailed
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status FAIL -Reason TestFailed -FixtureOnly -EvidencePath $evidence }
    Assert ((Get-Sha256 -Path $path) -ceq $pendingSha)
    $evidence=New-TestOutcome -Scope $failedScope -Candidate $candidate -Terminal FAIL -Reason ('TestFailed'+[char]0)
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status FAIL -Reason TestFailed -FixtureOnly -EvidencePath $evidence }
    Assert ((Get-Sha256 -Path $path) -ceq $pendingSha)
    $evidence=New-TestOutcome -Scope $failedScope -Candidate $candidate -Terminal FAIL -Reason TestFailed
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status FAIL -Reason TestFailed -FixtureOnly -EvidencePath ($evidence+[char]0) }
    $expectedEvidence=Get-Sha256 -Path $evidence
    $failed=Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status FAIL -Reason TestFailed -FixtureOnly -EvidencePath $evidence
    $saved=Read-JsonFile -Path $path
    Assert ($failed.status -ceq 'FAIL' -and $saved.status -ceq 'FAIL' -and $saved.runId -ceq '1' -and $saved.evidenceSha256 -ceq $expectedEvidence -and $failed.createdAtUtc -ceq $pending.createdAtUtc)
    $terminalSha=Get-Sha256 -Path $path
    Assert-Throws { Set-CandidateState -Path $path -WorkspaceRoot $failedScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly }
    Assert ((Get-Sha256 -Path $path) -ceq $terminalSha)
    Write-Output 'PASS fixture: false PASS and mismatched evidence refused; Pending→FAIL atomic with retained original timestamp and exact evidence hash; terminal immutable.'

    $blockedScope=New-TestScope -Parent $fixture -Name 'blocked'
    $blockedPath=Join-Path $blockedScope 'candidate-state.json'
    $null=Set-CandidateState -Path $blockedPath -WorkspaceRoot $blockedScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly
    $blockedEvidence=New-TestOutcome -Scope $blockedScope -Candidate $candidate -Terminal BLOCKED -Reason GateUnavailable
    Assert-Throws { Set-CandidateState -Path $blockedPath -WorkspaceRoot $blockedScope -Candidate $candidate -Status BLOCKED -Reason GateUnavailable -FixtureOnly -EvidencePath $evidence }
    $blocked=Set-CandidateState -Path $blockedPath -WorkspaceRoot $blockedScope -Candidate $candidate -Status BLOCKED -Reason GateUnavailable -FixtureOnly -EvidencePath $blockedEvidence
    Assert ($blocked.status -ceq 'BLOCKED' -and $blocked.reason -ceq 'GateUnavailable' -and $blocked.evidenceSha256 -ceq (Get-Sha256 -Path $blockedEvidence))
    Write-Output 'PASS fixture: unrelated evidence path rejected; Pending→BLOCKED records exact local evidence.'

    $unsafeScope=New-TestScope -Parent $fixture -Name 'unsafe'
    $unsafePath=Join-Path $unsafeScope 'candidate-state.json'
    [IO.File]::WriteAllText($unsafePath,'{"schemaVersion":1,"schemaVersion":1}')
    $corruptSha=Get-Sha256 -Path $unsafePath
    Assert-Throws { Set-CandidateState -Path $unsafePath -WorkspaceRoot $unsafeScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly }
    Assert ((Get-Sha256 -Path $unsafePath) -ceq $corruptSha)
    [IO.File]::Delete($unsafePath)
    $outside=[IO.Directory]::CreateDirectory((Join-Path $fixture 'outside')).FullName
    $outsideSentinel=Join-Path $outside 'sentinel.txt'
    [IO.File]::WriteAllText($outsideSentinel,'unchanged synthetic')
    [void](New-Item -ItemType Junction -Path $unsafePath -Target $outside -ErrorAction Stop)
    try {
        Assert-Throws { Set-CandidateState -Path $unsafePath -WorkspaceRoot $unsafeScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly }
        Assert ([IO.File]::ReadAllText($outsideSentinel) -ceq 'unchanged synthetic')
    } finally { [IO.Directory]::Delete($unsafePath,$false) }
    $hardSource=Join-Path $outside 'hardlink-source.json'
    [IO.File]::WriteAllText($hardSource,'{}')
    [void](New-Item -ItemType HardLink -Path $unsafePath -Target $hardSource -ErrorAction Stop)
    try {
        Assert-Throws { Set-CandidateState -Path $unsafePath -WorkspaceRoot $unsafeScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly }
        Assert ([IO.File]::ReadAllText($hardSource) -ceq '{}')
    } finally { [IO.File]::Delete($unsafePath) }
    $hardLockSource=Join-Path $outside 'hardlink-source.lock'
    [IO.File]::WriteAllText($hardLockSource,'')
    $unsafeLock=Join-Path $unsafeScope 'candidate-state.lock'
    if ([IO.File]::Exists($unsafeLock)) { [IO.File]::Delete($unsafeLock) }
    [void](New-Item -ItemType HardLink -Path $unsafeLock -Target $hardLockSource -ErrorAction Stop)
    try {
        Assert-Throws { Set-CandidateState -Path $unsafePath -WorkspaceRoot $unsafeScope -Candidate $candidate -Status Pending -Reason Queued -FixtureOnly }
        Assert (([IO.FileInfo]::new($hardLockSource)).Length -eq 0 -and -not [IO.File]::Exists($unsafePath))
    } finally { [IO.File]::Delete($unsafeLock) }
    Write-Output 'PASS fixture: corrupt/duplicate JSON, hardlinks and candidate reparse path refused; unrelated fixture remains unchanged.'
    Write-Output 'ACTUAL AUTO-06 SYNTHETIC: PendingToFAIL=true; PendingToBLOCKED=true; fakePASSRejected=true; terminalImmutable=true; lockContentionRejected=true; invalidPathAndHardlinksRejected=true; productionState=false'

    Write-Output 'BLOCKED gate integration: #243 UPD-20 is not accepted; candidate PASS intentionally unavailable; no production state or actual release/test gate claimed.'
} finally { [IO.Directory]::Delete($fixture,$true) }
