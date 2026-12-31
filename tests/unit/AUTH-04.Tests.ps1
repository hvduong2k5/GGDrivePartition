#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert-Auth04([bool]$Condition,[string]$Label){if(-not $Condition){throw ('AUTH-04 synthetic assertion failed: '+$Label)}}
function Assert-Auth04Receipt($r,[string]$Expected,[bool]$Read=$false,[bool]$Alias=$false){
    Assert-Auth04 ($r.Id -ceq 'AUTH-04' -and $r.Status -ceq 'BLOCKED' -and $r.ActualAcceptance -ceq 'BLOCKED' -and
        $r.SyntheticOutcome -ceq $Expected -and $r.SyntheticWouldReadMetadata -eq $Read -and $r.SyntheticLocalAliasOnly -eq $Alias -and
        $r.SyntheticFixtureOnly -and $r.SyntheticReadOnly -and -not $r.LocalRemoteAliasVerified -and -not $r.ActualOAuthVerified -and
        -not $r.ActualRemoteReadVerified -and -not $r.ActualPriorGrantRevocationVerified -and -not $r.ActualFolderScopeVerified -and
        $r.NoExecution -and $r.NoNetwork -and $r.NoCredentialAccess -and $r.NoDataRead -and $r.NoWrites -and $r.NoRawOutput) 'Fixed synthetic outcome only'
}
foreach($name in @('LsdMetadataObserved','LsfMetadataObserved')){
    $r=Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase $name -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
    Assert-Auth04Receipt $r 'MetadataSuccess' $true
    Assert-Auth04 $r.FixtureVerified 'Known success fixture'
    Assert-Auth04Receipt (Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase $name -TimeoutMs 10 -ConfirmSyntheticFixturesOnly) 'Timeout'
}
foreach($pair in @(@('NetworkFailure','NetworkError'),@('Http401','Unauthorized401'),@('Http403','Forbidden403'),@('ExplicitQuotaFailure','QuotaExceeded'),@('ReadDeadline','Timeout'),@('UnknownObservation','Unknown'))){
    $r=Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase $pair[0] -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
    Assert-Auth04Receipt $r $pair[1]
    Assert-Auth04 $r.FixtureVerified 'Known failure fixture'
}
Assert-Auth04Receipt (Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase LocalAliasOnly -TimeoutMs 500 -ConfirmSyntheticFixturesOnly) 'LocalAliasOnly' $false $true
foreach($bad in @('lsdMetadataObserved','Unrecognized',('Lsd'+[string][char]0+'MetadataObserved'),('Lsd'+[string][char]0x200b+'MetadataObserved'),('x'*33),4242,@{Case='LsdMetadataObserved'})){
    $r=Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase $bad -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
    Assert-Auth04Receipt $r 'Unknown'
    Assert-Auth04 (-not $r.FixtureVerified) 'Unknown selector'
}
foreach($bad in @('GGDP_fixture:',('ggdp_fixture:'+[string][char]0),'ggdp_fixture:folder','real-account:')){
    $r=Test-RemoteCredentials -Remote $bad -FixtureCase LsdMetadataObserved -TimeoutMs 500 -ConfirmSyntheticFixturesOnly
    Assert-Auth04Receipt $r 'Unknown'
}
foreach($bad in @(0,-1,300001,'500',500.0)){
    Assert-Auth04Receipt (Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase LsdMetadataObserved -TimeoutMs $bad -ConfirmSyntheticFixturesOnly) 'Unknown'
}
$script:auth04GetterInvoked=$false
$obj=[pscustomobject]@{}
$obj | Add-Member ScriptProperty Value {$script:auth04GetterInvoked=$true;throw 'getter'}
Assert-Auth04Receipt (Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase $obj -TimeoutMs 500 -ConfirmSyntheticFixturesOnly) 'Unknown'
Assert-Auth04 (-not $script:auth04GetterInvoked) 'No arbitrary getter'
Assert-Auth04Receipt (Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase LsdMetadataObserved -TimeoutMs 500) 'Unknown'
Write-Host 'AUTH-04 PASS SYNTHETIC FIXTURE ONLY'
Write-Host 'AUTH-04 ACTUAL ACCEPTANCE BLOCKED: No actual OAuth, local alias or cloud metadata proof'
