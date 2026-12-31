#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/package.ps1')
function Assert-Pkg03Test([bool]$Condition,[string]$Code){if(-not $Condition){throw ('PKG-03 pure review fixture: '+$Code)}}
$rows=@(Get-Pkg03RuntimeReviewAnchors)
$paths=[string[]]@($rows|ForEach-Object {$_.RelativePath})
Assert-Pkg03Test ($rows.Count -eq 24 -and @($rows|Where-Object {$_.CopyEligible}).Count -eq 0) 'all review-only anchors'
$absent=@($rows|Where-Object {$_.HistoricalState -ceq 'AbsentInHistoricalTree'})
Assert-Pkg03Test ($absent.Count -eq 5 -and @($absent|Where-Object {$null -ne $_.HistoricalGitBlob}).Count -eq 0) 'absent issue paths are not claimed present'
Assert-Pkg03Test (@($rows|Where-Object {$null -ne $_.HistoricalGitBlob -and $_.HistoricalGitBlob -cnotmatch '\A[0-9a-f]{40}\z'}).Count -eq 0) 'existing historical blob shape'
$expected=[string[]]$paths.Clone();[Array]::Sort($expected,[StringComparer]::Ordinal)
for($i=0;$i -lt $paths.Length;$i++){Assert-Pkg03Test ([string]::Equals($paths[$i],$expected[$i],[StringComparison]::Ordinal)) 'deterministic ordinal review anchors'}
$json=ConvertTo-Json -InputObject $paths -Compress
$result=Copy-RuntimeScripts -CandidatePathsJson $json
Assert-Pkg03Test ($result.Status -ceq 'BLOCKED' -and $result.PackageAcceptance -ceq 'BLOCKED' -and $result.ReviewListValidated -and $result.Reason -ceq 'RuntimeDependencyClosureNotAccepted' -and
    -not $result.FinalCopyManifestReady -and -not $result.UserEntryPointsVerified -and $result.CopiedCount -eq 0 -and $result.NoInputFileRead -and $result.NoWrite -and $result.NoRuntimeScriptInvocation -and $result.NoConfigCacheSecretAccess) 'exact draft not copy approval'
$reverse=[string[]]$paths.Clone();[Array]::Reverse($reverse)
$second=Copy-RuntimeScripts -CandidatePathsJson (ConvertTo-Json -InputObject $reverse -Compress)
Assert-Pkg03Test ($second.ReviewListValidated -and (ConvertTo-Json -InputObject $result -Depth 8 -Compress) -ceq (ConvertTo-Json -InputObject $second -Depth 8 -Compress)) 'same deterministic review result, independent list order'
foreach($badPath in @('scripts/../mount.ps1','C:\synthetic\mount.ps1','scripts\mount.ps1','scripts/mount.ps1:stream','scripts/Mount.ps1',
    ('scripts/mount.ps1'+[char]0),('scripts/mount.ps1'+[char]0x200B),'scripts/config.conf','scripts/cache.ps1','scripts/rclone.exe','scripts/test.ps1','scripts/component-loader.ps1 ')){
    $bad=[string[]]$paths.Clone();$bad[0]=$badPath
    $badResult=Copy-RuntimeScripts -CandidatePathsJson (ConvertTo-Json -InputObject $bad -Compress)
    Assert-Pkg03Test (-not $badResult.ReviewListValidated -and $badResult.Status -ceq 'BLOCKED' -and $badResult.CopiedCount -eq 0 -and -not (ConvertTo-Json -InputObject $badResult -Depth 8 -Compress).Contains($badPath,[StringComparison]::Ordinal)) 'malformed path not admitted or echoed'
}
$duplicate=[string[]]$paths.Clone();$duplicate[0]=$duplicate[1]
$cases=@(
    (ConvertTo-Json -InputObject $duplicate -Compress),
    (ConvertTo-Json -InputObject @($paths[0..($paths.Length-2)]) -Compress),
    (ConvertTo-Json -InputObject @($paths+@('scripts/extra.ps1')) -Compress),
    ('['+('0,'*30)+'0]'),
    '{"path":"scripts/mount.ps1"}',
    'not json',
    (' '*8193)
)
foreach($raw in $cases){Assert-Pkg03Test (-not (Copy-RuntimeScripts -CandidatePathsJson $raw).ReviewListValidated) 'duplicate/missing/extra/type/invalid/bounded refusal'}
Assert-Pkg03Test (-not (Copy-RuntimeScripts).ReviewListValidated) 'no input safe refusal'
Assert-Pkg03Test (-not (Copy-RuntimeScripts -CandidatePathsJson ([ordered]@{Paths=$paths})).ReviewListValidated) 'nonstring input refused'
Write-Host 'PKG-03 ACTUAL BLOCKED FIXTURE GATE: pure historical runtime review anchors, exact list validation and forbidden-path refusal; no script copied or run, no real package.'
