#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'Windows synthetic fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
# Explicit package facade first: shared same-process owned fixture registry.
. (Join-Path $repo 'scripts/package.ps1')
. (Join-Path $repo 'scripts/install-update.ps1')
function Assert-Inst02Test([bool]$Condition,[string]$Code){if(-not $Condition){throw ('INST-02 synthetic checksum: '+$Code)}}
$temp=ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\'))
$clock=[Diagnostics.Stopwatch]::StartNew()
Assert-Pkg01ExistingRoot -Root $temp -Clock $clock -TimeoutSeconds 30
$native=Get-Pkg01NativeDirectoryType
$base=[IO.Path]::Combine($temp,('GGDP-PKG08-'+[Guid]::NewGuid().ToString('N')))
$native::CreateNew($base);Assert-Pkg01ExistingRoot -Root $base -Clock $clock -TimeoutSeconds 30
$lab=[IO.Path]::Combine($base,'lab');$native::CreateNew($lab);Assert-Pkg01ExistingRoot -Root $lab -Clock $clock -TimeoutSeconds 30
$protected=[IO.Path]::Combine($base,'synthetic-protected');$native::CreateNew($protected);Assert-Pkg01ExistingRoot -Root $protected -Clock $clock -TimeoutSeconds 30
$sentinel=Join-Path $protected 'sentinel.txt'
Write-Pkg08NewFixtureFile -Path $sentinel -Bytes ([Text.Encoding]::ASCII.GetBytes('Synthetic protected bytes.'))
$sentinelHash=Get-Sha256 -Path $sentinel
$workspace=New-Workspace -Root (Join-Path $lab 'workspace')
$scope=@{WorkspaceRoot=$workspace;LabRoot=$lab;ProtectedRoots=@($protected)}
$verified=Get-Pkg08FixtureScope @scope -Clock $clock -TimeoutSeconds 90
Assert-Inst02Test ([string]::Equals($verified,$workspace,[StringComparison]::Ordinal)) 'exact owned fixture scope'
$pin='5bf6d605679f7c6120589907572545b7771cf76585b311695d61e92eda60a724'
$oldA='9c1d4c2acd2ec835895e25b1ef108c920e121eef0f4d8881759e3708eea8cf98'
$oldB='0ca2bf723682e19951682006c8b88895cbb167816734a5bde6abc80f490a2f27'
function Invoke-Inst02Fixture([string]$FixtureId,[string]$Expected=$pin){
    $proof=Verify-UpdateChecksum -SyntheticFixture -FixtureId $FixtureId -ExpectedManifestSha256 $Expected
    Assert-Inst02Test ($proof.Status -ceq 'BLOCKED' -and $proof.ActualAcceptance -ceq 'BLOCKED' -and -not $proof.UpdateAuthorized -and -not $proof.UpdateExecuted -and
        -not $proof.ActualReleaseApproved -and -not $proof.RealPackageVerified -and $proof.SignatureStatus -ceq 'NotVerified' -and
        $proof.NoWrite -and $proof.NoDelete -and $proof.NoQuarantineMove -and $proof.NoNetwork -and $proof.NoExecutableRun -and $proof.NoRealCredentialAccess -and $proof.NoRelease) 'never update/claim real signature'
    return $proof
}
function Get-Inst02OwnPayload([string]$FixtureId){
    # Only newly returned fixture IDs assigned by accepted registry, and
    # fixed owned paths. Revalidate exact child before fixture test edits.
    $setup=[Diagnostics.Stopwatch]::StartNew()
    $root=Get-Pkg08FixtureScope @scope -Clock $setup -TimeoutSeconds 30
    $stage=Find-Pkg01ExactChildDirectory -Parent $root -Name $FixtureId -WorkspaceRoot $root -Clock $setup -TimeoutSeconds 30
    return (Resolve-Patch02ExactChild -Parent $stage -Name 'payload' -Directory $true)
}
$clean=New-Pkg08SyntheticStage @scope
$sums=Write-PackageChecksums -FixtureId $clean.FixtureId
Assert-Inst02Test ($sums.FixtureChecksumStatus -ceq 'PASS' -and $sums.ManifestSha256 -ceq $pin) 'actual PKG09 owned fixture generation matches independent pin'
$cleanPayload=Get-Inst02OwnPayload $clean.FixtureId
$cleanList=Resolve-Patch02ExactChild -Parent $cleanPayload -Name 'SHA256SUMS.txt' -Directory $false
$cleanA=Resolve-Patch02ExactChild -Parent $cleanPayload -Name 'a-readme.txt' -Directory $false
$cleanB=Resolve-Patch02ExactChild -Parent $cleanPayload -Name 'z-notice.txt' -Directory $false
# Independent accepted COM10 verifies only fixed own ordinary fixture files.
Assert-Inst02Test ((Test-FileChecksum -Path $cleanA -Expected $oldA) -and (Test-FileChecksum -Path $cleanB -Expected $oldB) -and (Test-FileChecksum -Path $cleanList -Expected $pin)) 'independent COM10 exact known fixture pin'
$proof=Invoke-Inst02Fixture $clean.FixtureId
Assert-Inst02Test ($proof.FixtureChecksumStatus -ceq 'PASS' -and $proof.HistoricalFixturePinsVerified -and $proof.LocalFixtureChecksumVerified -and $proof.CanonicalManifestVerified -and $proof.AllKnownFilesVerified -and
    $proof.FixtureUnchangedAcrossReads -and $proof.VerifiedFileCount -eq 2 -and $proof.VerifiedManifestSha256 -ceq $pin) 'actual clean owned synthetic checksum'
$bad=Invoke-Inst02Fixture $clean.FixtureId ('f'*64)
Assert-Inst02Test (-not $bad.LocalFixtureChecksumVerified -and -not $bad.HistoricalFixturePinsVerified) 'wrong expected pin denied before fixture access'
$bad=Invoke-Inst02Fixture '..\outside' $pin
Assert-Inst02Test (-not $bad.LocalFixtureChecksumVerified -and -not $bad.HistoricalFixturePinsVerified) 'arbitrary path denied'
$missing=New-Pkg08SyntheticStage @scope
$bad=Invoke-Inst02Fixture $missing.FixtureId
Assert-Inst02Test (-not $bad.LocalFixtureChecksumVerified -and $bad.FixtureChecksumStatus -ceq 'BLOCKED') 'missing checksum refused'
# Use a distinct owned fixture for tamper cases; the clean fixture remains untouched.
$tamper=New-Pkg08SyntheticStage @scope
$null=Write-PackageChecksums -FixtureId $tamper.FixtureId
$payload=Get-Inst02OwnPayload $tamper.FixtureId
$a=Resolve-Patch02ExactChild -Parent $payload -Name 'a-readme.txt' -Directory $false
$list=Resolve-Patch02ExactChild -Parent $payload -Name 'SHA256SUMS.txt' -Directory $false
$reader=Get-Patch02ReaderType
# Only this exact ordinary own fixture file changes; never a real artifact.
$changed=[Text.Encoding]::ASCII.GetBytes('Harmless synthetic changed bytes.')
$stream=[IO.File]::Open($a,[IO.FileMode]::Truncate,[IO.FileAccess]::Write,[IO.FileShare]::None)
try{$stream.Write($changed,0,$changed.Length);$stream.Flush($true)}finally{$stream.Dispose()}
$changedHash=Get-Pkg08Digest $changed
$bad=Invoke-Inst02Fixture $tamper.FixtureId
Assert-Inst02Test ($bad.FixtureChecksumStatus -ceq 'FAIL' -and -not $bad.LocalFixtureChecksumVerified -and $bad.Reason -ceq 'KnownFixtureContentMismatch') 'actual wrong content rejected'
Assert-Inst02Test ((Get-Pkg08Digest ($reader::ReadBounded($a,4096,3000))) -ceq $changedHash) 'wrong content retained'
# A self-issued manifest for changed bytes is not the historical pin.
$forged=[Text.Encoding]::ASCII.GetBytes($changedHash+'  a-readme.txt'+[char]10+$oldB+'  z-notice.txt'+[char]10)
$stream=[IO.File]::Open($list,[IO.FileMode]::Truncate,[IO.FileAccess]::Write,[IO.FileShare]::None)
try{$stream.Write($forged,0,$forged.Length);$stream.Flush($true)}finally{$stream.Dispose()}
$forgedHash=Get-Pkg08Digest $forged
$bad=Invoke-Inst02Fixture $tamper.FixtureId $forgedHash
Assert-Inst02Test (-not $bad.LocalFixtureChecksumVerified -and -not $bad.HistoricalFixturePinsVerified) 'self-issued checksum refused'
Assert-Inst02Test ((Get-Pkg08Digest ($reader::ReadBounded($list,4096,3000))) -ceq $forgedHash) 'self-issued manifest retained'
# Actual canonical manifest mismatch with otherwise still-clean own files.
$manifestBad=New-Pkg08SyntheticStage @scope
$manifestPayload=Get-Inst02OwnPayload $manifestBad.FixtureId
$malformed=[Text.Encoding]::ASCII.GetBytes($oldA+'  ../a-readme.txt'+[char]10+$oldB+'  z-notice.txt'+[char]10)
$badList=Join-Path $manifestPayload 'SHA256SUMS.txt'
Write-Pkg08NewFixtureFile -Path $badList -Bytes $malformed
$bad=Invoke-Inst02Fixture $manifestBad.FixtureId
Assert-Inst02Test ($bad.FixtureChecksumStatus -ceq 'FAIL' -and $bad.Reason -ceq 'CanonicalManifestMismatch' -and -not $bad.LocalFixtureChecksumVerified -and
    (Get-Pkg08Digest ($reader::ReadBounded($badList,4096,3000))) -ceq (Get-Pkg08Digest $malformed)) 'unsafe manifest never parsed, retained'
$extra=New-Pkg08SyntheticStage @scope -Scenario unknown-name
$bad=Invoke-Inst02Fixture $extra.FixtureId
$extraPayload=Get-Inst02OwnPayload $extra.FixtureId
Assert-Inst02Test (-not $bad.LocalFixtureChecksumVerified -and $bad.FixtureChecksumStatus -ceq 'BLOCKED' -and $bad.Reason -ceq 'SyntheticPayloadRefused' -and [IO.File]::Exists((Join-Path $extraPayload 'untrusted.txt'))) 'extra name refused, unchanged'
# A missing expected known text file is refused independently of its
# prior manifest. Move only one newly created synthetic fixture file.
$missingText=New-Pkg08SyntheticStage @scope
$null=Write-PackageChecksums -FixtureId $missingText.FixtureId
$missingPayload=Get-Inst02OwnPayload $missingText.FixtureId
$notice=Resolve-Patch02ExactChild -Parent $missingPayload -Name 'z-notice.txt' -Directory $false
$savedNotice=Join-Path $base ('own-unused-notice-'+[Guid]::NewGuid().ToString('N')+'.txt')
[IO.File]::Move($notice,$savedNotice,$false)
$bad=Invoke-Inst02Fixture $missingText.FixtureId
Assert-Inst02Test (-not $bad.LocalFixtureChecksumVerified -and $bad.FixtureChecksumStatus -ceq 'BLOCKED' -and $bad.Reason -ceq 'SyntheticPayloadRefused' -and
    (Get-Pkg08Digest ($reader::ReadBounded($savedNotice,4096,3000))) -ceq $oldB) 'missing known text refused, moved fixture bytes preserved'
# Missing fixture has no checksum. Add an explicitly created hardlink to
# the synthetic protected sentinel; native verification must refuse it.
$linkPayload=Get-Inst02OwnPayload $missing.FixtureId
$link=Join-Path $linkPayload 'SHA256SUMS.txt'
$created=$false
try{
    $null=New-Item -ItemType HardLink -Path $link -Target $sentinel
    $created=$true
    $bad=Invoke-Inst02Fixture $missing.FixtureId
    Assert-Inst02Test (-not $bad.LocalFixtureChecksumVerified -and $bad.FixtureChecksumStatus -ceq 'BLOCKED' -and [IO.File]::Exists($link)) 'unsafe manifest hardlink refused, not deleted by verifier'
}finally{
    # Fixture test cleans only the explicitly created link, never the target.
    if($created){
        $attributes=[IO.File]::GetAttributes($link)
        if($attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)){throw 'Synthetic link type changed; no cleanup attempted.'}
        [IO.File]::Delete($link)
    }
}
Assert-Inst02Test ((Test-FileChecksum -Path $cleanA -Expected $oldA) -and (Test-FileChecksum -Path $cleanB -Expected $oldB) -and
    (Test-FileChecksum -Path $cleanList -Expected $pin) -and (Get-Sha256 -Path $sentinel) -ceq $sentinelHash) 'prior clean fixture and sentinel preserved'
$summary=[ordered]@{Id='INST-02';Status='BLOCKED';FixtureGateTestStatus='PASS';ActualAcceptance='BLOCKED';LocalFixtureChecksumVerified=$true;ManifestSha256=$pin;VerifiedFileCount=2
    HistoricalFixturePinsVerified=$true;WrongExpectedPinRefused=$true;WrongContentRefused=$true;SelfIssuedManifestRefused=$true;MalformedManifestRefused=$true;MissingOrExtraRefused=$true;UnsafeHardlinkRefused=$true
    MismatchPayloadPreserved=$true;PriorCleanFixturePreserved=$true;ProtectedSentinelUnchanged=$true;SignatureStatus='NotVerified';RealPackageVerified=$false;UpdateAuthorized=$false;UpdateExecuted=$false;NoExecutableRun=$true;NoRelease=$true}
Write-Host ('INST-02 ACTUAL BLOCKED FIXTURE GATE '+($summary|ConvertTo-Json -Compress))
