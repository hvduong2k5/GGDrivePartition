#requires -Version 7.2
# PKG-08 fixture-only source: no real package/config/cache/credential access.
# Publication gate remains BLOCKED until the full accepted package DAG exists.
. (Join-Path $PSScriptRoot 'PKG-01.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-02.ps1')
# Fresh in-process registry. Not a production credential boundary.
$script:Pkg08FixtureStages=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
function Assert-Pkg08Time([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds) {
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
}
function Get-Pkg08FixtureScope {
    param([string]$WorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if(-not $IsWindows){throw 'Private Windows synthetic fixture required.'}
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $root=ConvertTo-Pkg01CanonicalRoot -Root $WorkspaceRoot
    $lab=ConvertTo-Pkg01CanonicalRoot -Root $LabRoot
    $parent=[IO.Path]::GetDirectoryName($lab)
    if($null -eq $parent -or [IO.Path]::GetFileName($parent) -cnotmatch '\AGGDP-PKG08-[0-9a-f]{32}\z' -or
        -not [string]::Equals([IO.Path]::GetDirectoryName($parent),$temp,[StringComparison]::Ordinal) -or
        -not [string]::Equals($lab,[IO.Path]::Combine($parent,'lab'),[StringComparison]::Ordinal) -or
        -not [string]::Equals($root,[IO.Path]::Combine($lab,'workspace'),[StringComparison]::Ordinal) -or
        @($ProtectedRoots).Count -ne 1 -or $ProtectedRoots[0] -isnot [string] -or
        -not [string]::Equals($ProtectedRoots[0],[IO.Path]::Combine($parent,'synthetic-protected'),[StringComparison]::Ordinal)){
        throw 'Only exact, fresh, named synthetic temp fixture scope is allowed.'
    }
    Resolve-Pkg01ApprovedScope -WorkspaceRoot $root -LabRoot $lab -ProtectedRoots $ProtectedRoots -Clock $Clock -TimeoutSeconds $TimeoutSeconds
}
function Write-Pkg08NewFixtureFile {
    param([string]$Path,[byte[]]$Bytes)
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($Bytes,0,$Bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
}
function Get-Pkg08KnownBytes {
    param([ValidateSet('a-readme.txt','z-notice.txt',IgnoreCase=$false)][string]$Name,
        [ValidateSet('clean','canary','unknown-content',IgnoreCase=$false)][string]$Mode='clean')
    $str=if([string]::Equals($Name,'z-notice.txt',[StringComparison]::Ordinal)){'Synthetic notice fixture only.'}elseif([string]::Equals($Mode,'canary',[StringComparison]::Ordinal)){'GGDP_FAKE_SECRET_CANARY_01; refresh_token=GGDP_SYNTHETIC_ONLY'}elseif([string]::Equals($Mode,'unknown-content',[StringComparison]::Ordinal)){'Unrecognized harmless test bytes.'}else{'Synthetic readme fixture only.'}
    return ,([Text.UTF8Encoding]::new($false,$true).GetBytes($str+[string][char]10))
}
function Test-Pkg08AllowedName {
    param([string]$Name,[switch]$PermitChecksum)
    return [string]::Equals($Name,'a-readme.txt',[StringComparison]::Ordinal) -or
        [string]::Equals($Name,'z-notice.txt',[StringComparison]::Ordinal) -or
        ($PermitChecksum -and [string]::Equals($Name,'SHA256SUMS.txt',[StringComparison]::Ordinal))
}
function Read-Pkg08BoundedFile {
    param([string]$Path,[string]$Root,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    Assert-Pkg08Time $Clock $TimeoutSeconds
    if(-not (Test-PathWithinWorkspace -Path $Path -WorkspaceRoot $Root)){throw 'Fixture path escaped.'}
    $reader=Get-Patch02ReaderType
    $bytes=$reader::ReadBounded($Path,4096,3000)
    Assert-Pkg08Time $Clock $TimeoutSeconds
    return ,$bytes
}
function Get-Pkg08Digest([byte[]]$Bytes){
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
}
function Test-Pkg08BytesEqual([byte[]]$A,[byte[]]$B){
    if($A.Length -ne $B.Length){return $false}
    return [string]::Equals((Get-Pkg08Digest $A),(Get-Pkg08Digest $B),[StringComparison]::Ordinal)
}
function New-Pkg08SyntheticStage {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,
        [ValidateSet('clean','canary','unknown-content','forbidden-config','forbidden-cache','forbidden-log','unknown-name',IgnoreCase=$false)][string]$Scenario='clean',
        [ValidateRange(10,60)][int]$TimeoutSeconds=30)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $root=Get-Pkg08FixtureScope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -Clock $clock -TimeoutSeconds $TimeoutSeconds
    if($script:Pkg08FixtureStages.Count -ge 32){throw 'Synthetic stage count limit.'}
    $id=[Guid]::NewGuid().ToString('N')
    $stage=New-Pkg01ExclusiveChild -Parent $root -Name $id -WorkspaceRoot $root -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $payload=[IO.Path]::Combine($stage,'payload')
    if(-not (Test-PathWithinWorkspace -Path $payload -WorkspaceRoot $stage)){throw 'Unsafe synthetic payload path.'}
    $native=Get-Pkg01NativeDirectoryType;$native::CreateNew($payload)
    $payload=Resolve-Patch02ExactChild -Parent $stage -Name 'payload' -Directory $true
    $marker=[IO.Path]::Combine($stage,'.ggdp-pkg08-synthetic')
    Write-Pkg08NewFixtureFile -Path $marker -Bytes ([Text.UTF8Encoding]::new($false).GetBytes('GGDP-PKG08-SYNTHETIC-V1|'+$id))
    foreach($name in @('a-readme.txt','z-notice.txt')){
        Assert-Pkg08Time $clock $TimeoutSeconds
        $mode=if($Scenario -ceq 'canary'){'canary'}elseif($Scenario -ceq 'unknown-content'){'unknown-content'}else{'clean'}
        Write-Pkg08NewFixtureFile -Path ([IO.Path]::Combine($payload,$name)) -Bytes (Get-Pkg08KnownBytes -Name $name -Mode $mode)
    }
    $extra=switch -CaseSensitive ($Scenario) {
        'forbidden-config' {'rclone.conf'} 'forbidden-cache' {'cache'} 'forbidden-log' {'runtime.log'} 'unknown-name' {'untrusted.txt'} default {$null}
    }
    if($null -ne $extra){
        if($extra -ceq 'cache'){$native::CreateNew([IO.Path]::Combine($payload,$extra))}
        else{Write-Pkg08NewFixtureFile -Path ([IO.Path]::Combine($payload,$extra)) -Bytes ([Text.Encoding]::ASCII.GetBytes('Harmless synthetic forbidden-name placeholder.'))}
    }
    $script:Pkg08FixtureStages.Add($id,[pscustomobject]@{WorkspaceRoot=$root;LabRoot=$LabRoot;ProtectedRoots=@($ProtectedRoots);Stage=$stage;Payload=$payload;Id=$id})
    [pscustomobject]@{FixtureId=$id;SyntheticOnly=$true;Status='BLOCKED';FixtureCreated=$true;RealPackagePrepared=$false;NoExecutableRun=$true;NoRelease=$true}
}
function Get-Pkg08StageSnapshot {
    param([string]$FixtureId,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds,[switch]$PermitChecksum)
    if($FixtureId -cnotmatch '\A[0-9a-f]{32}\z' -or -not $script:Pkg08FixtureStages.ContainsKey($FixtureId)){throw 'Synthetic stage identity not registered in this process.'}
    $stage=$script:Pkg08FixtureStages[$FixtureId]
    $root=Get-Pkg08FixtureScope -WorkspaceRoot $stage.WorkspaceRoot -LabRoot $stage.LabRoot -ProtectedRoots $stage.ProtectedRoots -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $rooted=Find-Pkg01ExactChildDirectory -Parent $root -Name $FixtureId -WorkspaceRoot $root -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if(-not [string]::Equals($rooted,$stage.Stage,[StringComparison]::Ordinal)){throw 'Stage identity changed.'}
    $rootNames=@([IO.Directory]::EnumerateFileSystemEntries($rooted) | Select-Object -First 3)
    if($rootNames.Count -ne 2){throw 'Synthetic outer stage shape changed.'}
    $marker=Resolve-Patch02ExactChild -Parent $rooted -Name '.ggdp-pkg08-synthetic' -Directory $false
    $payload=Resolve-Patch02ExactChild -Parent $rooted -Name 'payload' -Directory $true
    if(-not [string]::Equals($payload,$stage.Payload,[StringComparison]::Ordinal)){throw 'Payload identity changed.'}
    $actualMarker=Read-Pkg08BoundedFile -Path $marker -Root $rooted -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $wantedMarker=[Text.UTF8Encoding]::new($false).GetBytes('GGDP-PKG08-SYNTHETIC-V1|'+$FixtureId)
    if(-not (Test-Pkg08BytesEqual $actualMarker $wantedMarker)){throw 'Synthetic marker mismatch.'}
    # Name-only pass: never open forbidden, unknown, nested or aliased entries.
    $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $count=0;$forbidden=$false;$unknown=$false
    foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($payload)){
        Assert-Pkg08Time $Clock $TimeoutSeconds
        $count++;if($count -gt 8){throw 'Synthetic payload entry limit.'}
        $name=[IO.Path]::GetFileName($entry)
        if(-not $names.Add($name)){throw 'Duplicate synthetic filename.'}
        if($name -match '(?i)(?:config|\.conf$|\.ini$|cache|log|token|password|secret|credential|\.exe$|\.dll$|\.zip$)'){$forbidden=$true}
        elseif(-not (Test-Pkg08AllowedName -Name $name -PermitChecksum:$PermitChecksum)){$unknown=$true}
    }
    if($forbidden -or $unknown -or -not $names.Contains('a-readme.txt') -or -not $names.Contains('z-notice.txt')){
        return [pscustomobject]@{Result=if($forbidden){'FAIL'}else{'BLOCKED'};Reason=if($forbidden){'ForbiddenSyntheticName'}else{'UnknownOrIncompleteSyntheticShape'};FileContentReads=0;Digests=$null;Payload=$payload}
    }
    $digests=[ordered]@{};$reads=0
    foreach($name in @('a-readme.txt','z-notice.txt')){
        $path=Resolve-Patch02ExactChild -Parent $payload -Name $name -Directory $false
        $actual=Read-Pkg08BoundedFile -Path $path -Root $payload -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        $reads++
        if(Test-Pkg08BytesEqual $actual (Get-Pkg08KnownBytes -Name $name -Mode clean)){
            $digests[$name]=Get-Pkg08Digest $actual
        }elseif(Test-Pkg08BytesEqual $actual (Get-Pkg08KnownBytes -Name $name -Mode canary)){
            return [pscustomobject]@{Result='FAIL';Reason='SyntheticCanaryDetected';FileContentReads=$reads;Digests=$null;Payload=$payload}
        }else{
            # Do not decode, emit or report an unknown value.
            return [pscustomobject]@{Result='BLOCKED';Reason='UnrecognizedSyntheticContent';FileContentReads=$reads;Digests=$null;Payload=$payload}
        }
    }
    Assert-Pkg08Time $Clock $TimeoutSeconds
    [pscustomobject]@{Result='PASS';Reason='KnownSyntheticContentOnly';FileContentReads=$reads;Digests=$digests;Payload=$payload}
}
function Scan-PackageForSecrets {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$FixtureId,[ValidateRange(10,60)][int]$TimeoutSeconds=30)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    try{$scan=Get-Pkg08StageSnapshot -FixtureId $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds}
    catch{$scan=[pscustomobject]@{Result='BLOCKED';Reason='SyntheticStageOrBoundRefused';FileContentReads=$null}}
    # No content, path, digest, exception, or credential-like value emitted.
    [pscustomobject]@{Id='PKG-08';Status='BLOCKED';FixtureScanStatus=$scan.Result;ReasonCode=$scan.Reason;FileContentReads=$scan.FileContentReads
        SyntheticOnly=$true;RealPackageScanned=$false;PackageAcceptance='BLOCKED';NoRealCredentialAccess=$true;NoSecretOutput=$true;NoDelete=$true;NoExecutableRun=$true;NoRelease=$true}
}
