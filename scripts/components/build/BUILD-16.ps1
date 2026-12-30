#requires -Version 7.2
# BUILD-16: public command inventory and private local read-only mount.
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/help.go
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/mountlib/mount.md
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/cmount/mount.go
$script:Build16Repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Build16ApprovedLab {
    if(-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
       $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
       $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
       $env:RUNNER_OS -cne 'Windows' -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64' -or
       $env:GGDP_BUILD16_APPROVED -cne 'true' -or $env:GGDP_RUNTIME_LAB_TASK -cne '096' -or
       $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '-096(?:-|\z)' -or
       $env:GGDP_RUNTIME_LAB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z'){return $false}
    try{
        $git=Get-Command git -CommandType Application -ErrorAction Stop|Select-Object -First 1
        $head=& $git.Source -C $script:Build16Repo rev-parse HEAD
        if($LASTEXITCODE -ne 0 -or @($head).Count -ne 1 -or ([string]$head).Trim() -cne $env:GGDP_RUNTIME_LAB_SHA){return $false}
        $branch=& $git.Source -C $script:Build16Repo symbolic-ref --quiet --short HEAD
        return ($LASTEXITCODE -eq 0 -and @($branch).Count -eq 1 -and ([string]$branch).Trim() -ceq $env:GGDP_RUNTIME_LAB_BRANCH)
    }catch{return $false}
}
function ConvertFrom-Build16PublicHelp {
    param([string]$StdOut,[ValidateSet('stock','core','plus',IgnoreCase=$false)][string]$Profile)
    if([string]::IsNullOrWhiteSpace($StdOut) -or [Text.Encoding]::UTF8.GetByteCount($StdOut) -gt 131072 -or $StdOut -match '[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\ufffd]'){throw 'Invalid bounded help text.'}
    # Exact locked Rclone cmd/help.go usageTemplate (case significant).
    $lines=@($StdOut -split '\r?\n')
    $head=@(for($i=0;$i -lt $lines.Count;$i++){if($lines[$i] -ceq 'Available commands:'){$i}})
    if($head.Count -ne 1){throw 'Unambiguous public command section required.'}
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $commands=[Collections.Generic.List[string]]::new()
    $end=$false
    for($i=$head[0]+1;$i -lt $lines.Count;$i++){
        if($lines[$i] -ceq ''){$end=$true;break}
        $rowMatch=[regex]::Match($lines[$i],'\A  ([a-z][a-z0-9-]{0,63})[ \t]+[^ \t].*\z')
        if(-not $rowMatch.Success){throw 'Malformed command row.'}
        $name=$rowMatch.Groups[1].Value
        if(-not $seen.Add($name)){throw 'Duplicate public command.'}
        $commands.Add($name)
        if($commands.Count -gt 200){throw 'Public command bound exceeded.'}
    }
    if(-not $end -or $commands.Count -lt 4){throw 'Incomplete public command section.'}
    foreach($required in @('mount','config','version','help')){if(-not $seen.Contains($required)){throw 'Required public command missing.'}}
    $sync=$seen.Contains('sync');$bisync=$seen.Contains('bisync')
    if(($Profile -ceq 'stock' -and (-not $sync -or -not $bisync)) -or
       ($Profile -cne 'stock' -and ($sync -or $bisync))){throw 'Public sync/bisync profile mismatch.'}
    return [pscustomobject]@{Commands=$commands.ToArray();Count=$commands.Count;SyncPublic=$sync;BisyncPublic=$bisync;LiteSyncExcluded=($Profile -cne 'stock')}
}
function Get-Build16AcceptedVersionRow {
    param([ValidateSet('stock','core','plus',IgnoreCase=$false)][string]$Profile)
    # Accepted #94 report pinned exact canonical bytes. PR338 accepted and
    # final manual rerun 52814604539 confirmed actual three rows unchanged.
    $pinBlob='5182025a926665bb4f2e19120a73edf14f7b7aa6'
    $pinSHA='36cbc67f3af16e04a2bcd697d0453bc3d91207b28d9c052a0ecd937b572b3496'
    $pinBytes=10490;$pinLF=206
    if($pinBlob -cnotmatch '\A[0-9a-f]{40}\z' -or $pinSHA -cnotmatch '\A[0-9a-f]{64}\z' -or $pinBytes -lt 1){throw 'Accepted #94 exact reviewed report pin unavailable.'}
    $trustedRoot=Resolve-Build01Root -Root $script:Build16Repo
    $reportPath=[IO.Path]::Combine($trustedRoot,'reports','build','BUILD-14.json')
    if(-not (Test-PathWithinWorkspace -Path $reportPath -WorkspaceRoot $trustedRoot)){throw 'Unsafe accepted report path.'}
    $stream=[IO.File]::Open($reportPath,'Open','Read','Read')
    try{
        Assert-Build08SingleLinkHandle -Stream $stream
        if($stream.Length -lt 1 -or $stream.Length -gt ($pinBytes+$pinLF) -or $stream.Length -gt 1MB){throw 'Accepted version report size mismatch.'}
        $bytes=[byte[]]::new([int]$stream.Length);$offset=0
        while($offset -lt $bytes.Length){$count=$stream.Read($bytes,$offset,$bytes.Length-$offset);if($count -le 0){throw 'Report interrupted.'};$offset+=$count}
        $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $bytes -ExpectedBytes $pinBytes -Newlines $pinLF -ExpectedBlob $pinBlob -ExpectedSHA256 $pinSHA -Kind BUILD-14
        $report=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($canonical)) -Depth 40 -AsHashtable
    }finally{$stream.Dispose()}
    $lab=$report.actualVerifiedMetadata
    if($report.id -cne 'BUILD-14' -or $report.status -cne 'PASS' -or $report.issue -ne 94 -or $lab.Id -cne 'BUILD-14' -or
       $lab.Status -cne 'PASS' -or $lab.Task -cne '094' -or $lab.RunId -cne '52813905748' -or $lab.VersionOnly -ne $true -or $lab.MountRuntimeVerified -ne $false -or $lab.NoRemoteCommand -ne $true -or $lab.NoInstall -ne $true -or $lab.NoBuild -ne $true -or $lab.Results.Count -ne 3){throw 'Accepted actual version evidence mismatch.'}
    $matchesVersion=@($lab.Results|Where-Object {$_.Profile -ceq $Profile})
    if($matchesVersion.Count -ne 1){throw 'Exactly one profile version receipt required.'}
    $rec=$matchesVersion[0]
    $suffix=@{stock='';core='-lite-core';plus='-lite-plus'}[$Profile]
    if($rec.ObservedVersion.VersionLine -cne ('rclone v1.76.1'+$suffix) -or $rec.Id -cne 'BUILD-14' -or $rec.Status -cne 'PASS' -or $rec.RuntimeVerified -ne $true -or $rec.MountRuntimeVerified -ne $false -or
       $rec.ExecutionVerified -ne $true -or $rec.VerifiedInputUnchanged -ne $true -or $rec.PrivateConfigUnchanged -ne $true -or $rec.VersionExitCode -ne 0 -or
       $rec.ObservedVersion.OS -cne 'windows' -or $rec.ObservedVersion.Architecture -cne 'amd64'){throw 'Accepted real version row incomplete.'}
    return $rec
}
function New-Build16LocalFixture {
    param([string]$WorkspaceRoot)
    # Reuse accepted BUILD14 fresh cleared private environment construction,
    # not its executable/version invocation. Only local absolute paths.
    $private=New-Build14PrivateProbeEnvironment -WorkspaceRoot $WorkspaceRoot
    $source=[IO.Path]::Combine($private.Root,'local-source')
    if(-not (Test-PathWithinWorkspace -Path $source -WorkspaceRoot $WorkspaceRoot) -or (Test-Path -LiteralPath $source)){throw 'Fresh fixture path required.'}
    [void][IO.Directory]::CreateDirectory($source)
    $name='ggdp-'+[guid]::NewGuid().ToString('N')+'.bin'
    $payload=[Text.Encoding]::UTF8.GetBytes(('GGDrivePartition synthetic read-only fixture '+[guid]::NewGuid().ToString('N')))
    $file=[IO.Path]::Combine($source,$name)
    $stream=[IO.File]::Open($file,'CreateNew','Write','None')
    try{$stream.Write($payload,0,$payload.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($payload)).ToLowerInvariant()
    return [pscustomobject]@{Private=$private;Source=$source;Name=$name;Path=$file;Bytes=$payload.Length;Sha256=$digest}
}
function Get-Build16MountArgs {
    param([string]$Config,[string]$Source,[string]$Letter,[string]$Label)
    if($Config -cnotmatch '\A[A-Za-z]:\\[^\p{Cc}<>:"|?*]+\z' -or $Source -cnotmatch '\A[A-Za-z]:\\[^\p{Cc}<>:"|?*]+\z' -or
       $Letter -cnotmatch '\A[D-Y]:\z' -or $Label -cnotmatch '\AGGDP[A-F0-9]{8}\z'){throw 'Invalid local mount argv scope.'}
    return @('--config',$Config,'mount',$Source,$Letter,'--read-only','--vfs-cache-mode','off','--volname',$Label,'--log-level','ERROR')
}
function Assert-Build16WinFsp {
    $installed=Test-WinFspInstalled
    if(-not $installed.ReadyForLab -or -not $installed.MemfsPath -or @($installed.Actual.Driver).Count -lt 1){throw 'WinFsp lab inventory unavailable.'}
    $sig=Get-AuthenticodeSignature -LiteralPath $installed.MemfsPath
    $hash=(Get-FileHash -LiteralPath $installed.MemfsPath -Algorithm SHA256).Hash
    if($hash -cne 'FC6674C1F6FD66185B177017E79446303E939BA934B52B35B657FB3DE5D5A60D' -or
       $sig.Status -ne 'Valid' -or -not $sig.SignerCertificate -or
       $sig.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -cne 'NAVIMATICS LLC'){
        throw 'Installed sample not exact approved ENV-08 signed package.'
    }
}
function Test-RegisteredCommands {
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][string]$Path,[Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,[switch]$ApprovedDisposableLab)
    $result=[ordered]@{Id='BUILD-16';Status='BLOCKED';Stage='gate';Profile=$null;Artifact=$null;Bytes=$null;Sha256=$null;BuildRunId=$null;ArtifactId=$null;PublicCommands=@();SyncPublic=$null;BisyncPublic=$null;Letter=$null;VolumeIdentity=$null;MountVisible=$false;ReadVerified=$false;ReadBytes=$null;ReadSha256=$null;FileSystem=$null;WriteRefused=$false;UnmountVerified=$false;GracefulSignal=$false;SourceUnchanged=$false;ArtifactUnchanged=$false;HelpExitCode=$null;MountExitCode=$null;RuntimeVerified=$false;NoCloudRemote=$true;NoUserData=$true;NoSyncExecution=$true;Reason=$null}
    if(-not $ApprovedDisposableLab -or $ProtectedRoots.Count -ne 1 -or -not (Test-Build16ApprovedLab)){$result.Reason='Explicit approved #096 hosted local-only lab required.';return [pscustomobject]$result}
    $guard=$null;$letter=$null;$attempted=$false
    try{
        $result.Stage='identity'
        $arch=Get-BinaryArchitecture -Path $Path -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        if($arch.Status -cne 'PASS' -or -not (Assert-Build14ReviewedArchitecture -Architecture $arch) -or $arch.Path -cne $Path){throw 'Fresh reviewed actual PE identity unavailable.'}
        $prior=Get-Build16AcceptedVersionRow -Profile $arch.Profile
        if($prior.Artifact -cne $arch.Artifact -or $prior.ArtifactSha256 -cne $arch.Sha256 -or $prior.ArtifactBytes -ne $arch.Bytes -or
           $prior.BuildRunId -cne $arch.RunId -or $prior.ArtifactId -cne $arch.ArtifactId -or $prior.ArchiveSha256 -cne $arch.ArchiveSha256){throw 'Version evidence does not bind fresh actual EXE.'}
        $workspace=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $result.Profile=$arch.Profile;$result.Artifact=$arch.Artifact;$result.Bytes=$arch.Bytes;$result.Sha256=$arch.Sha256;$result.BuildRunId=$arch.RunId;$result.ArtifactId=$arch.ArtifactId
        $fixture=New-Build16LocalFixture -WorkspaceRoot $workspace
        $guard=Open-Build14ArtifactGuard -Path $Path
        if((Get-Build14GuardHash -Stream $guard -ExpectedBytes $arch.Bytes) -cne $arch.Sha256){throw 'Artifact changed before help.'}
        $result.Stage='public help'
        $attempted=$true
        $helpResult=Invoke-Build05BoundedChild -Exe $Path -Arguments @('--config',$fixture.Private.Config,'--help') -WorkingDirectory $fixture.Private.Root -Settings $fixture.Private.Settings -TimeoutSeconds 25 -MaxOutputBytes 131072
        $result.HelpExitCode=$helpResult.ExitCode
        if($helpResult.ExitCode -ne 0 -or $helpResult.StdErrBytes -ne 0){throw 'Exact local root help failed.'}
        $pub=ConvertFrom-Build16PublicHelp -StdOut $helpResult.StdOut -Profile $arch.Profile
        $result.PublicCommands=$pub.Commands;$result.SyncPublic=$pub.SyncPublic;$result.BisyncPublic=$pub.BisyncPublic
        $result.Stage='local mount preflight'
        if(-not (Test-Build16ApprovedLab)){throw 'Approved disposable runtime unavailable.'}
        Assert-Build16WinFsp
        $letter=Get-Env08FreeDriveLetter -Occupied @(Get-Mnt03DriveInventory -TimeoutSeconds 5)
        if($letter -cnotmatch '\A[D-Y]:\z' -or -not (Test-DriveLetterAvailable -Letter $letter -TimeoutSeconds 5)){throw 'No unused local lab letter.'}
        $label='GGDP'+[guid]::NewGuid().ToString('N').Substring(0,8).ToUpperInvariant()
        $result.Letter=$letter;$result.VolumeIdentity=$label
        $helper=[IO.Path]::Combine($script:Build16Repo,'tests','runtime','BUILD-16.MountChild.ps1')
        if(-not (Test-PathWithinWorkspace -Path $helper -WorkspaceRoot $script:Build16Repo) -or -not [IO.File]::Exists($helper)){throw 'Reviewed helper unavailable.'}
        # Private helper console and process group; bounded child supervisor.
        # The child receives no account/token/remote variables. Environment
        # only includes isolated paths, system dirs and task provenance.
        $childEnv=[ordered]@{}
        foreach($key in $fixture.Private.Settings.Keys){$childEnv[$key]=$fixture.Private.Settings[$key]}
        # No GitHub token present; only gate indicators, not auth credentials.
        foreach($key in @('GITHUB_ACTIONS','GITHUB_EVENT_NAME','GITHUB_REPOSITORY','GITHUB_REF','GGDP_RUNNER_ENVIRONMENT','RUNNER_ENVIRONMENT','RUNNER_OS','GGDP_BUILD16_APPROVED','GGDP_RUNTIME_LAB_TASK','GGDP_RUNTIME_LAB_BRANCH','GGDP_RUNTIME_LAB_SHA','GITHUB_RUN_ID')){
            $childEnv[$key]=[Environment]::GetEnvironmentVariable($key)
        }
        $childEnv['GGDP_BUILD16_HELPER']='true'
        $receipt=[IO.Path]::Combine($fixture.Private.Root,'mount.actual.json')
        $pwsh=[IO.Path]::Combine($PSHOME,'pwsh.exe')
        $result.Stage='local read-only mount'
        $helperResult=Invoke-Build05BoundedChild -Exe $pwsh -Arguments @('-NoProfile','-NonInteractive','-File',$helper,
            '-ArtifactPath',$Path,'-WorkspaceRoot',$workspace,'-LabRoot',$LabRoot,'-ProtectedRoot',([string]$ProtectedRoots[0]),'-Source',$fixture.Source,
            '-Config',$fixture.Private.Config,'-Name',$fixture.Name,'-ExpectedSha256',$fixture.Sha256,'-ExpectedBytes',([string]$fixture.Bytes),
            '-Letter',$letter,'-Label',$label,'-ArtifactSha256',$arch.Sha256,'-ArtifactBytes',([string]$arch.Bytes),'-EvidencePath',$receipt) -WorkingDirectory $fixture.Private.Root -Settings $childEnv -TimeoutSeconds 90 -MaxOutputBytes 32768
        if($helperResult.ExitCode -ne 0 -or -not (Test-Build16ApprovedLab) -or -not [IO.File]::Exists($receipt) -or -not (Test-PathWithinWorkspace -Path $receipt -WorkspaceRoot $workspace)){throw 'Owned local mount helper refused or failed.'}
        $obs=Read-JsonFile -Path $receipt
        if($obs.Status -cne 'PASS' -or $obs.Label -cne $label -or $obs.Letter -cne $letter -or $obs.ReadSHA256 -cne $fixture.Sha256 -or $obs.ReadBytes -ne $fixture.Bytes -or
           $obs.FileSystem -cne 'FUSE-rclone' -or $obs.MountVisible -ne $true -or $obs.ReadVerified -ne $true -or $obs.WriteRefused -ne $true -or
           $obs.GracefulSignal -ne $true -or $obs.UnmountVerified -ne $true -or $obs.ForcedCleanup -ne $false -or $obs.ExitCode -notin @(0,1)){throw 'Actual local mount observation incomplete.'}
        $result.MountVisible=$true;$result.ReadVerified=$true;$result.ReadBytes=$obs.ReadBytes;$result.ReadSha256=$obs.ReadSHA256;$result.FileSystem=$obs.FileSystem;$result.WriteRefused=$true;$result.GracefulSignal=$true;$result.UnmountVerified=$true;$result.MountExitCode=$obs.ExitCode
        $result.Stage='postcheck'
        if(-not (Test-DriveLetterAvailable -Letter $letter -TimeoutSeconds 5)){throw 'Owned drive still occupied; no foreign unmap attempted.'}
        $result.SourceUnchanged=(@([IO.Directory]::EnumerateFileSystemEntries($fixture.Source)).Count -eq 1 -and
            (Get-Sha256 -Path $fixture.Path) -ceq $fixture.Sha256 -and ([IO.FileInfo]::new($fixture.Path)).Length -eq $fixture.Bytes -and ([IO.FileInfo]::new($fixture.Private.Config)).Length -eq 0)
        $result.ArtifactUnchanged=((Get-Build14GuardHash -Stream $guard -ExpectedBytes $arch.Bytes) -ceq $arch.Sha256)
        if(-not $result.SourceUnchanged -or -not $result.ArtifactUnchanged){throw 'Source/config or input EXE changed.'}
        $result.Status='PASS';$result.Stage='complete';$result.RuntimeVerified=$true
    }catch{if($attempted){$result.Status='FAIL'};$result.Reason='Reviewed scope, public help or bounded synthetic local mount failed; discard disposable lab.'}
    finally{if($null -ne $guard){$guard.Dispose()}}
    return [pscustomobject]$result
}
