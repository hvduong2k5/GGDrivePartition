#requires -Version 7.2
# Selects only internally generated, fictional canary fixtures. No external data argument or I/O.
function Test-NoSecretsInLogs {
    [CmdletBinding()]
    param([object]$FixtureCase,[switch]$ConfirmSyntheticFixturesOnly)
    $r=[ordered]@{Id='AUTH-07';Status='BLOCKED';ActualAcceptance='BLOCKED';SyntheticFixtureOnly=$true;FixtureVerified=$false
        KnownFakeOAuthAbsent=$false;KnownFakeClientSecretAbsent=$false;KnownFakeRcPasswordAbsent=$false
        KnownFakeOAuthDetected=$false;KnownFakeClientSecretDetected=$false;KnownFakeRcPasswordDetected=$false
        ExpectedLogShapeVerified=$false;ExpectedRedactedShapeVerified=$false;SyntheticNoKnownCanaryLeak=$false
        RealUserLogsInspected=$false;RealConfigInspected=$false;ActualOAuthLogSafetyVerified=$false
        LocalRemoteAliasVerified=$false;ActualRemoteReadVerified=$false;NoExecutableRun=$true;NoNetwork=$true;NoWrites=$true;NoContentReturned=$true}
    if(-not $ConfirmSyntheticFixturesOnly -or $FixtureCase -isnot [string]){return [pscustomobject]$r}
    # Native String length, not caller-attached PowerShell extended properties.
    try{
        $nativeType=([object].GetMethod('GetType')).Invoke($FixtureCase,[object[]]@())
        if($nativeType -ne [string]){return [pscustomobject]$r}
        $nativeLength=([string].GetProperty('Length')).GetValue($FixtureCase)
        if($nativeLength -lt 1 -or $nativeLength -gt 48){return [pscustomobject]$r}
    }catch{return [pscustomobject]$r}
    $eq=[StringComparison]::Ordinal
    $allowed=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($name in @('CleanLF','CleanCRLF','UnknownLog','DuplicateKey','WrongCaseKey','NulKey','FormatKey','UnknownKey','MissingKey','MalformedJson','NonStringValue','UnknownRedaction','NulLog','FormatLog','OversizedLog','OversizedJson')){[void]$allowed.Add($name)}
    # This table maps only known synthetic scenario names to fixed fixture mutations.
    $leaks=[System.Collections.Generic.Dictionary[string,string[]]]::new([StringComparer]::Ordinal)
    foreach($kind in @('OAuth','Client','RC')){
        foreach($encoding in @('Raw','Json','Uri','Base64')){
            foreach($surface in @('Stdout','Log','Json')){
                $name=$kind+$encoding+$surface
                $leaks.Add($name,[string[]]@($kind,$encoding,$surface));[void]$allowed.Add($name)
            }
        }
    }
    if(-not $allowed.Contains($FixtureCase)){return [pscustomobject]$r}
    $doc=$null
    try{
        $utf8=[Text.UTF8Encoding]::new($false,$true)
        # Invented non-credential strings are created only here, never emitted in the receipt.
        $canaries=[ordered]@{OAuth='AUTH07-SYNTHETIC-ACCESS-"\-ONLY';Client='AUTH07-SYNTHETIC-CLIENT-"\-ONLY';RC='AUTH07-SYNTHETIC-RC-"\-ONLY'}
        $variants=@{}
        foreach($kind in @('OAuth','Client','RC')){
            $literal=$canaries[$kind]
            $encoded=ConvertTo-Json -InputObject $literal -Compress
            $variants[$kind]=@{Raw=$literal;Json=$encoded.Substring(1,$encoded.Length-2);Uri=[Uri]::EscapeDataString($literal);Base64=[Convert]::ToBase64String($utf8.GetBytes($literal))}
        }
        $nl=[string][char]10
        $stdout=@('INFO AUTH07_SYNTHETIC_STDOUT_OK','token=[REDACTED]','client_secret=[REDACTED]','rc_password=[REDACTED]','') -join $nl
        $log=@('INFO AUTH07_SYNTHETIC_RCLONE_OK','token=[REDACTED]','client_secret=[REDACTED]','rc_password=[REDACTED]','') -join $nl
        $redacted='{"fixture":"AUTH07-SYNTHETIC-v1","token":"[REDACTED]","client_secret":"[REDACTED]","rc_password":"[REDACTED]"}'
        $r.FixtureVerified=$true
        if($leaks.ContainsKey($FixtureCase)){
            $mutation=$leaks[$FixtureCase]
            $fragment=$variants[$mutation[0]][$mutation[1]]
            if([string]::Equals($mutation[2],'Stdout',$eq)){$stdout+=$fragment}
            elseif([string]::Equals($mutation[2],'Log',$eq)){$log+=$fragment}
            else{$redacted+=$fragment}
        }elseif([string]::Equals($FixtureCase,'CleanCRLF',$eq)){$crlf=[string]::Concat([char]13,[char]10);$stdout=$stdout.Replace($nl,$crlf);$log=$log.Replace($nl,$crlf)}
        elseif([string]::Equals($FixtureCase,'UnknownLog',$eq)){$stdout+='unexpected invented line'}
        elseif([string]::Equals($FixtureCase,'DuplicateKey',$eq)){$redacted=$redacted.Replace('"token":','"token":"[REDACTED]","token":')}
        elseif([string]::Equals($FixtureCase,'WrongCaseKey',$eq)){$redacted=$redacted.Replace('"token"','"Token"')}
        elseif([string]::Equals($FixtureCase,'NulKey',$eq)){$redacted=$redacted.Replace('"token"','"tok\u0000en"')}
        elseif([string]::Equals($FixtureCase,'FormatKey',$eq)){$redacted=$redacted.Replace('"token"','"tok\u200ben"')}
        elseif([string]::Equals($FixtureCase,'UnknownKey',$eq)){$redacted=$redacted.Replace('"token"','"other"')}
        elseif([string]::Equals($FixtureCase,'MissingKey',$eq)){$redacted=$redacted.Replace('"token":"[REDACTED]",','')}
        elseif([string]::Equals($FixtureCase,'MalformedJson',$eq)){$redacted='{'}
        elseif([string]::Equals($FixtureCase,'NonStringValue',$eq)){$redacted=$redacted.Replace('"token":"[REDACTED]"','"token":null')}
        elseif([string]::Equals($FixtureCase,'UnknownRedaction',$eq)){$redacted=$redacted.Replace('"token":"[REDACTED]"','"token":"invented unrecognized value"')}
        elseif([string]::Equals($FixtureCase,'NulLog',$eq)){$stdout=$stdout.Replace('token','tok'+[string][char]0+'en')}
        elseif([string]::Equals($FixtureCase,'FormatLog',$eq)){$log=$log.Replace('token','tok'+[string][char]0x200b+'en')}
        elseif([string]::Equals($FixtureCase,'OversizedLog',$eq)){$stdout=('x'*4097)}
        elseif([string]::Equals($FixtureCase,'OversizedJson',$eq)){$redacted=('x'*4097)}
        foreach($value in @($stdout,$log,$redacted)){if($value.Length -gt 4096 -or $utf8.GetByteCount($value) -gt 16384){return [pscustomobject]$r}}
        $detected=$false
        foreach($kind in @('OAuth','Client','RC')){
            foreach($encoding in @('Raw','Json','Uri','Base64')){
                foreach($value in @($stdout,$log,$redacted)){
                    if($value.IndexOf($variants[$kind][$encoding],$eq) -ge 0){
                        $detected=$true
                        if([string]::Equals($kind,'OAuth',$eq)){$r.KnownFakeOAuthDetected=$true}
                        elseif([string]::Equals($kind,'Client',$eq)){$r.KnownFakeClientSecretDetected=$true}
                        else{$r.KnownFakeRcPasswordDetected=$true}
                    }
                }
            }
        }
        if($detected){$r.Status='FAIL';return [pscustomobject]$r}
        # No canary hit alone is not clean. All exact log and redacted shapes must succeed.
        $crlf=[string]::Concat([char]13,[char]10)
        foreach($pair in @(@($stdout,'STDOUT'),@($log,'RCLONE'))){
            $normalized=$pair[0].Replace($crlf,$nl)
            $canonical=@(('INFO AUTH07_SYNTHETIC_'+$pair[1]+'_OK'),'token=[REDACTED]','client_secret=[REDACTED]','rc_password=[REDACTED]','') -join $nl
            if(-not [string]::Equals($normalized,$canonical,$eq)){return [pscustomobject]$r}
        }
        $r.ExpectedLogShapeVerified=$true
        $options=[System.Text.Json.JsonDocumentOptions]::new();$options.MaxDepth=2
        $doc=[System.Text.Json.JsonDocument]::Parse($redacted,$options)
        if($doc.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object){return [pscustomobject]$r}
        $expected=[System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        $expected.Add('fixture','AUTH07-SYNTHETIC-v1');$expected.Add('token','[REDACTED]');$expected.Add('client_secret','[REDACTED]');$expected.Add('rc_password','[REDACTED]')
        $seen=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($field in $doc.RootElement.EnumerateObject()){
            if(-not $expected.ContainsKey($field.Name) -or -not $seen.Add($field.Name) -or $field.Value.ValueKind -ne [System.Text.Json.JsonValueKind]::String -or
                -not [string]::Equals($field.Value.GetString(),$expected[$field.Name],$eq)){return [pscustomobject]$r}
        }
        if($seen.Count -ne $expected.Count){return [pscustomobject]$r}
        $r.ExpectedRedactedShapeVerified=$true
        $r.KnownFakeOAuthAbsent=$true;$r.KnownFakeClientSecretAbsent=$true;$r.KnownFakeRcPasswordAbsent=$true
        $r.SyntheticNoKnownCanaryLeak=$true;$r.Status='PASS'
    }catch{$r.Status='BLOCKED';$r.SyntheticNoKnownCanaryLeak=$false;$r.KnownFakeOAuthAbsent=$false;$r.KnownFakeClientSecretAbsent=$false;$r.KnownFakeRcPasswordAbsent=$false}
    finally{if($null -ne $doc){$doc.Dispose()}}
    return [pscustomobject]$r
}
