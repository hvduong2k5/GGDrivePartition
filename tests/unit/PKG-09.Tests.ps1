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
$f=New-Pkg08SyntheticStage @scope -Scenario clean
$proof=Write-PackageChecksums -FixtureId $f.FixtureId
Assert-PkgFixture ($proof.Status -ceq 'BLOCKED' -and $proof.PackageAcceptance -ceq 'BLOCKED' -and $proof.FixtureChecksumStatus -ceq 'PASS' -and $proof.ManifestCreated -and $proof.ManifestReadbackVerified -and
    $proof.PerFileVerified -and $proof.FileCount -eq 2 -and $proof.ManifestSha256 -cmatch '\A[0-9a-f]{64}\z') 'synthetic checksum success only'
$payload=Join-Path (Join-Path $workspace $f.FixtureId) 'payload'
$list=Join-Path $payload 'SHA256SUMS.txt'
# Independent accepted COM-09 checks known, own, synthetic file paths only.
# Native guarded snapshot computed two known harmless fixture byte hashes;
# no generic package or external user file hash read.
$h1=Get-Sha256 -Path (Join-Path $payload 'a-readme.txt')
$h2=Get-Sha256 -Path (Join-Path $payload 'z-notice.txt')
$expected=($h1+'  a-readme.txt'+[char]10+$h2+'  z-notice.txt'+[char]10)
$reader=Get-Patch02ReaderType
$observed=$reader::ReadBounded($list,4096,3000)
$want=[Text.UTF8Encoding]::new($false,$true).GetBytes($expected)
Assert-PkgFixture (Test-Pkg08BytesEqual $observed $want) 'COM09 independently matches ordinal relative map and canonical LF bytes'
$before=Get-Sha256 -Path $list
$replay=Write-PackageChecksums -FixtureId $f.FixtureId
Assert-PkgFixture ($replay.Status -ceq 'BLOCKED' -and $replay.FixtureChecksumStatus -ceq 'BLOCKED' -and -not $replay.ManifestCreated -and (Get-Sha256 -Path $list) -ceq $before) 'existing checksum manifest not overwritten'
$another=New-Pkg08SyntheticStage @scope
$other=Write-PackageChecksums -FixtureId $another.FixtureId
Assert-PkgFixture ($other.FixtureChecksumStatus -ceq 'PASS' -and $other.ManifestSha256 -ceq $before -and $another.FixtureId -cne $f.FixtureId) 'independent fixture deterministic manifest'
foreach($scenario in @('canary','unknown-content','forbidden-config','forbidden-cache','forbidden-log','unknown-name')){
    $bad=New-Pkg08SyntheticStage @scope -Scenario $scenario
    $blocked=Write-PackageChecksums -FixtureId $bad.FixtureId
    $badList=Join-Path (Join-Path (Join-Path $workspace $bad.FixtureId) 'payload') 'SHA256SUMS.txt'
    Assert-PkgFixture ($blocked.Status -ceq 'BLOCKED' -and $blocked.FixtureChecksumStatus -ceq 'BLOCKED' -and -not $blocked.ManifestCreated -and -not [IO.File]::Exists($badList)) 'unclean fixture refuses manifest creation'
}
$invalid=Write-PackageChecksums -FixtureId 'unregistered'
Assert-PkgFixture ($invalid.FixtureChecksumStatus -ceq 'BLOCKED' -and -not $invalid.ManifestCreated) 'unregistered stage refuses writes'
foreach($badMap in @(
    @{'a-readme.txt'=$h1;'z-notice.txt'=$h2},
    [ordered]@{'A-readme.txt'=$h1;'z-notice.txt'=$h2},
    [ordered]@{('a-readme.txt'+[char]0)=$h1;'z-notice.txt'=$h2}
)){
    $denied=$false
    try{$null=Get-Pkg09ChecksumBytes -Digests $badMap}catch{$denied=$true}
    Assert-PkgFixture $denied 'nonbuiltin or nonordinal map refused'
}
$guardedMap=[ordered]@{'a-readme.txt'=$h1;'z-notice.txt'=$h2}
$script:PkgMapEtsCalls=0
$guardedMap.PSObject.Members.Add([System.Management.Automation.PSScriptProperty]::new('Count',{$script:PkgMapEtsCalls++;throw 'Caller Count getter invoked.'}))
$guardedMap.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('GetType',{$script:PkgMapEtsCalls++;throw 'Caller GetType method invoked.'}))
$guardedMap.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('GetEnumerator',{$script:PkgMapEtsCalls++;throw 'Caller GetEnumerator method invoked.'}))
Assert-PkgFixture ($guardedMap.PSObject.Members['Count'] -is [System.Management.Automation.PSScriptProperty] -and
    $guardedMap.PSObject.Members['GetType'] -is [System.Management.Automation.PSScriptMethod] -and
    $guardedMap.PSObject.Members['GetEnumerator'] -is [System.Management.Automation.PSScriptMethod]) 'ETS callbacks actually attached'
$guardedBytes=Get-Pkg09ChecksumBytes -Digests $guardedMap
Assert-PkgFixture ((Test-Pkg08BytesEqual $guardedBytes $want) -and $script:PkgMapEtsCalls -eq 0) 'ETS callbacks never invoked, exact builtin bytes retained'
Assert-PkgProtected
$summary=[ordered]@{Id='PKG-09';Status='BLOCKED';FixtureGateTestStatus='PASS';PackageAcceptance='BLOCKED';FileCount=2;ManifestSha256=$before;ExactRelativeSortedMap=$true;OrdinalAliasesAndNonbuiltinMapsRefused=$true;EtsCallbacksNotInvoked=$true;CanonicalLF=$true;PerFileCOM09Verified=$true;ManifestReadbackVerified=$true;NoOverwrite=$true;Deterministic=$true;UncleanFixturesRefused=$true;ProtectedSentinelUnchanged=$true;RealPackageScanned=$false;NoExecutableRun=$true;NoRelease=$true}
Write-Host ('PKG-09 ACTUAL BLOCKED FIXTURE GATE '+($summary|ConvertTo-Json -Compress))
