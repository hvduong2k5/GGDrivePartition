#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert-Mnt10([bool]$Condition,[string]$Label){if(-not $Condition){throw ('MNT-10 synthetic assertion failed: '+$Label)}}
function Invoke-Mnt10Fixture([string]$Credential,[string]$Directory,[string]$Probe,[int]$Budget=500){
    Test-RemoteAccessible -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase $Credential -DirectoryFixtureCase $Directory -FolderProbeFixtureCase $Probe -TimeoutMs $Budget -ConfirmSyntheticFixturesOnly
}
function Assert-Mnt10Receipt($r,[string]$Expected,[bool]$Accessible=$false,$ExitCode=$null){
    Assert-Mnt10 ($r.Id -ceq 'MNT-10' -and $r.Status -ceq 'BLOCKED' -and $r.ActualAcceptance -ceq 'BLOCKED' -and
        $r.SyntheticFixtureOnly -and $r.SyntheticOutcome -ceq $Expected -and $r.SyntheticFolderAccessible -eq $Accessible -and
        $r.SyntheticExitCode -eq $ExitCode -and -not $r.ActualRemoteReadVerified -and -not $r.ActualFolderPermissionVerified -and
        -not $r.ActualOAuthVerified -and -not $r.ActualPriorGrantRevocationVerified -and -not $r.LocalRemoteAliasVerified -and
        -not $r.MountAuthorized -and $r.NoExecution -and $r.NoNetwork -and $r.NoCredentialAccess -and $r.NoDataRead -and $r.NoWrites -and $r.NoRawOutput) 'Synthetic only'
}
foreach($probe in @('LsdMetadataObserved','LsfMetadataObserved')){
    Assert-Mnt10Receipt (Invoke-Mnt10Fixture 'LsdMetadataObserved' 'SingleExactFolder' $probe) 'MetadataSuccess' $true 0
    Assert-Mnt10Receipt (Invoke-Mnt10Fixture 'LsdMetadataObserved' 'SingleExactFolder' $probe 30) 'Timeout'
}
foreach($pair in @(@('NetworkFailure','NetworkError'),@('Http401','Unauthorized401'),@('Http403','Forbidden403'),@('ExplicitQuotaFailure','QuotaExceeded'))){
    Assert-Mnt10Receipt (Invoke-Mnt10Fixture 'LsfMetadataObserved' 'SingleExactFolder' $pair[0]) $pair[1] $false 1
}
Assert-Mnt10Receipt (Invoke-Mnt10Fixture 'LsfMetadataObserved' 'SingleExactFolder' 'ReadDeadline') 'Timeout'
Assert-Mnt10Receipt (Invoke-Mnt10Fixture 'LsfMetadataObserved' 'SingleExactFolder' 'UnknownObservation') 'Unknown'
foreach($credential in @('LocalAliasOnly','Http401','Http403','NetworkFailure','ExplicitQuotaFailure','ReadDeadline','UnknownObservation')){
    Assert-Mnt10Receipt (Invoke-Mnt10Fixture $credential 'SingleExactFolder' 'LsfMetadataObserved') 'FolderFixtureNotReady'
}
foreach($dir in @('FolderMissing','MultipleMatchingFolders','DirectoryUnauthorized','DirectoryProbeTimeout','DirectoryObservationUnknown')){
    Assert-Mnt10Receipt (Invoke-Mnt10Fixture 'LsfMetadataObserved' $dir 'LsfMetadataObserved') 'FolderFixtureNotReady'
}
foreach($bad in @('lsfMetadataObserved','LocalAliasOnly','unknown',('LsfMetadata'+[string][char]0+'Observed'),('LsfMetadata'+[string][char]0x200b+'Observed'),@{Case='LsfMetadataObserved'})){
    $r=Test-RemoteAccessible -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase LsdMetadataObserved -DirectoryFixtureCase SingleExactFolder -FolderProbeFixtureCase $bad -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
    Assert-Mnt10Receipt $r 'Unknown'
}
$r=Test-RemoteAccessible -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder/child' -CredentialFixtureCase LsdMetadataObserved -DirectoryFixtureCase SingleExactFolder -FolderProbeFixtureCase LsfMetadataObserved -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
Assert-Mnt10Receipt $r 'Unknown'
$r=Test-RemoteAccessible -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase LsdMetadataObserved -DirectoryFixtureCase SingleExactFolder -FolderProbeFixtureCase LsfMetadataObserved -TimeoutMs 500
Assert-Mnt10Receipt $r 'Unknown'
$script:mnt10GetterInvoked=$false
$obj=[pscustomobject]@{}
$obj | Add-Member ScriptProperty Value {$script:mnt10GetterInvoked=$true;throw 'getter'}
$r=Test-RemoteAccessible -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase LsdMetadataObserved -DirectoryFixtureCase SingleExactFolder -FolderProbeFixtureCase $obj -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
Assert-Mnt10Receipt $r 'Unknown'
Assert-Mnt10 (-not $script:mnt10GetterInvoked) 'No getter'
Write-Host 'MNT-10 PASS SYNTHETIC FIXTURE ONLY'
Write-Host 'MNT-10 ACTUAL ACCEPTANCE BLOCKED: No actual selected-folder read or mount authorization'
