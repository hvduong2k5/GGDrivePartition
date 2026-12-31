#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
function Assert-Auth07([bool]$Condition,[string]$Label){if(-not $Condition){throw ('AUTH-07 synthetic assertion failed: '+$Label)}}
function Assert-Auth07Receipt($r,[string]$Expected){
    Assert-Auth07 ($r.Status -ceq $Expected -and $r.ActualAcceptance -ceq 'BLOCKED' -and $r.SyntheticFixtureOnly -and
        -not $r.RealUserLogsInspected -and -not $r.RealConfigInspected -and -not $r.ActualOAuthLogSafetyVerified -and
        -not $r.LocalRemoteAliasVerified -and -not $r.ActualRemoteReadVerified -and $r.NoExecutableRun -and $r.NoNetwork -and $r.NoWrites -and $r.NoContentReturned) 'Fixed blocked actual scope'
    $allowed=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($k in @('Id','Status','ActualAcceptance','SyntheticFixtureOnly','FixtureVerified','KnownFakeOAuthAbsent','KnownFakeClientSecretAbsent','KnownFakeRcPasswordAbsent','KnownFakeOAuthDetected','KnownFakeClientSecretDetected','KnownFakeRcPasswordDetected','ExpectedLogShapeVerified','ExpectedRedactedShapeVerified','SyntheticNoKnownCanaryLeak','RealUserLogsInspected','RealConfigInspected','ActualOAuthLogSafetyVerified','LocalRemoteAliasVerified','ActualRemoteReadVerified','NoExecutableRun','NoNetwork','NoWrites','NoContentReturned')){[void]$allowed.Add($k)}
    Assert-Auth07 (@($r.PSObject.Properties).Count -eq $allowed.Count) 'Exact receipt field count'
    foreach($p in $r.PSObject.Properties){
        Assert-Auth07 ($allowed.Contains($p.Name)) 'No unexpected receipt fields'
        if($p.Name -cnotin @('Id','Status','ActualAcceptance')){Assert-Auth07 ($p.Value -is [bool]) 'Only bool evidence'}
    }
    Assert-Auth07 ($r.Id -ceq 'AUTH-07') 'Fixed ID'
    if($Expected -ceq 'PASS'){
        Assert-Auth07 ($r.FixtureVerified -and $r.KnownFakeOAuthAbsent -and $r.KnownFakeClientSecretAbsent -and $r.KnownFakeRcPasswordAbsent -and $r.ExpectedLogShapeVerified -and $r.ExpectedRedactedShapeVerified -and $r.SyntheticNoKnownCanaryLeak -and -not $r.KnownFakeOAuthDetected -and -not $r.KnownFakeClientSecretDetected -and -not $r.KnownFakeRcPasswordDetected) 'Clean exact synthetic shape'
    }else{
        Assert-Auth07 (-not $r.KnownFakeOAuthAbsent -and -not $r.KnownFakeClientSecretAbsent -and -not $r.KnownFakeRcPasswordAbsent -and -not $r.SyntheticNoKnownCanaryLeak) 'Never clean when failed or uncertain'
    }
}
foreach($name in @('CleanLF','CleanCRLF')){
    Assert-Auth07Receipt (Test-NoSecretsInLogs -ConfirmSyntheticFixturesOnly -FixtureCase $name) 'PASS'
}
foreach($kind in @('OAuth','Client','RC')){
    foreach($encoding in @('Raw','Json','Uri','Base64')){
        foreach($surface in @('Stdout','Log','Json')){
            $r=Test-NoSecretsInLogs -ConfirmSyntheticFixturesOnly -FixtureCase ($kind+$encoding+$surface)
            Assert-Auth07Receipt $r 'FAIL'
            Assert-Auth07 ($r.KnownFakeOAuthDetected -eq ($kind -ceq 'OAuth') -and $r.KnownFakeClientSecretDetected -eq ($kind -ceq 'Client') -and $r.KnownFakeRcPasswordDetected -eq ($kind -ceq 'RC')) 'Known canary category'
        }
    }
}
foreach($name in @('UnknownLog','DuplicateKey','WrongCaseKey','NulKey','FormatKey','UnknownKey','MissingKey','MalformedJson','NonStringValue','UnknownRedaction','NulLog','FormatLog','OversizedLog','OversizedJson')){
    $r=Test-NoSecretsInLogs -ConfirmSyntheticFixturesOnly -FixtureCase $name
    Assert-Auth07Receipt $r 'BLOCKED'
    Assert-Auth07 (-not $r.KnownFakeOAuthDetected -and -not $r.KnownFakeClientSecretDetected -and -not $r.KnownFakeRcPasswordDetected) 'Unknown is not a known detection'
}
foreach($bad in @('','cleanLF','UnknownScenario',('Clean'+[string][char]0+'LF'),('Clean'+[string][char]0x200b+'LF'),('x'*49),4242,@{Case='CleanLF'})){
    $r=Test-NoSecretsInLogs -ConfirmSyntheticFixturesOnly -FixtureCase $bad
    Assert-Auth07Receipt $r 'BLOCKED'
    Assert-Auth07 (-not $r.FixtureVerified) 'Unrecognized selector'
}
$script:auth07GetterInvoked=$false
$obj=[pscustomobject]@{}
$obj | Add-Member ScriptProperty Value {$script:auth07GetterInvoked=$true;throw 'getter'}
$r=Test-NoSecretsInLogs -ConfirmSyntheticFixturesOnly -FixtureCase $obj
Assert-Auth07Receipt $r 'BLOCKED'
Assert-Auth07 (-not $script:auth07GetterInvoked -and -not $r.FixtureVerified) 'No arbitrary getter'
$r=Test-NoSecretsInLogs -FixtureCase CleanLF
Assert-Auth07Receipt $r 'BLOCKED'
Assert-Auth07 (-not $r.FixtureVerified) 'No opt-in'
Assert-Auth07Receipt (Test-NoSecretsInLogs) 'BLOCKED'
Write-Host 'AUTH-07 PASS SYNTHETIC FIXTURE ONLY'
Write-Host 'AUTH-07 ACTUAL ACCEPTANCE BLOCKED: No real OAuth log or config safety, local alias or cloud read proof'
