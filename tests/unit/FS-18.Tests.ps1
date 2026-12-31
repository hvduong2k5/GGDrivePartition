#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/integration/run.ps1')
function Assert-Fs18Unit([bool]$Condition,[string]$Label){if(-not $Condition){throw "FS-18 assertion failed: $Label"}}
$denied=$false
try {$null=Test-OfficeStyleSave} catch {$denied=$true}
Assert-Fs18Unit $denied 'explicit fixture opt-in'
if (-not $IsWindows -or
    -not [string]::Equals($env:GITHUB_ACTIONS,'true',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:RUNNER_ENVIRONMENT,'github-hosted',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:RUNNER_OS,'Windows',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_REPOSITORY,'hvduong2k5/GGDrivePartition',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_EVENT_NAME,'pull_request',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_BASE_REF,'main',[StringComparison]::Ordinal) -or
    $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-150(?:-[0-9]{3})*\z') {
    Write-Host 'FS-18 LOCAL SKIP: exact owning hosted synthetic pull request required'; return
}
$type=Get-Fs18ReplaceType
$publicFlags=[Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Instance
$staticFlags=[Reflection.BindingFlags]::Public -bor [Reflection.BindingFlags]::Static
Assert-Fs18Unit ($type.GetConstructors($publicFlags).Count -eq 0) 'no public constructor'
Assert-Fs18Unit ($null -eq $type.GetMethod('Apply',$staticFlags)) 'no static path Apply'
$apply=$type.GetMethod('Apply',$publicFlags)
$create=$type.GetMethod('CreateOwnedCase',$staticFlags)
Assert-Fs18Unit ($null -ne $apply -and $apply.GetParameters().Count -eq 1 -and $apply.GetParameters()[0].ParameterType -eq [int]) 'instance one-shot Apply only deadline'
Assert-Fs18Unit ($null -ne $create -and $create.GetParameters().Count -eq 1 -and $create.GetParameters()[0].ParameterType -eq [int]) 'no caller path creation'
foreach($prop in @('CaseRoot','LabRoot','WorkspaceRoot','ProtectedRoot')){
    Assert-Fs18Unit (-not $type.GetProperty($prop).CanWrite) 'immutable capability path'
}
$r=Test-OfficeStyleSave -FixtureOnly -TimeoutSeconds 45
Assert-Fs18Unit ($r.Status -ceq 'BLOCKED' -and $r.LocalPortion -ceq 'PASS' -and $r.NativeReplaceFileWUsed -and $r.SameVolume -and $r.NativeIdentityVerified -and $r.PrivateOwnerSystemDaclVerified -and $r.AncestorNoDeleteHandlesHeld) 'local portion'
Assert-Fs18Unit ($r.NonZeroFinalBytes -eq 16 -and $r.OriginalBackupBytes -eq 16 -and $r.OriginalSHA256 -cne $r.ReplacementSHA256 -and $r.TempNameAbsent -and $r.OldContentPreserved) 'replacement and preserved original'
Assert-Fs18Unit ($r.OneShotRepeatRefused -and $r.BackupInitiallyAbsent -and $r.ProtectedSentinelUnchanged -and $r.NoManualDelete) 'scope'
Assert-Fs18Unit (-not $r.OpenFileHandleDuringReplaceVerified -and -not $r.MountRuntimeVerified -and -not $r.RemoteUploadVerified -and -not $r.IndependentRemoteReadbackVerified -and -not $r.RuntimeVerified) 'no runtime claim'
Write-Host ('ACTUAL FS-18 LOCAL RESULT '+($r|ConvertTo-Json -Compress -Depth 4))
