#requires -Version 7.2
[CmdletBinding()]
param(
    [switch]$Live,
    [string]$ArtifactWorkspaceRoot,
    [string]$LabRoot,
    [object[]]$ProtectedRoots
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
foreach ($commandName in @('Get-ExecutableSize','Compare-ExecutableSizes','ConvertTo-Build09MiB','Test-ExecutableExists','Get-Build08AcceptedArtifact','Get-Build08FileFacts')) {
    if (-not (Get-Command -Name $commandName -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted build facade missing $commandName." }
}
function Assert-SizeCase([bool]$Passed,[string]$Label) {if (-not $Passed) {throw "BUILD-09 fixture failed: $Label"}}
function Expect-SizeRefusal([scriptblock]$Action,[string]$Label) {
    $failed=$false
    try {$null=& $Action} catch {$failed=$true}
    Assert-SizeCase $failed $Label
}
if (-not $IsWindows) { throw 'BLOCKED: Windows fixed local artifact fixture environment required.' }
# Decimal arithmetic only, no claim that a synthetic size is actual.
$oneByte=ConvertTo-Build09MiB -Bytes 1L
Assert-SizeCase ($oneByte -is [decimal] -and $oneByte -eq [decimal]'0.00000095367431640625') 'one byte exact binary MiB'
Assert-SizeCase ((ConvertTo-Build09MiB -Bytes 1048576L) -eq [decimal]1) 'one MiB exact 2^20'
Assert-SizeCase ((ConvertTo-Build09MiB -Bytes 1536L) -eq [decimal]'0.00146484375') 'fractional MiB exact'
Assert-SizeCase ((ConvertTo-Build09MiB -Bytes 84347392L) -eq [decimal]'80.43994140625') 'known byte-count conversion arithmetic only'
foreach ($badBytes in @($null,0,-1,'1048576',3.5,536870913L)) {
    Expect-SizeRefusal {ConvertTo-Build09MiB -Bytes $badBytes} 'invalid byte length'
}
function New-SizeFixture([string]$Name,[long]$Length,[string]$Digest) {
    $identity=Get-Build09ProfileIdentity -Profile $Name
    # Synthetic receipt for comparison math/denials only; no file claim.
    [pscustomobject]@{
        Id='BUILD-09';Status='PASS';Stage='complete';Profile=$Name;BuildId=$identity.BuildId;RelativePath=$identity.RelativePath;Bytes=$Length
        MiB=(ConvertTo-Build09MiB -Bytes $Length);Sha256=$Digest;Tag='v1.76.1';Commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b'
        SourceSha256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2'
        VendorSha256='ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e';GoVersion='1.27.5'
        GoZipSha256='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847';GoExeSha256='cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109'
        Target='windows/amd64';ArgVector=[string[]]@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags',
            ('-s -X github.com/rclone/rclone/fs.Version=v1.76.1'+$identity.VersionSuffix),'-o',$identity.RelativePath,'.')
        Version=('rclone v1.76.1'+$identity.VersionSuffix);Format='PE32+';Machine='amd64';SourceBuildVerified=$true;ArtifactRechecked=$true
        NoExecutableRun=$true;RuntimeVerified=$false;Reason=$null
    }
}
function New-SizeFixtureGroup {
    return ,@((New-SizeFixture -Name stock -Length 1048576L -Digest ('a'*64)),(New-SizeFixture -Name core -Length 524288L -Digest ('b'*64)),(New-SizeFixture -Name plus -Length 786432L -Digest ('c'*64)))
}
$fixtureGroup=New-SizeFixtureGroup
$fixtureComparison=Compare-Build09MeasuredRows -Measurements $fixtureGroup
Assert-SizeCase ($fixtureComparison.Comparable -and $fixtureComparison.Status -ceq 'PASS' -and $fixtureComparison.StockBytes -eq 1048576 -and
    $fixtureComparison.Rows.Count -eq 3 -and $fixtureComparison.Rows[0].DifferenceFromStockBytes -eq 0 -and
    $fixtureComparison.Rows[1].MiB -eq [decimal]'0.5' -and $fixtureComparison.Rows[1].DifferenceFromStockBytes -eq 524288 -and $fixtureComparison.Rows[1].SizeReductionPercentDisplay -eq 50 -and
    $fixtureComparison.Rows[2].MiB -eq [decimal]'0.75' -and $fixtureComparison.Rows[2].DifferenceFromStockBytes -eq 262144 -and $fixtureComparison.Rows[2].SizeReductionPercentDisplay -eq 25) 'synthetic comparison exact arithmetic'
Assert-SizeCase (-not $fixtureComparison.MeasuredArtifactsVerified) 'synthetic arithmetic cannot claim actual measurements'
$syntheticPublic=Compare-ExecutableSizes -Measurements $fixtureGroup
Assert-SizeCase ($syntheticPublic.Status -ceq 'BLOCKED' -and -not $syntheticPublic.Comparable -and -not $syntheticPublic.MeasuredArtifactsVerified -and $syntheticPublic.Rows.Count -eq 0) 'public comparison rejects synthetic receipts'
$larger=New-SizeFixtureGroup
$larger[2]=New-SizeFixture -Name plus -Length 2097152L -Digest ('c'*64)
$negativeReduction=Compare-Build09MeasuredRows -Measurements $larger
Assert-SizeCase ($negativeReduction.Status -ceq 'PASS' -and $negativeReduction.Rows[2].DifferenceFromStockBytes -eq -1048576 -and $negativeReduction.Rows[2].SizeReductionPercentDisplay -eq -100) 'larger artifact correctly reports negative reduction'
foreach ($variant in @('duplicate profile','duplicate sha','missing third','wrong target','wrong source','wrong vendor','wrong Go','wrong flags','wrong suffix','wrong output','wrong MiB','bad SHA','unverified artifact','runtime claim')) {
    $bad=New-SizeFixtureGroup
    switch ($variant) {
        'duplicate profile' {$bad[2]=$bad[1]}
        'duplicate sha' {$bad[2].Sha256=$bad[1].Sha256}
        'missing third' {$bad=@($bad[0],$bad[1])}
        'wrong target' {$bad[1].Target='windows/arm64'}
        'wrong source' {$bad[1].SourceSha256='f'*64}
        'wrong vendor' {$bad[1].VendorSha256='f'*64}
        'wrong Go' {$bad[1].GoVersion='1.26.0'}
        'wrong flags' {$bad[1].ArgVector[2]='-mod=mod'}
        'wrong suffix' {$bad[1].ArgVector[7]=$bad[0].ArgVector[7]}
        'wrong output' {$bad[2].ArgVector[9]=$bad[1].ArgVector[9]}
        'wrong MiB' {$bad[1].MiB=[decimal]'0.6'}
        'bad SHA' {$bad[1].Sha256=[string]::Concat($bad[1].Sha256,[string][char]0)}
        'unverified artifact' {$bad[1].ArtifactRechecked=$false}
        'runtime claim' {$bad[1].RuntimeVerified=$true}
    }
    $denied=Compare-Build09MeasuredRows -Measurements $bad
    Assert-SizeCase ($denied.Status -ceq 'BLOCKED' -and -not $denied.Comparable -and $denied.Rows.Count -eq 0) "noncomparable fixture refused: $variant"
}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-build09-'+[guid]::NewGuid().ToString('N')))).FullName
$linkPath=$null;$hardPath=$null
try {
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $fixtureProtected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $fixtureProtected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    $stock=[IO.Path]::Combine($workspace,'dist','rclone-stock.exe')
    $core=[IO.Path]::Combine($workspace,'dist','rclone-lite-core.exe')
    $plus=[IO.Path]::Combine($workspace,'dist','rclone-lite-plus.exe')
    $fixtureArgs=@{WorkspaceRoot=$workspace;LabRoot=$fixtureLab;ProtectedRoots=@($fixtureProtected);TimeoutSeconds=5}
    $missing=Get-ExecutableSize -Path $stock @fixtureArgs
    Assert-SizeCase ($missing.Status -ne 'PASS' -and $null -eq $missing.Bytes -and $null -eq $missing.MiB) 'missing actual artifact no size'
    [IO.File]::WriteAllBytes($stock,[byte[]]@())
    $empty=Get-ExecutableSize -Path $stock @fixtureArgs
    Assert-SizeCase ($empty.Status -ne 'PASS' -and $null -eq $empty.Bytes) 'empty actual artifact no size'
    [IO.File]::WriteAllText($stock,'not a real executable')
    $fake=Get-ExecutableSize -Path $stock @fixtureArgs
    Assert-SizeCase ($fake.Status -ne 'PASS' -and $null -eq $fake.Bytes -and -not $fake.ArtifactRechecked) 'wrong stock bytes cannot become measured artifact size'
    foreach ($badPath in @($sentinel,($stock+':ads'),($workspace+'\dist\..\dist\rclone-stock.exe'),[string]::Concat($stock,[string][char]0),'\\example.invalid\share\rclone-stock.exe')) {
        $denied=Get-ExecutableSize -Path $badPath @fixtureArgs
        Assert-SizeCase ($denied.Status -ne 'PASS' -and $null -eq $denied.Bytes) 'unsafe path returns no measurement'
    }
    $linkPath=$core
    $null=New-Item -ItemType Junction -Path $linkPath -Target $fixtureProtected -ErrorAction Stop
    $denied=Get-ExecutableSize -Path $core @fixtureArgs
    Assert-SizeCase ($denied.Status -ne 'PASS' -and $null -eq $denied.Bytes) 'reparse/junction refused'
    [IO.Directory]::Delete($linkPath);$linkPath=$null
    $hardPath=$plus
    $null=New-Item -ItemType HardLink -Path $hardPath -Target $sentinel -ErrorAction Stop
    $denied=Get-ExecutableSize -Path $plus @fixtureArgs
    Assert-SizeCase ($denied.Status -ne 'PASS' -and $null -eq $denied.Bytes) 'hardlink refused'
    [IO.File]::Delete($hardPath);$hardPath=$null
    Assert-SizeCase ([IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'protected fixture unchanged'
    Write-Output 'FIXTURE BUILD-09 PASS: exact decimal MiB and signed-profile comparison math; reject missing/empty/wrong/unsafe/link artifact and incompatible flags/source/vendor/toolchain/identity/size; no actual artifact measurement claim.'
} finally {
    if ($null -ne $linkPath -and [IO.Directory]::Exists($linkPath)) {[IO.Directory]::Delete($linkPath)}
    if ($null -ne $hardPath -and [IO.File]::Exists($hardPath)) {[IO.File]::Delete($hardPath)}
    [IO.Directory]::Delete($base,$true)
}

if ($Live) {
    # Only the separately approved artifact-materialization lab invokes this
    # with all three previously accepted real EXEs. No artifact download or
    # build in this script; unavailable real input is a blocker, never a
    # prediction or synthetic substitute.
    if ([string]::IsNullOrWhiteSpace($ArtifactWorkspaceRoot) -or [string]::IsNullOrWhiteSpace($LabRoot) -or
        $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1) {throw 'ACTUAL BUILD-09 BLOCKED: approved three-artifact workspace unavailable.'}
    $root=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $measurements=@(foreach ($profileName in @('stock','core','plus')) {
        $identity=Get-Build09ProfileIdentity -Profile $profileName
        $path=[IO.Path]::GetFullPath((Join-Path $root $identity.RelativePath))
        $measured=Get-ExecutableSize -Path $path -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 30
        Write-Output ("ACTUAL BUILD-09 FILE CHECK: profile={0}; status={1}; stage={2}" -f $profileName,$measured.Status,$measured.Stage) | Out-Host
        Assert-SizeCase ($measured.Status -ceq 'PASS' -and $measured.ArtifactRechecked -and $measured.SourceBuildVerified -and $measured.NoExecutableRun -and
            -not $measured.RuntimeVerified -and $measured.Bytes -gt 0 -and $measured.MiB -eq (ConvertTo-Build09MiB -Bytes $measured.Bytes)) 'actual independently measured exact EXE length/hash'
        $measured
    })
    $actual=Compare-ExecutableSizes -Measurements $measurements
    Assert-SizeCase ($actual.Status -ceq 'PASS' -and $actual.Comparable -and $actual.Rows.Count -eq 3 -and $actual.CommonBuildFlagsVerified -and
        $actual.MeasuredArtifactsVerified -and $actual.NoExecutableRun -and -not $actual.RuntimeVerified) 'actual measured same-flag full profile comparison'
    $public=[ordered]@{Id='BUILD-09';Status='PASS';Comparable=$true;StockBytes=$actual.StockBytes;Rows=$actual.Rows;CommonBuildFlagsVerified=$true
        SourceTag='v1.76.1';Target='windows/amd64';MeasuredArtifactsVerified=$true;NoExecutableRun=$true;RuntimeVerified=$false
        ActualReceipts=@($measurements | ForEach-Object {[ordered]@{Profile=$_.Profile;RelativePath=$_.RelativePath;Bytes=$_.Bytes;MiB=$_.MiB;Sha256=$_.Sha256;BuildRunId=$_.BuildRunId;ArtifactId=$_.ArtifactId;BuildTestedHead=$_.BuildTestedHead;BuildDispatchHead=$_.BuildDispatchHead;ArchiveSha256=$_.ArchiveSha256;BuildReportGitBlob=$_.BuildReportGitBlob;ArgVector=$_.ArgVector}})}
    Write-Output ('ACTUAL BUILD-09 PASS: '+(ConvertTo-Json -InputObject $public -Depth 10 -Compress))
} else {Write-Output 'LIVE SKIP BUILD-09: actual size comparison requires complete approved BUILD-08 materialized artifacts; ordinary fixture PASS is not actual size proof.'}
Write-Output 'PASS BUILD-09: read-only exact size calculation and comparison; actual measurement separate.'
