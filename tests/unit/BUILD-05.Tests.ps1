#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/build.ps1')
function Assert-Build05Case([bool]$Condition,[string]$Label) { if (!$Condition) { throw "BUILD-05 fixture failed: $Label" } }
function Assert-Build05Reject([scriptblock]$Action,[string]$Label) {
    $didThrow=$false;try {$null=& $Action} catch {$didThrow=$true}
    Assert-Build05Case $didThrow $Label
}
if (!(Get-Command Build-StockRclone -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-05 build facade missing.' }
if (!$IsWindows) { throw 'BLOCKED: actual Windows fixture environment required.' }
$parentPath=[Environment]::GetEnvironmentVariable('PATH','Process')
$parentGo=[Environment]::GetEnvironmentVariable('GOOS','Process')
$tempRoot=Resolve-Build01Root -Root ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()))
$fixture=New-Workspace -Root (Join-Path $tempRoot ('ggdp-build05-fixture-'+[guid]::NewGuid().ToString('N')))
if (!(Test-Build05ApprovedLab)) {
    $blocked=Build-StockRclone -Source 'not-approved' -WorkspaceRoot $fixture -LabRoot $fixture -ProtectedRoots @($fixture) -ToolchainRoot $fixture
    Assert-Build05Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and !$blocked.BuildAttempted -and !$blocked.BuildExecuted) 'ordinary PR cannot perform stock build'
}
# A synthetic PE header is used only to exercise metadata parser; never execute
# it or claim it is the actual stock executable.
$fake=Join-Path $fixture 'work/fixture-pe.bin'
$bytes=[byte[]]::new(2048)
$stream=[IO.MemoryStream]::new($bytes,$true)
$writer=[IO.BinaryWriter]::new($stream)
try {
    $writer.Write([uint16]0x5a4d);$stream.Position=0x3c;$writer.Write([uint32]0x80)
    $stream.Position=0x80;$writer.Write([uint32]0x4550);$writer.Write([uint16]0x8664);$writer.Write([uint16]1)
    $stream.Position=0x80+20;$writer.Write([uint16]240);$writer.Write([uint16]0x0002);$writer.Write([uint16]0x20b)
} finally {$writer.Dispose();$stream.Dispose()}
[IO.File]::WriteAllBytes($fake,$bytes)
$pe=Get-Build05PeIdentity -Path $fake
Assert-Build05Case ($pe.Machine -ceq 'amd64' -and $pe.Format -ceq 'PE32+' -and $pe.Bytes -eq 2048 -and $pe.Sha256 -ceq (Get-Build05FileHash -Path $fake)) 'synthetic PE metadata'
$wrongMachine=[byte[]]$bytes.Clone();$wrongMachine[0x84]=0x4c;$wrongMachine[0x85]=0x01
[IO.File]::WriteAllBytes($fake,$wrongMachine)
Assert-Build05Reject { Get-Build05PeIdentity -Path $fake } 'wrong machine'
$wrongOffset=[byte[]]$bytes.Clone();$wrongOffset[0x3e]=0xff
[IO.File]::WriteAllBytes($fake,$wrongOffset)
Assert-Build05Reject { Get-Build05PeIdentity -Path $fake } 'bad header offset'
$dll=[byte[]]$bytes.Clone();$dll[0x80+23]=0x20
[IO.File]::WriteAllBytes($fake,$dll)
Assert-Build05Reject { Get-Build05PeIdentity -Path $fake } 'DLL refused'
[IO.File]::WriteAllBytes($fake,[byte[]]@(1,2,3))
Assert-Build05Reject { Get-Build05PeIdentity -Path $fake } 'truncated executable refused'
# Internal proof contract fixture only; no publisher authenticity inferred.
$syntheticProof=[pscustomobject]@{Id='SRC-07';Status='PASS';Reason=$null;Version='v1.76.1';Artifact='rclone-v1.76.1.tar.gz';ExpectedHash=('a'*64);HashVerified=$true;PrimaryFingerprint=('A'*40);SourceUrl='https://downloads.rclone.org/v1.76.1/SHA256SUMS';Bytes=42;SignatureHashAlgorithm='8'}
Assert-Build05SignedAsset -Proof $syntheticProof -Tag 'v1.76.1' -Asset 'rclone-v1.76.1.tar.gz' -Digest ('a'*64) -Primary ('A'*40) -Bytes 42
$syntheticProof.HashVerified=$false
Assert-Build05Reject { Assert-Build05SignedAsset -Proof $syntheticProof -Tag 'v1.76.1' -Asset 'rclone-v1.76.1.tar.gz' -Digest ('a'*64) -Primary ('A'*40) -Bytes 42 } 'synthetic unsigned receipt refused'
$tree=Join-Path $fixture 'work/tree-fixture';[void][IO.Directory]::CreateDirectory($tree)
$file=Join-Path $tree 'module.go';[IO.File]::WriteAllText($file,'fixture one')
$before=Get-Build05TreeDigest -Root $tree
$again=Get-Build05TreeDigest -Root $tree
Assert-Build05Case ($before.Sha256 -ceq $again.Sha256 -and $before.Files -eq 1) 'deterministic tree digest'
[IO.File]::WriteAllText($file,'fixture two')
$after=Get-Build05TreeDigest -Root $tree
Assert-Build05Case ($before.Sha256 -cne $after.Sha256) 'content change detected'
$outside=Join-Path $fixture 'work/outside-fixture';[void][IO.Directory]::CreateDirectory($outside)
[IO.File]::WriteAllText((Join-Path $outside 'keep.txt'),'fixture sentinel')
$alias=Join-Path $tree 'junction'
$null=New-Item -ItemType Junction -Path $alias -Target $outside -ErrorAction Stop
Assert-Build05Reject { Get-Build05TreeDigest -Root $tree } 'reparse source member refused'
Assert-Build05Case ([IO.File]::ReadAllText((Join-Path $outside 'keep.txt')) -ceq 'fixture sentinel') 'reparse target untouched'
# Real bounded Windows child, fixed PowerShell only; no Go run/build or network.
$exe=Join-Path $PSHOME 'pwsh.exe'
$private=New-Build05PrivateEnvironment -WorkspaceRoot $fixture -GoExe (Join-Path $PSHOME 'fixture-go.exe')
Assert-Build05Case ($private.Settings.GOTOOLCHAIN -ceq 'local' -and $private.Settings.GOPROXY -ceq 'off' -and $private.Settings.GOSUMDB -ceq 'off' -and $private.Settings.GOENV -ceq 'off' -and $private.Settings.CGO_ENABLED -ceq '0' -and !( $private.Settings.Contains('GITHUB_TOKEN'))) 'allowlisted offline child settings'
function Get-Build05FixtureCommand([string]$Text) {
    return ,([string[]]@('-NoLogo','-NoProfile','-NonInteractive','-EncodedCommand',[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Text))))
}
$normal=Invoke-Build05BoundedChild -Exe $exe -Arguments (Get-Build05FixtureCommand '[Console]::Write("ok");[Console]::Error.Write("fixture-error");exit 7') -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 10 -MaxOutputBytes 1024
Assert-Build05Case ($normal.ExitCode -eq 7 -and $normal.StdOut -ceq 'ok' -and $normal.StdErr -ceq 'fixture-error') 'actual separate streams and exit code'
$observed=$normal.ObservedEnvironment
Assert-Build05Case ($observed.Count -eq 7 -and $observed.GOOS -ceq 'windows' -and $observed.GOARCH -ceq 'amd64' -and $observed.CGO_ENABLED -ceq '0' -and $observed.GOTOOLCHAIN -ceq 'local' -and $observed.GOPROXY -ceq 'off' -and $observed.GOSUMDB -ceq 'off' -and $observed.GOVCS -ceq '*:off' -and !$observed.Contains('PATH')) 'actual child ProcessStartInfo allowlisted telemetry only'
Assert-Build05Reject { Invoke-Build05BoundedChild -Exe $exe -Arguments (Get-Build05FixtureCommand 'Start-Sleep -Seconds 6') -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 1 -MaxOutputBytes 1024 } 'bounded process timeout'
Assert-Build05Reject { Invoke-Build05BoundedChild -Exe $exe -Arguments (Get-Build05FixtureCommand '[Console]::Write("a"*4096)') -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 10 -MaxOutputBytes 1024 } 'bounded stdout'
Assert-Build05Case ([string]::Equals([Environment]::GetEnvironmentVariable('PATH','Process'),$parentPath,[StringComparison]::Ordinal) -and [string]::Equals([Environment]::GetEnvironmentVariable('GOOS','Process'),$parentGo,[StringComparison]::Ordinal)) 'ambient env unchanged'
'FIXTURE BUILD-05 PASS: actual bounded Windows child streams/nonzero/timeout/cap, synthetic PE and receipt rejection, tree digest mutation detection; no stock compile, no Go execution.'
'LIVE SKIP BUILD-05: real stock compile requires separate approved workflow_dispatch at exact reviewed -085 head; ordinary fixture PASS does not satisfy acceptance.'
# All files below test-owned isolated temp workspace. CI VM disposes it.
