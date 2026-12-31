#requires -Version 7.2
# Only a synthetic label selection, not a cloud operation or a profile writer.
function Select-DriveFolder {
    [CmdletBinding()]
    param([object]$Remote,[object]$FolderLabel,[object]$CredentialFixtureCase,[object]$DirectoryFixtureCase,
        [object]$TimeoutMs,[switch]$ConfirmSyntheticFixturesOnly)
    $r=[ordered]@{
        Id='AUTH-05';Status='BLOCKED';ActualAcceptance='BLOCKED';SyntheticFixtureOnly=$true
        FixtureVerified=$false;SyntheticOutcome='Unknown';SyntheticProfile=$null;SyntheticFolderWouldBeSelected=$false
        LocalRemoteAliasVerified=$false;ActualOAuthVerified=$false;ActualRemoteReadVerified=$false
        ActualPriorGrantRevocationVerified=$false;ActualFolderVerified=$false;ActualProfileWritten=$false
        NoExecution=$true;NoNetwork=$true;NoCredentialAccess=$true;NoDataRead=$true;NoWrites=$true;NoRawOutput=$true
    }
    $eq=[StringComparison]::Ordinal
    if(-not $ConfirmSyntheticFixturesOnly -or $Remote -isnot [string] -or $FolderLabel -isnot [string] -or
        -not [string]::Equals($Remote,'ggdp_fixture:',$eq) -or -not [string]::Equals($FolderLabel,'fixture-folder',$eq) -or
        $CredentialFixtureCase -isnot [string] -or $DirectoryFixtureCase -isnot [string] -or
        $TimeoutMs -isnot [int] -or $TimeoutMs -lt 1 -or $TimeoutMs -gt 300000){return [pscustomobject]$r}
    try{
        # Only native built-in strings, no extended-property or arbitrary getter reads.
        foreach($selector in @($CredentialFixtureCase,$DirectoryFixtureCase)){
            if(([object].GetMethod('GetType')).Invoke($selector,[object[]]@()) -ne [string]){return [pscustomobject]$r}
            $len=([string].GetProperty('Length')).GetValue($selector)
            if($len -lt 1 -or $len -gt 32){return [pscustomobject]$r}
        }
        $cases=[System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        $cases.Add('SingleExactFolder','Matched')
        $cases.Add('FolderMissing','Missing')
        $cases.Add('MultipleMatchingFolders','Ambiguous')
        $cases.Add('DirectoryUnauthorized','Unauthorized')
        $cases.Add('DirectoryProbeTimeout','Timeout')
        $cases.Add('DirectoryObservationUnknown','Unknown')
        if(-not $cases.ContainsKey($DirectoryFixtureCase)){return [pscustomobject]$r}
        # Never trust a caller-supplied AUTH-04 receipt. Independently evaluate the fixed fixture.
        $auth=Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase $CredentialFixtureCase -TimeoutMs $TimeoutMs -ConfirmSyntheticFixturesOnly
        if(-not [string]::Equals($auth.Id,'AUTH-04',$eq) -or -not [string]::Equals($auth.Status,'BLOCKED',$eq) -or
            -not [string]::Equals($auth.ActualAcceptance,'BLOCKED',$eq) -or -not $auth.SyntheticFixtureOnly -or -not $auth.FixtureVerified -or
            $auth.ActualOAuthVerified -or $auth.ActualRemoteReadVerified -or $auth.LocalRemoteAliasVerified -or
            $auth.ActualPriorGrantRevocationVerified -or -not $auth.NoExecution -or -not $auth.NoNetwork -or
            -not $auth.NoCredentialAccess -or -not $auth.NoDataRead -or -not $auth.NoWrites){return [pscustomobject]$r}
        $r.FixtureVerified=$true
        if(-not $auth.SyntheticWouldReadMetadata -or -not [string]::Equals($auth.SyntheticOutcome,'MetadataSuccess',$eq)){
            $r.SyntheticOutcome='CredentialFixtureNotReady';return [pscustomobject]$r
        }
        # A second invented directory observation completes at 20 cumulative ms; no actual clock or listing.
        if($TimeoutMs -le 20){$r.SyntheticOutcome='Timeout';return [pscustomobject]$r}
        $r.SyntheticOutcome=$cases[$DirectoryFixtureCase]
        if([string]::Equals($r.SyntheticOutcome,'Matched',$eq)){
            $r.SyntheticProfile=[pscustomobject][ordered]@{Mode='SyntheticOnly';RemoteLabel='ggdp_fixture:';FolderLabel='fixture-folder';ReadOnly=$true}
            $r.SyntheticFolderWouldBeSelected=$true
        }
    }catch{$r.FixtureVerified=$false;$r.SyntheticOutcome='Unknown';$r.SyntheticProfile=$null;$r.SyntheticFolderWouldBeSelected=$false}
    return [pscustomobject]$r
}
