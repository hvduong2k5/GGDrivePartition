#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/prepare.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'MOD-10 assertion failed.' } }
function Assert-Throws([scriptblock]$Action) { try { $null=& $Action } catch { return };throw 'Expected actual proof mismatch rejection.' }
function New-Mod10FixtureRows {
    return ,@(foreach ($name in @('stock','core','plus')) {
        [pscustomobject]@{Profile=$name;PublicCommands=(Get-Mod10SourceObservedRoster -Profile $name)}
    })
}
$rows=New-Mod10FixtureRows
$policy=Test-Mod10RosterPolicy -Results $rows
Assert ($policy.PolicyStatus -ceq 'PASS' -and -not $policy.ActualEvidenceVerified -and $policy.Profiles.Count -eq 3)
Assert ($policy.Profiles[0].PublicCount -eq 56 -and $policy.Profiles[1].PublicCount -eq 28 -and $policy.Profiles[2].PublicCount -eq 30)
Assert ($policy.Profiles[0].BannedPresent.Count -eq 5 -and $policy.Profiles[1].BannedAbsent.Count -eq 5 -and $policy.Profiles[2].BannedAbsent.Count -eq 5)
Write-Output 'PASS fixture policy only: full stock controls all five present, Core/Plus all five absent. Public root help counts 56/28/30, not import counts; no actual acceptance.'

# Exercise each banned command independently in BOTH Lite profiles, and
# independently remove it from the stock positive control.
foreach ($ban in (Get-Mod10ForbiddenNames)) {
    foreach ($index in @(1,2)) {
        $bad=New-Mod10FixtureRows
        $bad[$index].PublicCommands=@($bad[$index].PublicCommands)+$ban
        $blocked=Test-Mod10RosterPolicy -Results $bad
        Assert ($blocked.PolicyStatus -ceq 'FAIL' -and $blocked.Profiles[$index].BannedPresent -ccontains $ban -and -not $blocked.ActualEvidenceVerified)
    }
    $bad=New-Mod10FixtureRows
    $bad[0].PublicCommands=@($bad[0].PublicCommands | Where-Object { $_ -cne $ban })
    $blocked=Test-Mod10RosterPolicy -Results $bad
    Assert ($blocked.PolicyStatus -ceq 'FAIL' -and $blocked.Profiles[0].BannedAbsent -ccontains $ban)
}
Write-Output 'PASS fixture policy only: all 10 Lite deny cases and 5 missing stock controls refused.'

foreach ($badValue in @('SYNC',' sync','github.com/rclone/rclone/cmd/sync','mount','')) {
    $bad=New-Mod10FixtureRows
    $bad[1].PublicCommands=@($bad[1].PublicCommands)+$badValue
    Assert ((Test-Mod10RosterPolicy -Results $bad).PolicyStatus -ceq 'BLOCKED')
}
$bad=New-Mod10FixtureRows;$bad[2].PublicCommands=@($bad[2].PublicCommands | Where-Object { $_ -cne 'mount' })
Assert ((Test-Mod10RosterPolicy -Results $bad).PolicyStatus -ceq 'BLOCKED')
$bad=New-Mod10FixtureRows;$bad[2].Profile='core'
Assert ((Test-Mod10RosterPolicy -Results $bad).PolicyStatus -ceq 'BLOCKED')
Assert ((Test-Mod10RosterPolicy -Results @($rows[0],$rows[1])).PolicyStatus -ceq 'BLOCKED')
Assert ((Test-Mod10RosterPolicy -Results $null).PolicyStatus -ceq 'BLOCKED')
Write-Output 'PASS fixture policy only: case aliases, malformed/import-path input, duplicate command, missing required command/profile and incomplete rosters refused.'

# Actual accepted evidence-only check, no fresh executable or mount.
# Exact merged report and both independently accepted final runs pinned.
$pin=Get-Mod10AcceptedReportPin
Assert ($pin.FinalAcceptanceVerified -and $pin.AcceptedMerge -ceq '4e7f7eaeb97e72a14c19a4299bc4040999c4b449' -and
    $pin.ReportGitBlob -ceq '963717ae724193ed4ccbd86fac6f3a60324b1038' -and $pin.FinalRunId -ceq '52818761498' -and
    $pin.FinalOrdinaryRunId -ceq '52818561791' -and $pin.FinalOrdinaryArtifactId -ceq '18269261185')
$actual=Test-ForbiddenPublicCommands
Assert ($actual.Status -ceq 'PASS' -and $actual.Stage -ceq 'complete' -and $actual.ActualEvidenceVerified -and $actual.NoExecutableRun -and
    $actual.NoMountByThisTask -and $actual.NoCloudRemote -and $actual.NoUserData -and $actual.NoCommandInvocation -and
    $actual.Profiles.Count -eq 3 -and $actual.Build16RunId -ceq '52818023110' -and $actual.FinalAcceptanceRunId -ceq '52818761498' -and
    $actual.FinalAcceptanceArtifactId -ceq '18268682010' -and $actual.FinalOrdinaryArtifactId -ceq '18269261185' -and
    $actual.ReportSha256 -ceq '7b9b32924161ef1fb8d86049cee5a583d467ef7857530823d1b1c3b051e54d08')
foreach ($index in @(0,1,2)) {
    $row=$actual.Profiles[$index];$identity=Get-Mod10ReviewedArtifactIdentity -Profile $row.Profile
    $expected=Get-Mod10SourceObservedRoster -Profile $row.Profile
    Assert ($row.PolicyMatches -and $row.PublicCount -eq $expected.Count -and $row.Sha256 -ceq $identity.Sha256 -and $row.Bytes -eq $identity.Bytes -and
        $row.BuildRunId -ceq $identity.BuildRunId -and $row.ArtifactId -ceq $identity.ArtifactId)
    if ($index -eq 0) { Assert ($row.BannedPresent.Count -eq 5 -and $row.BannedAbsent.Count -eq 0) }
    else { Assert ($row.BannedPresent.Count -eq 0 -and $row.BannedAbsent.Count -eq 5) }
    Write-Output ('ACTUAL MOD-10 ACCEPTED ROSTER: '+(ConvertTo-Json -InputObject $row -Depth 4 -Compress))
}
# Adversarial in-memory alterations only, never edit committed report or
# try a forbidden command. Shape and identity checks remain independent.
$report=Read-Mod10AcceptedReport -Pin $pin
$report.actualVerifiedMetadata.Results[1].PublicCommands=@($report.actualVerifiedMetadata.Results[1].PublicCommands)+'purge'
Assert-Throws { Assert-Mod10AcceptedReport -Report $report -Pin $pin }
$report=Read-Mod10AcceptedReport -Pin $pin
$report.actualVerifiedMetadata.Results[2].ArtifactId='1'
Assert-Throws { Assert-Mod10AcceptedReport -Report $report -Pin $pin }
$report=Read-Mod10AcceptedReport -Pin $pin
$report.actualVerifiedMetadata.Results[0].NoSyncExecution=$false
Assert-Throws { Assert-Mod10AcceptedReport -Report $report -Pin $pin }
Write-Output 'PASS fixture only: in-memory forged roster, artifact identity and local-safety flag denied; no report edited.'
$again=Test-ForbiddenPublicCommands
Assert ($again.Status -ceq 'PASS' -and $again.ActualEvidenceVerified -and $again.ReportSha256 -ceq $actual.ReportSha256 -and $again.AcceptedMerge -ceq $actual.AcceptedMerge)
$summary=[ordered]@{Id=$actual.Id;Status=$actual.Status;Stage=$actual.Stage;Build16RunId=$actual.Build16RunId;Build16Head=$actual.Build16Head
    ReportGitBlob=$actual.ReportGitBlob;ReportSha256=$actual.ReportSha256;FinalAcceptanceRunId=$actual.FinalAcceptanceRunId;FinalAcceptanceHead=$actual.FinalAcceptanceHead
    FinalAcceptanceArtifactId=$actual.FinalAcceptanceArtifactId;FinalAcceptanceArtifactDigest=$actual.FinalAcceptanceArtifactDigest;FinalOrdinaryRunId=$actual.FinalOrdinaryRunId
    FinalOrdinaryArtifactId=$actual.FinalOrdinaryArtifactId;FinalOrdinaryArtifactDigest=$actual.FinalOrdinaryArtifactDigest;AcceptedMerge=$actual.AcceptedMerge
    ProfileCounts=@($actual.Profiles | ForEach-Object PublicCount);AllFiveStockPresent=$true;AllFiveCorePlusAbsent=$true;ActualEvidenceVerified=$actual.ActualEvidenceVerified
    NoExecutableRun=$actual.NoExecutableRun;NoMountByThisTask=$actual.NoMountByThisTask;NoCommandInvocation=$actual.NoCommandInvocation}
Write-Output ('ACTUAL MOD-10 PASS: '+(ConvertTo-Json -InputObject $summary -Depth 6 -Compress))
