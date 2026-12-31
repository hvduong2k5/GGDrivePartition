#requires -Version 7.2
# Pure fixture-only selected-folder metadata decision; no actual lsd/lsf.
function Test-RemoteAccessible {
    [CmdletBinding()]
    param([object]$Remote,[object]$FolderLabel,[object]$CredentialFixtureCase,[object]$DirectoryFixtureCase,
        [object]$FolderProbeFixtureCase,[object]$TimeoutMs,[switch]$ConfirmSyntheticFixturesOnly)
    $r=[ordered]@{Id='MNT-10';Status='BLOCKED';ActualAcceptance='BLOCKED';SyntheticFixtureOnly=$true;
        FixtureVerified=$false;SyntheticOutcome='Unknown';SyntheticFolderAccessible=$false;SyntheticExitCode=$null
        ActualRemoteReadVerified=$false;ActualFolderPermissionVerified=$false;ActualOAuthVerified=$false
        ActualPriorGrantRevocationVerified=$false;LocalRemoteAliasVerified=$false;MountAuthorized=$false
        NoExecution=$true;NoNetwork=$true;NoCredentialAccess=$true;NoDataRead=$true;NoWrites=$true;NoRawOutput=$true}
    $eq=[StringComparison]::Ordinal
    if(-not $ConfirmSyntheticFixturesOnly -or $Remote -isnot [string] -or $FolderLabel -isnot [string] -or
        -not [string]::Equals($Remote,'ggdp_fixture:',$eq) -or -not [string]::Equals($FolderLabel,'fixture-folder',$eq) -or
        $CredentialFixtureCase -isnot [string] -or $DirectoryFixtureCase -isnot [string] -or $FolderProbeFixtureCase -isnot [string] -or
        $TimeoutMs -isnot [int] -or $TimeoutMs -lt 1 -or $TimeoutMs -gt 300000){return [pscustomobject]$r}
    try{
        foreach($selector in @($CredentialFixtureCase,$DirectoryFixtureCase,$FolderProbeFixtureCase)){
            if(([object].GetMethod('GetType')).Invoke($selector,[object[]]@()) -ne [string]){return [pscustomobject]$r}
            $len=([string].GetProperty('Length')).GetValue($selector)
            if($len -lt 1 -or $len -gt 32){return [pscustomobject]$r}
        }
        $allowed=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($v in @('LsdMetadataObserved','LsfMetadataObserved','NetworkFailure','Http401','Http403','ExplicitQuotaFailure','ReadDeadline','UnknownObservation')){[void]$allowed.Add($v)}
        if(-not $allowed.Contains($FolderProbeFixtureCase)){return [pscustomobject]$r}
        # Re-evaluate AUTH-05 from selectors; never trust caller-provided readiness or profile.
        $folder=Select-DriveFolder -Remote 'ggdp_fixture:' -FolderLabel 'fixture-folder' -CredentialFixtureCase $CredentialFixtureCase -DirectoryFixtureCase $DirectoryFixtureCase -TimeoutMs $TimeoutMs -ConfirmSyntheticFixturesOnly
        if(-not [string]::Equals($folder.Id,'AUTH-05',$eq) -or -not [string]::Equals($folder.Status,'BLOCKED',$eq) -or
            -not [string]::Equals($folder.ActualAcceptance,'BLOCKED',$eq) -or -not $folder.SyntheticFixtureOnly -or
            $folder.ActualOAuthVerified -or $folder.ActualRemoteReadVerified -or $folder.ActualFolderVerified -or
            $folder.LocalRemoteAliasVerified -or $folder.ActualPriorGrantRevocationVerified -or $folder.ActualProfileWritten -or
            -not $folder.NoExecution -or -not $folder.NoNetwork -or -not $folder.NoCredentialAccess -or -not $folder.NoDataRead -or -not $folder.NoWrites){return [pscustomobject]$r}
        if(-not $folder.FixtureVerified){return [pscustomobject]$r}
        $r.FixtureVerified=$true
        if(-not $folder.SyntheticFolderWouldBeSelected -or -not [string]::Equals($folder.SyntheticOutcome,'Matched',$eq)){
            $r.SyntheticOutcome='FolderFixtureNotReady';return [pscustomobject]$r
        }
        # AUTH-05's synthetic selection consumes 20 mock ms. The separate probe gets only the remaining mock budget.
        if($TimeoutMs -le 20){$r.SyntheticOutcome='Timeout';return [pscustomobject]$r}
        $probe=Test-RemoteCredentials -Remote 'ggdp_fixture:' -FixtureCase $FolderProbeFixtureCase -TimeoutMs ($TimeoutMs-20) -ConfirmSyntheticFixturesOnly
        if(-not [string]::Equals($probe.Id,'AUTH-04',$eq) -or -not [string]::Equals($probe.Status,'BLOCKED',$eq) -or
            -not [string]::Equals($probe.ActualAcceptance,'BLOCKED',$eq) -or -not $probe.SyntheticFixtureOnly -or -not $probe.FixtureVerified -or
            $probe.ActualOAuthVerified -or $probe.ActualRemoteReadVerified -or $probe.LocalRemoteAliasVerified -or
            $probe.ActualPriorGrantRevocationVerified -or -not $probe.NoExecution -or -not $probe.NoNetwork -or
            -not $probe.NoCredentialAccess -or -not $probe.NoDataRead -or -not $probe.NoWrites){return [pscustomobject]$r}
        $outcomes=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($v in @('MetadataSuccess','NetworkError','Unauthorized401','Forbidden403','QuotaExceeded','Timeout','Unknown')){[void]$outcomes.Add($v)}
        if(-not $outcomes.Contains($probe.SyntheticOutcome)){return [pscustomobject]$r}
        $r.SyntheticOutcome=$probe.SyntheticOutcome
        if([string]::Equals($probe.SyntheticOutcome,'MetadataSuccess',$eq) -and $probe.SyntheticWouldReadMetadata){
            $r.SyntheticFolderAccessible=$true;$r.SyntheticExitCode=0
        }elseif([string]::Equals($probe.SyntheticOutcome,'MetadataSuccess',$eq)){
            $r.SyntheticOutcome='Unknown'
        }elseif(-not [string]::Equals($probe.SyntheticOutcome,'Timeout',$eq) -and -not [string]::Equals($probe.SyntheticOutcome,'Unknown',$eq)){
            # Fictional nonzero code only; not a claim about Rclone's actual exit taxonomy.
            $r.SyntheticExitCode=1
        }
    }catch{$r.FixtureVerified=$false;$r.SyntheticOutcome='Unknown';$r.SyntheticFolderAccessible=$false;$r.SyntheticExitCode=$null}
    return [pscustomobject]$r
}
