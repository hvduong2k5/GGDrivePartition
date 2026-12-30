#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'PATCH-02 Windows fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
if(-not (Get-Command Locate-CommandRegistry -CommandType Function -ErrorAction SilentlyContinue)){throw 'PATCH-02 prepare facade unavailable.'}
function Expect-Patch02Refused([scriptblock]$Action){
    $failed=$false
    try{$null=& $Action}catch{$failed=$true}
    if(-not $failed){throw 'Unsafe command registry fixture accepted.'}
}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH02-'+[guid]::NewGuid().ToString('N')))).FullName
$junction=$null;$hardlink=$null
try{
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=Join-Path $protected 'sentinel.go'
    [IO.File]::WriteAllText($sentinel,'fixture protected bytes')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $fixture=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/patch02')).FullName
    $folder=[IO.Directory]::CreateDirectory((Join-Path $fixture 'all')).FullName
    $registry=Join-Path $folder 'all.go'
    $fixtureBytes=[Text.Encoding]::UTF8.GetBytes("package all"+[Environment]::NewLine)
    [IO.File]::WriteAllBytes($registry,$fixtureBytes)
    $fixtureSha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($fixtureBytes)).ToLowerInvariant()
    $file=Resolve-Patch02ExactChild -Parent $folder -Name 'all.go' -Directory $false
    $read=Read-Patch02ExactFile -Path $file -ExpectedSHA256 $fixtureSha -ExpectedBytes $fixtureBytes.Length
    if($file -cne $registry -or $read.SHA256 -cne $fixtureSha -or $read.Text -cne [Text.Encoding]::UTF8.GetString($fixtureBytes) -or
       (Get-Sha256 -Path $registry) -cne $fixtureSha){throw 'Exact registry fixture locator/read modified bytes.'}
    Expect-Patch02Refused {Resolve-Patch02ExactChild -Parent $folder -Name 'missing.go' -Directory $false}
    Expect-Patch02Refused {Resolve-Patch02ExactChild -Parent $folder -Name 'ALL.GO' -Directory $false}
    Expect-Patch02Refused {Read-Patch02ExactFile -Path $registry -ExpectedSHA256 ('0'*64) -ExpectedBytes $fixtureBytes.Length}
    $hardlink=Join-Path $folder 'hardlink.go'
    $null=New-Item -ItemType HardLink -Path $hardlink -Target $sentinel -ErrorAction Stop
    $sentinelHash=Get-Sha256 -Path $sentinel
    $sentinelSize=([IO.FileInfo]::new($sentinel)).Length
    Expect-Patch02Refused {Read-Patch02ExactFile -Path $hardlink -ExpectedSHA256 $sentinelHash -ExpectedBytes $sentinelSize}
    [IO.File]::Delete($hardlink);$hardlink=$null
    $junction=Join-Path $fixture 'linked'
    $null=New-Item -ItemType Junction -Path $junction -Target $protected -ErrorAction Stop
    Expect-Patch02Refused {Resolve-Patch02ExactChild -Parent $fixture -Name 'linked' -Directory $true}
    [IO.Directory]::Delete($junction,$false);$junction=$null
    if([IO.File]::ReadAllText($sentinel) -cne 'fixture protected bytes'){throw 'Protected fixture changed.'}

    # Synthetic receipt cannot authenticate an arbitrary tree. Validation
    # rejects wrong scope and alternate/case/missing filenames before a byte read.
    $fakeSource=Join-Path $workspace 'work/core/v1.76.1'
    $fakeAll=[IO.Directory]::CreateDirectory((Join-Path $fakeSource 'cmd/all')).FullName
    $fakeMount=[IO.Directory]::CreateDirectory((Join-Path $fakeSource 'cmd/mount')).FullName
    $fakeCmount=[IO.Directory]::CreateDirectory((Join-Path $fakeSource 'cmd/cmount')).FullName
    $fakeRegistry=Join-Path $fakeAll 'all.go'
    [IO.File]::WriteAllBytes($fakeRegistry,$fixtureBytes)
    [IO.File]::WriteAllText((Join-Path $fakeMount 'mount.go'),'package mount')
    [IO.File]::WriteAllText((Join-Path $fakeCmount 'mount.go'),'package cmount')
    $receipt=[pscustomobject]@{Id='SRC-12';Status='PASS';Stage='complete';Profile='core';Version='v1.76.1';Archive='rclone-v1.76.1.tar.gz';
        Commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b';AuthenticatedDigest='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2';
        Source=(Join-Path $workspace 'upstream/v1.76.1');Destination=$fakeSource;Files=3;Directories=4;Bytes=20;Reason=$null;
        ReferenceContentHash=('1'*64);SourceBeforeContentHash=('1'*64);SourceAfterContentHash=('1'*64);DestinationContentHash=('1'*64);
        SourceBeforeMetadataHash=('2'*64);SourceAfterMetadataHash=('2'*64);DestinationMetadataHash=('2'*64)}
    $locatorParams=@{WorkspaceRoot=$workspace;VerifiedCopy=$receipt;LabRoot=$lab;ProtectedRoots=@($protected)}
    Expect-Patch02Refused {Locate-CommandRegistry -Source $receipt.Source @locatorParams}
    Expect-Patch02Refused {Locate-CommandRegistry -Source $fakeSource @locatorParams}
    $alternate=Join-Path $fakeAll 'alternate.go'
    [IO.File]::WriteAllText($alternate,'package all')
    Expect-Patch02Refused {Locate-CommandRegistry -Source $fakeSource @locatorParams}
    [IO.File]::Delete($alternate)
    [IO.File]::Move($fakeRegistry,(Join-Path $fakeAll 'temporary.go'))
    [IO.File]::Move((Join-Path $fakeAll 'temporary.go'),(Join-Path $fakeAll 'ALL.GO'))
    Expect-Patch02Refused {Locate-CommandRegistry -Source $fakeSource @locatorParams}
    [IO.File]::Delete((Join-Path $fakeAll 'ALL.GO'))
    Expect-Patch02Refused {Locate-CommandRegistry -Source $fakeSource @locatorParams}
    # Remove only the synthetic owned work tree before the actual SRC-12 copy.
    [IO.Directory]::Delete($fakeSource,$true)
    Write-Output 'FIXTURE PATCH-02 PASS: exact child scope and safe-read hash, missing/case/alternate/link and false copy receipt rejected.'

    $headRef=[Environment]::GetEnvironmentVariable('GITHUB_HEAD_REF')
    $runLive=$Live -or ($headRef -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $headRef -match '-067(?:-|$)')
    if($runLive){
        # Same accepted signed archive and guarded-copy recipe as SRC-12.
        # No actual upstream code build/run. Fresh private disposable workspace.
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        if($saved.Status -cne 'PASS'){throw 'Reviewed upstream lock unavailable.'}
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        if($download.Status -cne 'PASS' -or $download.Length -ne $locked['sourceArchiveBytes']){throw 'Locked source download failed.'}
        $upstream=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $upstream -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        if($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $locked['sha256']){throw 'Official locked source extraction failed.'}
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -Profile core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        if($copied.Status -cne 'PASS' -or $copied.Stage -cne 'complete'){throw 'Actual SRC-12 prerequisite copy failed.'}
        $paths=@('cmd/all/all.go','cmd/mount/mount.go','cmd/cmount/mount.go')
        $before=@(foreach($relative in $paths){Get-Sha256 -Path (Join-Path $copied.Destination $relative);Get-Sha256 -Path (Join-Path $upstream $relative)})
        $result=Locate-CommandRegistry -Source $copied.Destination -WorkspaceRoot $workspace -VerifiedCopy $copied -LabRoot $lab -ProtectedRoots @($protected)
        $after=@(foreach($relative in $paths){Get-Sha256 -Path (Join-Path $copied.Destination $relative);Get-Sha256 -Path (Join-Path $upstream $relative)})
        if(($before -join ',') -cne ($after -join ',') -or $result.Path -cne (Join-Path $copied.Destination 'cmd/all/all.go') -or
            $result.RelativePath -cne 'cmd/all/all.go' -or $result.SHA256 -cne '11e0282f2441fd9cde5dcc2944436a36ef23eee6ff1ea65deda4673f4652ebe5' -or
            $result.Package -cne 'all' -or -not $result.RegistryUnconditional -or $result.MountBuild -cne 'linux' -or
            $result.CmountBuild -cne 'cmount && ((linux && cgo) || (darwin && cgo) || (freebsd && cgo) || (openbsd && cgo) || windows)' -or
            $result.WindowsPrimaryCommand -cne 'mount' -or $result.WindowsAlias -cne 'cmount' -or
            $result.SourceMutated -or $result.BuildExecuted -or $result.RuntimeVerified){throw 'Actual registry/static observations disagree or source changed.'}
        $public=[ordered]@{Tag=$result.Tag;Profile=$result.Profile;RelativePath=$result.RelativePath;SHA256=$result.SHA256;Bytes=$result.Bytes;
            UpstreamCommit=$result.UpstreamCommit;SignedArchiveSHA256=$result.AuthenticatedDigest;CopyContentManifestSHA256=$result.CopyContentManifestSHA256;
            MountBuild=$result.MountBuild;CmountBuild=$result.CmountBuild;MountSHA256=$result.MountSHA256;CmountSHA256=$result.CmountSHA256;
            WindowsPrimaryCommand=$result.WindowsPrimaryCommand;WindowsAlias=$result.WindowsAlias;RuntimeVerified=$false;SourceMutated=$false;BuildExecuted=$false}
        Write-Output ('ACTUAL PATCH-02 PASS: '+(ConvertTo-Json -InputObject $public -Compress))
    }else{Write-Output 'LIVE SKIP: actual verified source copy/registry requires -Live or owning batch -067.'}
    if([IO.File]::ReadAllText($sentinel) -cne 'fixture protected bytes'){throw 'Protected fixture changed.'}
}finally{
    if($null -ne $hardlink -and [IO.File]::Exists($hardlink)){[IO.File]::Delete($hardlink)}
    if($null -ne $junction -and [IO.Directory]::Exists($junction)){[IO.Directory]::Delete($junction,$false)}
    [IO.Directory]::Delete($base,$true)
}
Write-Output 'PASS PATCH-02: bounded exact command registry locator; no edit/build.'
