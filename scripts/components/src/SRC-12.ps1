#requires -Version 7.2
# Copy freshly authenticated immutable source into a clean profile work tree.
. (Join-Path $PSScriptRoot 'SRC-08.ps1')
. (Join-Path $PSScriptRoot 'SRC-11.ps1')
. (Join-Path $PSScriptRoot '../com/COM-13.ps1')
$script:Src12Helper=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'SRC-12.go'))
function Invoke-Src12CopyHelper {
    param([string]$Source,[string]$Reference,[string]$Candidate,[ValidateRange(10,100)][int]$TimeoutSeconds=60)
    $go=Get-Command go -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $proc=[Diagnostics.Process]::new()
    try {
        $start=$proc.StartInfo
        $start.FileName=$go.Source
        $start.UseShellExecute=$false
        $start.CreateNoWindow=$true
        $start.RedirectStandardOutput=$true
        $start.RedirectStandardError=$true
        $start.StandardOutputEncoding=[Text.UTF8Encoding]::new($false,$true)
        foreach ($argValue in @('run',$script:Src12Helper,'-source',$Source,'-reference',$Reference,'-candidate',$Candidate)) { $start.ArgumentList.Add($argValue) }
        $envOverrides=@{GO111MODULE='off';GOPROXY='off';GOSUMDB='off';GOTOOLCHAIN='local';GOWORK='off';GOFLAGS='';GOENV='off';GOTELEMETRY='off';CGO_ENABLED='0'}
        foreach ($keyName in $envOverrides.Keys) { $start.Environment[$keyName]=$envOverrides[$keyName] }
        foreach ($keyName in @('GOOS','GOARCH','GOEXPERIMENT')) { [void]$start.Environment.Remove($keyName) }
        if (-not $proc.Start()) { throw 'Safe source copy helper did not start.' }
        $stdout=$proc.StandardOutput.ReadToEndAsync();$stderr=$proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutSeconds*1000)) { throw 'Source copy helper timed out.' }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),5000)) { throw 'Source copy helper streams timed out.' }
        if ($proc.ExitCode -ne 0) { throw 'Source copy helper refused or failed; no candidate publication.' }
        return (ConvertFrom-Json -InputObject $stdout.Result -ErrorAction Stop)
    } finally {
        try { if (-not $proc.HasExited) { $proc.Kill($true) } } catch {}
        $proc.Dispose()
    }
}
function Get-Src12VerifiedLock {
    param([string]$WorkspaceRoot)
    # SRC-11 deterministic accepted report constructor is reused read-only.
    # Do not create or replace a missing/altered lock in this task.
    $lockPath=Get-Src11Destination -WorkspaceRoot $WorkspaceRoot
    $lockItem=Get-Item -LiteralPath $lockPath -Force -ErrorAction Stop
    if ($lockItem -isnot [IO.FileInfo] -or ($lockItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $lockItem.Length -lt 1 -or $lockItem.Length -gt 64KB) { throw 'Existing verified upstream lock required.' }
    $saved=Read-JsonFile -Path $lockPath
    $reports=@{
        TagReport=(Read-Src11AcceptedReport -Relative 'reports/src/SRC-03.json')
        ArchiveReport=(Read-Src11AcceptedReport -Relative 'reports/src/SRC-07.json')
        MetadataReport=(Read-Src11AcceptedReport -Relative 'reports/src/SRC-09.json')
        GoReport=(Read-Src11AcceptedReport -Relative 'reports/src/SRC-10.json')
        JsonReport=(Read-Src11AcceptedReport -Relative 'reports/com/COM-08.json')
    }
    $expected=ConvertTo-Src11Lock @reports
    if ((ConvertTo-Json -InputObject $saved -Depth 20 -Compress) -cne (ConvertTo-Json -InputObject $expected -Depth 20 -Compress)) { throw 'Upstream lock differs from accepted provenance.' }
    return $saved
}
function Assert-Src12Stage {
    param([string]$StageRoot,[string]$Token,[string]$ProfileRoot)
    if ($Token -cnotmatch '\A[0-9a-f]{32}\z' -or [IO.Path]::GetDirectoryName($StageRoot) -cne $ProfileRoot -or
        [IO.Path]::GetFileName($StageRoot) -cne ".copy-$Token.partial") { throw 'Invalid source copy stage ownership path.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($StageRoot))
    $markerPath=Join-Path $StageRoot '.ggdp-owner';$markerText='GGDrivePartition isolated source copy '+$Token
    $markerItem=Get-Item -LiteralPath $markerPath -Force -ErrorAction Stop
    if ($markerItem -isnot [IO.FileInfo] -or ($markerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $markerItem.Length -ne $markerText.Length -or [IO.File]::ReadAllText($markerPath) -cne $markerText) { throw 'Invalid source copy stage marker.' }
}
function Remove-Src12Stage {
    param([string]$StageRoot,[string]$Token,[string]$ProfileRoot)
    Assert-Src12Stage -StageRoot $StageRoot -Token $Token -ProfileRoot $ProfileRoot
    $queue=[Collections.Generic.Queue[string]]::new();$queue.Enqueue($StageRoot);$count=0
    while ($queue.Count -gt 0) {
        $current=$queue.Dequeue()
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($current)) {
            $count++
            if ($count -gt 200010) { throw 'Copy stage cleanup bound exceeded.' }
            $attrs=[IO.File]::GetAttributes($entry)
            if ($attrs -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsafe copy stage entry; cleanup refused.' }
            if ($attrs -band [IO.FileAttributes]::Directory) { $queue.Enqueue($entry) }
        }
    }
    Assert-Src12Stage -StageRoot $StageRoot -Token $Token -ProfileRoot $ProfileRoot
    [IO.Directory]::Delete($StageRoot,$true)
}
function Copy-SourceToWorkDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [Parameter(Mandatory)][Alias('Profile')][ValidateSet('core','plus')][string]$ProfileName,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(5,20)][int]$VerificationTimeoutSeconds=12,
        [ValidateRange(10,100)][int]$HelperTimeoutSeconds=60
    )
    $r=[ordered]@{Id='SRC-12';Status='BLOCKED';Stage='isolation';Profile=$ProfileName.ToLowerInvariant();Version=$null;Archive=$null;Commit=$null;AuthenticatedDigest=$null
        Source=$null;Destination=$null;Files=$null;Directories=$null;Bytes=$null
        ReferenceContentHash=$null;SourceBeforeContentHash=$null;SourceAfterContentHash=$null;DestinationContentHash=$null
        SourceBeforeMetadataHash=$null;SourceAfterMetadataHash=$null;DestinationMetadataHash=$null;Reason=$null}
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
        $work=Join-Path $workspace 'work'
        $profileRoot=Join-Path $work $r.Profile
        $destination=Join-Path $profileRoot $tag
        foreach ($candidatePath in @($source,$archivePath,$work,$profileRoot,$destination)) {
            if (-not (Test-PathWithinWorkspace -Path $candidatePath -WorkspaceRoot $workspace)) { throw 'Unsafe source/copy path.' }
        }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($source))
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($work))
        $profileExists=Test-GgdpWorkspaceDirectory -Path $profileRoot
        if ($profileExists) { Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($profileRoot)) }
        try { $null=[IO.File]::GetAttributes($destination);throw 'Existing work tree preserved.' } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] {}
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
        $r.Stage='stage'
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($work))
        $null=Test-GgdpWorkspaceDirectory -Path $profileRoot
        [void][IO.Directory]::CreateDirectory($profileRoot)
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($profileRoot))
        $token=[guid]::NewGuid().ToString('N')
        $stageRoot=Join-Path $profileRoot ".copy-$token.partial"
        if ([IO.Directory]::Exists($stageRoot) -or [IO.File]::Exists($stageRoot)) { throw 'Copy stage already exists.' }
        [void][IO.Directory]::CreateDirectory($stageRoot)
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($stageRoot))
        $markerPath=Join-Path $stageRoot '.ggdp-owner'
        $markerStream=[IO.File]::Open($markerPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            $markerBytes=[Text.Encoding]::ASCII.GetBytes('GGDrivePartition isolated source copy '+$token)
            [void]$markerStream.Write($markerBytes,0,$markerBytes.Length);[void]$markerStream.Flush($true)
        } finally { [void]$markerStream.Dispose() }
        $owned=$true
        Assert-Src12Stage -StageRoot $stageRoot -Token $token -ProfileRoot $profileRoot
        $reference=[IO.Directory]::CreateDirectory((Join-Path $stageRoot 'reference')).FullName
        $candidate=[IO.Directory]::CreateDirectory((Join-Path $stageRoot 'candidate')).FullName
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($reference))
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($candidate))
        $r.Stage='reference'
        # Fresh signed bytes are the independent reference; an altered existing
        # extraction cannot pass just by matching its own before/after digest.
        $extracted=Invoke-Src08Extractor -Archive $archive.Path -Stage $reference -Prefix "rclone-$tag" -TimeoutSeconds $HelperTimeoutSeconds
        if ($extracted.Prefix -cne "rclone-$tag" -or $extracted.Files -lt 1 -or $extracted.Bytes -lt 1) { throw 'Reference extraction report invalid.' }
        $r.Stage='copy'
        $copy=Invoke-Src12CopyHelper -Source $source -Reference $reference -Candidate $candidate -TimeoutSeconds $HelperTimeoutSeconds
        $contentFields=@('ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','DestinationContentHash')
        $metadataFields=@('SourceBeforeMetadataHash','SourceAfterMetadataHash','DestinationMetadataHash')
        foreach ($keyName in ($contentFields+$metadataFields)) {
            if ($copy.$keyName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Manifest result invalid.' }
            $r[$keyName]=$copy.$keyName
        }
        if (@($contentFields | ForEach-Object { $r[$_] } | Select-Object -Unique).Count -ne 1 -or
            @($metadataFields | ForEach-Object { $r[$_] } | Select-Object -Unique).Count -ne 1 -or
            $copy.Files -ne $extracted.Files -or $copy.Directories -ne $extracted.Directories -or $copy.Bytes -ne $extracted.Bytes) { throw 'Manifest or count mismatch.' }
        $r.Stage='publish'
        Assert-Src12Stage -StageRoot $stageRoot -Token $token -ProfileRoot $profileRoot
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($candidate))
        if (-not (Test-PathWithinWorkspace -Path $destination -WorkspaceRoot $workspace)) { throw 'Destination path changed.' }
        [IO.Directory]::Move($candidate,$destination)
        $r.Source=$source;$r.Destination=$destination;$r.Files=$copy.Files;$r.Directories=$copy.Directories;$r.Bytes=$copy.Bytes
        $r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Source copy refused; see Stage. Existing source/work trees are not overwritten; do not build.'
    } finally {
        if ($null -ne $guard) { [void]$guard.Dispose() }
        if ($owned) {
            try { Remove-Src12Stage -StageRoot $stageRoot -Token $token -ProfileRoot $profileRoot }
            catch { $r.Status='BLOCKED';$r.Reason='Owned source copy stage cleanup could not be safely confirmed.' }
        }
    }
    return [pscustomobject]$r
}
