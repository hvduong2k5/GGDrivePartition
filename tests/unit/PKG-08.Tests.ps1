#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'Windows synthetic fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/package.ps1')
function Assert-PkgFixture([bool]$Condition,[string]$Label){if(-not $Condition){throw ('Synthetic package fixture failed: '+$Label)}}
$temp=ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\'))
$setupClock=[Diagnostics.Stopwatch]::StartNew()
Assert-Pkg01ExistingRoot -Root $temp -Clock $setupClock -TimeoutSeconds 30
$native=Get-Pkg01NativeDirectoryType
$base=[IO.Path]::Combine($temp,('GGDP-PKG08-'+[Guid]::NewGuid().ToString('N')))
$native::CreateNew($base)
Assert-Pkg01ExistingRoot -Root $base -Clock $setupClock -TimeoutSeconds 30
$lab=[IO.Path]::Combine($base,'lab')
$native::CreateNew($lab)
Assert-Pkg01ExistingRoot -Root $lab -Clock $setupClock -TimeoutSeconds 30
$protected=[IO.Path]::Combine($base,'synthetic-protected')
$native::CreateNew($protected)
Assert-Pkg01ExistingRoot -Root $protected -Clock $setupClock -TimeoutSeconds 30
$sentinel=Join-Path $protected 'sentinel.txt'
Write-Pkg08NewFixtureFile -Path $sentinel -Bytes ([Text.Encoding]::ASCII.GetBytes('Synthetic protected bytes.'))
$sentinelHash=Get-Sha256 -Path $sentinel
$workspace=New-Workspace -Root (Join-Path $lab 'workspace')
$scope=@{WorkspaceRoot=$workspace;LabRoot=$lab;ProtectedRoots=@($protected)}
$verifiedFixtureRoot=Get-Pkg08FixtureScope @scope -Clock $setupClock -TimeoutSeconds 90
Assert-PkgFixture ([string]::Equals($verifiedFixtureRoot,$workspace,[StringComparison]::Ordinal)) 'marked workspace has exact private fixture scope'
function Assert-PkgProtected { Assert-PkgFixture ((Get-Sha256 -Path $sentinel) -ceq $sentinelHash) 'protected synthetic sentinel unchanged' }
# Leave only these bounded ephemeral fixture folders for hosted runner cleanup.
# Never delete user files, a real package, cache, or a link target.
$bad=Scan-PackageForSecrets -FixtureId 'not-a-stage'
Assert-PkgFixture ($bad.Status -ceq 'BLOCKED' -and $bad.FixtureScanStatus -ceq 'BLOCKED' -and -not $bad.RealPackageScanned) 'arbitrary ID refused'
$badScope=$false
try{$null=New-Pkg08SyntheticStage -WorkspaceRoot $protected -LabRoot $lab -ProtectedRoots @($protected)}catch{$badScope=$true}
Assert-PkgFixture $badScope 'protected/outside workspace refused'
$rows=[Collections.Generic.List[object]]::new()
foreach($case in @(
    @{Scenario='clean';Expected='PASS';Reason='KnownSyntheticContentOnly';ContentReads=2},
    @{Scenario='canary';Expected='FAIL';Reason='SyntheticCanaryDetected';ContentReads=1},
    @{Scenario='unknown-content';Expected='BLOCKED';Reason='UnrecognizedSyntheticContent';ContentReads=1},
    @{Scenario='forbidden-config';Expected='FAIL';Reason='ForbiddenSyntheticName';ContentReads=0},
    @{Scenario='forbidden-cache';Expected='FAIL';Reason='ForbiddenSyntheticName';ContentReads=0},
    @{Scenario='forbidden-log';Expected='FAIL';Reason='ForbiddenSyntheticName';ContentReads=0},
    @{Scenario='unknown-name';Expected='BLOCKED';Reason='UnknownOrIncompleteSyntheticShape';ContentReads=0}
)){
    $f=New-Pkg08SyntheticStage @scope -Scenario $case.Scenario
    $proof=Scan-PackageForSecrets -FixtureId $f.FixtureId
    Assert-PkgFixture ($proof.Status -ceq 'BLOCKED' -and $proof.PackageAcceptance -ceq 'BLOCKED' -and $proof.FixtureScanStatus -ceq $case.Expected -and
        $proof.ReasonCode -ceq $case.Reason -and $proof.FileContentReads -eq $case.ContentReads -and $proof.SyntheticOnly -and -not $proof.RealPackageScanned -and $proof.NoSecretOutput -and $proof.NoExecutableRun -and $proof.NoRelease) 'synthetic scan classification'
    $json=$proof|ConvertTo-Json -Compress
    Assert-PkgFixture ($json -cnotmatch 'GGDP_FAKE_SECRET_CANARY|refresh_token|GGDP_SYNTHETIC_ONLY') 'no raw fixture secret output'
    $rows.Add([pscustomobject]@{Scenario=$case.Scenario;FixtureScanStatus=$proof.FixtureScanStatus;ContentReads=$proof.FileContentReads;Reason=$proof.ReasonCode})
}
$hard=New-Pkg08SyntheticStage @scope
$hardPath=Join-Path (Join-Path (Join-Path $workspace $hard.FixtureId) 'payload') 'z-notice.txt'
[IO.File]::Move($hardPath,(Join-Path $base 'own-unused-original.txt'))
$createdHardlink=$false
try{
    $null=New-Item -ItemType HardLink -Path $hardPath -Target $sentinel
    $createdHardlink=$true
    $proof=Scan-PackageForSecrets -FixtureId $hard.FixtureId
    Assert-PkgFixture ($proof.FixtureScanStatus -ceq 'BLOCKED' -and $proof.Status -ceq 'BLOCKED') 'hardlink refused by native read guard'
}finally{
    if($createdHardlink){
        $attributes=[IO.File]::GetAttributes($hardPath)
        if($attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)){throw 'Fixture hardlink type changed; no cleanup attempted.'}
        [IO.File]::Delete($hardPath)
    }
}
Assert-PkgFixture (-not [IO.File]::Exists($hardPath)) 'only created hardlink leaf removed'
$link=New-Pkg08SyntheticStage @scope
$dir=Join-Path (Join-Path $workspace $link.FixtureId) 'payload'
[IO.Directory]::Move($dir,(Join-Path $base 'own-unused-payload'))
$createdJunction=$false
try{
    $null=New-Item -ItemType Junction -Path $dir -Target $protected
    $createdJunction=$true
    $proof=Scan-PackageForSecrets -FixtureId $link.FixtureId
    Assert-PkgFixture ($proof.FixtureScanStatus -ceq 'BLOCKED' -and $proof.Status -ceq 'BLOCKED') 'junction refused before traversal'
}finally{
    if($createdJunction){
        $attributes=[IO.File]::GetAttributes($dir)
        if(-not ($attributes -band [IO.FileAttributes]::ReparsePoint) -or -not ($attributes -band [IO.FileAttributes]::Directory)){throw 'Fixture junction type changed; no cleanup attempted.'}
        [IO.Directory]::Delete($dir,$false)
    }
}
Assert-PkgFixture (-not [IO.Directory]::Exists($dir) -and [IO.File]::Exists($sentinel)) 'only created junction removed, target remains'
foreach($alias in @('A-readme.txt',('a-readme.txt'+[char]0),('z-notice.txt'+[char]0x200B),'sha256sums.txt',('SHA256SUMS.txt'+[char]0))){
    Assert-PkgFixture (-not (Test-Pkg08AllowedName -Name $alias -PermitChecksum)) 'ordinal alias rejected'
}
Assert-PkgFixture ((Test-Pkg08AllowedName -Name 'a-readme.txt') -and (Test-Pkg08AllowedName -Name 'SHA256SUMS.txt' -PermitChecksum) -and -not (Test-Pkg08AllowedName -Name 'SHA256SUMS.txt')) 'exact allowlist'
Assert-PkgProtected
$summary=[ordered]@{Id='PKG-08';Status='BLOCKED';FixtureGateTestStatus='PASS';PackageAcceptance='BLOCKED';Cases=$rows.ToArray();HardlinkRefused=$true;JunctionRefused=$true;FixtureLinksRemovedOnly=$true;OrdinalNameAliasesRefused=$true;ProtectedSentinelUnchanged=$true;RealPackageScanned=$false;NoSecretOutput=$true;NoExecutableRun=$true;NoRelease=$true}
Write-Host ('PKG-08 ACTUAL BLOCKED FIXTURE GATE '+($summary|ConvertTo-Json -Depth 6 -Compress))
