#requires -Version 7.2
# PKG-03: data-only runtime packaging review anchors, not an executable entry
# point or production copier. Dependencies #126/#125/#177 are open.
# Reviewed repository tree snapshot 246a64b4560603243711f4e1f19a42fc49c47bd6.
function Get-Pkg03RuntimeReviewAnchors {
    # Existing means present in the pinned historical repository inventory.
    # It does NOT mean accepted, safe to execute, needed in final package, or
    # independently usable outside the repository. Absent paths come directly
    # from issue-owned delivery paths, not invented executable wrappers.
    return @(
        [pscustomobject]@{RelativePath='scripts/backup-config.ps1';Role='BackupConfig/RestoreConfig facade';HistoricalState='ExistingFacadeNotRuntimeEntryPoint';HistoricalGitBlob='5f63f3b0f0521594797d68aea92a3a4f0ed5e20c';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/component-loader.ps1';Role='Facade loader';HistoricalState='ExistingReviewOnly';HistoricalGitBlob='c9aa73c6798cd3c72eaf4eecf4c3c7898690ca4a';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/auth/AUTH-01.ps1';Role='REST03 config path helper';HistoricalState='ExistingReviewOnly';HistoricalGitBlob='bfb4c03c7be96bf6fb9c38a33baf1d7e6b9e9143';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/build/BUILD-08.ps1';Role='REST03 direct helper';HistoricalState='ExistingRepositoryBoundHelper';HistoricalGitBlob='35ff88db8ce206e3f49e6b71f6445fe1ee76bbef';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/build/BUILD-14.ps1';Role='REST03 direct helper';HistoricalState='ExistingRepositoryBoundHelper';HistoricalGitBlob='34388d2b0295b24c55fd37fae0b1d7a25f012c8c';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/env/ENV-10.ps1';Role='REST03 direct helper';HistoricalState='ExistingReviewOnly';HistoricalGitBlob='c7748951461bbb18a97111b1d3424d09d3d2c1c7';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-02.ps1';Role='REST03 direct helper';HistoricalState='ExistingReviewOnly';HistoricalGitBlob='8adb2d7d5555637aab6761b6ed7a58e8a9c42210';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-03.ps1';Role='REST03 direct helper';HistoricalState='ExistingReviewOnly';HistoricalGitBlob='5b075aaaa520621eaa1480d5ead1d66e97a32b60';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-04.ps1';Role='REST03 direct helper';HistoricalState='ExistingReviewOnly';HistoricalGitBlob='6722dcf789c459e953504d4313614f38a3204cbc';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-08.ps1';Role='REST03 ACL helper';HistoricalState='ExistingReviewOnly';HistoricalGitBlob='084eed60f002f5d260fb9c90f0d259eb1a19b75b';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-11.ps1';Role='Mount argument construction #116';HistoricalState='ExistingAcceptedComponentReviewOnly';HistoricalGitBlob='ceebc7f18aa5bd092519c12826c5a8ec7626a263';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-12.ps1';Role='Mount process #119';HistoricalState='AbsentInHistoricalTree';HistoricalGitBlob=$null;CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-13.ps1';Role='Mount availability #121';HistoricalState='ExistingUnacceptedSyntheticSource';HistoricalGitBlob='36f740a35cf6d87ead6ddaf6b538e99dc02808c4';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-14.ps1';Role='Drive readability #123';HistoricalState='AbsentInHistoricalTree';HistoricalGitBlob=$null;CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-15.ps1';Role='Mount health #122';HistoricalState='AbsentInHistoricalTree';HistoricalGitBlob=$null;CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-16.ps1';Role='Status #125';HistoricalState='ExistingUnacceptedSyntheticSource';HistoricalGitBlob='433bda2d110c1247effa618850d8fa4b9b4d80b6';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-17.ps1';Role='Pending uploads #120';HistoricalState='ExistingUnacceptedSyntheticSource';HistoricalGitBlob='6bc4bc1daa2221c11c8743ca71c53ae7024f7fc2';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-18.ps1';Role='Wait uploads #124';HistoricalState='ExistingUnacceptedSyntheticSource';HistoricalGitBlob='b36e3ce15b76a2c51fe297e573f9f663f1021de7';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/mnt/MNT-19.ps1';Role='Unmount #126';HistoricalState='AbsentInHistoricalTree';HistoricalGitBlob=$null;CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/rest/REST-03.Dependencies.ps1';Role='BackupConfig dependency proof helper';HistoricalState='ExistingRepositoryBoundHelper';HistoricalGitBlob='0243272d4d765128c4bdbadc314a8dd6fba2934d';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/rest/REST-03.ps1';Role='BackupConfig #173';HistoricalState='AcceptedSyntheticBackupOnly';HistoricalGitBlob='ab57928f19986c707cffacb970d767ee04f5d660';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/rest/REST-04.ps1';Role='Backup readability #175';HistoricalState='ExistingUnacceptedSyntheticSource';HistoricalGitBlob='d99248103126b79885c655e0f93eac9299bd9875';CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/components/rest/REST-05.ps1';Role='RestoreConfig #177';HistoricalState='AbsentInHistoricalTree';HistoricalGitBlob=$null;CopyEligible=$false}
        [pscustomobject]@{RelativePath='scripts/mount.ps1';Role='Mount/Unmount/Status facade';HistoricalState='ExistingFacadeNotRuntimeEntryPoint';HistoricalGitBlob='76eacf1ccbdea1c8806390bbc26921b3d53c982a';CopyEligible=$false}
    )
}
function Test-Pkg03ReviewPathList {
    param([object]$CandidatePathsJson)
    # Data-only explicit synthetic inventory specification; no Get-Item,
    # directory probing, module import, path resolution or output-side writes.
    if($CandidatePathsJson -isnot [string] -or $CandidatePathsJson.Length -lt 2 -or $CandidatePathsJson.Length -gt 8192){
        return $false
    }
    $document=$null
    try{
        $opts=[System.Text.Json.JsonDocumentOptions]::new();$opts.MaxDepth=2
        $document=[System.Text.Json.JsonDocument]::Parse($CandidatePathsJson,$opts)
        $root=$document.RootElement
        $anchors=@(Get-Pkg03RuntimeReviewAnchors)
        if($root.ValueKind -ne [System.Text.Json.JsonValueKind]::Array -or $root.GetArrayLength() -ne $anchors.Count){return $false}
        $allowed=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($row in $anchors){if(-not $allowed.Add($row.RelativePath)){throw 'Review anchor identity invalid.'}}
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach($item in $root.EnumerateArray()){
            if($item.ValueKind -ne [System.Text.Json.JsonValueKind]::String){return $false}
            $path=$item.GetString()
            if($path -cnotmatch '\Ascripts/(?:[a-z][a-z0-9-]*\.ps1|components/[a-z]+/[A-Z]+-[0-9]{2}(?:\.Dependencies)?\.ps1)\z' -or
                -not $allowed.Contains($path) -or -not $seen.Add($path)){return $false}
        }
        return ($seen.Count -eq $allowed.Count)
    }catch{return $false}
    finally{if($null -ne $document){$document.Dispose()}}
}
function Copy-RuntimeScripts {
    [CmdletBinding()]
    param([object]$CandidatePathsJson)
    # Only a pure draft. No caller filesystem path or stage receipt is used;
    # even an exact reviewed list cannot authorize copying or execution.
    $anchors=@(Get-Pkg03RuntimeReviewAnchors)
    $verified=Test-Pkg03ReviewPathList -CandidatePathsJson $CandidatePathsJson
    return [pscustomobject]@{
        Id='PKG-03';Status='BLOCKED';PackageAcceptance='BLOCKED'
        HistoricalTree='246a64b4560603243711f4e1f19a42fc49c47bd6'
        Reason=if($verified){'RuntimeDependencyClosureNotAccepted'}else{'ReviewAnchorListMissingOrRefused'}
        ReviewListValidated=$verified;ReviewAnchors=$anchors;AnchorCount=$anchors.Count
        RequiredRoles=@('Mount','Unmount','Status','BackupConfig','RestoreConfig')
        DirectOpenDependencyIssues=@(126,125,177)
        HistoricalAcceptedDependencyIssues=@(192,173)
        AdditionalRuntimeClosureReviewRequired=$true;FinalCopyManifestReady=$false
        FacadesAreLoadersOnly=$true;RepositoryBoundBackupEvidence=$true
        UserEntryPointsVerified=$false;CopiedCount=0;RealPackagePrepared=$false
        NoInputFileRead=$true;NoPathProbe=$true;NoWrite=$true;NoExecutableRun=$true
        NoRuntimeScriptInvocation=$true;NoConfigCacheSecretAccess=$true;NoRelease=$true
    }
}
