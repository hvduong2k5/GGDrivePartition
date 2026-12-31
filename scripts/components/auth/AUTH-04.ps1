#requires -Version 7.2
# Pure synthetic outcome model. Never performs an OAuth or remote operation.
function Test-RemoteCredentials {
    [CmdletBinding()]
    param([object]$Remote,[object]$FixtureCase,[object]$TimeoutMs,[switch]$ConfirmSyntheticFixturesOnly)
    $r=[ordered]@{
        Id='AUTH-04';Status='BLOCKED';ActualAcceptance='BLOCKED';SyntheticFixtureOnly=$true
        FixtureVerified=$false;SyntheticOutcome='Unknown';SyntheticWouldReadMetadata=$false
        SyntheticLocalAliasOnly=$false;SyntheticReadOnly=$true
        LocalRemoteAliasVerified=$false;ActualOAuthVerified=$false;ActualRemoteReadVerified=$false
        ActualPriorGrantRevocationVerified=$false;ActualFolderScopeVerified=$false
        NoExecution=$true;NoNetwork=$true;NoCredentialAccess=$true;NoDataRead=$true;NoWrites=$true;NoRawOutput=$true
    }
    $eq=[StringComparison]::Ordinal
    if(-not $ConfirmSyntheticFixturesOnly -or $Remote -isnot [string] -or
        -not [string]::Equals($Remote,'ggdp_fixture:',$eq) -or $FixtureCase -isnot [string] -or
        $TimeoutMs -isnot [int] -or $TimeoutMs -lt 1 -or $TimeoutMs -gt 300000){return [pscustomobject]$r}
    # Exact native string length, avoiding caller-attached ETS members.
    try{
        if(([object].GetMethod('GetType')).Invoke($FixtureCase,[object[]]@()) -ne [string]){return [pscustomobject]$r}
        $len=([string].GetProperty('Length')).GetValue($FixtureCase)
        if($len -lt 1 -or $len -gt 32){return [pscustomobject]$r}
    }catch{return [pscustomobject]$r}
    # Invented fixture results, not inferred from real stderr, HTTP, a local alias, or exit codes.
    $cases=[System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $cases.Add('LsdMetadataObserved','MetadataSuccess')
    $cases.Add('LsfMetadataObserved','MetadataSuccess')
    $cases.Add('LocalAliasOnly','LocalAliasOnly')
    $cases.Add('NetworkFailure','NetworkError')
    $cases.Add('Http401','Unauthorized401')
    $cases.Add('Http403','Forbidden403')
    $cases.Add('ExplicitQuotaFailure','QuotaExceeded')
    $cases.Add('ReadDeadline','Timeout')
    $cases.Add('UnknownObservation','Unknown')
    if(-not $cases.ContainsKey($FixtureCase)){return [pscustomobject]$r}
    $r.FixtureVerified=$true
    $r.SyntheticOutcome=$cases[$FixtureCase]
    # Synthetic success fixtures represent a metadata sample completed at 10 ms, not a measured duration.
    if([string]::Equals($r.SyntheticOutcome,'MetadataSuccess',$eq)){
        if($TimeoutMs -le 10){$r.SyntheticOutcome='Timeout'}
        else{$r.SyntheticWouldReadMetadata=$true}
    }elseif([string]::Equals($r.SyntheticOutcome,'LocalAliasOnly',$eq)){$r.SyntheticLocalAliasOnly=$true}
    return [pscustomobject]$r
}
