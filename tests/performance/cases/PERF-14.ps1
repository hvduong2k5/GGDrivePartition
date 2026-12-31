#requires -Version 7.2
# PERF-14 strictly synthetic, bounded JSON -> deterministic comparable table.
function Get-Perf14Fields {
    param([System.Text.Json.JsonElement]$Element,[string[]]$Names)
    if($Element.ValueKind -ne [System.Text.Json.JsonValueKind]::Object){throw 'Expected object.'}
    $expected=[Collections.Generic.HashSet[string]]::new($Names,[StringComparer]::Ordinal)
    $fields=[Collections.Generic.Dictionary[string,System.Text.Json.JsonElement]]::new([StringComparer]::Ordinal)
    foreach($member in $Element.EnumerateObject()){
        if(-not $expected.Contains($member.Name) -or -not $fields.TryAdd($member.Name,$member.Value)){throw 'Unexpected or duplicate field.'}
    }
    if($fields.Count -ne $expected.Count){throw 'Missing field.'}
    return ,$fields
}
function Get-Perf14ExactString {
    param([System.Text.Json.JsonElement]$Element)
    if($Element.ValueKind -ne [System.Text.Json.JsonValueKind]::String){throw 'Expected string.'}
    return $Element.GetString()
}
function Get-Perf14Metric {
    param([System.Text.Json.JsonElement]$Element,[string]$Metric,[string]$Unit,[string]$Method)
    if($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Null){
        return [pscustomobject][ordered]@{Metric=$Metric;Unit=$Unit;Method=$Method;SampleCount=0;RawSamples=$null;Median=$null;Peak=$null}
    }
    if($Element.ValueKind -ne [System.Text.Json.JsonValueKind]::Array -or $Element.GetArrayLength() -lt 1 -or $Element.GetArrayLength() -gt 32){throw 'Invalid sample array.'}
    $samples=[Collections.Generic.List[object]]::new()
    $ordered=[Collections.Generic.List[decimal]]::new()
    foreach($elementValue in $Element.EnumerateArray()){
        if($elementValue.ValueKind -ne [System.Text.Json.JsonValueKind]::Number){throw 'Sample not a JSON number.'}
        $raw=$elementValue.GetRawText()
        # Strict decimal syntax, no coercion, exponent, NaN, negative or leading-zero alias.
        if($Unit -ceq 'bytes'){
            if($raw -cnotmatch '\A(?:0|[1-9][0-9]{0,11})\z'){throw 'Invalid byte count.'}
            [long]$value=[long]::Parse($raw,[Globalization.CultureInfo]::InvariantCulture)
        }else{
            if($raw -cnotmatch '\A(?:0|[1-9][0-9]{0,11})(?:\.[0-9]{1,6})?\z'){throw 'Invalid elapsed count.'}
            [decimal]$value=[decimal]::Parse($raw,[Globalization.NumberStyles]::AllowDecimalPoint,[Globalization.CultureInfo]::InvariantCulture)
        }
        $samples.Add($value)
        $ordered.Add([decimal]$value)
        Clear-Variable -Name value
    }
    $ordered.Sort()
    $count=$ordered.Count
    $middle=[int][Math]::Floor($count/2)
    [decimal]$median=$ordered[$middle]
    if($count%2 -eq 0){$median=($ordered[$middle-1]+$ordered[$middle])/[decimal]2}
    return [pscustomobject][ordered]@{Metric=$Metric;Unit=$Unit;Method=$Method;SampleCount=$count;RawSamples=$samples.ToArray();Median=$median;Peak=$ordered[$count-1]}
}
function Compare-BenchmarkResults {
    [CmdletBinding()]
    param([object]$Json)
    $result=[ordered]@{Id='PERF-14';Status='BLOCKED';ActualAcceptance='BLOCKED';SyntheticOnly=$true;ActualBenchmarkMeasured=$false;SchemaValidated=$false;Reason='Synthetic benchmark schema refused';Provenance=$null;Rows=@();Comparisons=@()}
    if($null -eq $Json){return [pscustomobject]$result}
    $document=$null
    try {
        # Intrinsic native object only: do not invoke attached ETS getters,
        # caller methods, conversion callbacks or a shadowed Length member.
        $baseJson=$Json.PSObject.BaseObject
        if($null -eq $baseJson -or [object].GetMethod('GetType',[type[]]@()).Invoke($baseJson,[object[]]@()) -ne [string]){return [pscustomobject]$result}
        $length=[string].GetProperty('Length').GetValue($baseJson)
        if($length -lt 1 -or $length -gt 65536){return [pscustomobject]$result}
        $strictUtf8=[Text.UTF8Encoding]::new($false,$true)
        $freshJson=$strictUtf8.GetString($strictUtf8.GetBytes($baseJson))
        if([regex]::IsMatch($freshJson,'[^\x09\x0a\x0d\x20-\x7e]')){return [pscustomobject]$result}
        $options=[System.Text.Json.JsonDocumentOptions]::new()
        $options.MaxDepth=8
        $options.AllowTrailingCommas=$false
        $options.CommentHandling=[System.Text.Json.JsonCommentHandling]::Disallow
        $document=[System.Text.Json.JsonDocument]::Parse($freshJson,$options)
        $root=Get-Perf14Fields -Element $document.RootElement -Names @('SyntheticOnly','Provenance','Rows')
        if($root['SyntheticOnly'].ValueKind -ne [System.Text.Json.JsonValueKind]::True){throw 'Synthetic flag required.'}
        $provenance=[ordered]@{Dataset='fixture-dataset-v1';Source='fixture-source-v1';Toolchain='fixture-toolchain-v1';Target='windows-amd64-fixture';Machine='fixture-machine-v1';BuildFlags='fixture-build-flags-v1'}
        $given=Get-Perf14Fields -Element $root['Provenance'] -Names @($provenance.Keys)
        foreach($field in $provenance.Keys){
            if(-not [string]::Equals((Get-Perf14ExactString -Element $given[$field]),$provenance[$field],[StringComparison]::Ordinal)){throw 'Non-comparable provenance.'}
        }
        $scenarios=@('stock-default','stock-tuned','core-tuned','plus-tuned','plus-crypt-active','plus-union-active')
        $caches=@('cold','warm')
        $metricDefs=@(
            @{Metric='PrivateBytes';Unit='bytes';Method='fixture-private-bytes'},
            @{Metric='WorkingSetBytes';Unit='bytes';Method='fixture-working-set-bytes'},
            @{Metric='ElapsedMilliseconds';Unit='milliseconds';Method='fixture-elapsed-ms'},
            @{Metric='AllocatedBytes';Unit='bytes';Method='fixture-allocated-bytes'}
        )
        if($root['Rows'].ValueKind -ne [System.Text.Json.JsonValueKind]::Array -or $root['Rows'].GetArrayLength() -lt 8 -or $root['Rows'].GetArrayLength() -gt 12){throw 'Invalid scenario row count.'}
        $rows=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        foreach($rawRow in $root['Rows'].EnumerateArray()){
            $row=Get-Perf14Fields -Element $rawRow -Names @('Scenario','Cache','TuneFlags','Feature','PrivateBytes','WorkingSetBytes','ElapsedMilliseconds','AllocatedBytes')
            $scenario=Get-Perf14ExactString -Element $row['Scenario']
            $cache=Get-Perf14ExactString -Element $row['Cache']
            if([Array]::IndexOf([string[]]$scenarios,$scenario) -lt 0 -or [Array]::IndexOf([string[]]$caches,$cache) -lt 0){throw 'Unexpected scenario or cache identity.'}
            $tune=if($scenario -ceq 'stock-default'){'fixture-default'}else{'fixture-tuned'}
            $feature=if($scenario -ceq 'plus-crypt-active'){'crypt'}elseif($scenario -ceq 'plus-union-active'){'union'}else{'none'}
            if(-not [string]::Equals((Get-Perf14ExactString -Element $row['TuneFlags']),$tune,[StringComparison]::Ordinal) -or
                -not [string]::Equals((Get-Perf14ExactString -Element $row['Feature']),$feature,[StringComparison]::Ordinal)){throw 'Non-comparable scenario settings.'}
            $metrics=[Collections.Generic.List[object]]::new()
            foreach($def in $metricDefs){
                $metrics.Add((Get-Perf14Metric -Element $row[$def.Metric] -Metric $def.Metric -Unit $def.Unit -Method $def.Method))
            }
            $entry=[pscustomobject][ordered]@{Scenario=$scenario;Cache=$cache;TuneFlags=$tune;Feature=$feature;Metrics=$metrics.ToArray()}
            if(-not $rows.TryAdd(($scenario+'|'+$cache),$entry)){throw 'Duplicate scenario/cache.'}
        }
        $outputRows=[Collections.Generic.List[object]]::new()
        $comparisons=[Collections.Generic.List[object]]::new()
        foreach($scenario in $scenarios){
            $hasCold=$rows.ContainsKey($scenario+'|cold')
            $hasWarm=$rows.ContainsKey($scenario+'|warm')
            if($hasCold -ne $hasWarm -or (-not $hasCold -and [Array]::IndexOf([string[]]$scenarios,$scenario) -lt 4)){throw 'Missing complete scenario pair.'}
            if(-not $hasCold){continue}
            $baseline=switch -CaseSensitive ($scenario){
                'stock-default' {$null}
                'stock-tuned' {'stock-default'}
                'core-tuned' {'stock-tuned'}
                'plus-tuned' {'stock-tuned'}
                'plus-crypt-active' {'plus-tuned'}
                'plus-union-active' {'plus-tuned'}
            }
            foreach($cache in $caches){
                $actual=$rows[$scenario+'|'+$cache]
                $outputRows.Add($actual)
                if($null -eq $baseline){continue}
                $base=$rows[$baseline+'|'+$cache]
                for($index=0;$index -lt $metricDefs.Count;$index++){
                    $currentMetric=$actual.Metrics[$index]
                    $baseMetric=$base.Metrics[$index]
                    # Each baseline is same cache, metric, unit, provenance. Never
                    # compare unknown to zero or feature-active to stock directly.
                    $medianDelta=$null;$peakDelta=$null
                    if($null -ne $currentMetric.Median -and $null -ne $baseMetric.Median){
                        $medianDelta=[decimal]$currentMetric.Median-[decimal]$baseMetric.Median
                        $peakDelta=[decimal]$currentMetric.Peak-[decimal]$baseMetric.Peak
                    }
                    $comparisons.Add([pscustomobject][ordered]@{Scenario=$scenario;BaselineScenario=$baseline;Cache=$cache;Metric=$currentMetric.Metric;Unit=$currentMetric.Unit;Method=$currentMetric.Method;MedianDelta=$medianDelta;PeakDelta=$peakDelta})
                }
            }
        }
        $result.SchemaValidated=$true
        $result.Reason='Synthetic comparable arithmetic only; actual benchmark acceptance blocked'
        $result.Provenance=[pscustomobject]$provenance
        $result.Rows=$outputRows.ToArray()
        $result.Comparisons=$comparisons.ToArray()
    }catch{
        # No raw input, paths, exception messages or partial arithmetic returned.
    }finally{
        if($null -ne $document){$document.Dispose()}
    }
    return [pscustomobject]$result
}
