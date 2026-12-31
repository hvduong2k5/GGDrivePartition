#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert-Auth05([bool]$Condition,[string]$Label){if(-not $Condition){throw ('AUTH-05 synthetic assertion failed: '+$Label)}}
function Invoke-Auth05Fixture([string]$AuthCase,[string]$DirCase,[int]$Budget=500){
    Select-DriveFolder -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase $AuthCase -DirectoryFixtureCase $DirCase -TimeoutMs $Budget -ConfirmSyntheticFixturesOnly
}
function Assert-Auth05Receipt($r,[string]$Expected,[bool]$Selected=$false){
    Assert-Auth05 ($r.Id -ceq 'AUTH-05' -and $r.Status -ceq 'BLOCKED' -and $r.ActualAcceptance -ceq 'BLOCKED' -and $r.SyntheticFixtureOnly -and
        $r.SyntheticOutcome -ceq $Expected -and $r.SyntheticFolderWouldBeSelected -eq $Selected -and -not $r.LocalRemoteAliasVerified -and
        -not $r.ActualOAuthVerified -and -not $r.ActualRemoteReadVerified -and -not $r.ActualPriorGrantRevocationVerified -and -not $r.ActualFolderVerified -and
        -not $r.ActualProfileWritten -and $r.NoExecution -and $r.NoNetwork -and $r.NoCredentialAccess -and $r.NoDataRead -and $r.NoWrites -and $r.NoRawOutput) 'Actual remains blocked'
    if($Selected){
        $profileData=$r.SyntheticProfile
        Assert-Auth05 ($null -ne $profileData -and @($profileData.PSObject.Properties).Count -eq 4 -and
            $profileData.Mode -ceq 'SyntheticOnly' -and $profileData.RemoteLabel -ceq 'ggdp_fixture:' -and
            $profileData.FolderLabel -ceq 'fixture-folder' -and $profileData.ReadOnly -is [bool] -and $profileData.ReadOnly) 'Fixed label-only readonly profile'
    }else{Assert-Auth05 ($null -eq $r.SyntheticProfile) 'No stale profile'}
}
foreach($authCase in @('LsdMetadataObserved','LsfMetadataObserved')){
    $r=Invoke-Auth05Fixture $authCase 'SingleExactFolder'
    Assert-Auth05Receipt $r 'Matched' $true
    Assert-Auth05 $r.FixtureVerified 'Known successful synthetic selection'
}
foreach($pair in @(@('FolderMissing','Missing'),@('MultipleMatchingFolders','Ambiguous'),@('DirectoryUnauthorized','Unauthorized'),@('DirectoryProbeTimeout','Timeout'),@('DirectoryObservationUnknown','Unknown'))){
    Assert-Auth05Receipt (Invoke-Auth05Fixture 'LsdMetadataObserved' $pair[0]) $pair[1]
}
foreach($authCase in @('LocalAliasOnly','NetworkFailure','Http401','Http403','ExplicitQuotaFailure','ReadDeadline','UnknownObservation')){
    Assert-Auth05Receipt (Invoke-Auth05Fixture $authCase 'SingleExactFolder') 'CredentialFixtureNotReady'
}
Assert-Auth05Receipt (Invoke-Auth05Fixture 'LsfMetadataObserved' 'SingleExactFolder' 10) 'CredentialFixtureNotReady'
Assert-Auth05Receipt (Invoke-Auth05Fixture 'LsfMetadataObserved' 'SingleExactFolder' 20) 'Timeout'
foreach($bad in @('Fixture-folder','fixture-folder/child','..','',[string]::Concat('fixture-folder',[char]0),[string]::Concat('fixture-folder',[char]0x200b),@{Folder='fixture-folder'})){
    $r=Select-DriveFolder -Remote 'ggdp_fixture:' -FolderLabel $bad -CredentialFixtureCase LsdMetadataObserved -DirectoryFixtureCase SingleExactFolder -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
    Assert-Auth05Receipt $r 'Unknown'
}
foreach($bad in @('singleExactFolder','Unknown','',[string]::Concat('SingleExactFolder',[char]0),[string]::Concat('SingleExactFolder',[char]0x200b),@{Case='SingleExactFolder'})){
    $r=Select-DriveFolder -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase LsdMetadataObserved -DirectoryFixtureCase $bad -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
    Assert-Auth05Receipt $r 'Unknown'
}
$script:auth05GetterInvoked=$false
$obj=[pscustomobject]@{}
$obj | Add-Member ScriptProperty Value {$script:auth05GetterInvoked=$true;throw 'getter'}
$r=Select-DriveFolder -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase $obj -DirectoryFixtureCase SingleExactFolder -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
Assert-Auth05Receipt $r 'Unknown'
Assert-Auth05 (-not $script:auth05GetterInvoked) 'No getter'
$r=Select-DriveFolder -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase LsdMetadataObserved -DirectoryFixtureCase SingleExactFolder -TimeoutMs 500
Assert-Auth05Receipt $r 'Unknown'
$r=Select-DriveFolder -Remote 'real-account:' -FolderLabel 'fixture-folder' -CredentialFixtureCase LsdMetadataObserved -DirectoryFixtureCase SingleExactFolder -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
Assert-Auth05Receipt $r 'Unknown'
Write-Host 'AUTH-05 PASS SYNTHETIC FIXTURE ONLY'
Write-Host 'AUTH-05 ACTUAL ACCEPTANCE BLOCKED: No genuine folder, cloud listing or profile written'
