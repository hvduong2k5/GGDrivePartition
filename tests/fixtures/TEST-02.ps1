#requires -Version 7.2
# TEST-02: bounded deterministic local synthetic bytes. Never write arbitrary paths.
function Get-Test02Names {
    # Explicit Unicode code points, NFC names independent of source checkout encoding.
    $one=('T'+[char]0x1EC7+'p-'+[char]0x0111+[char]0x1ECF+'.bin').Normalize([Text.NormalizationForm]::FormC)
    $two=('T'+[char]0x1EC7+'p c'+[char]0x00F3+' d'+[char]0x1EA5+'u c'+[char]0x00E1+'ch.bin').Normalize([Text.NormalizationForm]::FormC)
    return @('fixture-a.bin','fixture-b.bin',$one,$two)
}
function Test-Test02OwningHost {
    return ($IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:RUNNER_OS -ceq 'Windows' -and
        $env:GITHUB_EVENT_NAME -ceq 'pull_request' -and $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and $env:GITHUB_BASE_REF -ceq 'main' -and
        $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-(?:118|127)(?:-[0-9]{3})*\z')
}
function Get-Test02CheckedScope {
    param([object]$OwnedScope,[string]$Leaf)
    if(-not (Test-Test02OwningHost) -or $null -eq $OwnedScope -or -not ('Ggdp.Test01.OwnedScope' -as [type])){throw 'Only exact owning native fixture scope allowed.'}
    $base=$OwnedScope.PSObject.BaseObject
    $nativeScope=[Ggdp.Test01.OwnedScope]
    if($null -eq $base -or [object].GetMethod('GetType',[type[]]@()).Invoke($base,[object[]]@()) -ne $nativeScope){throw 'Forged fixture scope refused.'}
    $task=[int]$nativeScope.GetProperty('Task').GetValue($base)
    if($task -eq 118){$allowed=@('fixture-a.bin','fixture-b.bin')}
    elseif($task -eq 127){$allowed=@(@(Get-Test02Names)[2..3])+@('fixture-names.json')}
    else{throw 'Fixture capability role refused.'}
    if([Array]::IndexOf([string[]]$allowed,$Leaf) -lt 0 -or $env:GITHUB_HEAD_REF -cnotmatch ('\Abatch/[0-9]{8}(?:-[0-9]{3})*-'+$task+'(?:-[0-9]{3})*\z')){throw 'Fixture role or leaf mismatch.'}
    if(-not $nativeScope.GetMethod('CheckCandidate',[type[]]@([string],[int])).Invoke($base,[object[]]@($Leaf,[int]5000))){throw 'Owned fixture path refused.'}
    return [string]$nativeScope.GetProperty('DataRoot').GetValue($base)
}
function Get-Test02OwnedFilePath {
    param([object]$OwnedScope,[string]$Leaf)
    if(-not (Test-Test02OwningHost)){throw 'Only owning hosted fixture allowed.'}
    $root=Get-Test02CheckedScope -OwnedScope $OwnedScope -Leaf $Leaf
    # Dependency must be visible in this function's scope; TEST-01's private
    # dot-source does not export it. Preserve accepted strict path preflight.
    . (Join-Path $PSScriptRoot '../../scripts/components/com/COM-13.ps1')
    $target=[IO.Path]::Combine($root,$Leaf)
    if($target.Length -gt 240 -or -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $root)){throw 'Fixture path refused.'}
    # Bounded names-only inventory to reject existing leaf or case alias before CreateNew.
    $n=0
    foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($root)){
        if(++$n -gt 128){throw 'Owned fixture entry bound exceeded.'}
        if([string]::Equals([IO.Path]::GetFileName($entry),$Leaf,[StringComparison]::OrdinalIgnoreCase)){throw 'Fixture leaf already occupied.'}
    }
    return $target
}
function New-TestFile {
    [CmdletBinding()]
    param([object]$Size,[object]$Path,[object]$OwnedScope,[switch]$SyntheticFixtureOnly)
    if(-not $SyntheticFixtureOnly -or -not (Test-Test02OwningHost) -or ($Size -isnot [int] -and $Size -isnot [long]) -or $Size -lt 0 -or $Size -gt 1048576 -or $Path -isnot [string]){throw 'Explicit bounded synthetic fixture required.'}
    $leaf=$Path.PSObject.BaseObject
    if([Array]::IndexOf([string[]](Get-Test02Names),$leaf) -lt 0){throw 'Known fixture leaf required.'}
    # Native sealed scope owns derivation, deterministic bytes and final path/ACL.
    $null=Get-Test02OwnedFilePath -OwnedScope $OwnedScope -Leaf $leaf
    $base=$OwnedScope.PSObject.BaseObject
    $nativeScope=[Ggdp.Test01.OwnedScope]
    $raw=$nativeScope.GetMethod('CreateKnownFixture',[type[]]@([string],[int],[int])).Invoke($base,[object[]]@($leaf,[int]$Size,[int]10000))
    $actual=[pscustomobject][ordered]@{RelativePath=$raw.RelativePath;Bytes=$raw.Bytes;Sha256=$raw.Sha256;FileIdentityVerified=$raw.FileIdentityVerified;CreateNew=$raw.CreateNew}
    if(-not $actual.FileIdentityVerified -or -not $actual.CreateNew -or $actual.Bytes -ne $Size -or -not [string]::Equals($actual.RelativePath,$leaf,[StringComparison]::Ordinal)){throw 'Native fixture receipt refused.'}
    return [pscustomobject][ordered]@{Id='TEST-02';Status='BLOCKED';ActualAcceptance='BLOCKED';LocalFixtureCreated=$true;Seed=73;Generator='(i*131+73)%251';File=$actual;NoRemote=$true;NoOverwrite=$true;NoDelete=$true;NoUserData=$true;NoExecutableRun=$true}
}
