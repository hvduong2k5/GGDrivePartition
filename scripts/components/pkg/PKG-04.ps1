#requires -Version 7.2
# PKG-04: draft data only, never use the example as a mounted profile.
# Schema based on accepted MNT-01, blob b005ebb545e96d5c4b5ebdb42a5e3e49b8667f8c.
# TUNE-07 is not accepted; no tuned profile or production staging is claimed.
function Get-Pkg04DraftExample {
    return [ordered]@{
        remote='GGDP_EXAMPLE_REPLACE_ME:'
        config='GGDP_REPLACE_WITH_ABSOLUTE_PRIVATE_CONFIG_PATH'
        letter='X:'
        cacheDir='GGDP_REPLACE_WITH_ABSOLUTE_PRIVATE_CACHE_PATH'
        mode='fixed'
        sizes=[ordered]@{
            cacheMaxBytes=[long]0
            bufferBytes=[long]0
            maxBufferMemoryBytes=[long]0
            readAheadBytes=[long]0
            minFreeBytes=[long]0
        }
        vfsCacheMode='full'
        transfers=[int]1
        writebackSeconds=[int]0
    }
}
# Copy only builtin map entries into an owned ordinal dictionary. This
# intentionally bypasses caller ETS Count, Keys, GetType and GetEnumerator,
# caller indexers and comparers, and disallows custom IDictionary types.
function Get-Pkg04BuiltinDraftMap {
    param([object]$Value)
    if($null -eq $Value){throw 'Only an exact builtin draft map is allowed.'}
    $baseMap=$Value.PSObject.BaseObject
    $typeMethod=[object].GetMethod('GetType',[type[]]@())
    $actualType=$typeMethod.Invoke($baseMap,[object[]]@())
    # PS 7.2 ConvertFrom-Json -AsHashtable returns Hashtable; newer PS
    # returns System.Management.Automation.OrderedHashtable.
    $jsonMapType='System.Management.Automation.OrderedHashtable' -as [type]
    if($actualType -ne [Collections.Specialized.OrderedDictionary] -and
        $actualType -ne [Collections.Hashtable] -and
        ($null -eq $jsonMapType -or $actualType -ne $jsonMapType)){
        throw 'Only an exact builtin draft map is allowed.'
    }
    $enumeratorMethod=$actualType.GetMethod('GetEnumerator',[type[]]@())
    $enumerator=$enumeratorMethod.Invoke($baseMap,[object[]]@())
    $map=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    while($enumerator.MoveNext()){
        if($map.Count -ge 16){throw 'Draft field limit exceeded.'}
        $entry=$enumerator.Entry
        if($entry.Key -isnot [string] -or -not $map.TryAdd($entry.Key,$entry.Value)){
            throw 'Unexpected or duplicate draft field.'
        }
    }
    return ,$map
}
function Assert-Pkg04ExactDraftFields {
    param([object]$Actual,[object]$Expected,[ValidateRange(0,2)][int]$Depth=0)
    if($Depth -gt 1){throw 'Draft nesting limit exceeded.'}
    $actualFields=Get-Pkg04BuiltinDraftMap -Value $Actual
    $expectedFields=Get-Pkg04BuiltinDraftMap -Value $Expected
    if($actualFields.Count -ne $expectedFields.Count){throw 'Only the exact synthetic example schema is allowed.'}
    foreach($name in $expectedFields.Keys){
        if(-not $actualFields.ContainsKey($name)){throw 'Unexpected or missing synthetic example field.'}
        $value=$actualFields[$name];$wanted=$expectedFields[$name]
        if($wanted -is [System.Collections.IDictionary]){
            Assert-Pkg04ExactDraftFields -Actual $value -Expected $wanted -Depth ($Depth+1)
        }elseif($wanted -is [string]){
            if($value -isnot [string] -or -not [string]::Equals($value,$wanted,[StringComparison]::Ordinal)){
                throw 'Only fixed nonoperational synthetic placeholders are allowed.'
            }
        }elseif(($wanted -isnot [int] -and $wanted -isnot [long]) -or
            ($value -isnot [int] -and $value -isnot [long]) -or [long]$value -ne [long]$wanted){
            throw 'Only fixed nonoperational synthetic numeric placeholders are allowed.'
        }
    }
}
function Copy-ExampleMountProfile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('core','plus',IgnoreCase=$false)][string]$BuildProfile)
    # No caller paths, live profile, credentials or I/O. A future reviewed
    # implementation can copy the selected tuned artifact once #205 accepts.
    $draft=Get-Pkg04DraftExample
    Assert-Pkg04ExactDraftFields -Actual $draft -Expected (Get-Pkg04DraftExample)
    $json=(ConvertTo-Json -InputObject $draft -Depth 8 -Compress -ErrorAction Stop)+"`n"
    $roundtrip=ConvertFrom-Json -InputObject $json -AsHashtable -Depth 8 -ErrorAction Stop
    Assert-Pkg04ExactDraftFields -Actual $roundtrip -Expected $draft
    return [pscustomobject]@{
        Id='PKG-04'; Status='BLOCKED'; PackageAcceptance='BLOCKED'; Reason='TUNE-07 selected safe profile not accepted'
        BuildProfile=$BuildProfile; IntendedFileName='mount-profile.example.json'; DraftJson=$json
        PlaceholderSchemaVerified=$true; TunedProfileSelected=$false; MountReady=$false; FileCopied=$false
        NoCallerPaths=$true; NoCredentials=$true; NoCacheAccess=$true; NoExecutableRun=$true; NoMount=$true
        NoWrite=$true; NoRelease=$true; RealPackageVerified=$false
    }
}
