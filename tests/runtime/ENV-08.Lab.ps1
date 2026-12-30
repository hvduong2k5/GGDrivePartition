#requires -Version 7.2
# Manual-only isolated GitHub-hosted disposable VM. Never ordinary PR CI.
[CmdletBinding()]
param([switch]$ApprovedDisposableLab)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (!$ApprovedDisposableLab -or $env:GGDP_APPROVED_WINFSP_LAB -cne 'ENV-08-WINFSP-2.2.26323-CORE-DEVELOPER' -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
    $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GGDP_LAB_CHECKOUT_REF -cne 'refs/heads/issue-28-env-08' -or
    $env:GGDP_REVIEWED_SHA -cnotmatch '\A[0-9a-f]{40}\z') {
    throw 'BLOCKED: explicitly approved disposable Windows workflow_dispatch lab only.'
}
if ([Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64') { throw 'BLOCKED: reviewed x64 sample required.' }
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try {
    if (-not ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'BLOCKED: hosted runner does not already have MSI installation permission; no elevation attempt.'
    }
} finally { $identity.Dispose() }

$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
# The dispatch workflow must come from main, but the tested code is the
# fixed ENV-08 review branch at the independently reviewed exact commit.
$actualHead=(& git -C $repo rev-parse HEAD | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $actualHead -cne $env:GGDP_REVIEWED_SHA) { throw 'BLOCKED: checked-out reviewed commit differs.' }
$actualBranch=(& git -C $repo rev-parse --abbrev-ref HEAD | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $actualBranch -cne 'issue-28-env-08') { throw 'BLOCKED: checked-out lab branch differs.' }
. (Join-Path $repo 'scripts/components/env/ENV-07.ps1')
. (Join-Path $repo 'scripts/components/env/ENV-08.ps1')
. (Join-Path $repo 'scripts/components/mnt/MNT-03.ps1')
$pin=Get-Env07ReleasePin -Version '2.2.26323'
$publisher='CN=NAVIMATICS LLC, O=NAVIMATICS LLC, L=KIRKLAND, S=Washington, C=US, SERIALNUMBER=604 419 559, OID.2.5.4.15=Private Organization, OID.1.3.6.1.4.1.311.60.2.1.2=Washington, OID.1.3.6.1.4.1.311.60.2.1.3=US'
if ($pin.SHA256 -cne '36CE01F9EEDBBE6842B7FB4BEDC79D7D4F71983E8ACEB6877B46A07B331C7E19') { throw 'BLOCKED: reviewed installer pin changed.' }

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
function Get-LabOccupied {
    @(Get-Mnt03DriveInventory -TimeoutSeconds 5)
}
function Invoke-LabMemfsProbe([string]$Drive,[string]$FsName,[string]$Payload,[string]$Hash) {
    # Child checks unique filesystem identity before creating one new RAM-disk
    # fixture. Never accepts an existing file, path or volume as owned.
    $childCode=@'
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
try {
    $drive=$env:GGDP_MEMFS_LETTER
    $fs=$env:GGDP_MEMFS_IDENTITY
    if ($drive -cnotmatch '\A[D-Y]:\z' -or $fs -cnotmatch '\AGGDP[A-F0-9]{8}\z') { throw 'Invalid test scope.' }
    $info=[IO.DriveInfo]::new($drive)
    if (!$info.IsReady -or $info.DriveFormat -cne $fs) { throw 'Owned MEMFS identity not observed.' }
    $root=$drive+'\'
    $null=[IO.Directory]::GetFileSystemEntries($root)
    $payload=[Text.Encoding]::UTF8.GetBytes($env:GGDP_MEMFS_PAYLOAD)
    $target=Join-Path $root ($fs+'.fixture')
    $stream=[IO.File]::Open($target,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {$stream.Write($payload,0,$payload.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    $bytes=[IO.File]::ReadAllBytes($target)
    $actual=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
    if ($bytes.Length -ne $payload.Length -or $actual -cne $env:GGDP_MEMFS_HASH -or ([IO.DriveInfo]::new($drive)).DriveFormat -cne $fs) { throw 'MEMFS round-trip or identity mismatch.' }
    [pscustomobject]@{FileSystem=$fs;Bytes=$bytes.Length;ReadSHA256=$actual;WriteReadVerified=$true}|ConvertTo-Json -Compress
    exit 0
} catch {exit 1}
'@
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=(Get-Command pwsh -CommandType Application | Select-Object -First 1).Source
    $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
    $psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
    $psi.Environment['GGDP_MEMFS_LETTER']=$Drive;$psi.Environment['GGDP_MEMFS_IDENTITY']=$FsName
    $psi.Environment['GGDP_MEMFS_PAYLOAD']=$Payload;$psi.Environment['GGDP_MEMFS_HASH']=$Hash
    foreach($a in @('-NoProfile','-NonInteractive','-Command',$childCode)){$psi.ArgumentList.Add($a)}
    $child=[Diagnostics.Process]::Start($psi)
    if ($null -eq $child) {throw 'MEMFS probe could not start.'}
    try {
        $out=$child.StandardOutput.ReadToEndAsync();$err=$child.StandardError.ReadToEndAsync()
        if (!$child.WaitForExit(12000)) {try{$child.Kill($true)}catch{};throw 'MEMFS write/read timeout.'}
        if (-not [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($out,$err),3000) -or $child.ExitCode -ne 0) {throw 'MEMFS write/read failed.'}
        $observed=$out.GetAwaiter().GetResult()|ConvertFrom-Json
        if ($observed.WriteReadVerified -ne $true -or $observed.ReadSHA256 -cne $Hash -or $observed.FileSystem -cne $FsName) {throw 'MEMFS observation mismatch.'}
        return $observed
    } finally {$child.Dispose()}
}

$result=[ordered]@{Id='ENV-08';Status='BLOCKED';Stage='preflight';LabOnly=$true;Runner=$env:RUNNER_OS;Architecture='X64';DispatcherRef=$env:GITHUB_REF;WorkflowCommit=$env:GITHUB_SHA;
    CheckoutBranch=$actualBranch;ReviewedSHA=$env:GGDP_REVIEWED_SHA;TestedHead=$actualHead;
    InstallerVersion=$pin.Version;InstallerSHA256=$null;Publisher=$null;Features=@();AdminImageSampleSHA256=$null;InstalledSampleSHA256=$null;SamplePublisher=$null;
    DriverDetected=$false;MountVisible=$false;FileSystem=$null;ExpectedSHA256=$null;ReadSHA256=$null;Bytes=$null;WriteReadVerified=$false;UnmountVerified=$false;Reason=$null}
$process=$null;$letter=$null
$evidence=[IO.Path]::Combine($env:RUNNER_TEMP,'ggdp-env08-evidence.json')
if ([IO.File]::Exists($evidence) -or [IO.Directory]::Exists($evidence)) {throw 'BLOCKED: runner evidence path occupied.'}
try {
    Assert-LabOrdinaryPath $env:RUNNER_TEMP
    # Fresh runner only. Do not upgrade/reconfigure an existing WinFsp product.
    $before=Test-WinFspInstalled
    if ($null -eq $before.Actual -or @($before.Actual.Driver).Count -gt 0 -or
        @($before.Actual.Launcher).Count -gt 0 -or $before.Actual.MemfsPresent) {throw 'BLOCKED: existing WinFsp installation or inventory unavailable.'}
    foreach ($view in @([Microsoft.Win32.RegistryView]::Registry32,[Microsoft.Win32.RegistryView]::Registry64)) {
        $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,$view)
        try {$key=$base.OpenSubKey('SOFTWARE\WinFsp',$false); if($null -ne $key){$key.Dispose();throw 'BLOCKED: existing WinFsp product registry.'}}finally{$base.Dispose()}
    }
    $result.Stage='download'
    $download=Get-OfficialWinFspInstaller -Version '2.2.26323' -TimeoutSeconds 45
    if ($download.Status -cne 'PASS' -or !$download.Path) {throw 'BLOCKED: official MSI download/verification failed.'}
    Assert-LabMsi $download.Path
    $result.InstallerSHA256=$pin.SHA256;$result.Publisher=$publisher
    $result.Stage='feature verification'
    $features=Get-LabMsiFeatures $download.Path
    if (!$features.ContainsKey('F.Main') -or !$features.ContainsKey('F.User') -or !$features.ContainsKey('F.Developer') -or
        $features['F.User'].parent -cne 'F.Main' -or $features['F.User'].title -cne 'Core' -or
        $features['F.Developer'].parent -cne 'F.Main' -or $features['F.Developer'].title -cne 'Developer') {
        throw 'BLOCKED: package features do not match reviewed WinFsp v2.2 WiX source.'
    }
    $result.Features=@('F.Main','F.User','F.Developer')
    # Independently derive sample digest from an extraction of the *verified*
    # official MSI; never trust a self-hash of the installed executable.
    $result.Stage='administrative image'
    $image=[IO.Directory]::CreateDirectory((Join-Path $env:RUNNER_TEMP ('ggdp-env08-image-'+[guid]::NewGuid().ToString('N')))).FullName
    Assert-LabMsi $download.Path
    Invoke-LabMsi -Arguments @('/a',$download.Path,'/qn','/norestart',('TARGETDIR='+$image)) -Seconds 45
    $samples=@(Get-ChildItem -LiteralPath $image -Recurse -File -Filter 'memfs-x64.exe' -ErrorAction Stop)
    if ($samples.Count -ne 1) {throw 'BLOCKED: official administrative image sample is missing or ambiguous.'}
    Assert-LabOrdinaryPath $samples[0].FullName
    $sampleSignature=Get-AuthenticodeSignature -LiteralPath $samples[0].FullName
    if ($sampleSignature.Status -ne 'Valid' -or !$sampleSignature.SignerCertificate -or
        $sampleSignature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -cne 'NAVIMATICS LLC') {
        throw 'BLOCKED: extracted official MEMFS signature/publisher invalid.'
    }
    $expectedSample=(Get-FileHash -LiteralPath $samples[0].FullName -Algorithm SHA256).Hash
    if ($expectedSample -cnotmatch '\A[A-F0-9]{64}\z') {throw 'BLOCKED: invalid extracted MEMFS digest.'}
    $result.AdminImageSampleSHA256=$expectedSample
    $result.Stage='install core and developer only'
    Assert-LabMsi $download.Path
    Invoke-LabMsi -Arguments @('/i',$download.Path,'/qn','/norestart','ADDLOCAL=F.Main,F.User,F.Developer') -Seconds 75
    $result.Stage='installed sample and driver verification'
    $installed=Test-WinFspInstalled
    if (!$installed.ReadyForLab -or !$installed.MemfsPath -or @($installed.Actual.Driver).Count -lt 1) {throw 'BLOCKED: installed WinFsp driver/launcher/MEMFS inventory incomplete.'}
    $result.DriverDetected=$true
    Assert-LabOrdinaryPath $installed.MemfsPath
    $actualSample=(Get-FileHash -LiteralPath $installed.MemfsPath -Algorithm SHA256).Hash
    $sig=Get-AuthenticodeSignature -LiteralPath $installed.MemfsPath
    if ($actualSample -cne $expectedSample -or $sig.Status -ne 'Valid' -or !$sig.SignerCertificate -or
        $sig.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -cne 'NAVIMATICS LLC') {
        throw 'BLOCKED: installed MEMFS does not match signed official package sample.'
    }
    $result.InstalledSampleSHA256=$actualSample;$result.SamplePublisher=$sig.SignerCertificate.Subject

    $result.Stage='mount disposable MEMFS'
    $letter=Get-Env08FreeDriveLetter -Occupied @(Get-LabOccupied)
    if ($letter -cnotmatch '\A[D-Y]:\z') {throw 'BLOCKED: no free disposable mount letter.'}
    # Unique filesystem identity from upstream -F flag; child must verify it
    # before writing on the chosen letter. Never force/remap an existing drive.
    $fsName='GGDP'+[guid]::NewGuid().ToString('N').Substring(0,8).ToUpperInvariant()
    $payload='GGDrivePartition disposable MEMFS fixture '+[guid]::NewGuid().ToString('N')
    $expectedHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($payload)))
    $result.FileSystem=$fsName;$result.ExpectedSHA256=$expectedHash
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.FileName=$installed.MemfsPath;$psi.UseShellExecute=$false
    $psi.WorkingDirectory=[IO.Path]::GetDirectoryName($installed.MemfsPath)
    foreach ($a in @('-F',$fsName,'-n','64','-s','1048576','-m',$letter)){$psi.ArgumentList.Add($a)}
    if ($letter -in @(Get-LabOccupied)) {throw 'BLOCKED: drive letter became occupied before mount.'}
    $process=[Diagnostics.Process]::Start($psi)
    if ($null -eq $process) {throw 'MEMFS process could not start.'}
    $result.Status='FAIL'
    $deadline=[DateTime]::UtcNow.AddSeconds(20)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ($process.HasExited) {throw 'MEMFS process exited before test.'}
        if (([Environment]::GetLogicalDrives()) -contains ($letter+'\')) {$result.MountVisible=$true;break}
        Start-Sleep -Milliseconds 250
    }
    if (!$result.MountVisible) {throw 'MEMFS drive did not become visible.'}
    $result.Stage='MEMFS identity and write/read/hash'
    $observed=Invoke-LabMemfsProbe -Drive $letter -FsName $fsName -Payload $payload -Hash $expectedHash
    if ($process.HasExited) {throw 'MEMFS process exited before round-trip verification.'}
    $result.Bytes=$observed.Bytes;$result.ReadSHA256=$observed.ReadSHA256;$result.WriteReadVerified=$true
} catch { $result.Reason=$_.Exception.Message }
finally {
    if ($null -ne $process) {
        # Stop ONLY the process created by this lab. No force-unmount, net use
        # delete, service stop, driver removal or changes to unrelated mounts.
        try {
            if (!$process.HasExited) {$process.Kill($true)}
            if (!$process.WaitForExit(5000)) {throw 'Owned MEMFS process stop timed out.'}
            $end=[DateTime]::UtcNow.AddSeconds(15)
            while ([DateTime]::UtcNow -lt $end) {
                if (([Environment]::GetLogicalDrives()) -notcontains ($letter+'\')) {break}
                Start-Sleep -Milliseconds 250
            }
            $result.UnmountVerified=$letter -notin @(Get-LabOccupied)
            if (!$result.UnmountVerified) {throw 'Owned mount disappearance not verified.'}
        } catch {$result.Reason='MEMFS cleanup could not be verified; discard runner.'}
        finally {$process.Dispose()}
    }
    if (!$result.Reason -and $result.DriverDetected -and $result.MountVisible -and $result.WriteReadVerified -and
        $result.ReadSHA256 -ceq $result.ExpectedSHA256 -and $result.Bytes -gt 0 -and $result.UnmountVerified) {
        $result.Status='PASS';$result.Stage='completed'
    }
    $json=$result|ConvertTo-Json -Depth 7
    [IO.File]::WriteAllText($evidence,$json+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
    Write-Output $json
    # The hosted VM is discarded, including extracted binaries/install. No
    # upload of MSI, admin image, sample executable or local install logs.
}
if ($result.Status -cne 'PASS') {throw 'ENV-08 runtime lab not accepted; inspect actual evidence.'}
Write-Output ("ENV-08 LIVE PASS: MEMFS write/read/hash and unmount verified; bytes="+$result.Bytes+" SHA256="+$result.ReadSHA256)
