#requires -Version 7.2
# Extract only a freshly authenticated ordinary source archive (SRC-07) into
# a new local upstream/<tag> directory inside an isolated private workspace.
. (Join-Path $PSScriptRoot 'SRC-07.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-10.ps1')
$script:Src08GoHelper=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'SRC-08.go'))

function Invoke-Src08Extractor {
    param([string]$Archive,[string]$Stage,[string]$Prefix,[ValidateRange(10,100)][int]$TimeoutSeconds=60)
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
        foreach ($argValue in @('run',$script:Src08GoHelper,'-archive',$Archive,'-stage',$Stage,'-prefix',$Prefix)) {
            $start.ArgumentList.Add($argValue)
        }
        # No toolchain download, dependencies, workspace/module resolution or
        # execution of archived source. Only the trusted helper is compiled.
        $envOverrides=@{GO111MODULE='off';GOPROXY='off';GOSUMDB='off';GOTOOLCHAIN='local';GOWORK='off';GOFLAGS='';GOENV='off';GOTELEMETRY='off';CGO_ENABLED='0'}
        foreach ($keyName in $envOverrides.Keys) { $start.Environment[$keyName]=$envOverrides[$keyName] }
        foreach ($keyName in @('GOOS','GOARCH','GOEXPERIMENT')) { [void]$start.Environment.Remove($keyName) }
        if (-not $proc.Start()) { throw 'Safe source extractor did not start.' }
        $stdout=$proc.StandardOutput.ReadToEndAsync()
        $stderr=$proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutSeconds*1000)) { throw 'Safe source extraction timed out.' }
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),5000)) { throw 'Extractor streams timed out.' }
        if ($proc.ExitCode -ne 0) {
            # Only the helper's bounded machine code may escape stderr.
            $code='extractor-process-failure'
            $candidate=[regex]::Match($stderr.Result,'(?m)^SRC08_DIAG:([a-z0-9-]{1,80})\r?$')
            if ($candidate.Success) { $code=$candidate.Groups[1].Value }
            throw "SRC08_EXTRACTOR_CODE:$code"
        }
        return (ConvertFrom-Json -InputObject $stdout.Result -ErrorAction Stop)
    } finally {
        try { if (-not $proc.HasExited) { $proc.Kill($true) } } catch {}
        $proc.Dispose()
    }
}

function Assert-Src08OwnStage {
    param([string]$StageRoot,[string]$StageToken,[string]$Upstream)
    if ($StageToken -cnotmatch '\A[0-9a-f]{32}\z' -or
        [IO.Path]::GetDirectoryName($StageRoot) -cne $Upstream -or
        [IO.Path]::GetFileName($StageRoot) -cne ".expand-$StageToken.partial") { throw 'Invalid extraction stage ownership path.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($StageRoot))
    $ownerPath=Join-Path $StageRoot '.ggdp-owner'
    $ownerText='GGDrivePartition isolated extraction '+$StageToken
    $ownerItem=Get-Item -LiteralPath $ownerPath -Force -ErrorAction Stop
    if ($ownerItem -isnot [IO.FileInfo] -or ($ownerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $ownerItem.Length -ne $ownerText.Length -or [IO.File]::ReadAllText($ownerPath) -cne $ownerText) { throw 'Invalid extraction stage owner marker.' }
}
function Remove-Src08OwnStage {
    param([string]$StageRoot,[string]$StageToken,[string]$Upstream)
    Assert-Src08OwnStage -StageRoot $StageRoot -StageToken $StageToken -Upstream $Upstream
    $queue=[Collections.Generic.Queue[string]]::new()
    $queue.Enqueue($StageRoot)
    $count=0
    # Validate the private stage top-down; no recursion through reparse points,
    # no deletion when ownership or bounds cannot be re-established.
    while ($queue.Count -gt 0) {
        $current=$queue.Dequeue()
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($current)) {
            $count++
            if ($count -gt 100010) { throw 'Stage cleanup bound exceeded.' }
            $attrs=[IO.File]::GetAttributes($entry)
            if ($attrs -band [IO.FileAttributes]::ReparsePoint) { throw 'Unsafe stage entry; no cleanup performed.' }
            if ($attrs -band [IO.FileAttributes]::Directory) { $queue.Enqueue($entry) }
        }
    }
    Assert-Src08OwnStage -StageRoot $StageRoot -StageToken $StageToken -Upstream $Upstream
    [IO.Directory]::Delete($StageRoot,$true)
}
function Expand-SourceArchive {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory,Position=1)][ValidateNotNullOrEmpty()][string]$Destination,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(5,20)][int]$VerificationTimeoutSeconds=12,
        [ValidateRange(10,100)][int]$ExtractionTimeoutSeconds=60
    )
    $r=[ordered]@{Id='SRC-08';Status='BLOCKED';Version=$null;Archive=$null;Destination=$null;AuthenticatedDigest=$null;Files=$null;Directories=$null;Bytes=$null;Stage='archive-preflight';Diagnostic=$null;Reason=$null}
    $guard=$null; $stageRoot=$null; $stageToken=$null; $upstream=$null; $owned=$false
    try {
        # Re-use accepted source-archive preflight. No vendor-only archives
        # and never treat generated GitHub source archives as interchangeable.
        $archive=Get-Src07CheckedArchive -Path $Path
        if ($archive.AssetName -cne "rclone-$($archive.Version).tar.gz") { throw 'Expected ordinary source archive, not vendor artifact.' }
        $r.Version=$archive.Version; $r.Archive=$archive.AssetName
        $r.Stage='destination-preflight'
        $target=ConvertTo-Src05LocalPath -RawPath $Destination
        $downloadParent=[IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($archive.Path))
        $upstream=$downloadParent.Parent.FullName
        $workspace=$downloadParent.Parent.Parent.FullName
        if ($target -cne [IO.Path]::Combine($upstream,$archive.Version)) { throw 'Destination must be exact new workspace upstream/<tag>.' }
        $r.Stage='isolation'
        $canonical=$null; $isolationStatus=$null
        if (-not (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) -or
            $canonical -cne $workspace) {
            if ($isolationStatus -cin @('Blocked','OutsideLab','Overlap','UnsafePath','Unmarked','Isolated')) { $r.Diagnostic="isolation-$isolationStatus" }
            throw 'Dedicated lab isolation preflight did not PASS.'
        }
        $r.Stage='destination-availability'
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($upstream))
        try {
            $null=[IO.File]::GetAttributes($target)
            throw 'Source destination already exists; no overwrite.'
        } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] {}

        # Hold a shared-read lock throughout proof and extraction. On Windows
        # this denies concurrent writes/deletes while SRC07 and Go both read.
        $r.Stage='archive-lock'
        $guard=[IO.File]::Open($archive.Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        if ($guard.Length -ne $archive.Length) { throw 'Archive size changed.' }
        $r.Stage='signature-proof'
        $proof=Verify-SourceArchive -Path $archive.Path -TimeoutSeconds $VerificationTimeoutSeconds
        if ($null -eq $proof -or $proof.Id -cne 'SRC-07') { $r.Diagnostic='proof-identity';throw 'Fresh signed source archive verification failed.' }
        if ($proof.Status -cne 'PASS') { $r.Diagnostic='proof-status';throw 'Fresh signed source archive verification failed.' }
        if ($proof.HashVerified -ne $true) { $r.Diagnostic='proof-hash-not-verified';throw 'Fresh signed source archive verification failed.' }
        if ($proof.Version -cne $archive.Version -or $proof.Artifact -cne $archive.AssetName) { $r.Diagnostic='proof-artifact';throw 'Fresh signed source archive verification failed.' }
        if ($proof.Bytes -ne $archive.Length) { $r.Diagnostic='proof-size';throw 'Fresh signed source archive verification failed.' }
        if ($proof.ExpectedHash -cnotmatch '\A[0-9a-fA-F]{64}\z') { $r.Diagnostic='proof-digest';throw 'Fresh signed source archive verification failed.' }
        $r.AuthenticatedDigest=$proof.ExpectedHash
        $r.Stage='stage-create'
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($upstream))
        $stageToken=[guid]::NewGuid().ToString('N')
        $stageRoot=[IO.Path]::Combine($upstream,".expand-$stageToken.partial")
        if ([IO.Directory]::Exists($stageRoot) -or [IO.File]::Exists($stageRoot)) { throw 'Extraction stage already exists.' }
        [void][IO.Directory]::CreateDirectory($stageRoot)
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($stageRoot))
        $ownerPath=Join-Path $stageRoot '.ggdp-owner'
        $markerStream=[IO.File]::Open($ownerPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            $markerBytes=[Text.Encoding]::ASCII.GetBytes('GGDrivePartition isolated extraction '+$stageToken)
            $markerStream.Write($markerBytes,0,$markerBytes.Length)
            $markerStream.Flush($true)
        } finally { $markerStream.Dispose() }
        $owned=$true
        Assert-Src08OwnStage -StageRoot $stageRoot -StageToken $stageToken -Upstream $upstream
        $sourceStage=Join-Path $stageRoot 'source'
        [void][IO.Directory]::CreateDirectory($sourceStage)
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($sourceStage))
        $r.Stage='extractor'
        $result=Invoke-Src08Extractor -Archive $archive.Path -Stage $sourceStage -Prefix "rclone-$($archive.Version)" -TimeoutSeconds $ExtractionTimeoutSeconds
        $r.Stage='extractor-report'
        if ($result.Prefix -cne "rclone-$($archive.Version)" -or $result.Files -lt 1 -or $result.Files -gt 50000 -or
            $result.Directories -lt 0 -or $result.Bytes -lt 1 -or $result.Bytes -gt 512MB) { throw 'Invalid extraction report.' }
        Assert-Src08OwnStage -StageRoot $stageRoot -StageToken $stageToken -Upstream $upstream
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($sourceStage))
        # Same-parent atomic move; Directory.Move refuses any existing target.
        $r.Stage='publish'
        [IO.Directory]::Move($sourceStage,$target)
        $r.Destination=$target;$r.Files=$result.Files;$r.Directories=$result.Directories;$r.Bytes=$result.Bytes;$r.Status='PASS';$r.Stage='complete'
    } catch {
        if ($r.Stage -ceq 'extractor') {
            $hint=[regex]::Match($_.Exception.Message,'\ASRC08_EXTRACTOR_CODE:([a-z0-9-]{1,80})\z')
            if ($hint.Success) { $r.Diagnostic=$hint.Groups[1].Value }
        }
        if ($null -eq $r.Diagnostic) { $r.Diagnostic="blocked-$($r.Stage)" }
        $r.Reason='Extraction blocked; see bounded Stage and Diagnostic. No source execution or overwrite.'
    } finally {
        if ($null -ne $guard) { [void]$guard.Dispose() }
        if ($owned) {
            try { Remove-Src08OwnStage -StageRoot $stageRoot -StageToken $stageToken -Upstream $upstream }
            catch { $r.Status='BLOCKED';$r.Diagnostic='owned-stage-cleanup';$r.Reason='Owned stage cleanup could not be safely confirmed; lab review required.' }
        }
    }
    return [pscustomobject]$r
}
