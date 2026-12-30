#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/fetch.ps1')
if (!(Get-Command Test-PinnedToolchain -CommandType Function -ErrorAction SilentlyContinue)) { throw 'Fetch facade missing Test-PinnedToolchain.' }

function Assert-Src10Case([bool]$Condition,[string]$Case) { if (!$Condition) { throw "SRC-10 fixture failed: $Case" } }
function Assert-Src10Reject([scriptblock]$Action,[string]$Case) {
    $didThrow=$false; try {$null=& $Action} catch {$didThrow=$true}
    Assert-Src10Case $didThrow $Case
}
# Pure fixture checks do not claim that this runner has the version installed.
$required='1.26.0'; $pin='1.27.5'
$matching=Compare-Src10PinnedVersion -RequiredVersion $required -PinnedVersion $pin -VersionOutput 'go version go1.27.5 windows/amd64'
Assert-Src10Case ($matching.MatchesPin -and $matching.ActualVersion -ceq $pin -and $matching.Platform -ceq 'windows/amd64') 'exact pinned version'
$tooOld=Compare-Src10PinnedVersion -RequiredVersion $required -PinnedVersion $pin -VersionOutput 'go version go1.25.9 windows/amd64'
Assert-Src10Case (!$tooOld.MatchesPin -and $tooOld.ActualVersion -ceq '1.25.9' -and $tooOld.Reason -match 'minimum') 'below minimum'
foreach ($other in @('1.26.12','1.27.4','1.27.6','1.28.0')) {
    $mismatch=Compare-Src10PinnedVersion -RequiredVersion $required -PinnedVersion $pin -VersionOutput "go version go$other windows/amd64"
    Assert-Src10Case (!$mismatch.MatchesPin -and $mismatch.ActualVersion -ceq $other -and $mismatch.Reason -match 'exactly') 'different version even if minimum met'
}
foreach ($bad in @('go version go1.27rc1 windows/amd64','go version devel windows/amd64','go version go1.27 windows/amd64','go version go01.27.5 windows/amd64','go version go1.27.5 linux/amd64','go version go1.27.5 windows/amd64 extra',('junk'+[char]10+'go version go1.27.5 windows/amd64'))) {
    Assert-Src10Case (!(Compare-Src10PinnedVersion -RequiredVersion $required -PinnedVersion $pin -VersionOutput $bad).MatchesPin) 'malformed, prerelease or non-Windows probe'
}
Assert-Src10Case (!(Compare-Src10PinnedVersion -RequiredVersion '1.28.0' -PinnedVersion $pin -VersionOutput 'go version go1.27.5 windows/amd64').MatchesPin) 'pin below module minimum'
Assert-Src10Case (!(Compare-Src10PinnedVersion -RequiredVersion 'invalid' -PinnedVersion $pin -VersionOutput 'go version go1.27.5 windows/amd64').MatchesPin) 'invalid minimum'
Assert-Src10Case (!(Compare-Src10PinnedVersion -RequiredVersion $required -PinnedVersion 'latest' -VersionOutput 'go version go1.27.5 windows/amd64').MatchesPin) 'dynamic pin forbidden'

$parentToolchain=$env:GOTOOLCHAIN; $parentProxy=$env:GOPROXY; $parentGoenv=$env:GOENV
$probeSettings=Get-Src10VersionProbeSettings
Assert-Src10Case ($probeSettings.GOTOOLCHAIN -ceq 'local' -and $probeSettings.GOPROXY -ceq 'off' -and $probeSettings.GOSUMDB -ceq 'off' -and $probeSettings.GOENV -ceq 'off') 'version probe environment disables switching/download'
# Receipt below is explicitly synthetic. Only validate the future build
# environment helper; no file or Go executable is invoked using this receipt.
$fixtureReceipt=[pscustomobject]@{Id='SRC-10';Status='PASS';CanBuild=$true;ProbeToolchain='local';Executable='C:\synthetic\go.exe';RequiredVersion=$required;PinnedVersion=$pin;ActualVersion=$pin;Platform='windows/amd64'}
$buildEnv=Get-PinnedToolchainEnvironment -Receipt $fixtureReceipt
Assert-Src10Case ($buildEnv.GOTOOLCHAIN -ceq 'local' -and $buildEnv.GOENV -ceq 'off' -and $buildEnv.GOTELEMETRY -ceq 'off') 'future build child process settings'
$fixtureReceipt.ActualVersion='1.26.12'
Assert-Src10Reject { Get-PinnedToolchainEnvironment -Receipt $fixtureReceipt } 'mismatched synthetic receipt refuses build environment'
$blockedReceipt=[pscustomobject]@{Id='SRC-10';Status='BLOCKED'}
Assert-Src10Reject { Get-PinnedToolchainEnvironment -Receipt $blockedReceipt } 'BLOCKED receipt refuses build'
Assert-Src10Case ($env:GOTOOLCHAIN -ceq $parentToolchain -and $env:GOPROXY -ceq $parentProxy -and $env:GOENV -ceq $parentGoenv) 'parent process Go environment unchanged'
'FIXTURE SRC-10 PASS: exact/minimum comparison, higher/lower mismatch, malformed output and fail-closed process-local build environment.'

if ($Live) {
    # Require the committed, accepted SRC09 evidence from main. The coordinator
    # separately checks issue #53 closed before publishing/running this task.
    $receiptPath=Join-Path $repo 'reports/src/SRC-09.json'
    $file=Get-Item -LiteralPath $receiptPath -Force -ErrorAction Stop
    if ($file -isnot [IO.FileInfo] -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -lt 1 -or $file.Length -gt 1MB) {
        throw 'BLOCKED: accepted bounded SRC-09 evidence missing.'
    }
    $report=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file.FullName)) -ErrorAction Stop
    if ($report.id -cne 'SRC-09' -or $report.status -cne 'PASS') { throw 'BLOCKED: SRC-09 evidence not PASS.' }
    $source=$report.actualUpstreamGoMetadata
    if ($source.Id -cne 'SRC-09' -or $source.Status -cne 'PASS' -or $source.Stage -cne 'complete' -or $source.Version -cne 'v1.76.1' -or
        $source.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z' -or $source.RequiredGoVersion -cne $required -or $source.PinnedGoVersion -cne $pin) {
        throw 'BLOCKED: accepted SRC-09 actual upstream pin metadata mismatch.'
    }
    $actualResult=Test-PinnedToolchain -RequiredVersion $source.RequiredGoVersion -PinnedVersion $source.PinnedGoVersion -TimeoutSeconds 8
    $parentUnchanged=($env:GOTOOLCHAIN -ceq $parentToolchain -and $env:GOPROXY -ceq $parentProxy -and $env:GOENV -ceq $parentGoenv)
    [pscustomobject]@{Id='SRC-10';Status=$actualResult.Status;Command=$actualResult.Command;Version=$source.Version;AuthenticatedDigest=$source.AuthenticatedDigest;RequiredVersion=$actualResult.RequiredVersion;PinnedVersion=$actualResult.PinnedVersion;ActualVersion=$actualResult.ActualVersion;Platform=$actualResult.Platform;ProbeToolchain=$actualResult.ProbeToolchain;CanBuild=$actualResult.CanBuild;ParentEnvironmentUnchanged=$parentUnchanged;Reason=$actualResult.Reason} | ConvertTo-Json -Compress
    Assert-Src10Case $parentUnchanged 'actual probe does not modify parent environment'
    if ($actualResult.Status -cne 'PASS' -or !$actualResult.CanBuild -or $actualResult.ActualVersion -cne $pin) {
        Assert-Src10Reject { Get-PinnedToolchainEnvironment -Receipt $actualResult } 'actual mismatch prevents build'
        throw 'BLOCKED: actual Windows Go is not the exact accepted pin; no automatic fallback or build attempted.'
    }
    $actualBuildSettings=Get-PinnedToolchainEnvironment -Receipt $actualResult
    Assert-Src10Case ($actualBuildSettings.GOTOOLCHAIN -ceq 'local' -and $actualBuildSettings.GOENV -ceq 'off') 'verified pin permits local-only child configuration'
    'ACTUAL SRC-10 PASS: bundled Windows Go exact accepted pin; no build, automatic download or installation by the version probe.'
} else { 'LIVE SKIP SRC-10: requires explicit -Live from the approved manual disposable Go lab; fixtures are not actual toolchain acceptance.' }
