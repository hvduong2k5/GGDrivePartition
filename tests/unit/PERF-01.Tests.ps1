#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live,[string]$ArtifactWorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'PERF-01 Windows fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'tests/performance/run.ps1')
if(-not (Get-Command Measure-ExecutableSize -CommandType Function -ErrorAction SilentlyContinue)){throw 'PERF-01 performance facade unavailable.'}
function Expect-Perf01Refused([scriptblock]$Action){
    $refused=$false;try{$null=& $Action}catch{$refused=$true};if(-not $refused){throw 'Invalid size fixture accepted.'}
}
$metric=ConvertTo-Perf01SizeMetrics -Bytes 1048577L -StockBytes 2097152L
if($metric.Bytes -ne 1048577 -or $metric.MiB -ne [decimal]::Parse('1.00000095367431640625',[Globalization.CultureInfo]::InvariantCulture) -or $metric.MiBDisplay -ne 1.00 -or
   $metric.DifferenceFromStockBytes -ne 1048575 -or $metric.SizeReductionPercentDisplay -ne 50.00){throw 'Exact MiB and stock delta fixture mismatch.'}
$larger=ConvertTo-Perf01SizeMetrics -Bytes 3MB -StockBytes 2MB
if($larger.DifferenceFromStockBytes -ne -1048576 -or $larger.SizeReductionPercentDisplay -ne -50.00){throw 'Negative size reduction fixture failed.'}
foreach($bad in @(0,-1,536870913L,'1024',1.5,[decimal]1.5,$true)){
    Expect-Perf01Refused {ConvertTo-Perf01SizeMetrics -Bytes $bad -StockBytes 1024}
}
Expect-Perf01Refused {ConvertTo-Perf01SizeMetrics -Bytes 1024 -StockBytes 0}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PERF01-'+[guid]::NewGuid().ToString('N')))).FullName
try{
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=Join-Path $protected 'synthetic.txt'
    [IO.File]::WriteAllText($sentinel,'synthetic protected unchanged')
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    # Not an actual EXE, merely fixture bytes at isolated expected path.
    $file=[IO.Path]::Combine($workspace,'dist','rclone-stock.exe')
    $data=[byte[]]::new(1025);$data[0]=42
    [IO.File]::WriteAllBytes($file,$data)
    $actualLength=([IO.FileInfo]::new($file)).Length
    $synthetic=ConvertTo-Perf01SizeMetrics -Bytes $actualLength -StockBytes 2048
    if($actualLength -ne 1025 -or $synthetic.MiB -ne [decimal]::Parse('0.00097751617431640625',[Globalization.CultureInfo]::InvariantCulture) -or $synthetic.DifferenceFromStockBytes -ne 1023){throw 'Synthetic filesystem length arithmetic mismatch.'}
    $rejected=Get-ExecutableSize -Path $file -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected)
    if($rejected.Status -ceq 'PASS'){throw 'Synthetic bytes substituted for actual accepted executable.'}
    $unauthorized=Measure-ExecutableSize -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected)
    if($unauthorized.Status -cne 'BLOCKED' -or $unauthorized.VerifiedActualArtifacts -or @($unauthorized.Rows).Count -ne 0){throw 'Unapproved fixture measurement not blocked.'}
    $expectedDigest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($data)).ToLowerInvariant()
    if((Get-Sha256 -Path $file) -cne $expectedDigest -or [IO.File]::ReadAllText($sentinel) -cne 'synthetic protected unchanged'){throw 'Fixture/protected data changed.'}
    Write-Output 'FIXTURE PERF-01 PASS: synthetic decimal MiB/byte delta, invalid sizes, actual fixture length, missing real provenance and unapproved measurement refusal; no actual artifact measurement claim.'
}finally{[IO.Directory]::Delete($base,$true)}
if($Live){
    if(-not (Test-Perf01ApprovedArtifactLab) -or -not $ArtifactWorkspaceRoot -or -not $LabRoot -or @($ProtectedRoots).Count -lt 1){throw 'BLOCKED: approved exact grouped #099/#174/#210 retained artifact lab required.'}
    $canonical=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $result=Measure-ExecutableSize -WorkspaceRoot $canonical -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ApprovedDisposableLab
    if($result.Status -cne 'PASS' -or $result.Rows.Count -ne 3 -or -not $result.VerifiedActualArtifacts -or -not $result.InputArtifactsUnchanged -or
       -not $result.SameBuildFlagsVerified -or -not $result.NoExecutableRun -or $result.RuntimeVerified -or $result.RamMeasured -or
       $result.InstallFootprintMeasured -or $result.CacheMeasured -or $result.ArchiveSizeMeasured -or $result.DiskAllocatedSpaceMeasured -or
       $result.CacheState -cne 'NotApplicable'){throw 'Actual scoped EXE size benchmark unavailable.'}
    $proof=[ordered]@{Id='PERF-01';Status='PASS';Task='099-174-210';Head=$env:GGDP_ARTIFACT_SHA;RunId=$env:GITHUB_RUN_ID;Benchmark=$result}
    $path=[IO.Path]::Combine($canonical,'reports','perf','PERF-01.actual.json')
    if(-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $canonical) -or (Test-Path -LiteralPath $path)){throw 'Fresh private actual evidence path required.'}
    Write-JsonFile -Path $path -Data $proof
    Write-Output ('ACTUAL PERF-01 PASS: '+(ConvertTo-Json -InputObject $proof -Depth 14 -Compress))
}else{Write-Output 'LIVE SKIP PERF-01: synthetic fixture is not actual three real retained executable sizes.'}
Write-Output 'PASS PERF-01: scoped exact EXE file-size arithmetic and policy.'
