#requires -Version 7.2
# PERF-01 measures actual installed-in-lab executable FILE LENGTH, not ZIP,
# package footprint, allocated clusters, cache, RAM, transfer or runtime.
# https://rclone.org/commands/rclone_mount/
# Accepted BUILD-09 report dcc245dc73249daf0223140e7de58e586cf77b8c.
$script:Perf01Repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Perf01ApprovedArtifactLab {
    if(-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
       $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
       $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
       [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64' -or
       $env:GGDP_ARTIFACT_APPROVED -cne 'true' -or $env:GGDP_ARTIFACT_TASK -cne '099-174-210' -or
       $env:GGDP_ARTIFACT_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_ARTIFACT_BRANCH -cnotmatch '-099(?:-|\z)' -or $env:GGDP_ARTIFACT_BRANCH -cnotmatch '-174(?:-|\z)' -or $env:GGDP_ARTIFACT_BRANCH -cnotmatch '-210(?:-|\z)' -or
       $env:GGDP_ARTIFACT_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z' -or
       (Test-Path Env:GGDP_ARTIFACT_READ_TOKEN)){return $false}
    try{
        $git=Get-Command git -CommandType Application -ErrorAction Stop|Select-Object -First 1
        $head=& $git.Source -C $script:Perf01Repo rev-parse HEAD
        if($LASTEXITCODE -ne 0 -or @($head).Count -ne 1 -or ([string]$head).Trim() -cne $env:GGDP_ARTIFACT_SHA){return $false}
        $branch=& $git.Source -C $script:Perf01Repo symbolic-ref --quiet --short HEAD
        return ($LASTEXITCODE -eq 0 -and @($branch).Count -eq 1 -and ([string]$branch).Trim() -ceq $env:GGDP_ARTIFACT_BRANCH)
    }catch{return $false}
}
function ConvertTo-Perf01SizeMetrics {
    param([Parameter(Mandatory)][object]$Bytes,[Parameter(Mandatory)][object]$StockBytes)
    if(($Bytes -isnot [long] -and $Bytes -isnot [int]) -or ($StockBytes -isnot [long] -and $StockBytes -isnot [int]) -or
       $Bytes -lt 1 -or $Bytes -gt 512MB -or $StockBytes -lt 1 -or $StockBytes -gt 512MB){throw 'Strict positive integer byte sizes required.'}
    $difference=[long]$StockBytes-[long]$Bytes
    $mib=[decimal]$Bytes/[decimal]1048576
    return [pscustomobject]@{Bytes=[long]$Bytes;MiB=$mib;MiBDisplay=[Math]::Round($mib,2,[MidpointRounding]::AwayFromZero)
        DifferenceFromStockBytes=$difference;SizeReductionPercentDisplay=[Math]::Round(([decimal]$difference/[decimal]$StockBytes)*100,2,[MidpointRounding]::AwayFromZero)}
}
function Get-Perf01ReviewedRows {
    # Exact accepted #89 actualVerifiedMetadata.Rows and ActualReceipts.
    # These pins alone are not a measurement: all physically materialized
    # retained files must be freshly measured and compared before PASS.
    $raw=@'
[{"Profile":"stock","RelativePath":"dist/rclone-stock.exe","Bytes":84347392,"MiB":80.43994140625,"Sha256":"b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d","BuildRunId":"52778544880","ArtifactId":"18251199063","BuildTestedHead":"591e9ce813e05ed80330687c553b60e7aa5a9c0d","BuildDispatchHead":"89aa3973927aa62a926b1d526a4528891b62510e","ArchiveSha256":"5048cb0df26d0f3523b2ff56c92b9c7ddcba3dd4a37ea9c6d87b90bf4d5b29dd","BuildReportGitBlob":"fa3a1e2052e30dda528aea53f901c6a042017f5e","ArgVector":["build","-trimpath","-mod=vendor","-buildmode=exe","-tags","cmount","-ldflags","-s -X github.com/rclone/rclone/fs.Version=v1.76.1","-o","dist/rclone-stock.exe","."]},{"Profile":"core","RelativePath":"dist/rclone-lite-core.exe","Bytes":26610688,"MiB":25.3779296875,"Sha256":"a76f24c8a8e344fca8a3bb16469c2aa579fbebf9b9cea4245e5616f7a5689a06","BuildRunId":"52804085882","ArtifactId":"18263312802","BuildTestedHead":"c58eeef2b98804b0442b3e30571bfe1fe8023265","BuildDispatchHead":"081c7029b5f154ecce3cd9ecfae5f5458f6b75fe","ArchiveSha256":"ee5b6a79fd4eed4463567dc0a7306e1f1a9ef1f61962936e9cc8f67a4581ddb1","BuildReportGitBlob":"0712b63d90535c9c1d44f13e78708134ba1b77cc","ArgVector":["build","-trimpath","-mod=vendor","-buildmode=exe","-tags","cmount","-ldflags","-s -X github.com/rclone/rclone/fs.Version=v1.76.1-lite-core","-o","dist/rclone-lite-core.exe","."]},{"Profile":"plus","RelativePath":"dist/rclone-lite-plus.exe","Bytes":26883584,"MiB":25.63818359375,"Sha256":"f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c","BuildRunId":"52804144988","ArtifactId":"18261389592","BuildTestedHead":"c58eeef2b98804b0442b3e30571bfe1fe8023265","BuildDispatchHead":"081c7029b5f154ecce3cd9ecfae5f5458f6b75fe","ArchiveSha256":"0de2b15c3a7a31a6c42b8a2bba61dd7552fa93624f4a25841c74557c5e266f98","BuildReportGitBlob":"c5d6c4592db82f12e80604e7d7a95d10b8c0ebde","ArgVector":["build","-trimpath","-mod=vendor","-buildmode=exe","-tags","cmount","-ldflags","-s -X github.com/rclone/rclone/fs.Version=v1.76.1-lite-plus","-o","dist/rclone-lite-plus.exe","."]}]
'@
    return @(ConvertFrom-Json -InputObject $raw -Depth 12)
}
function Measure-ExecutableSize {
    <#
    .SYNOPSIS
    Benchmark only real EXE byte lengths on the same approved disposable
    Windows host. Fresh BUILD-09 reads lock/hash each accepted artifact,
    verify common source/vendor/toolchain/flags, compare to exact accepted
    #89 observations, then independently recheck all three physical files.
    No EXE run, install/cache/RAM measure or build.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,[switch]$ApprovedDisposableLab,[ValidateRange(1,45)][int]$TimeoutSeconds=25)
    $result=[ordered]@{Id='PERF-01';Status='BLOCKED';Stage='scope';Reason=$null;Measurement='EXE logical file length in bytes';Unit='MiB=bytes/1048576'
        Target='windows/amd64';SourceTag='v1.76.1';GoVersion='1.27.5';SameBuildFlagsVerified=$false;Rows=@()
        VerifiedActualArtifacts=$false;InputArtifactsUnchanged=$false;CacheState='NotApplicable';Dataset='Three retained exact executable files'
        InstallFootprintMeasured=$false;DiskAllocatedSpaceMeasured=$false;ArchiveSizeMeasured=$false;CacheMeasured=$false;RamMeasured=$false;RuntimeVerified=$false
        NoExecutableRun=$true;NoBuild=$true;NoInstall=$true;NoRemote=$true}
    if(-not $ApprovedDisposableLab -or -not (Test-Perf01ApprovedArtifactLab)){$result.Reason='Approved exact retained artifact lab required.';return [pscustomobject]$result}
    try{
        $workspace=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $result.Stage='measure'
        $observed=[Collections.Generic.List[object]]::new()
        $expectedRows=@(Get-Perf01ReviewedRows)
        if($expectedRows.Count -ne 3){throw 'Accepted prior measurements missing.'}
        foreach($profileName in @('stock','core','plus')){
            $expected=@($expectedRows|Where-Object {$_.Profile -ceq $profileName})
            if($expected.Count -ne 1){throw 'Accepted prior profile absent or ambiguous.'}
            $pin=$expected[0]
            $path=[IO.Path]::Combine($workspace,$pin.RelativePath.Replace('/','\'))
            $m=Get-ExecutableSize -Path $path -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
            if($m.Id -cne 'BUILD-09' -or $m.Status -cne 'PASS' -or $m.Stage -cne 'complete' -or
               -not $m.SourceBuildVerified -or -not $m.ArtifactRechecked -or -not $m.NoExecutableRun -or $m.RuntimeVerified){throw 'Actual fresh native length/hash and build provenance unavailable.'}
            foreach($field in @('Profile','RelativePath','Bytes','MiB','Sha256','BuildRunId','ArtifactId','BuildTestedHead','BuildDispatchHead','ArchiveSha256','BuildReportGitBlob')){
                if($m.$field -cne $pin.$field){throw 'Fresh actual measurement differs from accepted prior identity.'}
            }
            if($m.ArgVector.Count -ne $pin.ArgVector.Count){throw 'Build vector mismatch.'}
            for($index=0;$index -lt $m.ArgVector.Count;$index++){if($m.ArgVector[$index] -cne $pin.ArgVector[$index]){throw 'Actual common flags differ.'}}
            $observed.Add($m)
        }
        $result.Stage='compare'
        $comparison=Compare-ExecutableSizes -Measurements $observed.ToArray()
        if($comparison.Status -cne 'PASS' -or -not $comparison.Comparable -or -not $comparison.CommonBuildFlagsVerified -or
           -not $comparison.MeasuredArtifactsVerified -or -not $comparison.NoExecutableRun -or $comparison.RuntimeVerified -or $comparison.Rows.Count -ne 3){throw 'Common build comparison refused.'}
        $result.Stage='postcheck'
        $after=Test-Build08Artifacts -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        if($after.Status -cne 'PASS' -or $after.Artifacts.Count -ne 3 -or -not $after.NoExecution -or $after.RuntimeVerified){throw 'Actual physical postcheck refused.'}
        $records=[Collections.Generic.List[object]]::new()
        foreach($m in $observed){
            $compare=@($comparison.Rows|Where-Object {$_.Profile -ceq $m.Profile})
            $post=@($after.Artifacts|Where-Object {$_.Profile -ceq $m.Profile})
            if($compare.Count -ne 1 -or $post.Count -ne 1 -or $post[0].Status -cne 'PASS' -or $post[0].Id -cne 'BUILD-08' -or
               $post[0].Artifact -cne $m.RelativePath -or $post[0].Sha256 -cne $m.Sha256 -or $post[0].Bytes -ne $m.Bytes -or
               $post[0].RunId -cne $m.BuildRunId -or $post[0].ArtifactId -cne $m.ArtifactId -or $post[0].ArchiveSha256 -cne $m.ArchiveSha256){
                throw 'Physical artifact changed after fresh measurement.'
            }
            $metric=ConvertTo-Perf01SizeMetrics -Bytes $m.Bytes -StockBytes $comparison.StockBytes
            foreach($field in @('Bytes','MiB','MiBDisplay','DifferenceFromStockBytes','SizeReductionPercentDisplay')){
                if($metric.$field -ne $compare[0].$field){throw 'Independent exact size arithmetic mismatch.'}
            }
            $records.Add([pscustomobject][ordered]@{Profile=$m.Profile;Artifact=$m.RelativePath;Version=$m.Version;Bytes=$metric.Bytes;MiB=$metric.MiB;MiBDisplay=$metric.MiBDisplay
                DifferenceFromStockBytes=$metric.DifferenceFromStockBytes;SizeReductionPercentDisplay=$metric.SizeReductionPercentDisplay;Sha256=$m.Sha256
                BuildRunId=$m.BuildRunId;ArtifactId=$m.ArtifactId;BuildTestedHead=$m.BuildTestedHead;BuildDispatchHead=$m.BuildDispatchHead;ArchiveSha256=$m.ArchiveSha256
                BuildReportGitBlob=$m.BuildReportGitBlob;GoVersion=$m.GoVersion;Target=$m.Target;Tag=$m.Tag;Commit=$m.Commit;ArgVector=$m.ArgVector;ArtifactUnchanged=$true;NoExecutableRun=$true})
        }
        if(-not (Test-Perf01ApprovedArtifactLab)){throw 'Approved exact checkout scope changed.'}
        $result.Rows=$records.ToArray();$result.Status='PASS';$result.Stage='complete';$result.SameBuildFlagsVerified=$true
        $result.VerifiedActualArtifacts=$true;$result.InputArtifactsUnchanged=$true
    }catch{$result.Reason='Actual approved artifact measurement or comparison refused. No estimate or fixture substituted.'}
    return [pscustomobject]$result
}
