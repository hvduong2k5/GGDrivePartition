#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/build.ps1')
if (-not (Get-Command Get-BuildDependencyReport -CommandType Function -ErrorAction SilentlyContinue)) { throw 'Build facade missing Get-BuildDependencyReport.' }
function Assert-Build11([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "BUILD-11 case failed: $Label" } }
function Expect-Build11Refusal([scriptblock]$Action) {
    $refused=$false;try {$null=& $Action} catch {$refused=$true}
    Assert-Build11 $refused 'invalid dependency/evidence fixture refused'
}
$lf=[string][char]10;$nul=[string][char]0
$fixture='archive/zip'+$lf+'github.com/rclone/rclone/backend/crypt'+$lf+'github.com/rclone/rclone/backend/crypt/pkcs7'+$lf+'github.com/rclone/rclone/backend/drive'+$lf
$packages=ConvertTo-Build11PackageList -Text $fixture -ExpectedCount 4
Assert-Build11 ($packages.Count -eq 4 -and $packages[1] -ceq 'github.com/rclone/rclone/backend/crypt') 'exact ordinal LF graph fixture'
foreach ($bad in @(
    $fixture.Replace('archive/zip','archive/z'+$nul+'ip'),
    $fixture.Replace($lf,[string]([char]13)+$lf),
    $fixture.Replace('archive/zip'+$lf,('archive/zip'+$lf+'archive/zip'+$lf)),
    $fixture.Replace('github.com/rclone/rclone/backend/drive','github.com/rclone/rclone/backend/crypt'),
    $fixture.Replace('github.com/rclone/rclone/backend/drive','github.com/rclone/rclone/backend/Crypt'),
    $fixture.Replace('archive/zip','Archive/zip'+$lf+'archive/zip'),
    ('github.com/rclone/rclone/backend/drive'+$lf+'archive/zip'+$lf),
    $fixture.Replace('archive/zip','archive/../zip'),
    $fixture.TrimEnd([char]10)
)) { Expect-Build11Refusal { ConvertTo-Build11PackageList -Text $bad -ExpectedCount 4 } }
Expect-Build11Refusal { ConvertTo-Build11PackageList -Text $fixture -ExpectedCount 5 }
$groups=Get-Build11ProviderGroups -Packages $packages -Explicit @('drive') -StockProviderRoots @('drive','crypt')
Assert-Build11 ((Test-Build11ExactList -Actual $groups.NonSelectedProviderPackages -Expected @('github.com/rclone/rclone/backend/crypt','github.com/rclone/rclone/backend/crypt/pkcs7')) -and
    (Test-Build11ExactList -Actual $groups.SelectedProviderPackages -Expected @('github.com/rclone/rclone/backend/drive'))) 'transitive provider packages are not explicit registry selection'
$tree=[pscustomobject]@{Sha256=('a'*64);Files=100;Directories=10;Bytes=200}
Assert-Build11TreeBinding -Tree $tree -Expected $tree
foreach ($badTree in @(
    [pscustomobject]@{Sha256=('b'*64);Files=100;Directories=10;Bytes=200},
    [pscustomobject]@{Sha256=('a'*64)+$nul;Files=100;Directories=10;Bytes=200},
    [pscustomobject]@{Sha256=('a'*64);Files=101;Directories=10;Bytes=200},
    [pscustomobject]@{Sha256=('a'*64);Files=100;Directories=10;Bytes=201}
)) { Expect-Build11Refusal { Assert-Build11TreeBinding -Tree $badTree -Expected $tree } }
Expect-Build11Refusal { Assert-Build11ExactFields -Record ([pscustomobject]@{Profile='core'+$nul}) -Expected ([ordered]@{Profile='core'}) }
Expect-Build11Refusal { Assert-Build11ExactFields -Record ([pscustomobject]@{Flag=1}) -Expected ([ordered]@{Flag=$true}) }
Expect-Build11Refusal { Read-Build11PinnedFile -RelativePath 'reports/deps/../deps/core.txt' }
Expect-Build11Refusal { Read-Build11PinnedFile -RelativePath ('reports/deps/core.txt'+$nul) }
$pinTable=Get-Build11Pins
Assert-Build11 ($pinTable.Count -eq 17 -and @($pinTable.Values | Where-Object {$_.Blob -cnotmatch '\A[0-9a-f]{40}\z' -or $_.SHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or $_.Bytes+$_.Newlines -gt 65536}).Count -eq 0) 'reviewed pinned file bounds'
# Exact fixture checked canonical bytes and complete checkout conversion;
# malformed/mixed endings or hash mismatch are not a fallback.
$sample=[Text.Encoding]::ASCII.GetBytes("a"+$lf+"b"+$lf)
$sha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($sample)).ToLowerInvariant()
$blob=Get-Patch10GitBlobIdentity -Bytes $sample
$crlf=[Text.Encoding]::ASCII.GetBytes("a"+[char]13+$lf+"b"+[char]13+$lf)
$canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $crlf -ExpectedBytes 4 -Newlines 2 -ExpectedBlob $blob -ExpectedSHA256 $sha -Kind 'fixture'
Assert-Build11 ([Convert]::ToBase64String($sample) -ceq [Convert]::ToBase64String($canonical)) 'explicit exact full CRLF checkout canonical proof'
$mixed=[Text.Encoding]::ASCII.GetBytes("a"+[char]13+$lf+"b"+$lf)
Expect-Build11Refusal { ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $mixed -ExpectedBytes 4 -Newlines 2 -ExpectedBlob $blob -ExpectedSHA256 $sha -Kind 'fixture' }
Expect-Build11Refusal { ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $sample -ExpectedBytes 4 -Newlines 2 -ExpectedBlob $blob -ExpectedSHA256 ('0'*64) -Kind 'fixture' }
Write-Output 'FIXTURE BUILD-11 PASS: strict canonical graph/order/duplicate/NUL/CRLF/unsafe path, tracked pin, exact source-tree mismatch, selected vs transitive provider separation; no actual accepted list claim from fixtures.'
$branch=$env:GITHUB_HEAD_REF
$batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-091(?:-|\z)'
if ($Live -or $batchLive) {
    $result=Get-BuildDependencyReport -IncludePackages
    Write-Output ("ACTUAL BUILD-11 CHECKS: status={0}; stage={1}; profileCount={2}" -f $result.Status,$result.Stage,$result.ProfileCount)
    Assert-Build11 ($result.Status -ceq 'PASS' -and $result.Stage -ceq 'complete' -and $result.ProfileCount -eq 3 -and $result.SourceTreesMatched -and $result.ActualAcceptedDependencyLists -and
        -not $result.PublicFunctionEquivalenceVerified -and -not $result.PublicBackendRegistrationVerified -and -not $result.RuntimeVerified -and -not $result.NewGoExecution -and -not $result.NewBuild -and $result.NoWrites) 'actual ordinary read-only accepted build/list evidence'
    $counts=@(1657,685,691);$names=@('stock','core','plus')
    $treeHashes=@('c7fceab9fb1f44322f745e941892e7f55177a76ef4d2b87109fe8b028a0bd1e5','6a102a437f09592f740afa49c518eec77761764a962262905f89133cb1f92627','c3f111618ec3f6a5f9ef0a7d5f5f61deaca457adf855df6672fa632dbccdd436')
    for ($i=0;$i -lt 3;$i++) {
        $row=$result.Profiles[$i]
        $pin=$pinTable[$row.DependencyFile]
        Assert-Build11 ($row.Profile -ceq $names[$i] -and $row.PackageCount -eq $counts[$i] -and $row.Packages.Count -eq $counts[$i] -and
            $row.DependencyGitBlob -ceq $pin.Blob -and $row.DependencySHA256 -ceq $pin.SHA256 -and $row.DependencyBytes -eq $pin.Bytes -and
            $row.SourceTreeSHA256 -ceq $treeHashes[$i] -and $row.ActualBuildAndListTreesMatch -and -not $row.PublicRegistrationVerified -and -not $row.RuntimeVerified) 'actual per-profile exact graph and matching independently compiled tree'
        $again=Read-Build11PinnedFile -RelativePath $row.DependencyFile
        Assert-Build11 ($again.SHA256 -ceq $row.DependencySHA256 -and $again.CheckoutSHA256 -ceq $row.CheckoutSHA256) 'actual tracked dependency file unchanged'
    }
    Assert-Build11 ($result.Comparison.CoreSubsetPlus -and $result.Comparison.PlusSubsetStock -and $result.Comparison.RemovedFromStockCore -eq 972 -and
        $result.Comparison.RemovedFromStockPlus -eq 966 -and $result.Comparison.AddedPlusVsCore -eq 6 -and $result.Comparison.PackageGraphIsNotPublicFunctionList -and
        (Test-Build11ExactList -Actual $result.Profiles[1].ExplicitBackendModules -Expected @('drive','local')) -and
        (Test-Build11ExactList -Actual $result.Profiles[1].NonSelectedProviderPackages -Expected @('github.com/rclone/rclone/backend/crypt','github.com/rclone/rclone/backend/crypt/pkcs7'))) 'actual exact graph distinction, transitive crypt despite no explicit selection'
    $summary=[ordered]@{Id=$result.Id;Status=$result.Status;Stage=$result.Stage;ProfileCount=$result.ProfileCount;Profiles=@($result.Profiles | Select-Object * -ExcludeProperty Packages);Comparison=$result.Comparison
        SourceTreesMatched=$true;ActualAcceptedDependencyLists=$true;PublicFunctionEquivalenceVerified=$false;PublicBackendRegistrationVerified=$false;RuntimeVerified=$false;NewGoExecution=$false;NewBuild=$false;NoWrites=$true}
    Write-Output ('ACTUAL BUILD-11 PASS: '+(ConvertTo-Json -InputObject $summary -Depth 15 -Compress))
} else { Write-Output 'LIVE SKIP: actual pinned build/dependency data read-only acceptance requires -Live or owning branch -091.' }
Write-Output 'PASS BUILD-11: actual accepted dependency report binding and provider distinction; no new Go execution/build.'
