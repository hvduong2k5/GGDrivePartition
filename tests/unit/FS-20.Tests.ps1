#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/integration/run.ps1')
function Assert-Fs20Unit([bool]$Condition,[string]$Label){if(-not $Condition){throw "FS-20 assertion failed: $Label"}}
$denied=$false
try {$null=Test-ConcurrentReaders} catch {$denied=$true}
Assert-Fs20Unit $denied 'explicit fixture opt-in'
if (-not $IsWindows -or
    -not [string]::Equals($env:GITHUB_ACTIONS,'true',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:RUNNER_ENVIRONMENT,'github-hosted',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:RUNNER_OS,'Windows',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_REPOSITORY,'hvduong2k5/GGDrivePartition',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_EVENT_NAME,'pull_request',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_BASE_REF,'main',[StringComparison]::Ordinal) -or
    $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-152(?:-[0-9]{3})*\z') {
    Write-Host 'FS-20 LOCAL SKIP: exact owning hosted synthetic pull request required'; return
}
$readerType=Get-Fs20ReaderType
$wrong=[IO.Path]::Combine([IO.Path]::GetTempPath(),'ggdp-fs20-wrong-'+[Guid]::NewGuid().ToString('N'),'fixture.bin')
$wrongRefused=$false
try { $null=$readerType::ReadFour($wrong,1000) } catch {
    if ($_.Exception.ToString() -notmatch 'Exact owned fixture path required') { throw 'Wrong-path refusal did not reach lexical native gate.' }
    $wrongRefused=$true
}
Assert-Fs20Unit $wrongRefused 'native lexical wrong-path refusal without metadata'
$result=Test-ConcurrentReaders -FixtureOnly -TimeoutSeconds 45
Assert-Fs20Unit ($result.Status -ceq 'BLOCKED' -and $result.LocalPortion -ceq 'PASS' -and $result.ReaderCount -eq 4) 'local portion only'
Assert-Fs20Unit ($result.AllFourHandlesOpenConcurrently -and $result.WorkersJoined -and $result.SeparateReadResults -and $result.SameFileIdentity) 'independent handles and joins'
Assert-Fs20Unit ($result.SourceUnchanged -and $result.ProtectedSentinelUnchanged -and $result.NoDelete -and -not $result.RuntimeVerified -and -not $result.MountRuntimeVerified -and -not $result.RemoteUploadVerified -and -not $result.IndependentRemoteReadbackVerified) 'scope'
$expected='4a3723bd34dbdcf2357046ec7960c3abb5cb95721d554c3fa612de92f2d39078'
$ranges=@('3c5e81b4','0c5ec68e','04a3406c','97d63cfb')
for($n=0;$n -lt 4;$n++){
 $r=$result.Readers[$n]
 Assert-Fs20Unit ($r.Reader -eq $n -and $r.Bytes -eq 16 -and $r.Offset -eq $n*4 -and $r.SHA256 -ceq $expected -and $r.RangeHex -ceq $ranges[$n]) 'actual per-reader comparison'
}
Write-Host ('ACTUAL FS-20 LOCAL RESULT '+($result|ConvertTo-Json -Compress -Depth 5))
