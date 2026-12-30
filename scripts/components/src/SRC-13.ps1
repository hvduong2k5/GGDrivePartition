#requires -Version 7.2
# Independently compare signed immutable upstream source and profile work tree.
# Source/work are read-only. Only a separately owned reference stage is created.
. (Join-Path $PSScriptRoot 'SRC-12.ps1')
$script:Src13Helper=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'SRC-13.go'))
function Invoke-Src13CompareHelper {
    param([string]$Source,[string]$Reference,[string]$Work,[string]$BaselineContent,[string]$BaselineMetadata,[ValidateRange(10,100)][int]$TimeoutSeconds=60)
    $go=Get-Command go -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $proc=[Diagnostics.Process]::new()
    try {
        $start=$proc.StartInfo
        $start.FileName=$go.Source;$start.UseShellExecute=$false;$start.CreateNoWindow=$true
        $start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
        $start.StandardOutputEncoding=[Text.UTF8Encoding]::new($false,$true)
        foreach ($argValue in @('run',$script:Src13Helper,'-source',$Source,'-reference',$Reference,'-work',$Work,'-baseline-content',$BaselineContent,'-baseline-metadata',$BaselineMetadata)) { $start.ArgumentList.Add($argValue) }
        $envOverrides=@{GO111MODULE='off';GOPROXY='off';GOSUMDB='off';GOTOOLCHAIN='local';GOWORK='off';GOFLAGS='';GOENV='off';GOTELEMETRY='off';CGO_ENABLED='0'}
        foreach ($keyName in $envOverrides.Keys) { $start.Environment[$keyName]=$envOverrides[$keyName] }
        foreach ($keyName in @('GOOS','GOARCH','GOEXPERIMENT')) { [void]$start.Environment.Remove($keyName) }
        if (-not $proc.Start()) { throw 'Source verification helper did not start.' }
        $stdout=$proc.StandardOutput.ReadToEndAsync();$stderr=$proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutSeconds*1000)) { throw 'Source verification helper timed out.' }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),5000)) { throw 'Source verification streams timed out.' }
        if ($proc.ExitCode -ne 0) {
            if ($stderr.Result -cmatch '(?m)^SRC13_ORIGINAL_CHANGED\r?$') { throw 'SRC13_ORIGINAL_CHANGED' }
            throw 'SRC13_VERIFY_REFUSED'
        }
        return (ConvertFrom-Json -InputObject $stdout.Result -ErrorAction Stop)
    } finally {
        try { if (-not $proc.HasExited) { $proc.Kill($true) } } catch {}
        $proc.Dispose()
    }
}
function Assert-Src13ReferenceStage {
    param([string]$StageRoot,[string]$Token,[string]$ProfileRoot)
    if ($Token -cnotmatch '\A[0-9a-f]{32}\z' -or [IO.Path]::GetDirectoryName($StageRoot) -cne $ProfileRoot -or
        [IO.Path]::GetFileName($StageRoot) -cne ".verify-$Token.partial") { throw 'Invalid source verification stage ownership path.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($StageRoot))
    $markerPath=Join-Path $StageRoot '.ggdp-owner';$markerText='GGDrivePartition isolated source verification '+$Token
    $markerItem=Get-Item -LiteralPath $markerPath -Force -ErrorAction Stop
    if ($markerItem -isnot [IO.FileInfo] -or ($markerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $markerItem.Length -ne $markerText.Length -or [IO.File]::ReadAllText($markerPath) -cne $markerText) { throw 'Invalid verification stage marker.' }
}
function Remove-Src13ReferenceStage {
    param([string]$StageRoot,[string]$Token,[string]$ProfileRoot)
    Assert-Src13ReferenceStage -StageRoot $StageRoot -Token $Token -ProfileRoot $ProfileRoot
    $queue=[Collections.Generic.Queue[string]]::new();$queue.Enqueue($StageRoot);$count=0
    while ($queue.Count -gt 0) {
        $current=$queue.Dequeue()
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($current)) {
            $count++
            if ($count -gt 100010) { throw 'Verification stage cleanup bound exceeded.' }
            $attrs=[IO.File]::GetAttributes($entry)
            if ($attrs -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsafe verification stage entry; cleanup refused.' }
            if ($attrs -band [IO.FileAttributes]::Directory) { $queue.Enqueue($entry) }
        }
    }
    Assert-Src13ReferenceStage -StageRoot $StageRoot -Token $Token -ProfileRoot $ProfileRoot
    [IO.Directory]::Delete($StageRoot,$true)
}
function Assert-Src13CopyEvidence {
    param([object]$Evidence,[System.Collections.IDictionary]$Lock,[string]$ProfileName,[string]$Source,[string]$Work)
    # CopyEvidence must be the genuine local result of the accepted SRC-12
    # operation. Fresh signed archive verification independently proves source
    # content; original mtimes are compared to this supplied trusted snapshot.
    if ($null -eq $Evidence -or ($Evidence -isnot [pscustomobject] -and $Evidence -isnot [System.Collections.IDictionary]) -or $Evidence.Id -cne 'SRC-12' -or $Evidence.Status -cne 'PASS' -or $Evidence.Stage -cne 'complete' -or
        $null -ne $Evidence.Reason -or $Evidence.Profile -cne $ProfileName -or $Evidence.Version -cne $Lock['tag'] -or
        $Evidence.Archive -cne $Lock['sourceArchive'] -or $Evidence.Commit -cne $Lock['commit'] -or $Evidence.AuthenticatedDigest -cne $Lock['sha256'] -or
        $Evidence.Source -cne $Source -or $Evidence.Destination -cne $Work -or
        ($Evidence.Files -isnot [int] -and $Evidence.Files -isnot [long]) -or ($Evidence.Directories -isnot [int] -and $Evidence.Directories -isnot [long]) -or
        ($Evidence.Bytes -isnot [int] -and $Evidence.Bytes -isnot [long]) -or $Evidence.Files -lt 1 -or $Evidence.Files -gt 50000 -or
        $Evidence.Directories -lt 0 -or $Evidence.Directories -gt 100000 -or $Evidence.Bytes -lt 1 -or $Evidence.Bytes -gt 512MB) { throw 'Genuine successful matching SRC-12 result required.' }
    foreach ($group in @(
        @{Names=@('ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','DestinationContentHash')},
        @{Names=@('SourceBeforeMetadataHash','SourceAfterMetadataHash','DestinationMetadataHash')}
    )) {
        $values=@(foreach ($keyName in $group.Names) {
            $v=$Evidence.$keyName
            if ($v -isnot [string] -or $v -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid baseline manifest digest.' }
            $v
        })
        if (@($values | Select-Object -Unique).Count -ne 1) { throw 'SRC-12 baseline manifest does not prove unchanged source and identical initial copy.' }
    }
}
function Test-OriginalSourceUnchanged {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [Parameter(Mandatory)][Alias('Profile')][ValidateSet('core','plus')][string]$ProfileName,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][ValidateNotNull()][object]$CopyEvidence,
        [switch]$IncludeRelativeChanges,
        [ValidateRange(5,20)][int]$VerificationTimeoutSeconds=12,
        [ValidateRange(10,100)][int]$HelperTimeoutSeconds=60
    )
    $r=[ordered]@{Id='SRC-13';Status='BLOCKED';Stage='isolation';Profile=$ProfileName.ToLowerInvariant();Version=$null;Archive=$null;Commit=$null;AuthenticatedDigest=$null
        OriginalUnchanged=$false;MetadataTrust='Compared to caller-supplied genuine SRC-12 snapshot; signed reference independently authenticates bytes, paths and types.'
        Files=$null;Directories=$null;Bytes=$null;ReferenceContentHash=$null;SourceBeforeContentHash=$null;SourceAfterContentHash=$null
        SourceBeforeMetadataHash=$null;SourceAfterMetadataHash=$null;WorkContentHash=$null;WorkMetadataHash=$null
        WorkAdded=$null;WorkRemoved=$null;WorkContentChanged=$null;WorkTypeChanged=$null;WorkMetadataOnly=$null
        Changes=@();ChangesTruncated=$false;Reason=$null}
    $guard=$null;$stageRoot=$null;$token=$null;$profileRoot=$null;$owned=$false
    try {
        $workspace=ConvertTo-Src05LocalPath -RawPath $WorkspaceRoot
        $canonical=$null;$isolationStatus=$null
        if (-not (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) -or $canonical -cne $workspace) { throw 'Dedicated lab isolation did not pass.' }
        $r.Stage='lock'
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $workspace
        $tag=$lock['tag'];$assetName=$lock['sourceArchive']
        if ((Get-Src06ReleaseTag -Version $tag) -cne $tag -or $assetName -cne "rclone-$tag.tar.gz" -or $lock['sha256'] -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Unexpected ordinary source lock.' }
        $r.Version=$tag;$r.Archive=$assetName;$r.Commit=$lock['commit']
        $r.Stage='paths'
        $source=Join-Path $workspace "upstream/$tag"
        $archivePath=Join-Path $workspace "upstream/downloads/$assetName"
        $profileRoot=Join-Path $workspace "work/$($r.Profile)"
        $work=Join-Path $profileRoot $tag
        foreach ($candidatePath in @($source,$archivePath,$profileRoot,$work)) {
            if (-not (Test-PathWithinWorkspace -Path $candidatePath -WorkspaceRoot $workspace)) { throw 'Unsafe source/work path.' }
        }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($source))
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($work))
        $r.Stage='baseline'
        Assert-Src13CopyEvidence -Evidence $CopyEvidence -Lock $lock -ProfileName $r.Profile -Source $source -Work $work
        $archive=Get-Src07CheckedArchive -Path $archivePath
        if ($archive.AssetName -cne $assetName -or $archive.Version -cne $tag -or $archive.Length -ne $lock['sourceArchiveBytes']) { throw 'Archive does not match locked identity.' }
        $r.Stage='proof'
        $guard=[IO.File]::Open($archive.Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        if ($guard.Length -ne $archive.Length) { throw 'Archive changed.' }
        $proof=Verify-SourceArchive -Path $archive.Path -Hash $lock['sha256'] -TimeoutSeconds $VerificationTimeoutSeconds
        if ($proof.Id -cne 'SRC-07' -or $proof.Status -cne 'PASS' -or $proof.HashVerified -ne $true -or
            $proof.Version -cne $tag -or $proof.Artifact -cne $assetName -or $proof.Bytes -ne $archive.Length -or
            $proof.ExpectedHash -cne $lock['sha256'] -or $proof.SourceUrl -cne $lock['checksumSource'] -or
            $proof.PrimaryFingerprint -cne $lock['primaryFingerprint'] -or $proof.SignerFingerprint -cne $lock['signerFingerprint'] -or
            $proof.SignatureHashAlgorithm -cne $lock['signatureHashAlgorithm']) { throw 'Fresh archive proof disagrees with accepted lock.' }
        $r.AuthenticatedDigest=$proof.ExpectedHash
        $r.Stage='reference'
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($profileRoot))
        $token=[guid]::NewGuid().ToString('N')
        $stageRoot=Join-Path $profileRoot ".verify-$token.partial"
        if ([IO.Directory]::Exists($stageRoot) -or [IO.File]::Exists($stageRoot) -or
            -not (Test-PathWithinWorkspace -Path $stageRoot -WorkspaceRoot $workspace)) { throw 'Unsafe reference stage.' }
        [void][IO.Directory]::CreateDirectory($stageRoot)
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($stageRoot))
        $markerPath=Join-Path $stageRoot '.ggdp-owner'
        $markerStream=[IO.File]::Open($markerPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            $markerBytes=[Text.Encoding]::ASCII.GetBytes('GGDrivePartition isolated source verification '+$token)
            [void]$markerStream.Write($markerBytes,0,$markerBytes.Length);[void]$markerStream.Flush($true)
        } finally { [void]$markerStream.Dispose() }
        $owned=$true
        Assert-Src13ReferenceStage -StageRoot $stageRoot -Token $token -ProfileRoot $profileRoot
        $reference=[IO.Directory]::CreateDirectory((Join-Path $stageRoot 'reference')).FullName
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($reference))
        $extracted=Invoke-Src08Extractor -Archive $archive.Path -Stage $reference -Prefix "rclone-$tag" -TimeoutSeconds $HelperTimeoutSeconds
        if ($extracted.Prefix -cne "rclone-$tag" -or $extracted.Files -ne $CopyEvidence.Files -or
            $extracted.Directories -ne $CopyEvidence.Directories -or $extracted.Bytes -ne $CopyEvidence.Bytes) { throw 'Signed reference counts disagree with copy evidence.' }
        $r.Stage='compare'
        $verified=Invoke-Src13CompareHelper -Source $source -Reference $reference -Work $work -BaselineContent $CopyEvidence.SourceBeforeContentHash -BaselineMetadata $CopyEvidence.SourceBeforeMetadataHash -TimeoutSeconds $HelperTimeoutSeconds
        foreach ($keyName in @('ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','SourceBeforeMetadataHash','SourceAfterMetadataHash','WorkContentHash','WorkMetadataHash')) {
            if ($verified.$keyName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Manifest result invalid.' }
            $r[$keyName]=$verified.$keyName
        }
        if ($r.ReferenceContentHash -cne $CopyEvidence.SourceBeforeContentHash -or $r.SourceBeforeContentHash -cne $r.ReferenceContentHash -or
            $r.SourceAfterContentHash -cne $r.SourceBeforeContentHash -or $r.SourceBeforeMetadataHash -cne $CopyEvidence.SourceBeforeMetadataHash -or
            $r.SourceAfterMetadataHash -cne $r.SourceBeforeMetadataHash -or $verified.Files -ne $extracted.Files -or
            $verified.Directories -ne $extracted.Directories -or $verified.Bytes -ne $extracted.Bytes) { throw 'SRC13_ORIGINAL_CHANGED' }
        foreach ($fieldName in @('WorkAdded','WorkRemoved','WorkContentChanged','WorkTypeChanged','WorkMetadataOnly')) {
            if ($verified.$fieldName -lt 0 -or $verified.$fieldName -gt 200000) { throw 'Invalid diff counts.' }
            $r[$fieldName]=$verified.$fieldName
        }
        $r.Files=$verified.Files;$r.Directories=$verified.Directories;$r.Bytes=$verified.Bytes
        # Relative changes may contain local work filenames. Return only to
        # the caller when explicitly requested; never log them automatically.
        if ($IncludeRelativeChanges) { $r.Changes=@($verified.Changes);$r.ChangesTruncated=$verified.ChangesTruncated }
        $r.OriginalUnchanged=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        if ($_.Exception.Message -ceq 'SRC13_ORIGINAL_CHANGED') { $r.Status='FAIL';$r.Reason='Original source content or baseline metadata changed; do not build.' }
        else { $r.Reason='Source comparison refused; see Stage. Do not build without successful verification.' }
    } finally {
        if ($null -ne $guard) { [void]$guard.Dispose() }
        if ($owned) {
            try { Remove-Src13ReferenceStage -StageRoot $stageRoot -Token $token -ProfileRoot $profileRoot }
            catch { $r.Status='BLOCKED';$r.OriginalUnchanged=$false;$r.Reason='Owned verification stage cleanup could not be safely confirmed.' }
        }
    }
    return [pscustomobject]$r
}
