#requires -Version 7.2
# AUTO-06: local candidate state transitions only. The exact UPD-20 mandatory
# release gate (#243) is not accepted yet. Never persist candidate PASS from a
# caller-provided boolean, report shape, or fabricated fixture gate.
# https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule
# Load scripts/update.ps1: accepted AUTO-03 resolver and COM-08 atomic JSON.
# The current scope is explicitly disposable fixture workspaces; no production
# state, remote writes, workflow scheduling, notifications, release or install.
. (Join-Path $PSScriptRoot '../patch/PATCH-02.ps1')
function Test-Auto06Ordinal {
    param([AllowNull()][object]$A,[AllowNull()][object]$B)
    return ($A -is [string] -and $B -is [string] -and [string]::Equals($A,$B,[StringComparison]::Ordinal))
}
function Convert-Auto06Candidate {
    param([object]$Candidate)
    if ($Candidate -isnot [Collections.IDictionary]) { throw 'Candidate must be a dictionary.' }
    $keys=@('tag','commit','profile','patchDigest','runId')
    if (@($Candidate.Keys).Count -ne $keys.Count) { throw 'Invalid candidate identity shape.' }
    Assert-Auto06ExactKeys -Value $Candidate -Keys $keys
    if ($Candidate.tag -isnot [string] -or $Candidate.tag.Length -gt 40 -or $Candidate.tag -cnotmatch '\Av(?:0|[1-9][0-9]{0,9})\.(?:0|[1-9][0-9]{0,9})\.(?:0|[1-9][0-9]{0,9})\z' -or
        $Candidate.commit -isnot [string] -or $Candidate.commit -cnotmatch '\A[0-9a-f]{40}\z' -or (Test-Auto06Ordinal $Candidate.commit ('0'*40)) -or
        $Candidate.profile -isnot [string] -or $Candidate.profile -cnotmatch '\A(?:core|plus)\z' -or
        $Candidate.patchDigest -isnot [string] -or $Candidate.patchDigest -cnotmatch '\A[0-9a-f]{64}\z' -or (Test-Auto06Ordinal $Candidate.patchDigest ('0'*64)) -or
        $Candidate.runId -isnot [string] -or $Candidate.runId -cnotmatch '\A[1-9][0-9]{0,19}\z') {
        throw 'Invalid candidate tag, commit, profile, digest or run identity.'
    }
    return [ordered]@{tag=$Candidate.tag;commit=$Candidate.commit;profile=$Candidate.profile;patchDigest=$Candidate.patchDigest;runId=$Candidate.runId}
}
function Assert-Auto06ExactKeys {
    param([object]$Value,[string[]]$Keys)
    if ($Value -isnot [Collections.IDictionary] -or @($Value.Keys).Count -ne $Keys.Count) { throw 'Unexpected candidate record shape.' }
    $actual=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($key in $Value.Keys) {
        if ($key -isnot [string] -or $key -cnotmatch '\A[A-Za-z][A-Za-z0-9]*\z' -or -not $actual.Add($key)) { throw 'Invalid exact candidate record key.' }
    }
    foreach($key in $Keys) { if (-not $actual.Contains($key)) { throw 'Missing exact candidate record key.' } }
}
function Assert-Auto06IdentityMatch {
    param([Collections.IDictionary]$Record,[Collections.IDictionary]$Candidate)
    foreach ($key in @('tag','commit','profile','patchDigest','runId')) {
        if ($Record[$key] -isnot [string] -or -not (Test-Auto06Ordinal $Record[$key] $Candidate[$key])) { throw 'Candidate identity or run does not match.' }
    }
}
function Resolve-Auto06Workspace {
    param([string]$Path,[string]$WorkspaceRoot)
    if (-not $IsWindows) { throw 'Verified local Windows fixture workspace required.' }
    # Direct-child exact paths only. Reuse accepted AUTO-03 canonical resolver:
    # it verifies physical volume (before any metadata), path and top-down
    # non-reparse root. Its own fixed filename remains unchanged.
    if ($Path -match '\p{Cc}' -or $WorkspaceRoot -match '\p{Cc}') { throw 'Control character in candidate workspace path.' }
    $expected=[IO.Path]::Combine($WorkspaceRoot,'candidate-state.json')
    if (-not (Test-Auto06Ordinal $Path $expected) -or -not (Test-Auto06Ordinal ([IO.Path]::GetFullPath($Path)) $Path)) { throw 'Candidate state must be the exact workspace child.' }
    $approvedSibling=[IO.Path]::Combine($WorkspaceRoot,'evaluated-release.json')
    $null=Resolve-Auto03StateTarget -Path $approvedSibling -WorkspaceRoot $WorkspaceRoot
    $lockPath=[IO.Path]::Combine($WorkspaceRoot,'candidate-state.lock')
    $evidencePath=[IO.Path]::Combine($WorkspaceRoot,'candidate-evidence.json')
    $sentinel=[IO.Path]::Combine($WorkspaceRoot,'.ggdp-auto06-fixture')
    foreach ($candidatePath in @($Path,$lockPath,$evidencePath,$sentinel)) {
        if (-not (Test-PathWithinWorkspace -Path $candidatePath -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe candidate fixture path.' }
        try {
            $attributes=[IO.File]::GetAttributes($candidatePath)
            if ($attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) { throw 'Candidate entry is not an ordinary file.' }
        } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] {}
    }
    $marker='GGDrivePartition AUTO-06 disposable fixture v1'
    $reader=Get-Patch02ReaderType
    $markerBytes=$reader::ReadBounded($sentinel,128,5000)
    if ($markerBytes.Length -ne $marker.Length -or -not (Test-Auto06Ordinal ([Text.UTF8Encoding]::new($false,$true).GetString($markerBytes)) $marker)) {
        throw 'Only the explicitly owned AUTO-06 disposable fixture workspace is authorized.'
    }
    [pscustomobject]@{Target=$Path;Lock=$lockPath;Evidence=$evidencePath;Root=$WorkspaceRoot}
}
function Read-Auto06BoundedJson {
    param([string]$Path)
    # Accepted PATCH-02 uses a bounded ordinary single-link native handle,
    # no-follow and exact captured bytes. Never reopen a second JSON path.
    $reader=Get-Patch02ReaderType
    $bytes=$reader::ReadBounded($Path,8192,5000)
    if ($bytes.Length -lt 2) { throw 'Candidate JSON outside size bound.' }
    $json=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    $options=[System.Text.Json.JsonDocumentOptions]::new();$options.MaxDepth=8
    $document=[System.Text.Json.JsonDocument]::Parse($json,$options)
    try {
        if ($document.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { throw 'Expected JSON object.' }
        $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $document.RootElement.EnumerateObject()) {
            if ($property.Name -cnotmatch '\A[A-Za-z][A-Za-z0-9]*\z' -or -not $names.Add($property.Name)) { throw 'Duplicate, case-aliased or unsafe candidate property.' }
            if ($property.Value.ValueKind -in @([System.Text.Json.JsonValueKind]::Object,[System.Text.Json.JsonValueKind]::Array)) { throw 'Nested candidate data is not authorized.' }
        }
        $params=@{InputObject=$json;AsHashtable=$true;Depth=8;ErrorAction='Stop'}
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $params.DateKind='String' }
        $record=ConvertFrom-Json @params
        [pscustomobject]@{Record=$record;Sha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()}
    } finally { $document.Dispose() }
}
function Get-Auto06ExclusiveLock {
    param([string]$LockPath,[ValidateRange(1,10)][int]$TimeoutSeconds=3)
    # Accepted AUTO-05 checks the actual held Windows handle for an ordinary
    # single-link, empty identity and bounds the exclusive wait.
    $handle=Open-Auto05ExclusiveLock -Path $LockPath -TimeoutSeconds $TimeoutSeconds
    if ($null -eq $handle) { throw 'Candidate state lock unavailable before timeout.' }
    return $handle
}
function Convert-Auto06UtcTime {
    param([object]$Value)
    $parsed=[DateTimeOffset]::MinValue
    if ($Value -is [datetime] -and $Value.Kind -eq [DateTimeKind]::Utc) { $parsed=[DateTimeOffset]$Value }
    elseif ($Value -is [DateTimeOffset] -and $Value.Offset -eq [TimeSpan]::Zero) { $parsed=$Value }
    elseif ($Value -isnot [string] -or $Value.Length -gt 40 -or $Value -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,7})?(?:Z|\+00:00)\z' -or
        -not [DateTimeOffset]::TryParse($Value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$parsed)) {
        throw 'Candidate timestamp must be exact UTC ISO-8601.'
    }
    if ($parsed.Offset -ne [TimeSpan]::Zero) { throw 'Candidate timestamp must be UTC.' }
    return $parsed
}
function Set-CandidateState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][object]$Candidate,
        [Parameter(Mandatory)][ValidateSet('Pending','PASS','FAIL','BLOCKED',IgnoreCase=$false)][string]$Status,
        [Parameter(Mandatory)][ValidateSet('Queued','TestFailed','GateUnavailable','MissingEvidence','Timeout','EvidenceInvalid',IgnoreCase=$false)][string]$Reason,
        [switch]$FixtureOnly,
        [string]$EvidencePath,
        [ValidateRange(1,10)][int]$LockTimeoutSeconds=3
    )
    if (-not $FixtureOnly) { throw 'Production candidate state is not authorized.' }
    if ($Status -cnotmatch '\A(?:Pending|PASS|FAIL|BLOCKED)\z' -or $Reason -cnotmatch '\A(?:Queued|TestFailed|GateUnavailable|MissingEvidence|Timeout|EvidenceInvalid)\z') { throw 'Invalid exact status or reason.' }
    $identity=Convert-Auto06Candidate -Candidate $Candidate
    # Do not invent a future gate receipt schema. Even a plausible-looking
    # local report cannot grant PASS. UPD-20's actual accepted API and verified
    # mandatory per-ID evidence must be integrated before this guard changes.
    if ((Test-Auto06Ordinal $Status 'PASS')) { throw 'BLOCKED: accepted UPD-20 Test-ReleaseGate evidence is unavailable.' }
    if (((Test-Auto06Ordinal $Status 'Pending') -and (-not (Test-Auto06Ordinal $Reason 'Queued') -or -not [string]::IsNullOrEmpty($EvidencePath))) -or
        ((Test-Auto06Ordinal $Status 'FAIL') -and -not (Test-Auto06Ordinal $Reason 'TestFailed')) -or
        ((Test-Auto06Ordinal $Status 'BLOCKED') -and $Reason -cnotmatch '\A(?:GateUnavailable|MissingEvidence|Timeout|EvidenceInvalid)\z')) {
        throw 'Candidate status and reason are incompatible.'
    }
    $scope=Resolve-Auto06Workspace -Path $Path -WorkspaceRoot $WorkspaceRoot
    if (-not (Test-Auto06Ordinal $Status 'Pending') -and -not (Test-Auto06Ordinal $EvidencePath $scope.Evidence)) { throw 'Exact local fixture outcome evidence is required.' }
    $lease=Get-Auto06ExclusiveLock -LockPath $scope.Lock -TimeoutSeconds $LockTimeoutSeconds
    try {
        # Scope caller controls exclusive lab access; held lease serializes
        # all cooperating AUTO-06 readers/writers across the entire update.
        $now=[DateTimeOffset]::UtcNow
        $createdAt=$now
        $priorExists=$true
        try { $null=[IO.File]::GetAttributes($scope.Target) }
        catch [IO.FileNotFoundException] { $priorExists=$false }
        if ($priorExists) {
            $prior=(Read-Auto06BoundedJson -Path $scope.Target).Record
            Assert-Auto06ExactKeys -Value $prior -Keys @('schemaVersion','tag','commit','profile','patchDigest','runId','status','reason','createdAtUtc','updatedAtUtc','evidenceSha256')
            Assert-Auto06IdentityMatch -Record $prior -Candidate $identity
            if (($prior.schemaVersion -isnot [int] -and $prior.schemaVersion -isnot [long]) -or $prior.schemaVersion -ne 1 -or
                -not (Test-Auto06Ordinal $prior.status 'Pending') -or -not (Test-Auto06Ordinal $prior.reason 'Queued') -or $null -ne $prior.evidenceSha256 -or (Test-Auto06Ordinal $Status 'Pending')) {
                throw 'Only a matching Pending record may transition to a terminal status; no retry or overwrite.'
            }
            $createdAt=Convert-Auto06UtcTime -Value $prior.createdAtUtc
            $previousAt=Convert-Auto06UtcTime -Value $prior.updatedAtUtc
            if ($previousAt -ne $createdAt -or $now -lt $previousAt) { throw 'Candidate timestamp mismatch or clock reversal.' }
        } elseif (-not (Test-Auto06Ordinal $Status 'Pending')) { throw 'Candidate must start Pending.' }
        $evidenceDigest=$null
        if (-not (Test-Auto06Ordinal $Status 'Pending')) {
            # Fixture outcome evidence, not authoritative gate proof. Strict
            # fixed fields; no free-form error text/secrets/paths in records.
            $proof=Read-Auto06BoundedJson -Path $scope.Evidence
            $outcome=$proof.Record
            Assert-Auto06ExactKeys -Value $outcome -Keys @('schemaVersion','id','tag','commit','profile','patchDigest','runId','status','reason')
            Assert-Auto06IdentityMatch -Record $outcome -Candidate $identity
            if (($outcome.schemaVersion -isnot [int] -and $outcome.schemaVersion -isnot [long]) -or $outcome.schemaVersion -ne 1 -or
                -not (Test-Auto06Ordinal $outcome.id 'AUTO-06-fixture-outcome') -or -not (Test-Auto06Ordinal $outcome.status $Status) -or -not (Test-Auto06Ordinal $outcome.reason $Reason)) {
                throw 'Candidate fixture outcome evidence mismatch.'
            }
            $evidenceDigest=$proof.Sha256
        }
        $record=[ordered]@{
            schemaVersion=1;tag=$identity.tag;commit=$identity.commit;profile=$identity.profile;patchDigest=$identity.patchDigest;runId=$identity.runId
            status=$Status;reason=$Reason;createdAtUtc=$createdAt.UtcDateTime.ToString('o');updatedAtUtc=$now.UtcDateTime.ToString('o');evidenceSha256=$evidenceDigest
        }
        # Revalidate exact physical volume and all workspace paths immediately
        # before atomic COM-08 replacement. The caller controls path races.
        $recheck=Resolve-Auto06Workspace -Path $Path -WorkspaceRoot $WorkspaceRoot
        if (-not (Test-Auto06Ordinal $recheck.Target $scope.Target) -or -not (Test-Auto06Ordinal $recheck.Lock $scope.Lock)) { throw 'Candidate scope changed.' }
        if ($null -ne $evidenceDigest -and -not (Test-Auto06Ordinal (Read-Auto06BoundedJson -Path $scope.Evidence).Sha256 $evidenceDigest)) { throw 'Fixture outcome evidence changed.' }
        $expectedJson=ConvertTo-Json -InputObject $record -Depth 100 -ErrorAction Stop -WarningAction Stop
        $expectedBytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($expectedJson)
        $expectedSha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($expectedBytes)).ToLowerInvariant()
        Write-JsonFile -Path $scope.Target -Data $record
        # Read back actual persisted bytes with the accepted native single-link
        # reader while the same exclusive writer lock remains held.
        $actual=Read-Auto06BoundedJson -Path $scope.Target
        $saved=$actual.Record
        Assert-Auto06ExactKeys -Value $saved -Keys @('schemaVersion','tag','commit','profile','patchDigest','runId','status','reason','createdAtUtc','updatedAtUtc','evidenceSha256')
        Assert-Auto06IdentityMatch -Record $saved -Candidate $identity
        if (($saved.schemaVersion -isnot [int] -and $saved.schemaVersion -isnot [long]) -or $saved.schemaVersion -ne 1 -or
            -not (Test-Auto06Ordinal $saved.status $Status) -or -not (Test-Auto06Ordinal $saved.reason $Reason) -or
            (Convert-Auto06UtcTime $saved.createdAtUtc) -ne $createdAt -or (Convert-Auto06UtcTime $saved.updatedAtUtc) -ne $now -or
            ($null -eq $evidenceDigest -and $null -ne $saved.evidenceSha256) -or
            ($null -ne $evidenceDigest -and -not (Test-Auto06Ordinal $saved.evidenceSha256 $evidenceDigest)) -or
            -not (Test-Auto06Ordinal $actual.Sha256 $expectedSha)) {
            throw 'Candidate atomic write readback mismatch.'
        }
        return [pscustomobject]$record
    } finally { $lease.Dispose() }
}
