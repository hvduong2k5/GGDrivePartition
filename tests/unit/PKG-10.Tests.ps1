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
if(-not (Get-Command New-ReleaseZip -CommandType Function -ErrorAction SilentlyContinue)){throw 'Missing synthetic ZIP fixture facade.'}
$first=New-Pkg08SyntheticStage @scope -Scenario clean
$sums=Write-PackageChecksums -FixtureId $first.FixtureId
Assert-PkgFixture ($sums.Status -ceq 'BLOCKED' -and $sums.FixtureChecksumStatus -ceq 'PASS') 'fixture checksum gate only'
$proof=New-ReleaseZip -FixtureId $first.FixtureId
Assert-PkgFixture ($proof.Status -ceq 'BLOCKED' -and $proof.PackageAcceptance -ceq 'BLOCKED' -and $proof.FixtureZipStatus -ceq 'PASS' -and
    $proof.ArchiveFixtureId -cmatch '\A[0-9a-f]{32}\z' -and $proof.ArchiveCreated -and $proof.ArchiveReadbackVerified -and $proof.ArchiveBytes -gt 0 -and $proof.ArchiveBytes -le 4096 -and
    $proof.ArchiveSha256 -cmatch '\A[0-9a-f]{64}\z' -and $proof.MemberCount -eq 3 -and $proof.ExactMemberList -and $proof.AllMemberHashesVerified -and
    $proof.ExtractedToFreshFixture -and $proof.SourceUnchanged -and $proof.NoOverwrite -and $proof.NoUntrustedArchiveExtraction -and
    -not $proof.RealPackageCreated -and $proof.NoExecutableRun -and $proof.NoRelease) 'own synthetic ZIP readback and roundtrip'
$zip=Join-Path (Join-Path (Join-Path $workspace 'dist') $proof.ArchiveFixtureId) 'ggdp-synthetic-v0.0.0-win64.zip'
$original=Get-Sha256 -Path $zip
Assert-PkgFixture ($original -ceq $proof.ArchiveSha256) 'independent accepted COM09 checksum of known synthetic ZIP'
$second=New-Pkg08SyntheticStage @scope -Scenario clean
$sums=Write-PackageChecksums -FixtureId $second.FixtureId
Assert-PkgFixture ($sums.FixtureChecksumStatus -ceq 'PASS') 'independent second fixture checksum'
$another=New-ReleaseZip -FixtureId $second.FixtureId
Assert-PkgFixture ($another.FixtureZipStatus -ceq 'PASS' -and $another.ArchiveFixtureId -cne $proof.ArchiveFixtureId -and
    $another.ArchiveBytes -eq $proof.ArchiveBytes -and $another.ArchiveSha256 -ceq $original -and (Get-Sha256 -Path $zip) -ceq $original) 'independent archive deterministic and old fixture preserved'
$repeat=New-ReleaseZip -FixtureId $first.FixtureId
Assert-PkgFixture ($repeat.FixtureZipStatus -ceq 'PASS' -and $repeat.ArchiveFixtureId -cne $proof.ArchiveFixtureId -and
    $repeat.ArchiveSha256 -ceq $original -and (Get-Sha256 -Path $zip) -ceq $original) 'repeat creates new private path, no overwrite'
$dist=Join-Path $workspace 'dist'
$before=@([IO.Directory]::EnumerateFileSystemEntries($dist)|Sort-Object)
$unclean=New-Pkg08SyntheticStage @scope -Scenario canary
$bad=New-ReleaseZip -FixtureId $unclean.FixtureId
Assert-PkgFixture ($bad.Status -ceq 'BLOCKED' -and $bad.FixtureZipStatus -ceq 'BLOCKED' -and -not $bad.ArchiveCreated) 'unclean fixture refuses ZIP'
$missing=New-Pkg08SyntheticStage @scope -Scenario clean
$bad=New-ReleaseZip -FixtureId $missing.FixtureId
Assert-PkgFixture ($bad.FixtureZipStatus -ceq 'BLOCKED' -and -not $bad.ArchiveCreated) 'missing accepted fixture checksum refuses ZIP'
$tampered=New-Pkg08SyntheticStage @scope -Scenario clean
$null=Write-PackageChecksums -FixtureId $tampered.FixtureId
$list=Join-Path (Join-Path (Join-Path $workspace $tampered.FixtureId) 'payload') 'SHA256SUMS.txt'
# Only our own synthetic file changed for refusal test.
[IO.File]::WriteAllText($list,'synthetic wrong checksum')
$tamperHash=Get-Sha256 -Path $list
$bad=New-ReleaseZip -FixtureId $tampered.FixtureId
Assert-PkgFixture ($bad.FixtureZipStatus -ceq 'BLOCKED' -and -not $bad.ArchiveCreated -and (Get-Sha256 -Path $list) -ceq $tamperHash) 'wrong checksum refused and untouched'
$bad=New-ReleaseZip -FixtureId '..\outside.zip'
Assert-PkgFixture ($bad.FixtureZipStatus -ceq 'BLOCKED' -and -not $bad.ArchiveCreated) 'arbitrary archive path refused'
$after=@([IO.Directory]::EnumerateFileSystemEntries($dist)|Sort-Object)
Assert-PkgFixture (@(Compare-Object -ReferenceObject $before -DifferenceObject $after -CaseSensitive).Count -eq 0) 'refusals never create output'
$clock=[Diagnostics.Stopwatch]::StartNew()
$known=Get-Pkg10FixtureMembers -FixtureId $first.FixtureId -Clock $clock -TimeoutSeconds 30
$badMap=[ordered]@{'SHA256SUMS.txt'=$known.Files['SHA256SUMS.txt'];'../a-readme.txt'=$known.Files['a-readme.txt'];'z-notice.txt'=$known.Files['z-notice.txt']}
$denied=$false
try{$null=New-Pkg10OwnZipBytes -Files $badMap -Clock $clock -TimeoutSeconds 30}catch{$denied=$true}
Assert-PkgFixture $denied 'traversal name refused before archive creation'
foreach($extraBad in @(
    @{'SHA256SUMS.txt'=$known.Files['SHA256SUMS.txt'];'a-readme.txt'=$known.Files['a-readme.txt'];'z-notice.txt'=$known.Files['z-notice.txt']},
    [ordered]@{'sha256sums.txt'=$known.Files['SHA256SUMS.txt'];'a-readme.txt'=$known.Files['a-readme.txt'];'z-notice.txt'=$known.Files['z-notice.txt']},
    [ordered]@{'SHA256SUMS.txt'=$known.Files['SHA256SUMS.txt'];('a-readme.txt'+[char]0)=$known.Files['a-readme.txt'];'z-notice.txt'=$known.Files['z-notice.txt']}
)){
    $denied=$false
    try{$null=New-Pkg10OwnZipBytes -Files $extraBad -Clock $clock -TimeoutSeconds 30}catch{$denied=$true}
    Assert-PkgFixture $denied 'nonbuiltin or nonordinal member map refused'
}
$own=New-Pkg10OwnZipBytes -Files $known.Files -Clock $clock -TimeoutSeconds 30
$guardedMap=[ordered]@{'SHA256SUMS.txt'=$known.Files['SHA256SUMS.txt'];'a-readme.txt'=$known.Files['a-readme.txt'];'z-notice.txt'=$known.Files['z-notice.txt']}
$script:PkgMapEtsCalls=0
$guardedMap.PSObject.Members.Add([System.Management.Automation.PSScriptProperty]::new('Count',{$script:PkgMapEtsCalls++;throw 'Caller Count getter invoked.'}))
$guardedMap.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('GetType',{$script:PkgMapEtsCalls++;throw 'Caller GetType method invoked.'}))
$guardedMap.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('GetEnumerator',{$script:PkgMapEtsCalls++;throw 'Caller GetEnumerator method invoked.'}))
Assert-PkgFixture ($guardedMap.PSObject.Members['Count'] -is [System.Management.Automation.PSScriptProperty] -and
    $guardedMap.PSObject.Members['GetType'] -is [System.Management.Automation.PSScriptMethod] -and
    $guardedMap.PSObject.Members['GetEnumerator'] -is [System.Management.Automation.PSScriptMethod]) 'ETS callbacks actually attached'
$guardedZip=New-Pkg10OwnZipBytes -Files $guardedMap -Clock $clock -TimeoutSeconds 30
$guardedRead=Read-Pkg10OwnZipMembers -Bytes $guardedZip -Expected $guardedMap -Clock $clock -TimeoutSeconds 30
Assert-PkgFixture ((Test-Pkg08BytesEqual $guardedZip $own) -and $guardedRead.Count -eq 3 -and $script:PkgMapEtsCalls -eq 0) 'ETS callbacks never invoked, exact own ZIP preserved'
$badBytes=[byte[]]$own.Clone();$badBytes[0]=0
$denied=$false
try{$null=Read-Pkg10OwnZipMembers -Bytes $badBytes -Expected $known.Files -Clock $clock -TimeoutSeconds 30}catch{$denied=$true}
Assert-PkgFixture $denied 'non-own altered ZIP refused before parsing or extraction'
Assert-PkgProtected
$summary=[ordered]@{Id='PKG-10';Status='BLOCKED';FixtureGateTestStatus='PASS';PackageAcceptance='BLOCKED';OwnZipSha256=$original;OwnZipBytes=$proof.ArchiveBytes;MemberCount=3;ExactMemberList=$true;AllMemberHashesVerified=$true;ExtractedToFreshFixture=$true;SourceUnchanged=$true;Deterministic=$true;NoOverwrite=$true;MissingChecksumRefused=$true;TamperedChecksumRefused=$true;TraversalRefused=$true;OrdinalAliasesAndNonbuiltinMapsRefused=$true;EtsCallbacksNotInvoked=$true;NonOwnZipRefused=$true;ProtectedSentinelUnchanged=$true;RealPackageCreated=$false;NoExecutableRun=$true;NoRelease=$true}
Write-Host ('PKG-10 ACTUAL BLOCKED FIXTURE GATE '+($summary|ConvertTo-Json -Depth 6 -Compress))
