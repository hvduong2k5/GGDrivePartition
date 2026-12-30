#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
function Assert-Build17Case([bool]$Condition,[string]$Label) {if (!$Condition) {throw "BUILD-17 failed: $Label"}}
function Assert-Build17Reject([scriptblock]$Action,[string]$Label) {$rejected=$false;try {$null=& $Action} catch {$rejected=$true};Assert-Build17Case $rejected $Label}
function New-Build17FixtureReceipt {
    # Only synthetic fixture, not actual compiled output or accepted pin.
    $tree=[pscustomobject]@{Sha256=('a'*64);Files=10L;Directories=2L;Bytes=1000L}
    return [pscustomobject]@{Tag='v0.0.0';Commit=('1'*40);SourceSha256=('2'*64);VendorSha256=('3'*64);SourceSigner=('A'*40);VendorSigner=('B'*40)
        GoVersion='1.2.3';GoExeSha256=('4'*64);GoZipSha256=('5'*64);Target='windows/amd64';Version='rclone v0.0.0';Format='PE32+';Machine='amd64'
        ArtifactSha256=('6'*64);ArtifactBytes=100L;GoModSha256=('7'*64);RequiredModules=10L;VendorModules=10L;VendorPackages=20L
        ArgVector=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags','-s -X github.com/rclone/rclone/fs.Version=v0.0.0','-o','dist/rclone-stock.exe','.')
        ChildSettings=[ordered]@{GOOS='windows';GOARCH='amd64';CGO_ENABLED='0';GOTOOLCHAIN='local';GOPROXY='off';GOSUMDB='off';GOVCS='*:off'}
        SourceTreeBefore=$tree;SourceTreeAfter=[pscustomobject]@{Sha256=('a'*64);Files=10L;Directories=2L;Bytes=1000L}}
}
$fixture=New-Build17FixtureReceipt
$expected=ConvertTo-Build17Record -Receipt $fixture -ProfileName stock -RelativeArtifact 'dist/rclone-stock.exe'
$observed=ConvertTo-Build17Record -Receipt (New-Build17FixtureReceipt) -ProfileName stock -RelativeArtifact 'dist/rclone-stock.exe'
$match=Compare-Build17Records -Expected $expected -Observed $observed
Assert-Build17Case ($match.Reproducible -and $match.SameArtifactSHA256 -and $match.SameArtifactBytes -and $match.SameReviewedInputs -and $match.Differences.Count -eq 0) 'synthetic exact record comparison'
$observed.ArtifactSha256='8'*64
$changed=Compare-Build17Records -Expected $expected -Observed $observed
Assert-Build17Case (!$changed.Reproducible -and !$changed.SameArtifactSHA256 -and $changed.SameReviewedInputs -and $changed.Diagnosis -match 'cause undetermined') 'actual output difference never labeled reproducible even if metadata equal'
$observed=ConvertTo-Build17Record -Receipt (New-Build17FixtureReceipt) -ProfileName stock -RelativeArtifact 'dist/rclone-stock.exe'
$observed.GoVersion='1.2.4';$observed.ArgVector[2]='-mod=mod';$observed.ChildSettings.GOTOOLCHAIN='auto';$observed.SourceTree.Sha256='9'*64
$changed=Compare-Build17Records -Expected $expected -Observed $observed
Assert-Build17Case (!$changed.Reproducible -and $changed.SameArtifactSHA256 -and !$changed.SameReviewedInputs -and $changed.Differences -ccontains 'GoVersion' -and $changed.Differences -ccontains 'ArgVector' -and $changed.Differences -ccontains 'ChildSettings.GOTOOLCHAIN' -and $changed.Differences -ccontains 'SourceTree.Sha256') 'different inputs/flags/toolchain identified even with same hash'
$observed=ConvertTo-Build17Record -Receipt (New-Build17FixtureReceipt) -ProfileName stock -RelativeArtifact 'dist/rclone-stock.exe'
$observed.ArtifactBytes=101L
Assert-Build17Case (!(Compare-Build17Records -Expected $expected -Observed $observed).Reproducible) 'different byte size refused'
Assert-Build17Reject {ConvertTo-Build17Record -Receipt $fixture -ProfileName stock -RelativeArtifact '../secret.exe'} 'arbitrary artifact path refused'
$bad=New-Build17FixtureReceipt;$bad.ArgVector[9]='C:\Users\secret\artifact.exe'
Assert-Build17Reject {ConvertTo-Build17Record -Receipt $bad -ProfileName stock -RelativeArtifact 'dist/rclone-stock.exe'} 'absolute argv path withheld'
$bad=New-Build17FixtureReceipt;$bad.ArtifactSha256='invalid'
Assert-Build17Reject {ConvertTo-Build17Record -Receipt $bad -ProfileName stock -RelativeArtifact 'dist/rclone-stock.exe'} 'malformed artifact digest refused'
$bad=New-Build17FixtureReceipt;$bad.ChildSettings['PRIVATE_TOKEN']='not-permitted'
Assert-Build17Reject {ConvertTo-Build17Record -Receipt $bad -ProfileName stock -RelativeArtifact 'dist/rclone-stock.exe'} 'non-allowlisted environment key refused'
$bad=New-Build17FixtureReceipt;$bad.SourceTreeAfter.Sha256='b'*64
Assert-Build17Reject {ConvertTo-Build17Record -Receipt $bad -ProfileName stock -RelativeArtifact 'dist/rclone-stock.exe'} 'source tree mutation refused'
# Public gate test, never execute compiler/Go. In actual approved rebuild
# fixture run, select a deliberately DIFFERENT profile to prove isolation.
$denied=if ($env:GGDP_BUILD17_PROFILE -ceq 'stock') {'core'} else {'stock'}
Assert-Build17Case (!(Test-Build17ApprovedLab -ProfileName $denied)) 'wrong/unauthorized profile gate refused'
Assert-Build17Case (!(Test-Build17ApprovedLab -ProfileName 'STOCK')) 'case alias refused'
$blocked=Test-RebuildConsistency -ProfileName $denied -BuildReceipt ([pscustomobject]@{}) -WorkspaceRoot 'not-approved' -LabRoot 'not-approved' -ProtectedRoots @('not-approved')
Assert-Build17Case ($blocked.Id -ceq 'BUILD-17' -and $blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and !$blocked.Reproducible -and !$blocked.FreshArtifactVerified -and $null -eq $blocked.FreshBuildExecuted) 'public gate refuses forged receipt/workspace before any read'
if (!$IsWindows) {throw 'BLOCKED: actual accepted baseline native Windows read guard required.'}
# The historical sources and runtime scripts must stay exact, because
# already accepted BUILD-11/13 proofs still pin them. Compare copied
# declaration bodies via PowerShell AST, no execution/dot-sourcing.
function Read-Build17ReviewText {
    param([string]$RelativePath,[object]$Pin)
    if ($RelativePath -cnotin @('scripts/components/build/BUILD-05.ps1','scripts/components/build/BUILD-06.ps1','scripts/components/build/BUILD-07.ps1',
        'tests/runtime/BUILD-05.StockLab.ps1','tests/runtime/BUILD-06.LiteLab.ps1','scripts/components/build/BUILD-17.StockEngine.ps1',
        'scripts/components/build/BUILD-17.LiteEngine.ps1','tests/runtime/BUILD-17.StockLab.ps1','tests/runtime/BUILD-17.LiteLab.ps1','scripts/components/build/BUILD-17.ps1','tests/runtime/BUILD-17.RebuildLab.ps1')) {throw 'BUILD-17 unexpected review file.'}
    $parent=Resolve-Build01Root -Root $repo;$segments=$RelativePath.Split('/')
    for ($i=0;$i -lt $segments.Count;$i++) {$parent=Resolve-Patch02ExactChild -Parent $parent -Name $segments[$i] -Directory ($i -lt $segments.Count-1)}
    $raw=Get-Build13LockedBytes -Path $parent -Cap 65536
    if ($null -ne $Pin) {
        $raw=ConvertFrom-Build13PinnedBytes -Bytes $raw -CanonicalBytes $Pin.Bytes -Newlines $Pin.LF -GitBlob $Pin.Blob -SHA256 $Pin.Sha
    }
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($raw)
    if ($text.Contains([char]13)) {
        $countCR=@($raw | Where-Object {$_ -eq 13}).Count;$countLF=@($raw | Where-Object {$_ -eq 10}).Count
        $text=$text.Replace(([string][char]13+[char]10),[string][char]10)
        if ($countCR -ne $countLF -or $text.Contains([char]13)) {throw 'BUILD-17 mixed checkout line endings.'}
    }
    return $text
}
function Get-Build17ReviewAst {
    param([string]$Text)
    $tokens=$null;$parseErrors=$null
    $ast=[System.Management.Automation.Language.Parser]::ParseInput($Text,[ref]$tokens,[ref]$parseErrors)
    if ($parseErrors.Count -ne 0) {throw 'BUILD-17 source recipe parse error.'}
    return $ast
}
function Get-Build17FunctionExtent {
    param([object]$Ast,[string]$Name)
    $nodes=@($Ast.FindAll({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $Name},$true))
    if ($nodes.Count -ne 1) {throw 'BUILD-17 unique compiler recipe function required.'}
    return $nodes[0].Extent.Text
}
function Get-Build17ProvisioningExtent {
    param([string]$Text,[string]$EndMarker)
    $start=$Text.IndexOf('# Fixed URLs only',[StringComparison]::Ordinal)
    $stop=$Text.IndexOf($EndMarker,[StringComparison]::Ordinal)
    if ($start -lt 0 -or $stop -le $start) {throw 'BUILD-17 reviewed private provisioning section missing.'}
    return $Text.Substring($start,$stop-$start)
}
$legacyPins=[ordered]@{
    'scripts/components/build/BUILD-05.ps1'=@{Bytes=29563;LF=343;Blob='2425fe321923503867b8721bf3d0ce193e3e45e5';Sha='34477314a74496734f9089c3df8f0168bd07affd05569a737e351c4661d9cd29'}
    'scripts/components/build/BUILD-06.ps1'=@{Bytes=39721;LF=367;Blob='74ff15c7be011527ad55d5dc1b08d704cbb0e94f';Sha='771c347912893b0012ee8af50fb1844048042b8fec8a54ea77f5bb56de6dd8e2'}
    'scripts/components/build/BUILD-07.ps1'=@{Bytes=25588;LF=300;Blob='88741411562d345871bf9db083cae27e823db6f4';Sha='24d668b9eb27de5a2c0eabf88e2b5c3556f8e01bc20257d753cb132cdd6fbfa7'}
    'tests/runtime/BUILD-05.StockLab.ps1'=@{Bytes=21678;LF=284;Blob='bfbfff593c482f8886108156060f3e21dee894ac';Sha='e77a0dfd506e9a6ed7fc4cf8afa03685ad21ebbc78688fe64aebd824c2b44676'}
    'tests/runtime/BUILD-06.LiteLab.ps1'=@{Bytes=29397;LF=356;Blob='e4e3f55846a6e8f30f079833444162dd9311d7b6';Sha='5242f47558ae6cc8b536748e769c70207548ea7102891d9d4c9615824cb1b686'}
}
$historical=[ordered]@{}
foreach ($path in $legacyPins.Keys) {$historical[$path]=Read-Build17ReviewText -RelativePath $path -Pin $legacyPins[$path]}
$stockOld=Get-Build17FunctionExtent -Ast (Get-Build17ReviewAst -Text $historical['scripts/components/build/BUILD-05.ps1']) -Name 'Build-StockRclone'
$liteOld=Get-Build17FunctionExtent -Ast (Get-Build17ReviewAst -Text $historical['scripts/components/build/BUILD-06.ps1']) -Name 'Invoke-Build06Lite'
$plusOld=Get-Build17FunctionExtent -Ast (Get-Build17ReviewAst -Text $historical['scripts/components/build/BUILD-07.ps1']) -Name 'Build-LitePlus'
$stockEngine=Get-Build17ReviewAst -Text (Read-Build17ReviewText -RelativePath 'scripts/components/build/BUILD-17.StockEngine.ps1' -Pin $null)
$liteEngine=Get-Build17ReviewAst -Text (Read-Build17ReviewText -RelativePath 'scripts/components/build/BUILD-17.LiteEngine.ps1' -Pin $null)
Assert-Build17Case ($stockEngine.EndBlock.Statements.Count -eq 1 -and $liteEngine.EndBlock.Statements.Count -eq 2 -and @((@($stockEngine.EndBlock.Statements)+@($liteEngine.EndBlock.Statements)) | Where-Object {$_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst]}).Count -eq 0) 'dedicated engine files declaration-only, no import side effects'
$stockExpected=$stockOld.Replace('function Build-StockRclone {','function Invoke-Build17Stock {').Replace('Test-Build05ApprovedLab','Test-Build17ApprovedLab -ProfileName stock').Replace('$script:Build05RepoRoot','$script:Build17RepoRoot')
$liteExpected=$liteOld.Replace('function Invoke-Build06Lite {','function Invoke-Build17Lite {').Replace('Test-Build06ApprovedLab','Test-Build17ApprovedLab').Replace('$script:Build06RepoRoot','$script:Build17RepoRoot')
$plusExpected=$plusOld.Replace('function Build-LitePlus {','function Invoke-Build17Plus {').Replace('Test-Build06ApprovedLab','Test-Build17ApprovedLab').Replace('Invoke-Build06Lite','Invoke-Build17Lite')
Assert-Build17Case ((Get-Build17FunctionExtent -Ast $stockEngine -Name 'Invoke-Build17Stock') -ceq $stockExpected) 'Stock copied recipe exactly same except dedicated name/gate/repository root'
Assert-Build17Case ((Get-Build17FunctionExtent -Ast $liteEngine -Name 'Invoke-Build17Lite') -ceq $liteExpected) 'Lite copied recipe exactly same except dedicated name/gate/repository root'
Assert-Build17Case ((Get-Build17FunctionExtent -Ast $liteEngine -Name 'Invoke-Build17Plus') -ceq $plusExpected) 'Plus wrapper copied exact checks except dedicated name/gate/invocation'
$copyStock=Read-Build17ReviewText -RelativePath 'tests/runtime/BUILD-17.StockLab.ps1' -Pin $null
$copyLite=Read-Build17ReviewText -RelativePath 'tests/runtime/BUILD-17.LiteLab.ps1' -Pin $null
$null=Get-Build17ReviewAst -Text $copyStock;$null=Get-Build17ReviewAst -Text $copyLite
$null=Get-Build17ReviewAst -Text (Read-Build17ReviewText -RelativePath 'scripts/components/build/BUILD-17.ps1' -Pin $null)
$null=Get-Build17ReviewAst -Text (Read-Build17ReviewText -RelativePath 'tests/runtime/BUILD-17.RebuildLab.ps1' -Pin $null)
$stockMarker='$proof.Stage='+[char]39+'stock-build'+[char]39
$liteMarker='$proof.Stage='+[char]39+'lite-build'+[char]39
Assert-Build17Case ((Get-Build17ProvisioningExtent -Text $copyStock -EndMarker $stockMarker) -ceq (Get-Build17ProvisioningExtent -Text $historical['tests/runtime/BUILD-05.StockLab.ps1'] -EndMarker $stockMarker)) 'stock exact reviewed fresh provisioning/source/config section unchanged'
Assert-Build17Case ((Get-Build17ProvisioningExtent -Text $copyLite -EndMarker $liteMarker) -ceq (Get-Build17ProvisioningExtent -Text $historical['tests/runtime/BUILD-06.LiteLab.ps1'] -EndMarker $liteMarker)) 'Lite exact reviewed fresh provisioning/source/config section unchanged'
foreach ($newName in @('Invoke-Build17Stock','Invoke-Build17Lite','Invoke-Build17Plus')) {Assert-Build17Case (!(Get-Command $newName -CommandType Function -ErrorAction SilentlyContinue)) 'ordinary facade does not load private compiler recipe'}

$actualBaseline=Read-Build17Baseline
Assert-Build17Case ($actualBaseline.Pins.RawClosedCompleted -and $actualBaseline.Pins.FinalTrackedReplayVerified -and $actualBaseline.Pins.ManifestGitBlob -ceq 'f882e121b24aac55d383a33e5586a6ad63389316') 'exact actual accepted BUILD-13 baseline and final replay'
foreach ($name in @('stock','core','plus')) {
    $prior=Get-Build17ExpectedRecord -Baseline $actualBaseline -ProfileName $name
    Assert-Build17Case ($prior.Profile -ceq $name -and $prior.Tag -ceq 'v1.76.1' -and $prior.GoVersion -ceq '1.27.5' -and $prior.ArtifactSha256 -cmatch '\A[0-9a-f]{64}\z') 'actual prior build metadata read without fresh compile'
}
'FIXTURE BUILD-17 PASS: exact/mismatch comparison, source/flag/toolchain/tree, malformed/hash/path/environment guards and wrong-profile refusal; no actual compiler or reproducibility claim.'
'LIVE SKIP BUILD-17: independent actual Windows compile only on explicit reviewed manual workflow; fixtures are not acceptance.'
