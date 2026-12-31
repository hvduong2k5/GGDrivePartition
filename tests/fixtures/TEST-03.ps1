#requires -Version 7.2
# TEST-03 actual private NFC synthetic names, never arbitrary input filenames.
function New-VietnameseFilename {
    [CmdletBinding()]
    param([object]$OwnedScope,[switch]$SyntheticFixtureOnly)
    if(-not $SyntheticFixtureOnly -or -not (Test-Test02OwningHost) -or $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-127(?:-[0-9]{3})*\z'){throw 'Owning hosted synthetic filename fixture only.'}
    $names=@(Get-Test02Names)[2..3]
    # Preflight all leaves before initial creation; atomic per-file create only.
    foreach($leaf in $names+@('fixture-names.json')){$null=Get-Test02OwnedFilePath -OwnedScope $OwnedScope -Leaf $leaf}
    $files=@(
        (New-TestFile -Size 64 -Path $names[0] -OwnedScope $OwnedScope -SyntheticFixtureOnly).File
        (New-TestFile -Size 128 -Path $names[1] -OwnedScope $OwnedScope -SyntheticFixtureOnly).File
    )
    foreach($entry in $files){
        if(-not $entry.RelativePath.IsNormalized([Text.NormalizationForm]::FormC) -or $entry.RelativePath -cnotmatch '[^\x00-\x7f]'){throw 'NFC Vietnamese fixture identity mismatch.'}
    }
    $base=$OwnedScope.PSObject.BaseObject
    $nativeScope=[Ggdp.Test01.OwnedScope]
    $raw=$nativeScope.GetMethod('CreateKnownNameManifest',[type[]]@([int])).Invoke($base,[object[]]@([int]10000))
    $actual=[pscustomobject][ordered]@{RelativePath=$raw.RelativePath;Bytes=$raw.Bytes;Sha256=$raw.Sha256;FileIdentityVerified=$raw.FileIdentityVerified;CreateNew=$raw.CreateNew}
    if($actual.RelativePath -cne 'fixture-names.json' -or $actual.Bytes -le 0 -or -not $actual.FileIdentityVerified -or -not $actual.CreateNew){throw 'Native manifest receipt refused.'}
    return [pscustomobject][ordered]@{Id='TEST-03';Status='BLOCKED';ActualAcceptance='BLOCKED';LocalFixtureCreated=$true;Files=$files;Manifest=$actual;NfcVerified=$true;SpaceNameVerified=$names[1].Contains(' ');NoOverwrite=$true;NoDelete=$true;NoRemote=$true;NoExecutableRun=$true;NoUserData=$true}
}
