#requires -Version 7.2
# Compare semantic upstream versions only. This function never checks the
# network, installs, downloads, schedules or authorizes an update.
# Official upstream release identity: https://github.com/rclone/rclone/releases
# SemVer precedence: https://semver.org/spec/v2.0.0.html
function ConvertFrom-Upd03SemanticVersion {
    param([AllowNull()][object]$Value,[switch]$CurrentVersion)
    if($Value -isnot [string] -or $Value.Length -lt 5 -or $Value.Length -gt 192 -or $Value -cnotmatch '\A[\x20-\x7E]+\z'){throw 'Invalid bounded version input.'}
    # Accept the exact optional rclone EXE version line prefix and optional
    # lowercase v as well as bare major.minor.patch. No whitespace trimming.
    $match=[Text.RegularExpressions.Regex]::Match($Value,'\A(?:rclone )?v?(?<core>(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))(?<pre>-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?<build>\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?\z',[Text.RegularExpressions.RegexOptions]::CultureInvariant,[TimeSpan]::FromMilliseconds(100))
    if(-not $match.Success){throw 'Invalid semantic version syntax.'}
    $core=$match.Groups['core'].Value
    $preText=$match.Groups['pre'].Value
    $buildText=$match.Groups['build'].Value
    $suffix=''
    # Exact terminal project suffix is treated as packaging, not upstream
    # prerelease precedence. It can be attached to an upstream prerelease,
    # before optional SemVer build metadata. Latest upstream tags cannot
    # have these custom packaging suffixes.
    foreach($knownSuffix in @('-lite-core','-lite-plus')){
        if($preText.EndsWith($knownSuffix,[StringComparison]::Ordinal)){
            if(-not $CurrentVersion){throw 'Latest must be an upstream version, not a custom Lite package.'}
            $suffix=$knownSuffix
            $preText=$preText.Substring(0,$preText.Length-$knownSuffix.Length)
            break
        }
    }
    # Reject repeated/embedded project suffix tokens rather than silently
    # treating them as ordinary upstream prerelease after one was stripped.
    if($preText -match '(?:\A-|[.-])lite(?:-|\.|\z)'){
        throw 'Ambiguous repeated Lite packaging suffix.'
    }
    $preIds=@()
    if($preText.Length -gt 0){
        if($preText.Length -lt 2 -or $preText[0] -ne '-'){throw 'Invalid upstream prerelease.'}
        $preIds=@($preText.Substring(1).Split('.'))
        if($preIds.Count -gt 64){throw 'Prerelease identifier count exceeds bound.'}
        foreach($identifier in $preIds){
            if($identifier -cnotmatch '\A[0-9A-Za-z-]+\z' -or ($identifier -cmatch '\A[0-9]+\z' -and $identifier.Length -gt 1 -and $identifier[0] -eq '0')){
                throw 'Invalid semantic prerelease identifier.'
            }
        }
    }
    $components=@($core.Split('.'))
    if($components.Count -ne 3){throw 'Exact semantic major.minor.patch required.'}
    return [pscustomobject]@{
        UpstreamVersion=('v'+$core+$preText)
        CoreVersion=('v'+$core)
        Major=$components[0];Minor=$components[1];Patch=$components[2]
        Prerelease=if($preText.Length -gt 0){$preText.Substring(1)}else{''}
        PrereleaseIdentifiers=$preIds
        BuildMetadata=if($buildText.Length -gt 0){$buildText.Substring(1)}else{''}
        CustomSuffix=$suffix
        IsPrerelease=($preText.Length -gt 0)
        IsStable=($preText.Length -eq 0)
    }
}
function Compare-Upd03NumericIdentifier {
    param([string]$First,[string]$Second)
    # Inputs are already strict nonnegative decimal numeric identifiers,
    # without leading-zero aliases. Length first, then ordinal compares
    # arbitrary bounded numeric magnitudes without integer overflow.
    if($First.Length -lt $Second.Length){return -1}
    if($First.Length -gt $Second.Length){return 1}
    return [Math]::Sign([string]::CompareOrdinal($First,$Second))
}
function Compare-Upd03SemVerPrecedence {
    param([object]$First,[object]$Second)
    foreach($component in @('Major','Minor','Patch')){
        $order=Compare-Upd03NumericIdentifier -First $First.$component -Second $Second.$component
        if($order -ne 0){return $order}
    }
    if(-not $First.IsPrerelease -and -not $Second.IsPrerelease){return 0}
    if(-not $First.IsPrerelease){return 1}
    if(-not $Second.IsPrerelease){return -1}
    $firstIds=@($First.PrereleaseIdentifiers);$secondIds=@($Second.PrereleaseIdentifiers)
    $common=[Math]::Min($firstIds.Count,$secondIds.Count)
    for($i=0;$i -lt $common;$i++){
        $a=$firstIds[$i];$b=$secondIds[$i]
        $aNumeric=$a -cmatch '\A[0-9]+\z';$bNumeric=$b -cmatch '\A[0-9]+\z'
        if($aNumeric -and $bNumeric){
            $order=Compare-Upd03NumericIdentifier -First $a -Second $b
        }elseif($aNumeric){$order=-1}
        elseif($bNumeric){$order=1}
        else{$order=[Math]::Sign([string]::CompareOrdinal($a,$b))}
        if($order -ne 0){return $order}
    }
    return [Math]::Sign($firstIds.Count-$secondIds.Count)
}
function Compare-ReleaseVersions {
    <#
    .SYNOPSIS
    Pure semantic version comparison. Pass the verified UPD-01 FullVersion
    and UPD-02 tag_name strings; this routine does not establish provenance,
    retrieve release metadata or initiate any upgrade.
    .OUTPUTS
    Comparison compares Current versus Latest: -1 (older), 0 (equal),
    1 (newer). UpdateAvailable is true only if Latest is stable and Current
    is older. A newer prerelease is comparable but is not a stable update.
    Packaging suffix and build metadata do not affect upstream precedence.
    Malformed or missing values are BLOCKED, never a positive update.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position=0)][AllowNull()][object]$Current,
        [Parameter(Position=1)][AllowNull()][object]$Latest
    )
    $receipt=[ordered]@{Id='UPD-03';Status='BLOCKED';Stage='current-input';Relation=$null;Comparison=$null;Current=$null;Latest=$null;
        LatestStable=$null;UpdateAvailable=$false;StableUpdateEligible=$false;ProvenanceVerified=$false;
        NoNetwork=$true;NoWrites=$true;NoBuild=$true;NoInstall=$true;NoScheduling=$true;NoReleasePublication=$true;RuntimeVerified=$false;Reason=$null}
    try{
        $left=ConvertFrom-Upd03SemanticVersion -Value $Current -CurrentVersion
        $receipt.Stage='latest-input'
        $right=ConvertFrom-Upd03SemanticVersion -Value $Latest
        $receipt.Stage='compare'
        $order=Compare-Upd03SemVerPrecedence -First $left -Second $right
        $receipt.Current=$left;$receipt.Latest=$right
        $receipt.Comparison=$order;$receipt.Relation=if($order -lt 0){'Older'}elseif($order -gt 0){'Newer'}else{'Equal'}
        $receipt.LatestStable=$right.IsStable
        $receipt.UpdateAvailable=($order -lt 0 -and $right.IsStable)
        $receipt.StableUpdateEligible=$receipt.UpdateAvailable
        $receipt.Status='PASS';$receipt.Stage='complete'
    }catch{
        $receipt.Reason='Version comparison refused; see Stage. No update availability claimed.'
    }
    return [pscustomobject]$receipt
}
