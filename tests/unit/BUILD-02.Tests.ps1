#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/build.ps1')
if (!(Get-Command Set-TargetArchitecture -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-02 facade missing.' }
function Assert-Build02Case([bool]$Condition,[string]$Case) { if (!$Condition) { throw "BUILD-02 failed: $Case" } }
function Assert-Build02Reject([scriptblock]$Action,[string]$Case) {
    $didThrow=$false
    try { $null=& $Action } catch { $didThrow=$true }
    Assert-Build02Case $didThrow $Case
}
function Read-Build02ParentState {
    # Never emit actual inherited values, including PATH or other env data.
    $snapshot=[ordered]@{}
    foreach ($envKey in @('GOOS','GOARCH','CGO_ENABLED','PATH','GOTOOLCHAIN','GOENV','GOPROXY','GOFLAGS')) {
        $snapshot[$envKey]=[Environment]::GetEnvironmentVariable($envKey,[EnvironmentVariableTarget]::Process)
    }
    return ,$snapshot
}
function Test-Build02ParentUnchanged([System.Collections.IDictionary]$Before) {
    $after=Read-Build02ParentState
    foreach ($envKey in $Before.Keys) {
        if (![string]::Equals($Before[$envKey],$after[$envKey],[StringComparison]::Ordinal) -or (($null -eq $Before[$envKey]) -ne ($null -eq $after[$envKey]))) { return $false }
    }
    return $true
}
$parentBefore=Read-Build02ParentState
$first=Set-TargetArchitecture -Target 'windows/amd64'
Assert-Build02Case ($first -is [System.Collections.IDictionary] -and $first.Count -eq 3 -and $first.GOOS -ceq 'windows' -and $first.GOARCH -ceq 'amd64' -and $first.CGO_ENABLED -ceq '0') 'exact isolated target map'
$first.GOOS='fixture-mutated'
$fresh=Set-TargetArchitecture -Target 'windows/amd64'
Assert-Build02Case ($fresh.GOOS -ceq 'windows') 'fresh independent map per call'
$childFixture=[Diagnostics.ProcessStartInfo]::new()
$childFixture.UseShellExecute=$false
$childFixture.Environment['GOOS']='fixture-old-os'
$childFixture.Environment['GOARCH']='fixture-old-arch'
$childFixture.Environment['CGO_ENABLED']='1'
$childFixture.Environment['GGDP_BUILD02_SENTINEL']='preserve-fixture-only'
$childBefore=$childFixture.Environment['PATH']
foreach ($badTarget in @('linux/amd64','windows/386','windows/arm64','WINDOWS/AMD64','windows/amd64 ',' windows/amd64','windows/amd64; echo fixture','windows\amd64','','amd64',1,$true,$null)) {
    Assert-Build02Reject { Set-TargetArchitecture -Target $badTarget -ProcessStartInfo $childFixture } 'unsupported/malformed target rejected before child mutation'
    Assert-Build02Case ($childFixture.Environment['GOOS'] -ceq 'fixture-old-os' -and $childFixture.Environment['GOARCH'] -ceq 'fixture-old-arch' -and $childFixture.Environment['CGO_ENABLED'] -ceq '1') 'child state unchanged on target rejection'
}
Assert-Build02Reject { Set-TargetArchitecture -Target @('windows/amd64','linux/amd64') -ProcessStartInfo $childFixture } 'target collection rejected'
Assert-Build02Reject { Set-TargetArchitecture -Target 'windows/amd64' -ProcessStartInfo $null } 'null child object refused'
$shellFixture=[Diagnostics.ProcessStartInfo]::new()
$shellFixture.UseShellExecute=$true
Assert-Build02Reject { Set-TargetArchitecture -Target 'windows/amd64' -ProcessStartInfo $shellFixture } 'shell-start object refused'
$applied=Set-TargetArchitecture -Target 'windows/amd64' -ProcessStartInfo $childFixture
Assert-Build02Case ($childFixture.Environment['GOOS'] -ceq 'windows' -and $childFixture.Environment['GOARCH'] -ceq 'amd64' -and $childFixture.Environment['CGO_ENABLED'] -ceq '0') 'overrides confined to explicit child object'
Assert-Build02Case ($childFixture.Environment['GGDP_BUILD02_SENTINEL'] -ceq 'preserve-fixture-only' -and [string]::Equals($childFixture.Environment['PATH'],$childBefore,[StringComparison]::Ordinal)) 'unrelated child environment untouched'
Assert-Build02Case (Test-Build02ParentUnchanged -Before $parentBefore) 'parent process environment untouched in pure fixture'
'FIXTURE BUILD-02 PASS: exact map, isolated child settings, no global environment writes, malformed target and shell rejection.'

if (!$IsWindows) { throw 'BLOCKED: actual Windows child-process environment evidence required.' }
$profile=Read-BuildProfile
Assert-Build02Case ($profile.Target -ceq 'windows/amd64' -and $profile.GOOS -ceq 'windows' -and $profile.GOARCH -ceq 'amd64' -and $profile.Tag -ceq 'v1.76.1' -and $profile.BuildExecuted -eq $false -and $profile.RuntimeVerified -eq $false) 'actual accepted BUILD-01 pinned profile'
# Confirm approved cgo choice anchored to exact authenticated release
# workflow digest. Pre-review read verified Windows matrix cgo: '0' and
# environment binding. No new network fetch or upstream command.
$proofPath=Join-Path $repo 'reports/src/SRC-09.json'
Assert-Build02Case (Test-PathWithinWorkspace -Path $proofPath -WorkspaceRoot $repo) 'safe reviewed source report path'
$proofItem=Get-Item -LiteralPath $proofPath -Force -ErrorAction Stop
Assert-Build02Case ($proofItem -is [IO.FileInfo] -and $proofItem.Length -gt 0 -and $proofItem.Length -le 1MB -and !($proofItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) 'bounded source report'
$proof=Read-JsonFile -Path $proofPath
$metadata=$proof.actualUpstreamGoMetadata
$workflowSource=@($metadata.Sources | Where-Object { $_.RelativePath -ceq '.github/workflows/build.yml' })
$workflowHash='f81ce76968b87b77277bcde1fafa4e42689e1516fb8e41ef5aa8c9abb3eeba51'
Assert-Build02Case ($proof.id -ceq 'SRC-09' -and $proof.status -ceq 'PASS' -and $metadata.Status -ceq 'PASS' -and $metadata.Stage -ceq 'complete' -and
    $metadata.Version -ceq $profile.Tag -and $metadata.AuthenticatedDigest -ceq $profile.SourceArchiveSha256 -and $workflowSource.Count -eq 1 -and
    $workflowSource[0].Official -ceq 'https://github.com/rclone/rclone/blob/v1.76.1/.github/workflows/build.yml' -and $workflowSource[0].SHA256 -ceq $workflowHash) 'actual signed-source workflow proof matches accepted pin'

function Invoke-Build02ActualChild {
    param([string]$Target,[switch]$Fail)
    # Fixed local PowerShell executable, fixed literal command, no Go build,
    # module resolver, network and no user code/arguments.
    $exe=Join-Path $PSHOME 'pwsh.exe'
    $exeItem=Get-Item -LiteralPath $exe -Force -ErrorAction Stop
    if ($exeItem -isnot [IO.FileInfo] -or ($exeItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Trusted local PowerShell executable unavailable.' }
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=$exeItem.FullName; $psi.WorkingDirectory=$PSHOME
    $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
    $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
    $scriptText='[pscustomobject]@{GOOS=$env:GOOS;GOARCH=$env:GOARCH;CGO_ENABLED=$env:CGO_ENABLED} | ConvertTo-Json -Compress; exit 0'
    if ($Fail) { $scriptText='[pscustomobject]@{GOOS=$env:GOOS;GOARCH=$env:GOARCH;CGO_ENABLED=$env:CGO_ENABLED} | ConvertTo-Json -Compress; exit 19' }
    foreach ($arg in @('-NoLogo','-NoProfile','-NonInteractive','-EncodedCommand',[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($scriptText)))) { $psi.ArgumentList.Add($arg) }
    $map=Set-TargetArchitecture -Target $Target -ProcessStartInfo $psi
    $process=[Diagnostics.Process]::new()
    try {
        $process.StartInfo=$psi
        if (!$process.Start()) { throw 'Windows child probe did not start.' }
        $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit(10000)) { throw [TimeoutException]::new('Windows child probe timed out.') }
        if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),2000)) { throw 'Child output timeout.' }
        $raw=$stdout.GetAwaiter().GetResult()
        if ($raw.Length -gt 512 -or $stderr.GetAwaiter().GetResult().Length -ne 0) { throw 'Unexpected child probe output.' }
        $observed=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
        return [pscustomobject]@{ExitCode=$process.ExitCode; GOOS=$observed.GOOS; GOARCH=$observed.GOARCH; CGO_ENABLED=$observed.CGO_ENABLED}
    } finally {
        try { if (!$process.HasExited) { $process.Kill($true) } } catch {}
        $process.Dispose()
        # Discard this child-only object; nothing changed in parent scope.
    }
}
$actual=Invoke-Build02ActualChild -Target $profile.Target
Assert-Build02Case ($actual.ExitCode -eq 0 -and $actual.GOOS -ceq 'windows' -and $actual.GOARCH -ceq 'amd64' -and $actual.CGO_ENABLED -ceq '0') 'actual Windows child received intended build settings'
Assert-Build02Case (Test-Build02ParentUnchanged -Before $parentBefore) 'parent unchanged after normal child exit'
$failure=Invoke-Build02ActualChild -Target $profile.Target -Fail
Assert-Build02Case ($failure.ExitCode -eq 19 -and $failure.GOOS -ceq 'windows' -and $failure.GOARCH -ceq 'amd64' -and $failure.CGO_ENABLED -ceq '0') 'actual controlled child failure sees same isolated settings'
$unchanged=Test-Build02ParentUnchanged -Before $parentBefore
Assert-Build02Case $unchanged 'parent unchanged after controlled child failure'
[pscustomobject]@{Id='BUILD-02';Status='PASS';Tag=$profile.Tag;Target=$profile.Target;GOOS=$actual.GOOS;GOARCH=$actual.GOARCH;CGO_ENABLED=$actual.CGO_ENABLED;ChildExitCode=$actual.ExitCode;FailureChildExitCode=$failure.ExitCode;ParentEnvironmentUnchanged=$unchanged;ChildScopeOnly=$true;UpstreamWorkflowSha256=$workflowHash;SourceArchiveSha256=$profile.SourceArchiveSha256;BuildExecuted=$false;GoExecuted=$false;RuntimeMountVerified=$false} | ConvertTo-Json -Compress
'ACTUAL BUILD-02 PASS: Windows child environment inherits exact pinned architecture isolation; no Go execution, build, download or permanent environment changes.'
