# PKG-11 clean-install synthetic preflight; pure data validation only.
# Compatible syntax with Windows PowerShell 5.1; package facade tests use pwsh.
# No filesystem access, processes, ZIP/MSI retrieval, mount, auth or release.
function Get-Pkg11NativeType {
    param([AllowNull()][object]$Value)
    if($null -eq $Value){return $null}
    # Reflect Object.GetType, never invoke a caller's ETS method or property.
    return [object].GetMethod('GetType').Invoke($Value,$null)
}
function Test-Pkg11ExactString {
    param([AllowNull()][object]$A,[AllowNull()][object]$B)
    return ((Get-Pkg11NativeType $A) -eq [string] -and (Get-Pkg11NativeType $B) -eq [string] -and [string]::Equals([string]$A,[string]$B,[StringComparison]::Ordinal))
}
function Copy-Pkg11ExactFields {
    param([object]$Value,[string[]]$Expected)
    $type=Get-Pkg11NativeType $Value
    if($type -ne [Collections.Hashtable] -and $type -ne [Collections.Specialized.OrderedDictionary]){throw 'Exact native synthetic metadata map required.'}
    # Use native reflection enumerator and DictionaryEntry getters; no caller
    # Count/Keys/indexer, comparer lookup, ETS property or custom IDictionary.
    $enum=$type.GetMethod('GetEnumerator',[type[]]@()).Invoke($Value,$null)
    $move=[Collections.IEnumerator].GetMethod('MoveNext')
    $entryProperty=[Collections.IDictionaryEnumerator].GetProperty('Entry')
    $keyProperty=[Collections.DictionaryEntry].GetProperty('Key')
    $valueProperty=[Collections.DictionaryEntry].GetProperty('Value')
    $safe=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    while([bool]$move.Invoke($enum,$null)){
        $entry=$entryProperty.GetValue($enum,$null)
        $key=$keyProperty.GetValue($entry,$null)
        if((Get-Pkg11NativeType $key) -ne [string] -or $key -cnotmatch '\A[A-Za-z][A-Za-z0-9]*\z' -or $safe.Count -ge $Expected.Count -or $safe.ContainsKey($key)){throw 'Invalid exact metadata field.'}
        $safe.Add($key,$valueProperty.GetValue($entry,$null))
    }
    if($safe.Count -ne $Expected.Count){throw 'Unexpected synthetic metadata field count.'}
    foreach($key in $Expected){if(-not $safe.ContainsKey($key)){throw 'Unexpected synthetic metadata field.'}}
    return ,$safe
}
function Copy-Pkg11ExactMetadata {
    param([object]$Value)
    $safe=Copy-Pkg11ExactFields $Value @('schemaVersion','tag','profile','target','zipName','zipSha256','zipBytes','members')
    $raw=$safe['members']
    if((Get-Pkg11NativeType $raw) -ne [object[]]){throw 'Exact native object array of three synthetic members required.'}
    $length=[Array].GetProperty('Length').GetValue($raw,$null)
    if($length -ne 3){throw 'Exact three synthetic members required.'}
    $getter=[Array].GetMethod('GetValue',[type[]]@([int]))
    $rows=[object[]]::new(3)
    for($i=0;$i -lt 3;$i++){
        $entry=$getter.Invoke($raw,[object[]]@([int]$i))
        $rows[$i]=Copy-Pkg11ExactFields $entry @('name','sha256','bytes')
    }
    $safe['members']=$rows
    return ,$safe
}
function Test-Pkg11Hash {
    param([object]$Value)
    return ((Get-Pkg11NativeType $Value) -eq [string] -and $Value -cmatch '\A[0-9a-f]{64}\z' -and -not (Test-Pkg11ExactString $Value ('0'*64)))
}
function Test-Pkg11PositiveLength {
    param([object]$Value)
    $type=Get-Pkg11NativeType $Value
    return (($type -eq [int] -or $type -eq [long]) -and $Value -gt 0 -and $Value -le 536870912)
}
function Test-CleanInstall {
    [CmdletBinding()]
    param([Alias('Profile')][AllowNull()][object]$BuildProfile,[AllowNull()][object]$FixtureRoot,[AllowNull()][object]$ExpectedMetadata,[AllowNull()][object]$ObservedMetadata,[switch]$FixtureOnly)
    # An unapproved or real path cannot start a preflight; none of these
    # in-memory values establish a real filesystem or actual package identity.
    $r=[ordered]@{
        Id='PKG-11';Status='BLOCKED';Reason='AcceptedReleaseZIPAndCleanWindowsRuntimeRequired'
        FixtureOnly=$true;PlanValid=$false;SyntheticMetadataCompared=$false;Layout=$null
        DependencyPKG10Accepted=$false;WinFspInstalledOnThisLabVerified=$false;ActualZipVerified=$false
        ActualMemberHashesVerified=$false;ActualExtractVerified=$false;ActualMountXVerified=$false
        ActualSyntheticReadWriteVerified=$false;ActualCleanInstallNoGitGoVerified=$false
        LocalAliasSavedVerified=$false;RealDriveReadVerified=$false;RealDriveWriteVerified=$false
        ExecutableSignatureVerified=$false;SecurityClearanceVerified=$false;RuntimeAuthorized=$false
        NoFileAccess=$true;NoDownload=$true;NoInstall=$true;NoExecution=$true;NoMount=$true;NoAuth=$true;NoCredentialLogging=$true
    }
    if(-not $FixtureOnly){$r.Reason='SyntheticModeRequired';return [pscustomobject]$r}
    if((Get-Pkg11NativeType $BuildProfile) -ne [string] -or $BuildProfile -cnotmatch '\A(?:core|plus)\z' -or
       (Get-Pkg11NativeType $FixtureRoot) -ne [string] -or $FixtureRoot -cnotmatch '\AC:\\GGDP-PKG11-SYNTHETIC-[0-9a-f]{32}\z'){
        throw 'Exact synthetic Windows root and explicit Lite profile required.'
    }
    $exe='rclone-lite-'+$BuildProfile+'.exe'
    # These three fixed synthetic entries are deliberately NOT an accepted PKG-10 package list.
    $zip='GGDP-PKG11-SYNTHETIC-v0.0.1-win64-'+$BuildProfile+'.zip'
    $names=@($exe,'README-user.md','SHA256SUMS.txt')
    $ExpectedMetadata=Copy-Pkg11ExactMetadata $ExpectedMetadata
    $ObservedMetadata=Copy-Pkg11ExactMetadata $ObservedMetadata
    foreach($metadata in @($ExpectedMetadata,$ObservedMetadata)){
        if(((Get-Pkg11NativeType $metadata.schemaVersion) -ne [int] -and (Get-Pkg11NativeType $metadata.schemaVersion) -ne [long]) -or $metadata.schemaVersion -ne 1 -or
           -not (Test-Pkg11ExactString $metadata.tag 'v0.0.1') -or -not (Test-Pkg11ExactString $metadata.profile $BuildProfile) -or
           -not (Test-Pkg11ExactString $metadata.target 'windows/amd64') -or -not (Test-Pkg11ExactString $metadata.zipName $zip) -or
           -not (Test-Pkg11Hash $metadata.zipSha256) -or -not (Test-Pkg11PositiveLength $metadata.zipBytes) -or
           $metadata.members -isnot [array] -or $metadata.members.Count -ne $names.Count){throw 'Invalid synthetic ZIP plan identity, length or members.'}
        $total=[long]0
        for($i=0;$i -lt $names.Count;$i++){
            $member=$metadata.members[$i]
            if(-not (Test-Pkg11ExactString $member.name $names[$i]) -or -not (Test-Pkg11Hash $member.sha256) -or
               -not (Test-Pkg11PositiveLength $member.bytes)){throw 'Invalid synthetic package member identity, length or hash.'}
            $total+=[long]$member.bytes
        }
        if($total -gt 536870912){throw 'Synthetic planned extracted size outside bound.'}
    }
    if(-not (Test-Pkg11ExactString $ExpectedMetadata.zipSha256 $ObservedMetadata.zipSha256) -or $ExpectedMetadata.zipBytes -ne $ObservedMetadata.zipBytes){throw 'Synthetic ZIP metadata mismatch.'}
    for($i=0;$i -lt $names.Count;$i++){
        if(-not (Test-Pkg11ExactString $ExpectedMetadata.members[$i].sha256 $ObservedMetadata.members[$i].sha256) -or
           $ExpectedMetadata.members[$i].bytes -ne $ObservedMetadata.members[$i].bytes){throw 'Synthetic member metadata mismatch.'}
    }
    $r.PlanValid=$true;$r.SyntheticMetadataCompared=$true
    $r.Layout=[pscustomobject][ordered]@{
        Profile=$BuildProfile;FixtureRoot=$FixtureRoot;ZipRelativePath=('package\'+$zip)
        ExtractRelativeRoot='extract';ExpectedSyntheticMembers=$names
        ConfigRelativePath='private\test.conf';CacheRelativePath='private\cache';TempRelativePath='private\tmp'
        SyntheticLocalSourceRelativePath='fixture\source';ReadWriteFixtureRelativePath='fixture\source\probe.txt'
        MountLetterPlan='X:';MustVerifyLetterUnused=$true;MustVerifyFreshPhysicalPrivateRoots=$true
        WinFspOfficialDownload='https://winfsp.dev/rel/';WinFspSeparateInstallerRequired=$true
    }
    [pscustomobject]$r
}
