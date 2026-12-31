#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/package.ps1')
function Assert-Pkg12Test([bool]$Condition,[string]$Code){if(-not $Condition){throw ('PKG-12 synthetic portability: '+$Code)}}
# Non-owning runs exercise only fail-closed pure refusal. No process-temp
# materialization or ZIP creation unless this is the exact owning hosted PR.
$refusal=Test-PortableUsage -SyntheticFixture -FixtureId 'not-a-fixture' -FolderName '..\outside'
Assert-Pkg12Test ($refusal.Status -ceq 'BLOCKED' -and $refusal.FixturePortabilityStatus -ceq 'BLOCKED' -and
    $null -eq $refusal.CaseFixtureId -and $null -eq $refusal.ArchiveFixtureId -and -not $refusal.ActualLocalUnicodeSpacePathVerified -and
    -not $refusal.ActualRuntimeScriptsVerified -and $refusal.NoExecutableRun) 'pure invalid identity/name refusal'
$owningHosted=$IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:GITHUB_EVENT_NAME -ceq 'pull_request' -and
    $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and $env:GITHUB_BASE_REF -ceq 'main' -and
    $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:RUNNER_OS -ceq 'Windows' -and
    [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -ceq 'X64' -and
    $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-218(?:-|\z)'
if(-not $owningHosted){
    Write-Host 'LIVE SKIP PKG-12: only owning hosted Windows PR -218 may create the local synthetic ZIP portability fixture; pure refusal passed.'
    return
}
$temp=ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\'))
$setup=[Diagnostics.Stopwatch]::StartNew()
Assert-Pkg01ExistingRoot -Root $temp -Clock $setup -TimeoutSeconds 30
$native=Get-Pkg01NativeDirectoryType
$base=[IO.Path]::Combine($temp,('GGDP-PKG08-'+[Guid]::NewGuid().ToString('N')))
$native::CreateNew($base);Assert-Pkg01ExistingRoot -Root $base -Clock $setup -TimeoutSeconds 30
$lab=[IO.Path]::Combine($base,'lab');$native::CreateNew($lab);Assert-Pkg01ExistingRoot -Root $lab -Clock $setup -TimeoutSeconds 30
$protected=[IO.Path]::Combine($base,'synthetic-protected');$native::CreateNew($protected);Assert-Pkg01ExistingRoot -Root $protected -Clock $setup -TimeoutSeconds 30
$sentinel=Join-Path $protected 'sentinel.txt'
Write-Pkg08NewFixtureFile -Path $sentinel -Bytes ([Text.Encoding]::ASCII.GetBytes('Synthetic protected bytes.'))
$sentinelHash=Get-Sha256 -Path $sentinel
$workspace=New-Workspace -Root (Join-Path $lab 'workspace')
$scope=@{WorkspaceRoot=$workspace;LabRoot=$lab;ProtectedRoots=@($protected)}
$verified=Get-Pkg08FixtureScope @scope -Clock $setup -TimeoutSeconds 90
Assert-Pkg12Test ([string]::Equals($verified,$workspace,[StringComparison]::Ordinal) -and ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($workspace))).DriveFormat -ceq 'NTFS') 'actual owned fixed NTFS fixture'
$f=New-Pkg08SyntheticStage @scope
$sum=Write-PackageChecksums -FixtureId $f.FixtureId
Assert-Pkg12Test ($sum.FixtureChecksumStatus -ceq 'PASS' -and $sum.ManifestSha256 -ceq '5bf6d605679f7c6120589907572545b7771cf76585b311695d61e92eda60a724') 'actual clean synthetic checksums'
$nfc='Thử nghiệm có dấu'
$nfd=$nfc.Normalize([Text.NormalizationForm]::FormD)
Assert-Pkg12Test ($nfc.IsNormalized([Text.NormalizationForm]::FormC) -and -not [string]::Equals($nfc,$nfd,[StringComparison]::Ordinal)) 'actually distinct canonical/noncanonical strings'
$entriesBefore=@([IO.Directory]::EnumerateFileSystemEntries($workspace)|Sort-Object)
foreach($badName in @('Thử nghiệm có dấu ',('Thử nghiệm có dấu'+[char]0),$nfd,'..\Thử nghiệm có dấu','C:\synthetic','working fixture','khác')){
    $bad=Test-PortableUsage -SyntheticFixture -FixtureId $f.FixtureId -FolderName $badName
    Assert-Pkg12Test ($bad.Status -ceq 'BLOCKED' -and $bad.FixturePortabilityStatus -ceq 'BLOCKED' -and $null -eq $bad.CaseFixtureId -and $null -eq $bad.ArchiveFixtureId -and -not $bad.ActualLocalUnicodeSpacePathVerified) 'wrong/non-NFC/traversal name refused before fixture mutation'
}
$bad=Test-PortableUsage -SyntheticFixture -FixtureId '..\outside'
Assert-Pkg12Test ($bad.FixturePortabilityStatus -ceq 'BLOCKED' -and $null -eq $bad.CaseFixtureId) 'unsafe fixture identity refused'
$entriesAfter=@([IO.Directory]::EnumerateFileSystemEntries($workspace)|Sort-Object)
Assert-Pkg12Test (@(Compare-Object -ReferenceObject $entriesBefore -DifferenceObject $entriesAfter -CaseSensitive).Count -eq 0) 'invalid scopes create no case'
$cwd=[Environment]::CurrentDirectory;$psCwd=(Get-Location).Path
$proof=Test-PortableUsage -SyntheticFixture -FixtureId $f.FixtureId -FolderName $nfc
Assert-Pkg12Test ($proof.Status -ceq 'BLOCKED' -and $proof.ActualAcceptance -ceq 'BLOCKED' -and $proof.FixturePortabilityStatus -ceq 'PASS' -and
    $proof.HistoricalFixturePinsVerified -and $proof.ActualLocalUnicodeSpacePathVerified -and $proof.OwnZipBytesVerified -and $proof.RelativeManifestVerified -and
    $proof.SeparateBaseReadbackVerified -and $proof.CurrentDirectoryUnchanged -and $proof.AllMemberHashesVerified -and $proof.SourceUnchanged -and $proof.ArchiveUnchanged -and $proof.MemberCount -eq 3 -and
    -not $proof.ActualRuntimeScriptsVerified -and -not $proof.ActualPortablePackageVerified -and $proof.NoAbsolutePathInResult -and $proof.NoRuntimeScriptInvocation -and
    $proof.NoExecutableRun -and $proof.NoUntrustedArchiveExtraction -and $proof.NoInstall -and $proof.NoNetwork -and $proof.NoRelease -and $proof.NoOverwrite -and $proof.NoDelete) 'actual harmless Unicode/spaces own ZIP roundtrip only'
Assert-Pkg12Test ([string]::Equals($cwd,[Environment]::CurrentDirectory,[StringComparison]::Ordinal) -and [string]::Equals($psCwd,(Get-Location).Path,[StringComparison]::Ordinal)) 'process and PowerShell locations unchanged'
Assert-Pkg12Test ($proof.CaseFixtureId -cmatch '\A[0-9a-f]{32}\z' -and $proof.ArchiveFixtureId -cmatch '\A[0-9a-f]{32}\z') 'relative identifiers only'
$caseClock=[Diagnostics.Stopwatch]::StartNew()
$case=Get-Pkg12VerifiedCase -CaseId $proof.CaseFixtureId -Clock $caseClock -TimeoutSeconds 30
$portable=Resolve-Patch02ExactChild -Parent $case.Case -Name $nfc -Directory $true
$work=Resolve-Patch02ExactChild -Parent $case.Case -Name 'working fixture' -Directory $true
Assert-Pkg12Test ([string]::Equals([IO.Path]::GetFileName($portable),$nfc,[StringComparison]::Ordinal) -and $portable.Contains(' ') -and $portable.IsNormalized([Text.NormalizationForm]::FormC)) 'actual exact NFC Unicode leaf with space'
$a=Resolve-Patch02ExactChild -Parent $portable -Name 'a-readme.txt' -Directory $false
$b=Resolve-Patch02ExactChild -Parent $portable -Name 'z-notice.txt' -Directory $false
$list=Resolve-Patch02ExactChild -Parent $portable -Name 'SHA256SUMS.txt' -Directory $false
$decoy=Resolve-Patch02ExactChild -Parent $work -Name 'a-readme.txt' -Directory $false
Assert-Pkg12Test ((Get-Sha256 -Path $a) -ceq '9c1d4c2acd2ec835895e25b1ef108c920e121eef0f4d8881759e3708eea8cf98' -and
    (Get-Sha256 -Path $b) -ceq '0ca2bf723682e19951682006c8b88895cbb167816734a5bde6abc80f490a2f27' -and
    (Get-Sha256 -Path $list) -ceq '5bf6d605679f7c6120589907572545b7771cf76585b311695d61e92eda60a724' -and
    (Get-Sha256 -Path $decoy) -cne (Get-Sha256 -Path $a)) 'independent COM09 actual fixed content and different base'
# Occupied known leaf refused non-destructively through the same private
# case-bound exclusive creation helper, without using caller paths.
$oldHash=Get-Sha256 -Path $a
$refused=$false
try{$null=New-Pkg12ExactFixtureLeaf -CaseId $proof.CaseFixtureId -Name $nfc -Clock $caseClock -TimeoutSeconds 30}catch{$refused=$true}
Assert-Pkg12Test ($refused -and (Get-Sha256 -Path $a) -ceq $oldHash) 'occupied Unicode leaf refused, content preserved'
$json=ConvertTo-Json -InputObject $proof -Depth 6 -Compress
Assert-Pkg12Test ($json -cnotmatch '[A-Za-z]:[\\/]' -and -not $json.Contains('\\\\') -and -not $json.Contains($portable,[StringComparison]::Ordinal) -and
    -not $json.Contains($repo,[StringComparison]::Ordinal)) 'no absolute path leakage'
$archive=Join-Path (Join-Path (Join-Path $workspace 'dist') $proof.ArchiveFixtureId) 'ggdp-synthetic-v0.0.0-win64.zip'
Assert-Pkg12Test ((Get-Sha256 -Path $archive) -ceq '94e6dbdf1cbe091c862a0a0417b9e5d9d35d1587a0a8433a72db3200bea7e13c' -and
    (Get-Sha256 -Path $sentinel) -ceq $sentinelHash) 'own ZIP and protected sentinel unchanged'
$summary=[ordered]@{Id='PKG-12';Status='BLOCKED';FixtureGateTestStatus='PASS';ActualAcceptance='BLOCKED';ActualLocalUnicodeSpacePathVerified=$true;OwnZipBytesVerified=$true
    RelativeManifestVerified=$true;SeparateBaseReadbackVerified=$true;CurrentDirectoryUnchanged=$true;AllMemberHashesVerified=$true;SourceUnchanged=$true;ArchiveUnchanged=$true
    NonNfcAndTraversalRefused=$true;OccupiedLeafRefused=$true;NoAbsolutePathInResult=$true;ProtectedSentinelUnchanged=$true
    ActualRuntimeScriptsVerified=$false;ActualPortablePackageVerified=$false;NoExecutableRun=$true;NoRelease=$true}
Write-Host ('PKG-12 ACTUAL BLOCKED FIXTURE GATE '+($summary|ConvertTo-Json -Compress))
