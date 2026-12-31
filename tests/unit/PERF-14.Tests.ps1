#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/performance/run.ps1')
function Assert-Perf14Test([bool]$Condition,[string]$Label){if(-not $Condition){throw ('PERF-14: '+$Label)}}
function New-Perf14SyntheticInput {
    $rows=[Collections.Generic.List[object]]::new()
    foreach($scenario in @('stock-default','stock-tuned','core-tuned','plus-tuned','plus-crypt-active','plus-union-active')){
        foreach($cache in @('cold','warm')){
            $number=switch -CaseSensitive ($scenario){
                'stock-default' {50}
                'stock-tuned' {40}
                'core-tuned' {20}
                'plus-tuned' {30}
                'plus-crypt-active' {35}
                'plus-union-active' {45}
            }
            if($cache -ceq 'warm'){$number+=100}
            $row=[ordered]@{
                Scenario=$scenario;Cache=$cache
                TuneFlags=if($scenario -ceq 'stock-default'){'fixture-default'}else{'fixture-tuned'}
                Feature=if($scenario -ceq 'plus-crypt-active'){'crypt'}elseif($scenario -ceq 'plus-union-active'){'union'}else{'none'}
                PrivateBytes=@(($number+10),($number-10),$number)
                WorkingSetBytes=$null
                ElapsedMilliseconds=@([decimal]2.25,[decimal]1.0)
                AllocatedBytes=@(0,4)
            }
            if($scenario -ceq 'plus-tuned'){$row.WorkingSetBytes=@(10,12)}
            $rows.Add($row)
        }
    }
    return [ordered]@{SyntheticOnly=$true;Provenance=[ordered]@{Dataset='fixture-dataset-v1';Source='fixture-source-v1';Toolchain='fixture-toolchain-v1';Target='windows-amd64-fixture';Machine='fixture-machine-v1';BuildFlags='fixture-build-flags-v1'};Rows=$rows.ToArray()}
}
function ConvertTo-Perf14TestJson($value){return (ConvertTo-Json -InputObject $value -Depth 8 -Compress)}
function Assert-Perf14Refused([object]$Json){
    $r=Compare-BenchmarkResults -Json $Json
    Assert-Perf14Test ($r.Status -ceq 'BLOCKED' -and $r.ActualAcceptance -ceq 'BLOCKED' -and -not $r.SchemaValidated -and
       $r.SyntheticOnly -and -not $r.ActualBenchmarkMeasured -and $null -eq $r.Provenance -and $r.Rows.Count -eq 0 -and $r.Comparisons.Count -eq 0) 'Invalid schema refused, no partial output.'
}
$inputData=New-Perf14SyntheticInput
$json=ConvertTo-Perf14TestJson $inputData
$r=Compare-BenchmarkResults -Json $json
Assert-Perf14Test ($r.Status -ceq 'BLOCKED' -and $r.ActualAcceptance -ceq 'BLOCKED' -and $r.SyntheticOnly -and -not $r.ActualBenchmarkMeasured -and
    $r.SchemaValidated -and $r.Rows.Count -eq 12 -and $r.Comparisons.Count -eq 40) 'Complete fixed synthetic schema accepted, actual benchmark blocked.'
$stock=$r.Rows[0]
Assert-Perf14Test ($stock.Scenario -ceq 'stock-default' -and $stock.Cache -ceq 'cold' -and
    $stock.Metrics[0].Median -eq 50 -and $stock.Metrics[0].Peak -eq 60 -and $stock.Metrics[0].SampleCount -eq 3 -and
    $stock.Metrics[0].RawSamples[0] -eq 60 -and $stock.Metrics[0].RawSamples[1] -eq 40 -and $stock.Metrics[0].RawSamples[2] -eq 50) 'Odd unsorted median, peak, raw order.'
Assert-Perf14Test ($stock.Metrics[2].Median -eq [decimal]1.625 -and $stock.Metrics[2].Peak -eq [decimal]2.25 -and
    $stock.Metrics[3].Median -eq 2 -and $stock.Metrics[3].Peak -eq 4 -and $stock.Metrics[3].RawSamples[0] -eq 0) 'Even decimal median and actual synthetic zero retained.'
Assert-Perf14Test ($stock.Metrics[1].SampleCount -eq 0 -and $null -eq $stock.Metrics[1].RawSamples -and
    $null -eq $stock.Metrics[1].Median -and $null -eq $stock.Metrics[1].Peak) 'Unknown distinct from numeric zero.'
function Get-Perf14TestDelta($receipt,[string]$Scenario,[string]$Cache,[string]$Metric){
    $found=@($receipt.Comparisons | Where-Object {$_.Scenario -ceq $Scenario -and $_.Cache -ceq $Cache -and $_.Metric -ceq $Metric})
    Assert-Perf14Test ($found.Count -eq 1) 'Unique delta row.'
    return $found[0]
}
$delta=Get-Perf14TestDelta $r 'stock-tuned' 'cold' 'PrivateBytes'
Assert-Perf14Test ($delta.BaselineScenario -ceq 'stock-default' -and $delta.MedianDelta -eq -10 -and $delta.PeakDelta -eq -10) 'Intentional tune delta.'
$delta=Get-Perf14TestDelta $r 'core-tuned' 'warm' 'PrivateBytes'
Assert-Perf14Test ($delta.BaselineScenario -ceq 'stock-tuned' -and $delta.MedianDelta -eq -20 -and $delta.PeakDelta -eq -20 -and
    $r.Rows[5].Metrics[0].Median -eq 120) 'Matched warm cache; no cold substitution.'
$delta=Get-Perf14TestDelta $r 'plus-tuned' 'cold' 'WorkingSetBytes'
Assert-Perf14Test ($null -eq $delta.MedianDelta -and $null -eq $delta.PeakDelta) 'Unknown baseline delta remains null.'
$delta=Get-Perf14TestDelta $r 'plus-crypt-active' 'cold' 'PrivateBytes'
Assert-Perf14Test ($delta.BaselineScenario -ceq 'plus-tuned' -and $delta.MedianDelta -eq 5) 'Crypt compared separately against tuned Plus.'
$delta=Get-Perf14TestDelta $r 'plus-union-active' 'cold' 'PrivateBytes'
Assert-Perf14Test ($delta.BaselineScenario -ceq 'plus-tuned' -and $delta.MedianDelta -eq 15) 'Union compared separately against tuned Plus.'
$onlyBase=New-Perf14SyntheticInput
$onlyBase.Rows=@($onlyBase.Rows[0..7])
$b=Compare-BenchmarkResults -Json (ConvertTo-Perf14TestJson $onlyBase)
Assert-Perf14Test ($b.SchemaValidated -and $b.Rows.Count -eq 8 -and $b.Comparisons.Count -eq 24) 'Feature scenarios optional only as complete pairs.'
$rev=New-Perf14SyntheticInput
[Array]::Reverse($rev.Rows)
Assert-Perf14Test ((ConvertTo-Perf14TestJson (Compare-BenchmarkResults -Json (ConvertTo-Perf14TestJson $rev))) -ceq (ConvertTo-Perf14TestJson $r)) 'Deterministic table order.'
Assert-Perf14Test ((ConvertTo-Perf14TestJson $inputData) -ceq $json) 'Input unchanged.'
# Decorated native string must be interpreted via intrinsic base and reflected
# native Length, not a caller ScriptProperty or a conversion callback.
$script:Perf14EtsGetterCalls=0
# String instance ETS metadata needs a retained PSObject, not a transient
# wrapper from repeatedly accessing PSObject on a plain native string.
# Add-Member -PassThru creates the documented retained string wrapper.
$nativeFixtureString=[string]::new($json.ToCharArray())
[psobject]$decorated=Add-Member -InputObject $nativeFixtureString -MemberType NoteProperty -Name Perf14FixtureWrapper -Value $true -PassThru
$decorated.PSObject.Members.Add([System.Management.Automation.PSScriptProperty]::new('Length',{
    $script:Perf14EtsGetterCalls++
    throw 'Attached getter must not run'
}))
$decorated.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('ToString',{
    $script:Perf14EtsGetterCalls++
    throw 'Attached converter must not run'
}))
Assert-Perf14Test ($decorated.PSObject.Members['Perf14FixtureWrapper'] -is [System.Management.Automation.PSNoteProperty] -and
    $decorated.PSObject.Members['Length'] -is [System.Management.Automation.PSScriptProperty] -and
    $decorated.PSObject.Members['ToString'] -is [System.Management.Automation.PSScriptMethod]) 'Decorated string callback metadata installed.'
$decoratedResult=Compare-BenchmarkResults -Json $decorated
Assert-Perf14Test ($decoratedResult.SchemaValidated -and (ConvertTo-Perf14TestJson $decoratedResult) -ceq (ConvertTo-Perf14TestJson $r) -and $script:Perf14EtsGetterCalls -eq 0) 'Decorated native string parsed without attached getter.'
$custom=[pscustomobject]@{Kind='Not a native string'}
Add-Member -InputObject $custom -MemberType ScriptProperty -Name Length -Value {
    $script:Perf14EtsGetterCalls++
    throw 'Custom getter must not run'
}
Add-Member -InputObject $custom -MemberType ScriptMethod -Name ToString -Value {
    $script:Perf14EtsGetterCalls++
    throw 'Custom conversion must not run'
} -Force
Assert-Perf14Refused $custom
Assert-Perf14Test ($script:Perf14EtsGetterCalls -eq 0) 'Unsupported custom object refused before getters/conversion.'

foreach($bad in @($null,42,'','{}','[]',('x'*65537),($json+'x'),$json.Replace('"SyntheticOnly":true','"SyntheticOnly":false'),$json.Replace('"SyntheticOnly":true','"SyntheticOnly":true,"SyntheticOnly":true'),$json.Replace('"Dataset":','"dataset":'),$json.Replace('"Source":','"Source":"fixture-source-v1","Source":'),$json.Replace('"PrivateBytes":','"PrivateBytes":null,"PrivateBytes":'),$json.Replace('fixture-source-v1','fixture-source-v2'),$json.Replace('fixture-build-flags-v1','fixture-build-flags-v2'),$json.Replace('fixture-machine-v1','actual-machine'),$json.Replace('fixture-default','fixture-tuned'),$json.Replace('stock-default','stock-tuned'),$json.Replace('plus-crypt-active','plus-union-active'),$json.Replace('"Feature":"crypt"','"Feature":"none"'),$json.Replace('"Cache":"cold"','"Cache":"warm"'),$json.Replace('"Cache":"cold"','"Cache":"cold\u0000"'),$json.Replace('"PrivateBytes":','"privateBytes":'),$json.Replace('[60,40,50]','[-1]'),$json.Replace('[60,40,50]','[1.5]'),$json.Replace('[60,40,50]','[1e2]'),$json.Replace('[60,40,50]','[true]'),$json.Replace('[60,40,50]','["1"]'),$json.Replace('[60,40,50]','[null]'),$json.Replace('[60,40,50]','[]'),$json.Replace('[60,40,50]','[1000000000000]'),$json.Replace('[60,40,50]','[01]'),$json.Replace('[60,40,50]','[NaN]'),$json.Replace('[60,40,50]',('['+(@(1)*33 -join ',')+']')),$json.Replace('2.25','2.1234567'))){
    Assert-Perf14Refused $bad
}
$unpaired=New-Perf14SyntheticInput
$unpaired.Rows=@($unpaired.Rows[0..10])
Assert-Perf14Refused (ConvertTo-Perf14TestJson $unpaired)
$missing=New-Perf14SyntheticInput
$missing.Rows=@($missing.Rows[1..11])
Assert-Perf14Refused (ConvertTo-Perf14TestJson $missing)
# Pure fixture on actual owning Windows CI; no machine/process/cache observation.
$owning=$IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and
    $env:GITHUB_EVENT_NAME -ceq 'pull_request' -and $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and
    $env:GITHUB_BASE_REF -ceq 'main' -and $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-195(?:-[0-9]{3})*\z'
if(-not $owning){Write-Host 'PERF-14 LIVE SKIP: non-owning context, no actual Windows fixture evidence.';return}
$evidence=[ordered]@{Id='PERF-14';Status='BLOCKED';FixtureGateTestStatus='PASS';SyntheticOnly=$true;ActualBenchmarkMeasured=$false;ComputedTable=$r;OddEvenMedianVerified=$true;PeakVerified=$true;UnknownPreserved=$true;MalformedAndMismatchRefused=$true;RawSamplesPreserved=$true;DeterministicOrder=$true;DecoratedStringAndCustomObjectGetterNotInvoked=$true;NoExternalActions=$true}
Write-Host ('PERF-14 ACTUAL SYNTHETIC MATH GATE: '+(ConvertTo-Json -InputObject $evidence -Depth 12 -Compress))
