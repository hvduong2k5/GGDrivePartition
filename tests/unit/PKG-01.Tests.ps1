#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/package.ps1')
if (-not $IsWindows) { throw 'BLOCKED: PKG-01 requires verified local Windows fixture lab.' }
function Assert([bool]$Condition) { if (-not $Condition) { throw 'PKG-01 assertion failed.' } }
function Assert-Throws([scriptblock]$Action,[string]$ExpectedMessage='') {
    try { $null=& $Action } catch { if ($ExpectedMessage -ne '' -and $_.Exception.Message -cne $ExpectedMessage) { throw }; return }
    throw 'Expected terminating package staging refusal.'
}
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp PKG01 '+[Guid]::NewGuid().ToString('N')))).FullName
try {
    $lab=[IO.Directory]::CreateDirectory((Join-Path $fixture 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'untouched.txt'
    [IO.File]::WriteAllText($sentinel,'protected synthetic fixture unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $staging=Join-Path $workspace 'dist/staging'
    Assert (-not [IO.Directory]::Exists($staging))
    foreach ($bad in @('v1.76.1-beta','v01.76.1','v1.76.2','../v1.76.1','v1.76.1:stream')) {
        Assert-Throws { New-PackageStagingDirectory -Version $bad -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) }
    }
    Assert-Throws { New-PackageStagingDirectory -Version 'v1.76.1' -Profile stock -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) }
    Assert-Throws { New-PackageStagingDirectory -Version 'v1.76.1' -Profile Plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) }
    foreach ($badRoot in @('\\invalid-ggdp-host\fixture',($workspace+'\..'),($workspace+':stream'),([IO.Path]::GetPathRoot($workspace)),($workspace+'\PROGRA~1'))) {
        Assert-Throws { New-PackageStagingDirectory -Version 'v1.76.1' -Profile plus -WorkspaceRoot $badRoot -LabRoot $lab -ProtectedRoots @($protected) }
    }
    Assert-Throws { New-PackageStagingDirectory -Version 'v1.76.1' -Profile plus -WorkspaceRoot $workspace -LabRoot $fixture -ProtectedRoots @($protected) }
    Assert (-not [IO.Directory]::Exists($staging))
    Write-Output 'PASS: wrong/unreviewed tag, stock/case profile, UNC/traversal/ADS/short alias/volume root and protected overlap all refused before staging mutation.'

    $first=New-PackageStagingDirectory -Version 'v1.76.1' -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    Assert ($first.Id -ceq 'PKG-01' -and $first.Status -ceq 'PASS' -and $first.Profile -ceq 'plus' -and $first.Tag -ceq 'v1.76.1' -and
        $first.StagingId -cmatch '\A[0-9a-f]{32}\z' -and $first.RelativePath -ceq ('dist/staging/v1.76.1/plus/'+$first.StagingId) -and
        $first.Path -ceq $first.StagingPath -and $first.WorkspaceRoot -ceq $workspace -and $first.ManifestGitBlob -ceq 'f882e121b24aac55d383a33e5586a6ad63389316' -and
        $first.Artifact -ceq 'dist/rclone-lite-plus.exe' -and $first.ArtifactBytes -eq 26883584 -and $first.CreatedEmpty -and $first.NoOverwrite -and $first.NoDelete -and $first.NoPackagePublished -and $first.NoExecutableRun)
    Assert (@(Get-ChildItem -LiteralPath $first.Path -Force).Count -eq 0)
    $oldPackage=Join-Path $first.Path 'prior-package-fixture.txt'
    [IO.File]::WriteAllText($oldPackage,'prior staging bytes preserved')
    $before=Get-Sha256 -Path $oldPackage
    $second=New-PackageStagingDirectory -Tag 'v1.76.1' -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    Assert ($second.Status -ceq 'PASS' -and $second.StagingId -cne $first.StagingId -and $second.Path -cne $first.Path -and $second.CreatedEmpty)
    Assert (@(Get-ChildItem -LiteralPath $second.Path -Force).Count -eq 0)
    Assert ((Get-Sha256 -Path $oldPackage) -ceq $before)
    Write-Output ('ACTUAL PKG-01 FIRST: '+(ConvertTo-Json -InputObject ([ordered]@{Id=$first.Id;status=$first.Status;tag=$first.Tag;profile=$first.Profile;relativePath=$first.RelativePath;uuid=$first.StagingId;manifestSha256=$first.ManifestSha256;artifact=$first.Artifact;emptyAtCreation=$first.CreatedEmpty}) -Compress))
    Write-Output ('ACTUAL PKG-01 SECOND: '+(ConvertTo-Json -InputObject ([ordered]@{Id=$second.Id;status=$second.Status;tag=$second.Tag;profile=$second.Profile;relativePath=$second.RelativePath;uuid=$second.StagingId;empty=$second.CreatedEmpty;priorBytesPreserved=$true}) -Compress))
    Write-Output 'PASS: two actual fresh UUID paths, prior staging file and hash preserved.'

    # Collision native guard independently refuses existing UUID; no
    # overwrite/delete/rename and no data read from protected root.
    $native=Get-Pkg01NativeDirectoryType
    Assert-Throws { $native::CreateNew($first.Path) }
    $tagDir=[IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($first.Path))
    $plusDir=[IO.Path]::GetDirectoryName($first.Path)
    Assert-Throws { New-Pkg01ExclusiveChild -Parent $plusDir -Name $first.StagingId -WorkspaceRoot $workspace -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10 } 'Existing staging child cannot be reused as fresh.'
    Assert ((Get-Sha256 -Path $oldPackage) -ceq $before)
    # Case alias and actual junction fixtures tested in exact selected tag parent.
    $caseDir=[IO.Directory]::CreateDirectory((Join-Path $tagDir 'CORE')).FullName
    try { Assert-Throws { Find-Pkg01ExactChildDirectory -Parent $tagDir -Name 'core' -WorkspaceRoot $workspace -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10 } 'Ambiguous or case-aliased staging child.' }
    finally { [IO.Directory]::Delete($caseDir,$false) }
    $junction=Join-Path $tagDir 'core'
    [void](New-Item -ItemType Junction -Path $junction -Target $protected -ErrorAction Stop)
    try {
        Assert-Throws { New-Pkg01ExclusiveChild -Parent $tagDir -Name 'core' -WorkspaceRoot $workspace -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10 } 'Unsafe staging child path.'
        Assert ([IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture unchanged')
    } finally { [IO.Directory]::Delete($junction,$false) }
    $wrongKind=Join-Path $tagDir 'core'
    [IO.File]::WriteAllText($wrongKind,'not a directory')
    try { Assert-Throws { Find-Pkg01ExactChildDirectory -Parent $tagDir -Name 'core' -WorkspaceRoot $workspace -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10 } 'Workspace path cannot be a file.' }
    finally { [IO.File]::Delete($wrongKind) }
    Write-Output 'PASS: existing UUID, case alias, actual junction and wrong entry kind refused; earlier staging bytes and protected fixture unchanged.'

    $core=New-PackageStagingDirectory -Version 'v1.76.1' -Profile core -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    Assert ($core.Status -ceq 'PASS' -and $core.RelativePath -ceq ('dist/staging/v1.76.1/core/'+$core.StagingId) -and
        $core.Artifact -ceq 'dist/rclone-lite-core.exe' -and $core.ArtifactBytes -eq 26610688 -and $core.CreatedEmpty)
    Assert (@(Get-ChildItem -LiteralPath $core.Path -Force).Count -eq 0)
    Assert ((Get-Sha256 -Path $oldPackage) -ceq $before -and [IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture unchanged')
    Write-Output ('ACTUAL PKG-01 CORE: '+(ConvertTo-Json -InputObject ([ordered]@{Id=$core.Id;status=$core.Status;tag=$core.Tag;profile=$core.Profile;relativePath=$core.RelativePath;uuid=$core.StagingId;empty=$core.CreatedEmpty;protectedSentinelUnchanged=$true;noPackagePublished=$core.NoPackagePublished;noExecutableRun=$core.NoExecutableRun}) -Compress))
    Write-Output 'ACTUAL PKG-01 PASS: isolated Core/Plus UUID staging directories physically created and empty; prior staging hash and protected sentinel unchanged; no package/EXE copy/release/install.'
} finally { [IO.Directory]::Delete($fixture,$true) }
