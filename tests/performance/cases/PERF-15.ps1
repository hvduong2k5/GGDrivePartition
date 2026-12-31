#requires -Version 7.2
# PERF-15: bounded private synthetic report serializer, not benchmark runtime.
# Existing performance facade loads PERF-14 before PERF-15. Exact helper
# paths below load only accepted local path/guard definitions.
$script:Perf15RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
. (Join-Path $script:Perf15RepoRoot 'scripts/components/com/COM-13.ps1')
. (Join-Path $script:Perf15RepoRoot 'scripts/components/pkg/PKG-01.ps1')
function Assert-Perf15AggregationSource {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # Exact staged PERF14 source, requires actual same-cohort reviewed file.
    $pin=@{Blob='e96292e0227c105b6bed85aef116fd3d33b9e370';SHA='e5f40dbb2a2cd40879262553fdcffb084d5c3d8839437121ef8f2f2155055a8a';Bytes=10054;LF=148}
    if($pin.Blob -cnotmatch '\A[0-9a-f]{40}\z' -or $pin.SHA -cnotmatch '\A[0-9a-f]{64}\z'){throw 'Reviewed PERF-14 source not bound.'}
    $repo=ConvertTo-Pkg01CanonicalRoot -Root $script:Perf15RepoRoot
    Assert-Pkg01ExistingRoot -Root $repo -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $fn=Get-Command Compare-BenchmarkResults -CommandType Function -ErrorAction Stop
    $path=$repo;$parts=@('tests','performance','cases','PERF-14.ps1')
    for($i=0;$i -lt $parts.Length;$i++){$path=Resolve-Patch02ExactChild -Parent $path -Name $parts[$i] -Directory ($i -lt ($parts.Length-1))}
    if(-not [string]::Equals($fn.ScriptBlock.File,$path,[StringComparison]::Ordinal) -or
        -not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)){throw 'PERF-14 origin mismatch.'}
    $reader=Get-Patch02ReaderType;$raw=$reader::ReadBounded($path,65536,5000)
    $null=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.LF -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.SHA -Kind 'PERF-14 staged source'
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
}
function ConvertTo-Perf15NumberText {
    param([AllowNull()][object]$Value)
    if($null -eq $Value){return 'UNKNOWN'}
    if($Value -isnot [int] -and $Value -isnot [long] -and $Value -isnot [decimal]){throw 'Unexpected synthetic numeric type.'}
    $bound=[decimal]::Parse('999999999999.999999',[Globalization.CultureInfo]::InvariantCulture)
    if([decimal]$Value -lt -$bound -or [decimal]$Value -gt $bound){throw 'Synthetic numeric bound.'}
    return ([decimal]$Value).ToString('0.############################',[Globalization.CultureInfo]::InvariantCulture)
}
function Assert-Perf15FixedLabel {
    param([object]$Value,[string[]]$Allowed)
    if($Value -isnot [string]){throw 'Unexpected synthetic label type.'}
    $found=$false
    foreach($one in $Allowed){if([string]::Equals($Value,$one,[StringComparison]::Ordinal)){$found=$true}}
    if(-not $found){throw 'Unexpected synthetic label.'}
}
function New-Perf15SyntheticDocuments {
    # Accept JSON only, never a caller receipt or externally supplied PASS.
    param([object]$Json,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if($null -eq $Json){throw 'Synthetic JSON required.'}
    $baseJson=$Json.PSObject.BaseObject
    if($null -eq $baseJson -or [object].GetMethod('GetType',[type[]]@()).Invoke($baseJson,[object[]]@()) -ne [string]){throw 'Synthetic JSON required.'}
    $length=[string].GetProperty('Length').GetValue($baseJson)
    if($length -lt 1 -or $length -gt 65536){throw 'Synthetic JSON bound.'}
    $strictUtf8=[Text.UTF8Encoding]::new($false,$true)
    $freshJson=$strictUtf8.GetString($strictUtf8.GetBytes($baseJson))
    Assert-Perf15AggregationSource -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $aggregate=Compare-BenchmarkResults -Json $freshJson
    if($aggregate.Id -cne 'PERF-14' -or $aggregate.Status -cne 'BLOCKED' -or $aggregate.ActualAcceptance -cne 'BLOCKED' -or
        $aggregate.SyntheticOnly -isnot [bool] -or -not $aggregate.SyntheticOnly -or $aggregate.ActualBenchmarkMeasured -isnot [bool] -or $aggregate.ActualBenchmarkMeasured -or
        $aggregate.SchemaValidated -isnot [bool] -or -not $aggregate.SchemaValidated){throw 'Reviewed synthetic aggregate refused input.'}
    $provenance=$aggregate.Provenance
    $fixed=[ordered]@{Dataset='fixture-dataset-v1';Source='fixture-source-v1';Toolchain='fixture-toolchain-v1';Target='windows-amd64-fixture';Machine='fixture-machine-v1';BuildFlags='fixture-build-flags-v1'}
    foreach($key in $fixed.Keys){Assert-Perf15FixedLabel $provenance.$key @($fixed[$key])}
    $scenarios=@('stock-default','stock-tuned','core-tuned','plus-tuned','plus-crypt-active','plus-union-active')
    $cacheLabels=@('cold','warm')
    $metrics=@('PrivateBytes','WorkingSetBytes','ElapsedMilliseconds','AllocatedBytes')
    $units=@('bytes','milliseconds')
    $methods=@('fixture-private-bytes','fixture-working-set-bytes','fixture-elapsed-ms','fixture-allocated-bytes')
    if($aggregate.Rows.Count -notin @(8,10,12) -or $aggregate.Comparisons.Count -gt 48){throw 'Synthetic aggregate row bound.'}
    $jsonRows=[Collections.Generic.List[object]]::new()
    $jsonComparisons=[Collections.Generic.List[object]]::new()
    $csv=[Collections.Generic.List[string]]::new()
    $md=[Collections.Generic.List[string]]::new()
    $csv.Add('kind,scenario,baseline,cache,tune_flags,feature,metric,unit,method,sample_count,raw_samples,median,peak,median_delta,peak_delta')
    foreach($line in @(
        '# Synthetic benchmark serialization (BLOCKED; NOT an actual benchmark)'
        ''
        'Dataset: fixture-dataset-v1; source: fixture-source-v1; toolchain: fixture-toolchain-v1; target: windows-amd64-fixture.'
        'Machine: fixture-machine-v1; build flags: fixture-build-flags-v1 (invented labels, not observed system information).'
        'Actual Windows version: UNKNOWN. Actual WinFsp version: UNKNOWN. Actual machine, workload and runtime: UNKNOWN.'
        'Cold/warm groups are synthetic labels, not actual cache observations. UNKNOWN is not zero.'
        ''
        '| Scenario | Cache | Tune flags | Feature | Metric | Unit | Method | Samples | Raw samples | Median | Peak |'
        '| --- | --- | --- | --- | --- | --- | --- | ---: | --- | ---: | ---: |'
    )){$md.Add($line)}
    foreach($row in $aggregate.Rows){
        Assert-Perf15FixedLabel $row.Scenario $scenarios
        Assert-Perf15FixedLabel $row.Cache $cacheLabels
        Assert-Perf15FixedLabel $row.TuneFlags @('fixture-default','fixture-tuned')
        Assert-Perf15FixedLabel $row.Feature @('none','crypt','union')
        if($row.Metrics.Count -ne 4){throw 'Metric row count mismatch.'}
        $metricRows=[Collections.Generic.List[object]]::new()
        foreach($metric in $row.Metrics){
            Assert-Perf15FixedLabel $metric.Metric $metrics
            Assert-Perf15FixedLabel $metric.Unit $units
            Assert-Perf15FixedLabel $metric.Method $methods
            if(($metric.SampleCount -isnot [int] -and $metric.SampleCount -isnot [long]) -or $metric.SampleCount -lt 0 -or $metric.SampleCount -gt 32){throw 'Synthetic sample count bound.'}
            $rawText='UNKNOWN';$rawValues=$null
            if($null -eq $metric.RawSamples){
                if($metric.SampleCount -ne 0 -or $null -ne $metric.Median -or $null -ne $metric.Peak){throw 'Unknown synthetic metric contradiction.'}
            }else{
                if($metric.RawSamples.Count -ne $metric.SampleCount -or $metric.SampleCount -eq 0 -or $null -eq $metric.Median -or $null -eq $metric.Peak){throw 'Synthetic samples contradiction.'}
                $rawValues=@($metric.RawSamples)
                $parts=@(foreach($value in $rawValues){if($null -eq $value -or [decimal]$value -lt 0){throw 'Unexpected metric sample.'};ConvertTo-Perf15NumberText -Value $value})
                $rawText=$parts -join ';'
            }
            $median=ConvertTo-Perf15NumberText $metric.Median;$peak=ConvertTo-Perf15NumberText $metric.Peak
            $sampleText=ConvertTo-Perf15NumberText $metric.SampleCount
            $metricRows.Add([ordered]@{Metric=$metric.Metric;Unit=$metric.Unit;Method=$metric.Method;SampleCount=$metric.SampleCount;RawSamples=$rawValues;Median=$metric.Median;Peak=$metric.Peak})
            $csv.Add((@('measurement',$row.Scenario,'',$row.Cache,$row.TuneFlags,$row.Feature,$metric.Metric,$metric.Unit,$metric.Method,$sampleText,$rawText,$median,$peak,'','') -join ','))
            $md.Add('| '+(@($row.Scenario,$row.Cache,$row.TuneFlags,$row.Feature,$metric.Metric,$metric.Unit,$metric.Method,$sampleText,$rawText,$median,$peak) -join ' | ')+' |')
        }
        $jsonRows.Add([ordered]@{Scenario=$row.Scenario;Cache=$row.Cache;TuneFlags=$row.TuneFlags;Feature=$row.Feature;Metrics=$metricRows.ToArray()})
    }
    foreach($line in @('','## Synthetic deltas (same cache and metric)','',
        '| Scenario | Baseline | Cache | Metric | Unit | Method | Median delta | Peak delta |',
        '| --- | --- | --- | --- | --- | --- | ---: | ---: |')){$md.Add($line)}
    foreach($comparison in $aggregate.Comparisons){
        Assert-Perf15FixedLabel $comparison.Scenario $scenarios
        Assert-Perf15FixedLabel $comparison.BaselineScenario $scenarios
        Assert-Perf15FixedLabel $comparison.Cache $cacheLabels
        Assert-Perf15FixedLabel $comparison.Metric $metrics
        Assert-Perf15FixedLabel $comparison.Unit $units
        Assert-Perf15FixedLabel $comparison.Method $methods
        $medianDelta=ConvertTo-Perf15NumberText $comparison.MedianDelta;$peakDelta=ConvertTo-Perf15NumberText $comparison.PeakDelta
        $jsonComparisons.Add([ordered]@{Scenario=$comparison.Scenario;BaselineScenario=$comparison.BaselineScenario;Cache=$comparison.Cache;Metric=$comparison.Metric;Unit=$comparison.Unit;Method=$comparison.Method;MedianDelta=$comparison.MedianDelta;PeakDelta=$comparison.PeakDelta})
        $csv.Add((@('comparison',$comparison.Scenario,$comparison.BaselineScenario,$comparison.Cache,'','',$comparison.Metric,$comparison.Unit,$comparison.Method,'','','','',$medianDelta,$peakDelta) -join ','))
        $md.Add('| '+(@($comparison.Scenario,$comparison.BaselineScenario,$comparison.Cache,$comparison.Metric,$comparison.Unit,$comparison.Method,$medianDelta,$peakDelta) -join ' | ')+' |')
    }
    $doc=[ordered]@{
        SchemaVersion=1;Id='PERF-15';Status='BLOCKED';SyntheticOnly=$true;ActualBenchmarkMeasured=$false
        Provenance=$fixed;ActualMachine=$null;ActualWindowsVersion=$null;ActualWinFspVersion=$null;ActualWorkload=$null
        Rows=$jsonRows.ToArray();Comparisons=$jsonComparisons.ToArray()
        Limitations=@('Invented synthetic samples, not observed Windows performance.','No actual runtime, cache cold/warm state, WinFsp or workload verified.','Unknown metrics are null, not zero.','PERF-14 actual acceptance remains open.')
    }
    $enc=[Text.UTF8Encoding]::new($false,$true)
    $documents=[ordered]@{
        'benchmark.json'=$enc.GetBytes((ConvertTo-Json -InputObject $doc -Depth 18 -Compress -ErrorAction Stop)+[char]10)
        'benchmark.csv'=$enc.GetBytes(($csv.ToArray() -join [char]10)+[char]10)
        'benchmark.md'=$enc.GetBytes(($md.ToArray() -join [char]10)+[char]10)
    }
    foreach($bytes in $documents.Values){if($bytes.Length -lt 1 -or $bytes.Length -gt 262144){throw 'Synthetic report byte bound.'}}
    [pscustomobject]@{Documents=$documents;RowCount=$jsonRows.Count;ComparisonCount=$jsonComparisons.Count}
}
function Get-Perf15ReportDigest([byte[]]$Bytes){
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
}
function Test-Perf15ReportBytes([byte[]]$Actual,[byte[]]$Expected){
    if($Actual.Length -ne $Expected.Length){return $false}
    for($i=0;$i -lt $Actual.Length;$i++){if($Actual[$i] -ne $Expected[$i]){return $false}}
    return $true
}
function Write-BenchmarkReport {
    [CmdletBinding()]
    param([switch]$SyntheticFixture,[object]$Json,[ValidateRange(10,90)][int]$TimeoutSeconds=45)
    $r=[ordered]@{Id='PERF-15';Status='BLOCKED';ActualAcceptance='BLOCKED';FixtureSerializationStatus='BLOCKED';Reason='ExplicitSyntheticFixtureRequired'
        SyntheticOnly=$true;ActualBenchmarkMeasured=$false;SyntheticAggregationValidated=$false;ActualLocalReportsVerified=$false
        CaseFixtureId=$null;OutputFiles=@();OutputFileCount=0;PartialOutputPreserved=$false;RowCount=0;ComparisonCount=0
        NoExecutableRun=$true;NoBenchmarkRun=$true;NoNetwork=$true;NoActualCacheAccess=$true;NoUserData=$true;NoOverwrite=$true;NoDelete=$true;NoRelease=$true}
    if(-not $SyntheticFixture){return [pscustomobject]$r}
    $clock=[Diagnostics.Stopwatch]::StartNew();$created=$false
    $published=[Collections.Generic.List[object]]::new()
    try{
        # Complete all validation/serialization before allocating any output.
        $docs=New-Perf15SyntheticDocuments -Json $Json -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.SyntheticAggregationValidated=$true;$r.RowCount=$docs.RowCount;$r.ComparisonCount=$docs.ComparisonCount
        $temp=ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\'))
        Assert-Pkg01ExistingRoot -Root $temp -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not [string]::Equals(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($temp))).DriveFormat,'NTFS',[StringComparison]::Ordinal)){throw 'Fixed physical NTFS required.'}
        $native=Get-Pkg01NativeDirectoryType
        $id=[Guid]::NewGuid().ToString('N');$base=[IO.Path]::Combine($temp,('GGDP-PERF15-'+$id))
        $native::CreateNew($base);$created=$true;$r.CaseFixtureId=$id
        Assert-Pkg01ExistingRoot -Root $base -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $lab=[IO.Path]::Combine($base,'lab');$native::CreateNew($lab);Assert-Pkg01ExistingRoot -Root $lab -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $protected=[IO.Path]::Combine($base,'synthetic-protected');$native::CreateNew($protected);Assert-Pkg01ExistingRoot -Root $protected -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $workspace=[IO.Path]::Combine($lab,'workspace');$native::CreateNew($workspace);Assert-Pkg01ExistingRoot -Root $workspace -Clock $clock -TimeoutSeconds $TimeoutSeconds
        # Exact accepted ENV09 marker, no broad workspace skeleton needed.
        $marker=[IO.Path]::Combine($workspace,'.ggdrivepartition-workspace')
        $markerBytes=[Text.Encoding]::ASCII.GetBytes('GGDrivePartition dedicated workspace v1')
        $stream=[IO.File]::Open($marker,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$stream.Write($markerBytes,0,$markerBytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        $root=Resolve-Pkg01ApprovedScope -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $reports=[IO.Path]::Combine($root,'reports');$native::CreateNew($reports);$reports=Resolve-Patch02ExactChild -Parent $root -Name 'reports' -Directory $true
        $performance=[IO.Path]::Combine($reports,'performance');$native::CreateNew($performance);$performance=Resolve-Patch02ExactChild -Parent $reports -Name 'performance' -Directory $true
        if(-not (Test-PathWithinWorkspace -Path $performance -WorkspaceRoot $root)){throw 'Report directory escaped.'}
        $reader=Get-Patch02ReaderType
        foreach($name in @('benchmark.json','benchmark.csv','benchmark.md')){
            Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
            $parent=Resolve-Patch02ExactChild -Parent (Resolve-Patch02ExactChild -Parent $root -Name 'reports' -Directory $true) -Name 'performance' -Directory $true
            if(-not [string]::Equals($parent,$performance,[StringComparison]::Ordinal)){throw 'Report parent identity changed.'}
            $target=[IO.Path]::Combine($parent,$name)
            $tmpName='.'+$name+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
            $tmp=[IO.Path]::Combine($parent,$tmpName)
            if(-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $parent) -or -not (Test-PathWithinWorkspace -Path $tmp -WorkspaceRoot $parent)){throw 'Report child escaped.'}
            $bytes=$docs.Documents[$name]
            $stream=[IO.File]::Open($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
            $tempFile=Resolve-Patch02ExactChild -Parent $parent -Name $tmpName -Directory $false
            $staged=$reader::ReadBounded($tempFile,262144,5000)
            if(-not (Test-Perf15ReportBytes -Actual $staged -Expected $bytes)){throw 'Temporary report byte mismatch.'}
            [IO.File]::Move($tempFile,$target,$false)
            $published.Add([pscustomobject]@{RelativePath=('reports/performance/'+$name);Bytes=$bytes.Length;SHA256=(Get-Perf15ReportDigest $bytes);ReadbackVerified=$false})
            $final=Resolve-Patch02ExactChild -Parent $parent -Name $name -Directory $false
            $readback=$reader::ReadBounded($final,262144,5000)
            if(-not (Test-Perf15ReportBytes -Actual $readback -Expected $bytes)){throw 'Final report byte mismatch.'}
            $published[$published.Count-1].ReadbackVerified=$true
        }
        if(@([IO.Directory]::EnumerateFileSystemEntries($performance)|Select-Object -First 4).Count -ne 3){throw 'Unexpected final report directory shape.'}
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $r.OutputFiles=$published.ToArray();$r.OutputFileCount=3;$r.ActualLocalReportsVerified=$true;$r.FixtureSerializationStatus='PASS';$r.Reason='ExactOwnedSyntheticReportsOnly'
    }catch{
        # Never delete partial file(s) or overwrite any earlier file.
        $r.OutputFiles=$published.ToArray();$r.OutputFileCount=$published.Count
        $r.PartialOutputPreserved=$created;$r.Reason='SyntheticValidationOrLocalWriteRefused'
    }
    return [pscustomobject]$r
}
