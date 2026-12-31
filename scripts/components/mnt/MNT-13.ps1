# Pure synthetic observation evaluator. No process, drive, RC, filesystem or executable access.
function Wait-MountAvailable {
    [CmdletBinding()]
    param([object]$Drive,[object]$Timeout,[object]$SyntheticObservationsJson,[switch]$SyntheticFixture)
    $r=[ordered]@{
        Id='MNT-13'; Status='Unknown'; Reason='NotObserved'; SyntheticFixtureOnly=$true
        SyntheticWouldBeAvailable=$false; ActualMountAvailable=$false; ExplorerVerified=$false
        ActualAcceptance='BLOCKED'; SamplesChecked=0; NoRuntimeProbe=$true; NoExecution=$true; NoMutation=$true
    }
    if (-not $SyntheticFixture -or $Drive -isnot [string] -or -not [string]::Equals($Drive,'X:',[StringComparison]::Ordinal) -or
        $Timeout -isnot [int] -or $Timeout -lt 1 -or $Timeout -gt 300000 -or
        $SyntheticObservationsJson -isnot [string] -or $SyntheticObservationsJson.Length -lt 2 -or $SyntheticObservationsJson.Length -gt 65536) {
        $r.Reason='InvalidFixtureInput'; return [pscustomobject]$r
    }
    $doc=$null
    try {
        $opt=[System.Text.Json.JsonDocumentOptions]::new(); $opt.MaxDepth=4
        $doc=[System.Text.Json.JsonDocument]::Parse($SyntheticObservationsJson,$opt)
        $root=$doc.RootElement
        if ($root.ValueKind -ne [System.Text.Json.JsonValueKind]::Array -or $root.GetArrayLength() -lt 1 -or $root.GetArrayLength() -gt 256) { throw 'shape' }
        $last=-1; $terminal=$false; $eq=[StringComparison]::Ordinal
        foreach($sample in $root.EnumerateArray()) {
            if ($terminal -or $sample.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { throw 'trace shape' }
            $fields=[System.Collections.Generic.Dictionary[string,System.Text.Json.JsonElement]]::new([StringComparer]::Ordinal)
            $expected=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach($k in @('source','elapsedMs','process','identity','letter')) { [void]$expected.Add($k) }
            foreach($prop in $sample.EnumerateObject()) {
                if (-not $expected.Contains($prop.Name) -or $fields.ContainsKey($prop.Name)) { throw 'field' }
                $fields.Add($prop.Name,$prop.Value)
            }
            if ($fields.Count -ne $expected.Count) { throw 'missing' }
            foreach($k in @('source','process','identity','letter')) {
                if ($fields[$k].ValueKind -ne [System.Text.Json.JsonValueKind]::String) { throw 'type' }
            }
            if (-not [string]::Equals($fields['source'].GetString(),'ggdp_fixture:',$eq)) { throw 'source' }
            $p=$fields['process'].GetString(); $i=$fields['identity'].GetString(); $l=$fields['letter'].GetString()
            $rules=@{process=@('Running','Exited','Unknown');identity=@('Matches','Wrong','Unknown');letter=@('Visible','Absent','Unknown')}
            foreach($k in $rules.Keys) {
                $allowed=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                foreach($v in $rules[$k]) { [void]$allowed.Add($v) }
                if (-not $allowed.Contains($fields[$k].GetString())) { throw 'enum' }
            }
            $elapsed=[int]0
            if ($fields['elapsedMs'].ValueKind -ne [System.Text.Json.JsonValueKind]::Number -or
                $fields['elapsedMs'].GetRawText() -cnotmatch '\A(?:0|[1-9][0-9]{0,5})\z' -or
                -not $fields['elapsedMs'].TryGetInt32([ref]$elapsed) -or $elapsed -gt 300000 -or
                $elapsed -le $last -or ($last -eq -1 -and $elapsed -ne 0)) { throw 'clock' }
            $last=$elapsed; $r.SamplesChecked++
            if ($elapsed -ge $Timeout) { $r.Status='Timeout'; $r.Reason='DeadlineReached'; $terminal=$true }
            elseif ([string]::Equals($p,'Exited',$eq)) { $r.Status='Error'; $r.Reason='ProcessExited'; $terminal=$true }
            elseif ([string]::Equals($i,'Wrong',$eq)) { $r.Status='Error'; $r.Reason='IdentityMismatch'; $terminal=$true }
            elseif ([string]::Equals($p,'Running',$eq) -and [string]::Equals($i,'Matches',$eq) -and [string]::Equals($l,'Visible',$eq)) {
                $r.Status='SyntheticAvailable'; $r.Reason='FixtureProcessAndLetterObserved'
                $r.SyntheticWouldBeAvailable=$true; $terminal=$true
            }
            elseif ([string]::Equals($p,'Unknown',$eq) -or [string]::Equals($i,'Unknown',$eq) -or [string]::Equals($l,'Unknown',$eq)) {
                $r.Status='Unknown'; $r.Reason='ObservationUnknown'
            } else { $r.Status='Waiting'; $r.Reason='LetterNotReady' }
        }
        if (-not $terminal) { $r.Status='Unknown'; $r.Reason='IncompleteTrace' }
    } catch { $r.Status='Unknown'; $r.Reason='MalformedFixture'; $r.SyntheticWouldBeAvailable=$false; $r.SamplesChecked=0 }
    finally { if ($null -ne $doc) { $doc.Dispose() } }
    return [pscustomobject]$r
}
