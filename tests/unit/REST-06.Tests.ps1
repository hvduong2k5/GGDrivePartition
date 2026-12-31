#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/backup-config.ps1')
function Assert-Rest06Unit([bool]$Condition,[string]$Label) { if (-not $Condition) { throw "REST-06 assertion failed: $Label" } }
function Assert-Rest06Throws([scriptblock]$Action,[string]$Label) {
    $refused=$false
    try { $null=& $Action } catch { $refused=$true }
    Assert-Rest06Unit $refused $Label
}
if (-not $IsWindows -or
    -not [string]::Equals($env:GITHUB_ACTIONS,'true',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:RUNNER_ENVIRONMENT,'github-hosted',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:RUNNER_OS,'Windows',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_REPOSITORY,'hvduong2k5/GGDrivePartition',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_EVENT_NAME,'pull_request',[StringComparison]::Ordinal) -or
    -not [string]::Equals($env:GITHUB_BASE_REF,'main',[StringComparison]::Ordinal) -or
    $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-172(?:-[0-9]{3})*\z') {
    Write-Host 'REST-06 LOCAL SKIP: exact owning hosted synthetic pull request required'; return
}
$clock=[Diagnostics.Stopwatch]::StartNew()
$temp=Get-Rest06TempRoot
Assert-Rest06Ntfs -TempRoot $temp -Clock $clock -TimeoutSeconds 35
$native=Get-Pkg01NativeDirectoryType
$case=[IO.Path]::Combine($temp,'ggdp-rest06-case-'+[Guid]::NewGuid().ToString('N'))
$lab=[IO.Path]::Combine($case,'lab')
$workspace=[IO.Path]::Combine($lab,'workspace')
$old=[IO.Path]::Combine($case,'old-cache')
foreach ($d in @($case,$lab,$workspace,$old)) {
    Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds 35
    $native::CreateNew($d)
    Assert-Rest06Unit (Test-GgdpWorkspaceDirectory -Path $d) 'fresh setup ordinary directory'
    if (-not [string]::Equals((Get-Item -LiteralPath $d -Force).FullName,$d,[StringComparison]::Ordinal)) { throw 'Fresh setup identity mismatch.' }
}
function Write-Rest06Fixture([string]$Path,[string]$Value) {
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $bytes=[Text.Encoding]::ASCII.GetBytes($Value);$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true) }
    finally {$stream.Dispose()}
}
Write-Rest06Fixture ([IO.Path]::Combine($workspace,'.ggdrivepartition-workspace')) 'GGDrivePartition dedicated workspace v1'
$sentinel=[IO.Path]::Combine($old,'sentinel.bin')
Write-Rest06Fixture $sentinel 'rest06-old-cache-synthetic'
$before=(Get-FileHash -LiteralPath $sentinel -Algorithm SHA256).Hash
$argsMap=@{FixtureOnly=$true;WorkspaceRoot=$workspace;LabRoot=$lab;ProtectedOldCacheRoot=$old;TimeoutSeconds=30}
# Actual only: two independent fresh directories. Never run Rclone.
$one=Create-FreshCacheDirectory -Profile plus @argsMap
$two=Create-FreshCacheDirectory -Profile stock @argsMap
Assert-Rest06Unit ($one.Status -ceq 'BLOCKED' -and $two.Status -ceq 'BLOCKED' -and $one.LocalPortion -ceq 'PASS' -and $two.LocalPortion -ceq 'PASS' -and $one.Acceptance -ceq 'BLOCKED' -and $two.Acceptance -ceq 'BLOCKED') 'local-only result'
Assert-Rest06Unit (-not [string]::Equals($one.Path,$two.Path,[StringComparison]::OrdinalIgnoreCase)) 'distinct UUID'
foreach ($r in @($one,$two)) {
    Assert-Rest06Unit ($r.RelativePath -cmatch '\Acache-[0-9a-f]{32}\z' -and $r.Empty -and $r.PhysicalLocalNtfs -and -not $r.RuntimeVerified) 'receipt'
    Assert-Rest06Unit ((Test-GgdpWorkspaceDirectory -Path $r.Path) -and @(Get-ChildItem -LiteralPath $r.Path -Force).Count -eq 0) 'independent real emptiness'
}
Assert-Rest06Throws { Create-FreshCacheDirectory -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedOldCacheRoot $old } 'no opt-in'
Assert-Rest06Throws { Create-FreshCacheDirectory -Profile 'Plus' @argsMap } 'profile case'
Assert-Rest06Throws { Create-FreshCacheDirectory -FixtureOnly -Profile plus -WorkspaceRoot ($workspace+'\..') -LabRoot $lab -ProtectedOldCacheRoot $old } 'traversal'
Assert-Rest06Throws { Create-FreshCacheDirectory -FixtureOnly -Profile plus -WorkspaceRoot $old -LabRoot $lab -ProtectedOldCacheRoot $old } 'protected root'
Assert-Rest06Throws { Create-FreshCacheDirectory -FixtureOnly -Profile plus -WorkspaceRoot ($lab+'\Workspace') -LabRoot $lab -ProtectedOldCacheRoot $old } 'case alias'
Assert-Rest06Throws { Create-FreshCacheDirectory -FixtureOnly -Profile plus -WorkspaceRoot '\\server\share' -LabRoot $lab -ProtectedOldCacheRoot $old } 'UNC'
Assert-Rest06Throws { New-Rest06ExclusiveCacheLeaf -Root $workspace -Name $one.RelativePath -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10 } 'occupied UUID'
$linkName='cache-'+[Guid]::NewGuid().ToString('N')
$linkPath=[IO.Path]::Combine($workspace,$linkName)
$linkCreated=$false
try {
    $null=New-Item -ItemType Junction -Path $linkPath -Target $old -ErrorAction Stop
    $linkCreated=$true
    Assert-Rest06Throws { New-Rest06ExclusiveCacheLeaf -Root $workspace -Name $linkName -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10 } 'reparse leaf'
} finally {
    if ($linkCreated) {
        $entry=Get-Item -LiteralPath $linkPath -Force -ErrorAction Stop
        if ($entry -isnot [IO.DirectoryInfo] -or -not ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $entry.LinkType -cne 'Junction' -or
            -not [string]::Equals($entry.FullName,$linkPath,[StringComparison]::Ordinal) -or
            -not [string]::Equals($entry.LinkTarget,$old,[StringComparison]::OrdinalIgnoreCase)) { throw 'Owned junction identity not verified; leave untouched.' }
        [IO.Directory]::Delete($linkPath,$false)
    }
}
# Remove only the exact owned junction nonrecursively. Leave disposable VM fixture.
Assert-Rest06Unit ([string]::Equals((Get-FileHash -LiteralPath $sentinel -Algorithm SHA256).Hash,$before,[StringComparison]::Ordinal)) 'old synthetic bytes unchanged'
Assert-Rest06Unit (@(Get-ChildItem -LiteralPath $old -Force).Count -eq 1) 'old synthetic directory unchanged'
Write-Host ('ACTUAL REST-06 LOCAL RESULT '+([ordered]@{LocalPortion='PASS';Acceptance='BLOCKED';Test01Accepted=$false;DistinctEmptyCaches=2;PhysicalLocalNtfs=$true;OldSyntheticCacheUnchanged=$true;InvalidPathRefused=$true;OccupiedRefused=$true;ReparseRefused=$true;NonNtfsRefusalActual=$false;RuntimeVerified=$false;RealRestoreVerified=$false;NoDelete=$true}|ConvertTo-Json -Compress))
