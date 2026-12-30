#requires -Version 7.2
# Separate approved WinFsp/local read-only mount lab; not BUILD08/14 workflow.
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
# Transport helpers exactly accepted BUILD-08 runtime da41465ce4551b84ae71a7df2b735346da2443d5.
# MSI verification/install helpers exactly accepted ENV-08 runtime 808aca0538f1190cbf1fb3576c5a622c67994639.
function Assert-LabOrdinaryPath([string]$Path) {
    $f=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'BLOCKED: lab path is a reparse point.' }
    $parent=if($f -is [IO.DirectoryInfo]){$f.Parent}else{$f.Directory}
    for ($d=$parent;$null -ne $d;$d=$d.Parent) {
        if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'BLOCKED: lab path has a reparse ancestor.' }
    }
}
function Assert-LabMsi([string]$Path) {
    Assert-LabOrdinaryPath $Path
    $check=Test-Env07OfficialInstaller -Path $Path -Version '2.2.26323'
    if ($check.Status -cne 'PASS' -or $check.Hash -cne $pin.SHA256 -or
        $check.Signature -cne 'Valid' -or $check.Signer -cne $publisher) {
        throw 'BLOCKED: exact approved MSI digest/publisher invalid.'
    }
}
function Get-LabMsiFeatures([string]$Path) {
    # Read-only signed-MSI database verification of exact vendor WiX features.
    $installer=$null;$database=$null;$view=$null;$record=$null
    $features=@{}
    try {
        $installer=New-Object -ComObject WindowsInstaller.Installer
        $flags=[Reflection.BindingFlags]::InvokeMethod
        $get=[Reflection.BindingFlags]::GetProperty
        $database=$installer.GetType().InvokeMember('OpenDatabase',$flags,$null,$installer,@($Path,0))
        $sql='SELECT `Feature`, `Feature_Parent`, `Title` FROM `Feature`'
        $view=$database.GetType().InvokeMember('OpenView',$flags,$null,$database,@($sql))
        $null=$view.GetType().InvokeMember('Execute',$flags,$null,$view,@())
        while ($null -ne ($record=$view.GetType().InvokeMember('Fetch',$flags,$null,$view,@()))) {
            try {
                $id=[string]$record.GetType().InvokeMember('StringData',$get,$null,$record,@(1))
                $parent=[string]$record.GetType().InvokeMember('StringData',$get,$null,$record,@(2))
                $title=[string]$record.GetType().InvokeMember('StringData',$get,$null,$record,@(3))
                if ($features.ContainsKey($id)) { throw 'Duplicate MSI feature ID.' }
                $features[$id]=[pscustomobject]@{parent=$parent;title=$title}
            } finally {
                [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($record)
                $record=$null
            }
        }
        return $features
    } finally {
        if ($null -ne $view) {
            try { $null=$view.GetType().InvokeMember('Close',[Reflection.BindingFlags]::InvokeMethod,$null,$view,@()) } catch {}
        }
        foreach ($obj in @($record,$view,$database,$installer)) {
            if ($null -ne $obj -and [Runtime.InteropServices.Marshal]::IsComObject($obj)) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($obj) }
        }
    }
}
function Invoke-LabMsi([string[]]$Arguments,[int]$Seconds) {
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=[IO.Path]::Combine([Environment]::SystemDirectory,'msiexec.exe')
    $psi.UseShellExecute=$false
    $psi.CreateNoWindow=$true
    foreach ($a in $Arguments) { $psi.ArgumentList.Add($a) }
    $p=[Diagnostics.Process]::Start($psi)
    if ($null -eq $p) { throw 'BLOCKED: Windows Installer could not start.' }
    try {
        if (!$p.WaitForExit($Seconds*1000)) {
            # Only our MSI client, not installer service or unrelated process.
            try {$p.Kill()}catch{}
            throw 'BLOCKED: Windows Installer exceeded deadline; discard runner.'
        }
        if ($p.ExitCode -ne 0) { throw "BLOCKED: Windows Installer exit $($p.ExitCode); no restart/retry." }
    } finally { $p.Dispose() }
}

function Install-Build16ReviewedWinFsp {
    # No elevation attempt; MSI install permitted only already-admin hosted VM.
    if(-not (Test-Build16ApprovedLab)){throw 'BLOCKED: explicit #096 reviewed hosted lab required.'}
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try{if(-not ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'BLOCKED: installation permission absent.'}}
    finally{$identity.Dispose()}
    $pin=Get-Env07ReleasePin -Version '2.2.26323'
    $publisher='CN=NAVIMATICS LLC, O=NAVIMATICS LLC, L=KIRKLAND, S=Washington, C=US, SERIALNUMBER=604 419 559, OID.2.5.4.15=Private Organization, OID.1.3.6.1.4.1.311.60.2.1.2=Washington, OID.1.3.6.1.4.1.311.60.2.1.3=US'
    $samplePin='FC6674C1F6FD66185B177017E79446303E939BA934B52B35B657FB3DE5D5A60D'
    if($pin.SHA256 -cne '36CE01F9EEDBBE6842B7FB4BEDC79D7D4F71983E8ACEB6877B46A07B331C7E19'){throw 'Reviewed MSI pin changed.'}
    $before=Test-WinFspInstalled
    if($null -eq $before.Actual -or @($before.Actual.Driver).Count -gt 0 -or @($before.Actual.Launcher).Count -gt 0 -or $before.Actual.MemfsPresent){
        throw 'BLOCKED: preexisting WinFsp or inventory unavailable, no upgrade/reconfigure.'
    }
    foreach($view in @([Microsoft.Win32.RegistryView]::Registry32,[Microsoft.Win32.RegistryView]::Registry64)){
        $registry=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,$view)
        try{$key=$registry.OpenSubKey('SOFTWARE\WinFsp',$false);if($null -ne $key){$key.Dispose();throw 'BLOCKED: preexisting WinFsp product.'}}finally{$registry.Dispose()}
    }
    $download=Get-OfficialWinFspInstaller -Version '2.2.26323' -TimeoutSeconds 45
    if($download.Status -cne 'PASS' -or -not $download.Path){throw 'Verified official MSI download unavailable.'}
    Assert-LabMsi $download.Path
    $features=Get-LabMsiFeatures $download.Path
    if(-not $features.ContainsKey('F.Main') -or -not $features.ContainsKey('F.User') -or -not $features.ContainsKey('F.Developer') -or
       $features['F.User'].parent -cne 'F.Main' -or $features['F.User'].title -cne 'Core' -or
       $features['F.Developer'].parent -cne 'F.Main' -or $features['F.Developer'].title -cne 'Developer'){throw 'Reviewed MSI features mismatch.'}
    $image=[IO.Directory]::CreateDirectory((Join-Path $env:RUNNER_TEMP ('ggdp-build16-image-'+[guid]::NewGuid().ToString('N')))).FullName
    Assert-LabMsi $download.Path
    Invoke-LabMsi -Arguments @('/a',$download.Path,'/qn','/norestart',('TARGETDIR='+$image)) -Seconds 45
    $samples=@(Get-ChildItem -LiteralPath $image -Recurse -File -Filter 'memfs-x64.exe' -ErrorAction Stop)
    if($samples.Count -ne 1){throw 'Official MSI sample ambiguous.'}
    Assert-LabOrdinaryPath $samples[0].FullName
    $sig=Get-AuthenticodeSignature -LiteralPath $samples[0].FullName
    $sampleHash=(Get-FileHash -LiteralPath $samples[0].FullName -Algorithm SHA256).Hash
    if($sig.Status -ne 'Valid' -or -not $sig.SignerCertificate -or
       $sig.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -cne 'NAVIMATICS LLC' -or
       $sampleHash -cne $samplePin){throw 'Exact signed admin image sample mismatch with accepted ENV08 evidence.'}
    Assert-LabMsi $download.Path
    Invoke-LabMsi -Arguments @('/i',$download.Path,'/qn','/norestart','ADDLOCAL=F.Main,F.User,F.Developer') -Seconds 75
    $installed=Test-WinFspInstalled
    if(-not $installed.ReadyForLab -or -not $installed.MemfsPath -or @($installed.Actual.Driver).Count -lt 1){throw 'Installed WinFsp driver/launcher not verified.'}
    Assert-LabOrdinaryPath $installed.MemfsPath
    $installedSig=Get-AuthenticodeSignature -LiteralPath $installed.MemfsPath
    $installedHash=(Get-FileHash -LiteralPath $installed.MemfsPath -Algorithm SHA256).Hash
    if($installedHash -cne $samplePin -or $installedSig.Status -ne 'Valid' -or -not $installedSig.SignerCertificate -or
       $installedSig.SignerCertificate.Subject -cne $publisher){throw 'Installed sample signature or pinned digest mismatch.'}
    return [pscustomobject]@{Version=$pin.Version;InstallerSha256=$pin.SHA256;Publisher=$publisher;Features=@('F.Main','F.User','F.Developer');AdminImageSampleSHA256=$sampleHash;InstalledSampleSHA256=$installedHash;DriverDetected=$true;HostedDisposableOnly=$true;NoElevationAttempt=$true}
}

$token=$null
try{
    if(-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
       $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
       $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
       $env:GGDP_BUILD16_APPROVED -cne 'true' -or $env:GGDP_RUNTIME_LAB_TASK -cne '096' -or
       $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '-096(?:-|\z)' -or
       $env:GGDP_RUNTIME_LAB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or $env:RUNNER_OS -cne 'Windows' -or
       [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64'){throw 'BLOCKED: exact approved hosted lab required.'}
    $token=$env:GGDP_ARTIFACT_READ_TOKEN
    if([string]::IsNullOrWhiteSpace($token)){throw 'BLOCKED: artifact read token unavailable.'}
    Remove-Item Env:GGDP_ARTIFACT_READ_TOKEN -ErrorAction Stop
    $git=Get-Command git -CommandType Application -ErrorAction Stop|Select-Object -First 1
    $actualHead=& $git.Source -C $repo rev-parse HEAD
    if($LASTEXITCODE -ne 0 -or @($actualHead).Count -ne 1 -or ([string]$actualHead).Trim() -cne $env:GGDP_RUNTIME_LAB_SHA){throw 'Reviewed HEAD changed.'}
    $actualBranch=& $git.Source -C $repo symbolic-ref --quiet --short HEAD
    if($LASTEXITCODE -ne 0 -or @($actualBranch).Count -ne 1 -or ([string]$actualBranch).Trim() -cne $env:GGDP_RUNTIME_LAB_BRANCH){throw 'Reviewed branch changed.'}
    . (Join-Path $repo 'tests/runtime/BUILD-16.Transport.ps1')
    . (Join-Path $repo 'scripts/env.ps1')
    . (Join-Path $repo 'scripts/build.ps1')
    . (Join-Path $repo 'scripts/mount.ps1')
    if(-not (Test-Build16ApprovedLab)){throw 'Approved lab scope unavailable.'}
    # Refuse before MSI or executable if any actual accepted #94 pin absent.
    foreach($name in @('stock','core','plus')){$null=Get-Build16AcceptedVersionRow -Profile $name}
    $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
    Assert-LabOrdinaryPath $runnerTemp
    $base=Join-Path $runnerTemp ('ggdp-build16-local-'+[guid]::NewGuid().ToString('N'))
    if(-not (Test-PathWithinWorkspace -Path $base -WorkspaceRoot $runnerTemp) -or (Test-Path -LiteralPath $base)){throw 'Fresh private lab required.'}
    [void][IO.Directory]::CreateDirectory($base)
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt'
    [IO.File]::WriteAllText($sentinel,'protected synthetic fixture unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $null=Resolve-Build08Scope -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    $zipRoot=Join-Path $workspace 'work/artifact-zips'
    if(-not (Test-PathWithinWorkspace -Path $zipRoot -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $zipRoot)){throw 'Fresh archive stage required.'}
    [void][IO.Directory]::CreateDirectory($zipRoot)
    $transfers=@()
    try{
        foreach($name in @('stock','core','plus')){
            $pin=Get-Build08AcceptedArtifact -Profile $name
            $zipPath=Join-Path $zipRoot "$name.zip"
            $download=Invoke-Build08RetainedZip -Pin $pin -ZipPath $zipPath -WorkspaceRoot $workspace -Token $token
            $materialized=Expand-Build08VerifiedZip -ZipPath $zipPath -WorkspaceRoot $workspace -Pin $pin
            $transfers += [pscustomobject]@{Download=$download;Materialized=$materialized}
        }
    }finally{$token=$null}
    if(Test-Path Env:GGDP_ARTIFACT_READ_TOKEN){throw 'Artifact token retained.'}
    $before=Test-Build08Artifacts -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    if($before.Status -cne 'PASS' -or $before.Artifacts.Count -ne 3 -or -not $before.NoExecution -or $before.RuntimeVerified){throw 'Actual physical artifact precheck failed.'}
    foreach($rec in $before.Artifacts){
        $arch=Get-BinaryArchitecture -Path $rec.Path -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
        if(-not (Assert-Build14ReviewedArchitecture -Architecture $arch)){throw 'Reviewed actual PE identity mismatch.'}
        $prior=Get-Build16AcceptedVersionRow -Profile $rec.Profile
        if($prior.ArtifactSha256 -cne $rec.Sha256 -or $prior.ArtifactBytes -ne $rec.Bytes -or $prior.BuildRunId -cne $rec.RunId -or $prior.ArtifactId -cne $rec.ArtifactId){throw 'Version acceptance differs before install.'}
    }
    $winfsp=Install-Build16ReviewedWinFsp
    & (Join-Path $repo 'tests/unit/BUILD-16.Tests.ps1') -Live -ArtifactWorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    $actual=[IO.Path]::Combine($workspace,'reports','build','BUILD-16.actual.json')
    if(-not (Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $workspace)){throw 'Actual report unsafe.'}
    $proof=Read-JsonFile -Path $actual
    $after=Test-Build08Artifacts -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    if($proof.Status -cne 'PASS' -or $proof.Id -cne 'BUILD-16' -or $proof.Task -cne '096' -or $proof.Head -cne $env:GGDP_RUNTIME_LAB_SHA -or
       $proof.RunId -cne $env:GITHUB_RUN_ID -or $proof.Results.Count -ne 3 -or $after.Status -cne 'PASS' -or $after.Artifacts.Count -ne 3 -or
       [IO.File]::ReadAllText($sentinel) -cne 'protected synthetic fixture unchanged'){throw 'Whole-lab postcheck failed.'}
    for($index=0;$index -lt 3;$index++){
        $entry=$proof.Results[$index]
        if($entry.Profile -cne $before.Artifacts[$index].Profile -or $entry.Sha256 -cne $before.Artifacts[$index].Sha256 -or
           $entry.Bytes -ne $before.Artifacts[$index].Bytes -or $after.Artifacts[$index].Sha256 -cne $entry.Sha256 -or $after.Artifacts[$index].Bytes -ne $entry.Bytes -or
           -not $entry.UnmountVerified -or -not (Test-DriveLetterAvailable -Letter $entry.Letter -TimeoutSeconds 5)){throw 'Input identity or proper unmount postcheck failed.'}
    }
    $proof['WinFsp']=$winfsp;$proof['Transfers']=$transfers;$proof['ProtectedSentinelUnchanged']=$true;$proof['InputArtifactsUnchanged']=$true
    $proof['NoExecutableUpload']=$true;$proof['ArtifactReadTokenRemoved']=$true;$proof['ExactCheckoutVerified']=$true
    $evidence=Join-Path $base 'BUILD-16.lab.json'
    Write-JsonFile -Path $evidence -Data $proof
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "evidence_path=$evidence" -Encoding utf8
    Write-Output 'ACTUAL BUILD-16 LAB COMPLETE: three local read-only mounts, public command policy, targeted unmount, input hashes unchanged.'
}finally{
    $token=$null
    Remove-Item Env:GGDP_ARTIFACT_READ_TOKEN -ErrorAction SilentlyContinue
}
# No uninstall/restart/upgrade; platform discards the hosted runner.
