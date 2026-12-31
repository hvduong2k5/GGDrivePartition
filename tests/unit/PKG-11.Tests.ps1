#requires -Version 7.2
$ErrorActionPreference='Stop'; Set-StrictMode -Version 3
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/package.ps1')
function Must([bool]$Ok){if(!$Ok){throw 'PKG-11 assertion failed.'}}
function Reject([scriptblock]$Action){try{$null=& $Action}catch{return};throw 'Expected strict synthetic clean-install plan rejection.'}
function New-Metadata([string]$P='plus'){
    [ordered]@{schemaVersion=1;tag='v0.0.1';profile=$P;target='windows/amd64';zipName=('GGDP-PKG11-SYNTHETIC-v0.0.1-win64-'+$P+'.zip');zipSha256=('a'*64);zipBytes=4096;members=@(
        [ordered]@{name=('rclone-lite-'+$P+'.exe');sha256=('b'*64);bytes=2048},
        [ordered]@{name='README-user.md';sha256=('c'*64);bytes=1024},
        [ordered]@{name='SHA256SUMS.txt';sha256=('d'*64);bytes=512}
    )}
}
$root='C:\GGDP-PKG11-SYNTHETIC-'+('a'*32)
foreach($p in @('core','plus')){
    $r=Test-CleanInstall -Profile $p -FixtureRoot $root -ExpectedMetadata (New-Metadata $p) -ObservedMetadata (New-Metadata $p) -FixtureOnly
    Must ($r.Status -ceq 'BLOCKED' -and $r.PlanValid -and $r.SyntheticMetadataCompared -and !$r.RuntimeAuthorized -and
        !$r.DependencyPKG10Accepted -and !$r.ActualZipVerified -and !$r.ActualMemberHashesVerified -and !$r.ActualExtractVerified -and
        !$r.ActualMountXVerified -and !$r.ActualSyntheticReadWriteVerified -and !$r.ActualCleanInstallNoGitGoVerified -and
        !$r.LocalAliasSavedVerified -and !$r.RealDriveReadVerified -and !$r.RealDriveWriteVerified -and !$r.ExecutableSignatureVerified -and !$r.SecurityClearanceVerified -and
        $r.NoFileAccess -and $r.NoDownload -and $r.NoInstall -and $r.NoExecution -and $r.NoMount -and $r.NoAuth -and $r.NoCredentialLogging)
    Must ($r.Layout.MountLetterPlan -ceq 'X:' -and $r.Layout.MustVerifyLetterUnused -and $r.Layout.MustVerifyFreshPhysicalPrivateRoots -and
        $r.Layout.ExpectedSyntheticMembers[0] -ceq ('rclone-lite-'+$p+'.exe') -and $r.Layout.ConfigRelativePath -ceq 'private\test.conf')
}
$r=Test-CleanInstall -Profile plus -FixtureRoot 'C:\Users\unknown'
Must ($r.Status -ceq 'BLOCKED' -and !$r.PlanValid -and $r.Reason -ceq 'SyntheticModeRequired')
foreach($bad in @('stock','PLUS',('plus'+[char]0),$null,42)){
    Reject {Test-CleanInstall -Profile $bad -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata (New-Metadata) -FixtureOnly}
}
foreach($bad in @('C:\Users\unknown','..\fixture','\\server\share',($root+[char]0),($root+'\..'),($root+':ads'),($root+' '))){
    Reject {Test-CleanInstall -Profile plus -FixtureRoot $bad -ExpectedMetadata (New-Metadata) -ObservedMetadata (New-Metadata) -FixtureOnly}
}
foreach($field in @('zipSha256','zipBytes','zipName','profile','target','tag')){
    $bad=New-Metadata;$bad[$field]='invalid'
    Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
}
foreach($name in @('..\rclone-lite-plus.exe','RCLONE-LITE-PLUS.EXE',('rclone-lite-plus.exe'+[char]0),'test.conf','cache\file','token.json','WinFsp.msi')){
    $bad=New-Metadata;$bad.members[0].name=$name
    Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
}
$bad=New-Metadata;$bad.members[1].sha256=('e'*64)
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
$bad=New-Metadata;$bad.zipSha256=('e'*64)
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
$bad=New-Metadata;$bad.members+=,$bad.members[2]
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
# Native snapshot must never invoke malicious ETS getter or custom map.
$script:pkg11GetterInvoked=$false
$bad=New-Metadata
$bad.Remove('zipSha256')
$bad | Add-Member -MemberType ScriptProperty -Name zipSha256 -Value { $script:pkg11GetterInvoked=$true; ('a'*64) }
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
Must (!$script:pkg11GetterInvoked)
$bad=New-Metadata
$bad.members[0].Remove('sha256')
$bad.members[0] | Add-Member -MemberType ScriptProperty -Name sha256 -Value { $script:pkg11GetterInvoked=$true; ('b'*64) }
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
Must (!$script:pkg11GetterInvoked)
$custom=[Collections.Specialized.ListDictionary]::new()
foreach($entry in (New-Metadata).GetEnumerator()){$custom.Add($entry.Key,$entry.Value)}
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $custom -FixtureOnly}
$bad=New-Metadata
$bad.Remove('zipSha256');$bad.Add('ZipSha256',('a'*64))
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
$bad=New-Metadata
$duplicate=[Collections.Hashtable]::new([StringComparer]::Ordinal)
foreach($entry in $bad.GetEnumerator()){$duplicate.Add($entry.Key,$entry.Value)}
$duplicate.Add('ZipSha256',('a'*64))
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $duplicate -FixtureOnly}
$bad=New-Metadata
$bad.members=[Collections.ArrayList]::new($bad.members)
Reject {Test-CleanInstall -Profile plus -FixtureRoot $root -ExpectedMetadata (New-Metadata) -ObservedMetadata $bad -FixtureOnly}
Write-Output 'ACTUAL PKG-11 OFFLINE PREFLIGHT: core/plus synthetic layout and expected/observed metadata agreement, invalid profile/path/member/hash and getter/custom-map/alias rejection. No actual ZIP, mount, Git/Go independence, WinFsp installation, OAuth or Drive read/write proof. Runtime acceptance BLOCKED.'
