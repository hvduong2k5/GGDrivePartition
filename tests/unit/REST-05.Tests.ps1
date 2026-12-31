#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'BLOCKED: REST-05 fixture is Windows only.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
. (Join-Path $repo 'scripts/backup-config.ps1')
function Must-Rest05([bool]$Condition){if(-not $Condition){throw 'REST-05 synthetic fixture assertion failed.'}}
function Assert-Rest05BlockedScope($r){
    Must-Rest05 ($r.Id -ceq 'REST-05' -and $r.Status -ceq 'BLOCKED' -and $r.ActualAcceptance -ceq 'BLOCKED' -and -not $r.DependencyIssue175Accepted -and
        -not $r.ActualUserRestoreVerified -and -not $r.ActualHumanPassphraseEntered -and -not $r.ActualRcloneRuntimeVerified -and
        $r.NoExternalInput -and $r.NoSourceConfigRead -and $r.NoOverwrite -and $r.NoDeletion -and $r.NoRealConfig -and
        $r.NoRemote -and $r.NoRcloneExecute -and $r.NoMount -and $r.NoSecretLog -and -not $r.PassphrasePersisted)
}
$command=Get-Command Restore-ConfigToTestProfile -CommandType Function -ErrorAction Stop
Must-Rest05 ($command.Parameters.ContainsKey('ApprovedSyntheticRestore') -and -not $command.Parameters.ContainsKey('Path') -and
    -not $command.Parameters.ContainsKey('Passphrase') -and -not $command.Parameters.ContainsKey('RestoreLabRoot'))
$notApproved=Restore-ConfigToTestProfile
Assert-Rest05BlockedScope $notApproved
Must-Rest05 ($notApproved.Stage -ceq 'approval' -and -not $notApproved.HistoricalPartialProofVerified -and
    -not $notApproved.PrivateSyntheticFixtureRetained -and -not $notApproved.ActualSyntheticRestoreVerified)
# Exact reviewed historical partial evidence is not the issue-175 closure.
Assert-Rest05HistoricalSyntheticDependencies
# Only known invented bytes tested in memory; no actual restoration or caller data.
$native=Get-Rest05SyntheticRestoreType
$known=[Text.UTF8Encoding]::new($false,$true).GetBytes('[rest03-fixture]'+[char]10+'type = local'+[char]10)
$other=[Text.UTF8Encoding]::new($false,$true).GetBytes('[rest03-otherxx]'+[char]10+'type = local'+[char]10)
try{Must-Rest05 ($known.Length -eq 30 -and $other.Length -eq 30 -and $native::IsExactSyntheticMemory($known) -and -not $native::IsExactSyntheticMemory($other))}
finally{[Array]::Clear($known,0,$known.Length);[Array]::Clear($other,0,$other.Length)}
# Native mutation capability has no caller path, descriptor or file/stream arguments.
Must-Rest05 ($null -eq $native.GetMethod('CreateFreshDirectory') -and $null -eq $native.GetMethod('IsExactSynthetic') -and @($native.GetConstructors()).Count -eq 0)
$factory=$native.GetMethod('CreateOwnedScope')
Must-Rest05 ($null -ne $factory -and $factory.IsStatic -and $factory.GetParameters().Count -eq 0)
$restore=$native.GetMethod('RestoreVerified');$restoreParams=@($restore.GetParameters())
Must-Rest05 (-not $restore.IsStatic -and $restoreParams.Count -eq 2 -and $restoreParams[0].ParameterType -eq [Security.SecureString] -and $restoreParams[1].ParameterType -eq [int])
$verify=$native.GetMethod('VerifyOwnOutput');$verifyParams=@($verify.GetParameters())
Must-Rest05 (-not $verify.IsStatic -and $verifyParams.Count -eq 1 -and $verifyParams[0].ParameterType -eq [int])
$child=$native.GetMethod('CreateChild')
Must-Rest05 (-not $child.IsStatic -and @($child.GetParameters()).Count -eq 1 -and $child.GetParameters()[0].ParameterType -eq [string])
foreach($property in @('BasePath','BackupWorkspacePath','RestoreWorkspacePath','CipherPath','TargetPath','CachePath')){
    Must-Rest05 (-not $native.GetProperty($property).CanWrite)
}
Write-Output 'REST-05 FIXTURE ONLY: fixed invented payload policy and partial historical evidence checked; actual acceptance remains BLOCKED.'
if(-not (Test-Rest05ApprovedSyntheticLab)){
    Write-Output 'LIVE SKIP REST-05: actual local synthetic restoration requires separately approved exact owning -177 hosted PR.'
    return
}
# This branch must be separately reviewed/approved before publication/dispatch.
$proof=Restore-ConfigToTestProfile -ApprovedSyntheticRestore
Assert-Rest05BlockedScope $proof
if($proof.SyntheticFunctionalProof -cne 'PASS'){
    Write-Output ('REST-05 SYNTHETIC LOCAL FUNCTIONAL BLOCKED: stage='+$proof.Stage)
    throw 'REST-05 actual private synthetic fixture did not complete; no fallback.'
}
foreach($flag in @('HistoricalPartialProofVerified','OutsideWindowsPartition','AuthenticatedKnownSynthetic','RestoredExactSynthetic',
    'RestoredConfigAclVerified','FreshPrivateRootVerified','EmptyNewCache','BackupUnchanged','PriorSyntheticCacheUnchanged',
    'ProtectedSentinelUnchanged','WrongPassphraseRefusedBeforeOutput','TamperedEnvelopeRefusedBeforeOutput',
    'OtherAuthenticatedSyntheticAliasRefusedBeforeOutput','ActualSyntheticRestoreVerified','PrivateSyntheticFixtureRetained')){
    Must-Rest05 ($proof.$flag -is [bool] -and $proof.$flag)
}
Must-Rest05 ($proof.Stage -ceq 'complete')
# Boolean/enum evidence only. No plaintext, secrets, user paths or backup ciphertext.
Write-Output ('REST-05 SYNTHETIC LOCAL FUNCTIONAL PASS; ACTUAL ACCEPTANCE BLOCKED: '+(ConvertTo-Json -InputObject $proof -Compress -Depth 4))
