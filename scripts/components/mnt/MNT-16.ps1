# Pure synthetic state mapping; no OS process, drive, user paths or RC.
function Get-MountStatus {
    [CmdletBinding()]
    param([object]$SyntheticObservationJson,[switch]$SyntheticFixture)
    $r=[ordered]@{
        Id='MNT-16'; Status='Error'; Reason='NotObserved'; PID=$null; Remote=$null; Cache=$null; Timestamp=$null
        SyntheticFixtureOnly=$true; ActualMountStatusVerified=$false; ActualAcceptance='BLOCKED'
        NoRuntimeProbe=$true; NoExecution=$true; NoMutation=$true
    }
    if (-not $SyntheticFixture -or $SyntheticObservationJson -isnot [string] -or
        $SyntheticObservationJson.Length -lt 2 -or $SyntheticObservationJson.Length -gt 4096) {
        $r.Reason='InvalidFixtureInput'; return [pscustomobject]$r
    }
    $doc=$null
    try {
        $opt=[System.Text.Json.JsonDocumentOptions]::new(); $opt.MaxDepth=3
        $doc=[System.Text.Json.JsonDocument]::Parse($SyntheticObservationJson,$opt)
        if ($doc.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { throw 'shape' }
        $f=[System.Collections.Generic.Dictionary[string,System.Text.Json.JsonElement]]::new([StringComparer]::Ordinal)
        $expected=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($k in @('source','pid','remote','cache','timestamp','process','identity','letter','readProbe')) { [void]$expected.Add($k) }
        foreach($prop in $doc.RootElement.EnumerateObject()) {
            if (-not $expected.Contains($prop.Name) -or $f.ContainsKey($prop.Name)) { throw 'field' }
            $f.Add($prop.Name,$prop.Value)
        }
        if ($f.Count -ne $expected.Count) { throw 'missing' }
        foreach($k in @('source','remote','cache','timestamp','process','identity','letter','readProbe')) {
            if ($f[$k].ValueKind -ne [System.Text.Json.JsonValueKind]::String) { throw 'type' }
        }
        if (-not [string]::Equals($f['source'].GetString(),'ggdp_fixture:',[StringComparison]::Ordinal) -or
            -not [string]::Equals($f['remote'].GetString(),'ggdp_fixture:',[StringComparison]::Ordinal) -or
            -not [string]::Equals($f['cache'].GetString(),'cache/fixture',[StringComparison]::Ordinal) -or
            $f['pid'].ValueKind -ne [System.Text.Json.JsonValueKind]::Number -or
            -not [string]::Equals($f['pid'].GetRawText(),'4242',[StringComparison]::Ordinal)) { throw 'labels' }
        $stamp=$f['timestamp'].GetString()
        $dt=[DateTimeOffset]::MinValue
        if ($stamp -cnotmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z' -or
            -not [DateTimeOffset]::TryParseExact($stamp,"yyyy-MM-dd'T'HH:mm:ss'Z'",[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$dt)) { throw 'time' }
        $p=$f['process'].GetString(); $i=$f['identity'].GetString(); $l=$f['letter'].GetString(); $probe=$f['readProbe'].GetString()
        $rules=@{
            process=@('Running','Exited','Unknown'); identity=@('Matches','Wrong','Unknown')
            letter=@('Visible','Absent','Unknown'); readProbe=@('Readable','Unavailable','Error','Unknown','NotAttempted')
        }
        foreach($k in $rules.Keys) {
            $allowed=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach($v in $rules[$k]) { [void]$allowed.Add($v) }
            if (-not $allowed.Contains($f[$k].GetString())) { throw 'enum' }
        }
        $eq=[StringComparison]::Ordinal
        if ([string]::Equals($i,'Wrong',$eq)) { $r.Status='Error'; $r.Reason='IdentityMismatch' }
        elseif ([string]::Equals($p,'Unknown',$eq) -or [string]::Equals($i,'Unknown',$eq) -or [string]::Equals($l,'Unknown',$eq)) {
            $r.Status='Error'; $r.Reason='ObservationUnknown'
        } elseif ([string]::Equals($p,'Exited',$eq)) {
            if ([string]::Equals($l,'Absent',$eq) -and [string]::Equals($probe,'NotAttempted',$eq)) { $r.Status='Stopped'; $r.Reason='FixtureExitedAndLetterAbsent' }
            else { $r.Status='Error'; $r.Reason='InconsistentObservation' }
        } elseif ([string]::Equals($l,'Absent',$eq)) {
            if ([string]::Equals($probe,'NotAttempted',$eq)) { $r.Status='Offline'; $r.Reason='FixtureLetterAbsent' }
            else { $r.Status='Error'; $r.Reason='InconsistentObservation' }
        } elseif ([string]::Equals($probe,'Readable',$eq)) { $r.Status='Mounted'; $r.Reason='FixtureReadObserved' }
        elseif ([string]::Equals($probe,'Unavailable',$eq)) { $r.Status='Offline'; $r.Reason='FixtureReadUnavailable' }
        else { $r.Status='Error'; $r.Reason='FixtureProbeNotVerified' }
        $r.PID=4242; $r.Remote='ggdp_fixture:'; $r.Cache='cache/fixture'; $r.Timestamp=$stamp
    } catch { $r.Status='Error'; $r.Reason='MalformedFixture'; $r.PID=$null; $r.Remote=$null; $r.Cache=$null; $r.Timestamp=$null }
    finally { if ($null -ne $doc) { $doc.Dispose() } }
    return [pscustomobject]$r
}
