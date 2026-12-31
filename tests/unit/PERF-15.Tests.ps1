#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'Windows synthetic report fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/performance/run.ps1')
function Assert-Perf15Test([bool]$Condition,[string]$Code){if(-not $Condition){throw ('PERF-15 synthetic reporting: '+$Code)}}
function New-Perf15FixtureInput {
    $rows=@(foreach($scenario in @('stock-default','stock-tuned','core-tuned','plus-tuned')){
        foreach($cache in @('cold','warm')){
            $samples=if($scenario -ceq 'stock-tuned'){@(10,12,14)}else{@(10,20,30)}
            [ordered]@{
                Scenario=$scenario;Cache=$cache;TuneFlags=if($scenario -ceq 'stock-default'){'fixture-default'}else{'fixture-tuned'}
                Feature='none';PrivateBytes=$samples;WorkingSetBytes=$null;ElapsedMilliseconds=@([decimal]1.25,[decimal]2.5);AllocatedBytes=@(0,4)
            }
        }
    })
    return [ordered]@{
        SyntheticOnly=$true
        Provenance=[ordered]@{Dataset='fixture-dataset-v1';Source='fixture-source-v1';Toolchain='fixture-toolchain-v1';Target='windows-amd64-fixture';Machine='fixture-machine-v1';BuildFlags='fixture-build-flags-v1'}
        Rows=$rows
    }
}
$temp=ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\'))
$setup=[Diagnostics.Stopwatch]::StartNew()
Assert-Pkg01ExistingRoot -Root $temp -Clock $setup -TimeoutSeconds 30
Assert-Perf15Test (([IO.DriveInfo]::new([IO.Path]::GetPathRoot($temp))).DriveFormat -ceq 'NTFS') 'fixed physical NTFS temp'
function Get-Perf15SyntheticCaseNames {
    # Name-only bounded count of this fixture prefix, never read other temp files.
    $names=[Collections.Generic.List[string]]::new();$count=0
    foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($temp)){
        $count++;if($count -gt 4096){throw 'Synthetic case observation bound.'}
        $name=[IO.Path]::GetFileName($entry)
        if($name -cmatch '\AGGDP-PERF15-[0-9a-f]{32}\z'){$names.Add($name)}
    }
    $names.ToArray()
}
$before=@(Get-Perf15SyntheticCaseNames|Sort-Object)
$bad=New-Perf15FixtureInput;$bad.Provenance.Machine='=SYNTHETIC_FORMULA'
$invalid=Write-BenchmarkReport -SyntheticFixture -Json (ConvertTo-Json -InputObject $bad -Depth 10 -Compress)
Assert-Perf15Test ($invalid.Status -ceq 'BLOCKED' -and $invalid.OutputFileCount -eq 0 -and $null -eq $invalid.CaseFixtureId -and -not $invalid.PartialOutputPreserved) 'invalid provenance creates no output'
$bad=New-Perf15FixtureInput;$bad.Rows[0].PrivateBytes=@(-1,2)
$invalid=Write-BenchmarkReport -SyntheticFixture -Json (ConvertTo-Json -InputObject $bad -Depth 10 -Compress)
Assert-Perf15Test ($invalid.OutputFileCount -eq 0 -and $null -eq $invalid.CaseFixtureId -and -not $invalid.ActualLocalReportsVerified) 'invalid samples create no output'
$raw=ConvertTo-Json -InputObject (New-Perf15FixtureInput) -Depth 10 -Compress
$denied=Write-BenchmarkReport -Json $raw
Assert-Perf15Test ($denied.OutputFileCount -eq 0 -and $null -eq $denied.CaseFixtureId) 'explicit fixture required'
$after=@(Get-Perf15SyntheticCaseNames|Sort-Object)
Assert-Perf15Test (@(Compare-Object -ReferenceObject $before -DifferenceObject $after -CaseSensitive).Count -eq 0) 'invalid inputs created no case directories'
# A caller's ETS-decorated string must not run a Length getter or method.
# Use the existing positive report run, not an extra output case.
$script:Perf15JsonEtsCalls=0
# Retain the documented Add-Member -PassThru PSObject wrapper for a string.
$nativeFixtureString=[Text.UTF8Encoding]::new($false,$true).GetString([Text.UTF8Encoding]::new($false,$true).GetBytes($raw))
[psobject]$decoratedRaw=Add-Member -InputObject $nativeFixtureString -MemberType NoteProperty -Name Perf15FixtureWrapper -Value $true -PassThru
$decoratedRaw.PSObject.Members.Add([System.Management.Automation.PSScriptProperty]::new('Length',{$script:Perf15JsonEtsCalls++;throw 'Caller JSON Length invoked.'}))
$decoratedRaw.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('ToString',{$script:Perf15JsonEtsCalls++;throw 'Caller JSON ToString invoked.'}))
Assert-Perf15Test ($decoratedRaw.PSObject.Members['Perf15FixtureWrapper'] -is [System.Management.Automation.PSNoteProperty] -and
    $decoratedRaw.PSObject.Members['Length'] -is [System.Management.Automation.PSScriptProperty] -and
    $decoratedRaw.PSObject.Members['ToString'] -is [System.Management.Automation.PSScriptMethod]) 'caller string ETS callbacks attached'
$first=Write-BenchmarkReport -SyntheticFixture -Json $decoratedRaw -TimeoutSeconds 60
Assert-Perf15Test ($script:Perf15JsonEtsCalls -eq 0) 'caller JSON callbacks not invoked'
Assert-Perf15Test ($first.Status -ceq 'BLOCKED' -and $first.ActualAcceptance -ceq 'BLOCKED' -and $first.FixtureSerializationStatus -ceq 'PASS' -and
    $first.SyntheticAggregationValidated -and $first.ActualLocalReportsVerified -and $first.OutputFileCount -eq 3 -and $first.RowCount -eq 8 -and $first.ComparisonCount -eq 24 -and
    -not $first.ActualBenchmarkMeasured -and -not $first.PartialOutputPreserved -and $first.NoExecutableRun -and $first.NoBenchmarkRun -and $first.NoNetwork -and $first.NoActualCacheAccess -and $first.NoUserData -and $first.NoOverwrite -and $first.NoDelete -and $first.NoRelease) 'actual owned report files only'
function Get-Perf15TestOutput([string]$CaseId){
    Assert-Perf15Test ($CaseId -cmatch '\A[0-9a-f]{32}\z') 'case ID'
    $base=Resolve-Patch02ExactChild -Parent $temp -Name ('GGDP-PERF15-'+$CaseId) -Directory $true
    $lab=Resolve-Patch02ExactChild -Parent $base -Name 'lab' -Directory $true
    $protected=Resolve-Patch02ExactChild -Parent $base -Name 'synthetic-protected' -Directory $true
    $workspace=Resolve-Patch02ExactChild -Parent $lab -Name 'workspace' -Directory $true
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $verified=Resolve-Pkg01ApprovedScope -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) -Clock $clock -TimeoutSeconds 30
    $reports=Resolve-Patch02ExactChild -Parent $verified -Name 'reports' -Directory $true
    $performance=Resolve-Patch02ExactChild -Parent $reports -Name 'performance' -Directory $true
    [pscustomobject]@{Performance=$performance;Protected=$protected}
}
$own=Get-Perf15TestOutput $first.CaseFixtureId
$reader=Get-Patch02ReaderType
$files=[ordered]@{};$hashes=[ordered]@{}
foreach($name in @('benchmark.json','benchmark.csv','benchmark.md')){
    $file=Resolve-Patch02ExactChild -Parent $own.Performance -Name $name -Directory $false
    $bytes=$reader::ReadBounded($file,262144,5000)
    $files[$name]=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    $hashes[$name]=Get-Perf15ReportDigest $bytes
    $record=@($first.OutputFiles|Where-Object {$_.RelativePath -ceq ('reports/performance/'+$name)})
    Assert-Perf15Test ($record.Count -eq 1 -and $record[0].Bytes -eq $bytes.Length -and $record[0].SHA256 -ceq $hashes[$name] -and $record[0].ReadbackVerified) 'independent report native bytes/hash'
    Assert-Perf15Test ($files[$name].EndsWith([string][char]10,[StringComparison]::Ordinal) -and -not $files[$name].Contains([char]13) -and $bytes[0] -ne 239) 'canonical UTF8 LF no BOM'
}
Assert-Perf15Test (@([IO.Directory]::EnumerateFileSystemEntries($own.Performance)|Select-Object -First 4).Count -eq 3) 'only three final report files'
$doc=ConvertFrom-Json -InputObject $files['benchmark.json'] -AsHashtable -Depth 20
Assert-Perf15Test ($doc.Status -ceq 'BLOCKED' -and $doc.SyntheticOnly -and -not $doc.ActualBenchmarkMeasured -and
    $null -eq $doc.ActualMachine -and $null -eq $doc.ActualWindowsVersion -and $null -eq $doc.ActualWinFspVersion -and $null -eq $doc.ActualWorkload) 'no observed machine/runtime claims'
$rows=@($doc.Rows|Where-Object {$_.Scenario -ceq 'stock-default' -and $_.Cache -ceq 'cold'})
Assert-Perf15Test ($rows.Count -eq 1) 'exact raw row'
$private=@($rows[0].Metrics|Where-Object {$_.Metric -ceq 'PrivateBytes'})[0]
$unknown=@($rows[0].Metrics|Where-Object {$_.Metric -ceq 'WorkingSetBytes'})[0]
$elapsed=@($rows[0].Metrics|Where-Object {$_.Metric -ceq 'ElapsedMilliseconds'})[0]
Assert-Perf15Test (($private.RawSamples -join ',') -ceq '10,20,30' -and $private.Median -eq 20 -and $private.Peak -eq 30 -and $private.SampleCount -eq 3 -and
    $null -eq $unknown.RawSamples -and $null -eq $unknown.Median -and $null -eq $unknown.Peak -and $unknown.SampleCount -eq 0 -and
    [decimal]$elapsed.Median -eq [decimal]1.875 -and [decimal]$elapsed.Peak -eq [decimal]2.5) 'raw samples, unknown and decimal medians preserved'
$delta=@($doc.Comparisons|Where-Object {$_.Scenario -ceq 'stock-tuned' -and $_.Cache -ceq 'cold' -and $_.Metric -ceq 'PrivateBytes'})[0]
Assert-Perf15Test ($delta.BaselineScenario -ceq 'stock-default' -and $delta.MedianDelta -eq -8 -and $delta.PeakDelta -eq -16) 'same cache/metric baseline deltas'
$csvRows=@(ConvertFrom-Csv -InputObject ($files['benchmark.csv']))
Assert-Perf15Test ($csvRows.Count -eq 56) 'CSV measurement+comparison row count'
$csvKnown=@($csvRows|Where-Object {$_.kind -ceq 'measurement' -and $_.scenario -ceq 'stock-default' -and $_.cache -ceq 'cold' -and $_.metric -ceq 'PrivateBytes'})[0]
$csvUnknown=@($csvRows|Where-Object {$_.kind -ceq 'measurement' -and $_.scenario -ceq 'stock-default' -and $_.cache -ceq 'cold' -and $_.metric -ceq 'WorkingSetBytes'})[0]
Assert-Perf15Test ($csvKnown.raw_samples -ceq '10;20;30' -and $csvKnown.median -ceq '20' -and $csvUnknown.raw_samples -ceq 'UNKNOWN' -and $csvUnknown.median -ceq 'UNKNOWN') 'CSV raw samples/unknown preserved'
Assert-Perf15Test ($files['benchmark.md'].Contains('NOT an actual benchmark') -and $files['benchmark.md'].Contains('UNKNOWN is not zero') -and $files['benchmark.md'].Contains('10;20;30')) 'Markdown context and raw samples'
# Protected synthetic sibling sentinel, prior outputs retained across re-run.
$sentinel=Join-Path $own.Protected 'sentinel.txt'
$sentinelBytes=[Text.Encoding]::ASCII.GetBytes('Synthetic protected report sentinel.')
$stream=[IO.File]::Open($sentinel,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
try{$stream.Write($sentinelBytes,0,$sentinelBytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
$sentinelHash=Get-Perf15ReportDigest ($reader::ReadBounded($sentinel,4096,3000))
$second=Write-BenchmarkReport -SyntheticFixture -Json $raw -TimeoutSeconds 60
Assert-Perf15Test ($second.FixtureSerializationStatus -ceq 'PASS' -and $second.CaseFixtureId -cne $first.CaseFixtureId) 'fresh independent case'
$secondOwn=Get-Perf15TestOutput $second.CaseFixtureId
foreach($name in @('benchmark.json','benchmark.csv','benchmark.md')){
    $oldPath=Resolve-Patch02ExactChild -Parent $own.Performance -Name $name -Directory $false
    $newPath=Resolve-Patch02ExactChild -Parent $secondOwn.Performance -Name $name -Directory $false
    Assert-Perf15Test ((Get-Perf15ReportDigest ($reader::ReadBounded($oldPath,262144,5000))) -ceq $hashes[$name] -and
        (Get-Perf15ReportDigest ($reader::ReadBounded($newPath,262144,5000))) -ceq $hashes[$name]) 'deterministic reports, prior bytes unchanged'
}
Assert-Perf15Test ((Get-Perf15ReportDigest ($reader::ReadBounded($sentinel,4096,3000))) -ceq $sentinelHash) 'protected sentinel unchanged'
$summary=[ordered]@{Id='PERF-15';Status='BLOCKED';FixtureGateTestStatus='PASS';ActualAcceptance='BLOCKED';ActualLocalReportsVerified=$true;SyntheticAggregationValidated=$true
    OutputFiles=$first.OutputFiles;Rows=8;Comparisons=24;RawSamplesPreserved=$true;UnknownNullPreserved=$true;CsvAndMarkdownVerified=$true;Deterministic=$true
    InvalidInputNoOutput=$true;JsonEtsCallbacksNotInvoked=$true;PriorReportsUnchanged=$true;ProtectedSentinelUnchanged=$true;ActualBenchmarkMeasured=$false;NoExecutableRun=$true;NoRelease=$true}
Write-Host ('PERF-15 ACTUAL BLOCKED FIXTURE GATE '+($summary|ConvertTo-Json -Depth 6 -Compress))
