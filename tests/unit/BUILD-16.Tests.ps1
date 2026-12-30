#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live,[string]$ArtifactWorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'BUILD-16 Windows fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
if(-not (Get-Command Test-RegisteredCommands -CommandType Function -ErrorAction SilentlyContinue)){throw 'BUILD-16 build facade unavailable.'}
function Expect-Build16Refused([scriptblock]$Action){
    $refused=$false;try{$null=& $Action}catch{$refused=$true};if(-not $refused){throw 'Unsafe or malformed fixture accepted.'}
}
$sample=@'
Usage:
  rclone [command]

Available commands:
  config  Configuration
  help    Show help
  mount   Mount a filesystem
  version Print version

Use "rclone [command] --help" for more information about a command.
'@
$lite=ConvertFrom-Build16PublicHelp -StdOut $sample -Profile core
if($lite.Count -ne 4 -or $lite.SyncPublic -or $lite.BisyncPublic -or -not $lite.LiteSyncExcluded){throw 'Lite fixture parse failed.'}
$plus=ConvertFrom-Build16PublicHelp -StdOut $sample -Profile plus
if($plus.Count -ne 4 -or $plus.SyncPublic -or $plus.BisyncPublic){throw 'Plus fixture parse failed.'}
$stock=$sample.Replace('  mount   Mount a filesystem',("  bisync  Synchronize both ways"+[char]10+"  mount   Mount a filesystem"+[char]10+"  sync    Synchronize files"))
$control=ConvertFrom-Build16PublicHelp -StdOut $stock -Profile stock
if($control.Count -ne 6 -or -not $control.SyncPublic -or -not $control.BisyncPublic){throw 'Stock positive control fixture failed.'}
Expect-Build16Refused {ConvertFrom-Build16PublicHelp -StdOut $stock -Profile core}
Expect-Build16Refused {ConvertFrom-Build16PublicHelp -StdOut $stock -Profile plus}
Expect-Build16Refused {ConvertFrom-Build16PublicHelp -StdOut $sample -Profile stock}
foreach($bad in @(
    ($sample.Replace('Available commands:','Available Commands:')),
    ($sample.Replace('  mount   Mount a filesystem','  other   Not a mount command')),
    ($sample.Replace('  version Print version',("  version Print version"+[char]10+"  version Duplicate"))),
    ($sample.Replace('  mount   Mount a filesystem',' invalid')),
    ($sample.Replace('  config  Configuration','  config')),
    ($sample.Replace('  version Print version',("  version Print version"+[char]10+"  sync Synchronize files"))),
    ($sample.Replace('  version Print version',("  version Print version"+[char]10+"  bisync Synchronize files"))),
    ($sample.Replace('  config  Configuration',('  config C'+[char]27+'onfiguration'))),
    ('X'*131073)
)){Expect-Build16Refused {ConvertFrom-Build16PublicHelp -StdOut $bad -Profile plus}}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-BUILD16-'+[guid]::NewGuid().ToString('N')))).FullName
try{
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=Join-Path $protected 'protected.txt'
    [IO.File]::WriteAllText($sentinel,'protected synthetic unchanged')
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    $f=New-Build16LocalFixture -WorkspaceRoot $workspace
    if(@([IO.Directory]::EnumerateFileSystemEntries($f.Source)).Count -ne 1 -or
       (Get-Sha256 -Path $f.Path) -cne $f.Sha256 -or ([IO.FileInfo]::new($f.Private.Config)).Length -ne 0){throw 'Fresh local fixture failed.'}
    $argv=Get-Build16MountArgs -Config $f.Private.Config -Source $f.Source -Letter 'Y:' -Label 'GGDP1234ABCD'
    $expected=@('--config',$f.Private.Config,'mount',$f.Source,'Y:','--read-only','--vfs-cache-mode','off','--volname','GGDP1234ABCD','--log-level','ERROR')
    if($argv.Count -ne $expected.Count){throw 'Unexpected mount vector length.'}
    for($index=0;$index -lt $expected.Count;$index++){if($argv[$index] -cne $expected[$index]){throw 'Unexpected mount argument.'}}
    Expect-Build16Refused {Get-Build16MountArgs -Config $f.Private.Config -Source 'drive:' -Letter 'Y:' -Label 'GGDP1234ABCD'}
    Expect-Build16Refused {Get-Build16MountArgs -Config $f.Private.Config -Source '\\server\share' -Letter 'Y:' -Label 'GGDP1234ABCD'}
    Expect-Build16Refused {Get-Build16MountArgs -Config $f.Private.Config -Source $f.Source -Letter 'Z:' -Label 'GGDP1234ABCD'}
    Expect-Build16Refused {Get-Build16MountArgs -Config $f.Private.Config -Source $f.Source -Letter 'C:' -Label 'GGDP1234ABCD'}
    Expect-Build16Refused {Get-Build16MountArgs -Config $f.Private.Config -Source $f.Source -Letter 'Y:' -Label 'unsafe'}
    $blocked=Test-RegisteredCommands -Path $f.Path -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected)
    if($blocked.Status -cne 'BLOCKED' -or $blocked.RuntimeVerified -or $blocked.MountVisible -or $blocked.GracefulSignal){throw 'Unapproved execution/mount not refused.'}
    if([IO.File]::ReadAllText($sentinel) -cne 'protected synthetic unchanged'){throw 'Protected fixture changed.'}
    Write-Output 'FIXTURE BUILD-16 PASS: public command policy, stock control, malformed help, exact local read-only argv and unapproved runtime refusal; no EXE or mount.'
}finally{[IO.Directory]::Delete($base,$true)}
if($Live){
    if(-not (Test-Build16ApprovedLab) -or -not $ArtifactWorkspaceRoot -or -not $LabRoot -or @($ProtectedRoots).Count -ne 1){throw 'BLOCKED: separate approved local mount lab required.'}
    $canonical=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $names=[ordered]@{stock='rclone-stock.exe';core='rclone-lite-core.exe';plus='rclone-lite-plus.exe'}
    $records=[Collections.Generic.List[object]]::new()
    foreach($profileName in $names.Keys){
        $file=[IO.Path]::Combine($canonical,'dist',$names[$profileName])
        $rec=Test-RegisteredCommands -Path $file -WorkspaceRoot $canonical -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ApprovedDisposableLab
        if($rec.Status -cne 'PASS' -or $rec.Profile -cne $profileName -or -not $rec.RuntimeVerified -or -not $rec.ReadVerified -or -not $rec.WriteRefused -or
           -not $rec.UnmountVerified -or -not $rec.GracefulSignal -or -not $rec.SourceUnchanged -or -not $rec.ArtifactUnchanged -or
           -not $rec.NoCloudRemote -or -not $rec.NoUserData -or -not $rec.NoSyncExecution -or
           ($profileName -ceq 'stock' -and (-not $rec.SyncPublic -or -not $rec.BisyncPublic)) -or
           ($profileName -cne 'stock' -and ($rec.SyncPublic -or $rec.BisyncPublic))){
            Write-Output ('ACTUAL BUILD-16 REFUSED: profile='+$profileName+' stage='+$rec.Stage+' status='+$rec.Status)
            throw 'Actual public help/local read-only mount verification failed.'
        }
        $records.Add($rec)
    }
    if($records.Count -ne 3){throw 'All three real profiles required.'}
    $proof=[ordered]@{Id='BUILD-16';Status='PASS';Task='096';Head=$env:GGDP_RUNTIME_LAB_SHA;Branch=$env:GGDP_RUNTIME_LAB_BRANCH;DispatchHead=$env:GITHUB_SHA;
        RunId=$env:GITHUB_RUN_ID;Results=$records.ToArray();LocalReadOnlyMountOnly=$true;NoCloudRemote=$true;NoUserData=$true;NoSyncExecution=$true}
    $path=[IO.Path]::Combine($canonical,'reports','build','BUILD-16.actual.json')
    if(-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $canonical) -or (Test-Path -LiteralPath $path)){throw 'Private actual report path unsafe.'}
    Write-JsonFile -Path $path -Data $proof
    Write-Output ('ACTUAL BUILD-16 PASS: '+(ConvertTo-Json -InputObject $proof -Depth 14 -Compress))
}else{Write-Output 'LIVE SKIP BUILD-16: no real WinFsp install, rclone execution or mount in ordinary CI.'}
Write-Output 'PASS BUILD-16: public help parser and guarded local-only mount policy.'
