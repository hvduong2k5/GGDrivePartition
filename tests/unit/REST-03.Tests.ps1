#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'REST-03 actual Windows lab required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
. (Join-Path $repo 'scripts/backup-config.ps1')
if(-not (Get-Command Backup-EncryptedConfig -CommandType Function -ErrorAction SilentlyContinue) -or
   -not (Get-Command Get-ActiveConfigPath -CommandType Function -ErrorAction SilentlyContinue)){throw 'REST-03 accepted backup facade/dependency unavailable.'}
function New-SyntheticPassphrase {
    # Random test-only passphrase generated in private memory, never print,
    # never environment, disk or shell string. Caller disposes SecureString.
    $random=[Security.Cryptography.RandomNumberGenerator]::GetBytes(40)
    $alphabet='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#%+=-_'
    $secure=[Security.SecureString]::new()
    try{
        foreach($b in $random){$secure.AppendChar($alphabet[$b % $alphabet.Length])}
        $secure.MakeReadOnly()
        return $secure
    }finally{[Array]::Clear($random,0,$random.Length)}
}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{$current=$identity.User}finally{$identity.Dispose()}
$system=[Security.Principal.SecurityIdentifier]::new('S-1-5-18')
function Set-PrivateSyntheticDirectoryAcl {
    param([string]$Path)
    $acl=[Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($current);$acl.SetAccessRuleProtection($true,$false)
    $inherit=[Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
    foreach($who in @($current,$system)){
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($who,[Security.AccessControl.FileSystemRights]::FullControl,$inherit,[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}
function Set-PrivateSyntheticFileAcl {
    param([string]$Path)
    $acl=[Security.AccessControl.FileSecurity]::new();$acl.SetOwner($current);$acl.SetAccessRuleProtection($true,$false)
    foreach($who in @($current,$system)){$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($who,[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow))}
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}
$passphrase=New-SyntheticPassphrase;$wrongPassphrase=New-SyntheticPassphrase
$crypto=Get-Rest03EnvelopeType
$payload=[Text.Encoding]::UTF8.GetBytes('[synthetic-fixture]' + [char]10 + 'type = local' + [char]10)
$fixtureStream=[IO.MemoryStream]::new($payload,$false)
try{
    $encrypted=$crypto::Encrypt($fixtureStream,$passphrase,15000)
    $again=$crypto::Encrypt($fixtureStream,$passphrase,15000)
    if($encrypted.Length -ne $payload.Length+60 -or $crypto::CipherEquals($encrypted,$again) -or
       -not $crypto::VerifyAgainst($fixtureStream,$encrypted,$passphrase,15000) -or
       $crypto::VerifyAgainst($fixtureStream,$encrypted,$wrongPassphrase,15000)){throw 'Synthetic authenticated encryption/passphrase/randomness failed.'}
    $tampered=[byte[]]$encrypted.Clone();$tampered[$tampered.Length-1]=$tampered[$tampered.Length-1] -bxor 1
    if($crypto::VerifyAgainst($fixtureStream,$tampered,$passphrase,15000)){throw 'Tampered authentication tag accepted.'}
    $badHeader=[byte[]]$encrypted.Clone();$badHeader[8]=$badHeader[8] -bxor 1
    if($crypto::VerifyAgainst($fixtureStream,$badHeader,$passphrase,15000)){throw 'Tampered KDF header accepted.'}
    $truncated=[byte[]]::new($encrypted.Length-1);[Array]::Copy($encrypted,$truncated,$truncated.Length)
    if($crypto::VerifyAgainst($fixtureStream,$truncated,$passphrase,15000)){throw 'Truncated encrypted backup accepted.'}
    Write-Output 'FIXTURE REST-03 PASS: synthetic in-memory authenticated envelope, independent passphrase, random salts/nonces, wrong key/tamper/truncation refused; no real config.'
}finally{$fixtureStream.Dispose();[Array]::Clear($payload,0,$payload.Length)}
$base=$null;$sourceGuard=$null
try{
    # Actual partition and synthetic file backup only on exact owning PR.
    # Ordinary unrelated branches run memory-only fixture and never backup.
    $ownBranch=($env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-173(?:-|\z)')
    if(-not $ownBranch){
        Write-Output 'LIVE SKIP REST-03: actual distinct partition backup requires approved exact owning -173 PR.'
        Write-Output 'PASS REST-03: memory-only encryption fixture; no actual file backup claim.'
        return
    }
    Assert-Rest03AcceptedDependencies
    if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'pull_request' -or $env:GITHUB_BASE_REF -cne 'main' -or
       $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
       $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or
       [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64'){throw 'BLOCKED: actual synthetic backup only on approved hosted Windows.'}
    if(Test-Rest03OutsideWindowsPartition -Path ([Environment]::SystemDirectory)){throw 'Windows system partition incorrectly approved.'}
    $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
    if(-not (Test-Rest03OutsideWindowsPartition -Path $runnerTemp)){
        Write-Output 'ACTUAL REST-03 BLOCKED: hosted runner temp not on independently verified distinct non-Windows NTFS partition.'
        throw 'Actual non-Windows partition unavailable; no partition creation, formatting or mount fallback.'
    }
    $base=[IO.Directory]::CreateDirectory((Join-Path $runnerTemp ('GGDP-REST03-'+[guid]::NewGuid().ToString('N')))).FullName
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'synthetic protected unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'source-workspace')
    $backupWorkspace=New-Workspace -Root (Join-Path $lab 'backup-workspace')
    Set-PrivateSyntheticDirectoryAcl -Path $workspace
    Set-PrivateSyntheticDirectoryAcl -Path (Join-Path $workspace 'config')
    Set-PrivateSyntheticDirectoryAcl -Path $backupWorkspace
    Set-PrivateSyntheticDirectoryAcl -Path (Join-Path $backupWorkspace 'work')
    $configPath=Join-Path $workspace 'config/rest03-synthetic-explicit.conf'
    [IO.File]::WriteAllText($configPath,('[rest03-fixture]'+[char]10+'type = local'+[char]10))
    Set-PrivateSyntheticFileAcl -Path $configPath
    $configHash=Get-Sha256 -Path $configPath
    $configSddl=(Get-Acl -LiteralPath $configPath).Sddl
    $profilePath=Join-Path $workspace 'config/mount-profile.json'
    $profileData=[ordered]@{remote='rest03-fixture:';config=$configPath;letter='Z:';cacheDir=(Join-Path $workspace 'work/cache');mode='fixed';vfsCacheMode='full';
        sizes=[ordered]@{cacheMaxBytes=5368709120L;bufferBytes=4194304;maxBufferMemoryBytes=33554432;readAheadBytes=33554432;minFreeBytes=1048576};transfers=2;writebackSeconds=5}
    Write-JsonFile -Path $profilePath -Data $profileData
    $mountProfile=Read-MountProfile -Path $profilePath
    $selected=Resolve-Auth01ExplicitPlan -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) -ConfigPath $configPath
    if(-not $selected.Exists -or $selected.ConfigPath -cne $configPath -or $selected.ConfigContentRead -or $selected.ConfigWritten){throw 'Explicit private config fixture path mismatch.'}
    $argsMap=@{Path=$configPath;Profile=$mountProfile;WorkspaceRoot=$workspace;LabRoot=$lab;ProtectedRoots=@($protected);BackupWorkspaceRoot=$backupWorkspace;BackupLabRoot=$lab;Passphrase=$passphrase;TimeoutSeconds=15}
    $blocked=Backup-EncryptedConfig @argsMap
    if($blocked.Status -cne 'BLOCKED' -or $blocked.BackupRelativePath){throw 'Unapproved backup was allowed.'}
    $argsMap.ApprovedPrivateBackup=$true
    $argsMap.BackupWorkspaceRoot=$workspace
    $overlap=Backup-EncryptedConfig @argsMap
    if($overlap.Status -cne 'BLOCKED' -or $overlap.BackupRelativePath){throw 'Overlapping backup workspace was allowed.'}
    $argsMap.BackupWorkspaceRoot=$backupWorkspace
    $first=Backup-EncryptedConfig @argsMap
    if($first.Status -cne 'PASS' -or -not $first.OutsideWindowsPartition -or -not $first.SourceAclVerified -or -not $first.BackupAclVerified -or -not $first.RoundTripVerified -or
       -not $first.SourceUnchanged -or -not $first.NoPlaintextBackupWritten -or $first.PassphrasePersisted -or -not $first.NoRemoteUpload -or -not $first.NoRcloneExecute){
        Write-Output ('ACTUAL REST-03 REFUSED: stage='+$first.Stage+' status='+$first.Status)
        throw 'Actual selected synthetic backup did not PASS.'
    }
    if($first.BackupRelativePath -cnotmatch '\Awork/config-backup-[0-9a-f]{32}\.ggdpcfg\z'){throw 'Unexpected encrypted output relative identity.'}
    $file=[IO.Path]::GetFullPath((Join-Path $backupWorkspace $first.BackupRelativePath))
    if(-not (Test-PathWithinWorkspace -Path $file -WorkspaceRoot $backupWorkspace) -or -not (Test-Rest03OutsideWindowsPartition -Path $file)){throw 'Actual backup not outside Windows.'}
    $sourceGuard=Open-Build14ArtifactGuard -Path $file
    try{$stored=$crypto::ReadCiphertext($sourceGuard,[int]$first.CiphertextBytes,15000)}finally{$sourceGuard.Dispose();$sourceGuard=$null}
    if($stored.Length -ne $first.CiphertextBytes -or (Get-Sha256 -Path $file) -cne $first.CiphertextSha256){throw 'Actual encrypted backup identity mismatch.'}
    $sourceGuard=Open-Build14ArtifactGuard -Path $configPath
    if(-not $crypto::VerifyAgainst($sourceGuard,$stored,$passphrase,15000) -or $crypto::VerifyAgainst($sourceGuard,$stored,$wrongPassphrase,15000)){
        throw 'Actual output authentication or wrong-passphrase refusal failed.'
    }
    $copy=[byte[]]$stored.Clone();$copy[$copy.Length-1]=$copy[$copy.Length-1] -bxor 1
    if($crypto::VerifyAgainst($sourceGuard,$copy,$passphrase,15000)){throw 'Actual encrypted output tamper accepted.'}
    $sourceGuard.Dispose();$sourceGuard=$null
    $second=Backup-EncryptedConfig @argsMap
    if($second.Status -cne 'PASS' -or $second.BackupRelativePath -ceq $first.BackupRelativePath -or $second.CiphertextSha256 -ceq $first.CiphertextSha256 -or
       (Get-Sha256 -Path $file) -cne $first.CiphertextSha256){throw 'Fresh encrypted backup randomized/no overwrite failed.'}
    if((Get-Sha256 -Path $configPath) -cne $configHash -or (Get-Acl -LiteralPath $configPath).Sddl -cne $configSddl -or
       [IO.File]::ReadAllText($sentinel) -cne 'synthetic protected unchanged'){throw 'Synthetic source config or protected fixture changed.'}
    if(@([IO.Directory]::EnumerateFileSystemEntries((Join-Path $backupWorkspace 'work'))).Count -ne 2){throw 'Unexpected plaintext/partial/extra backup outputs.'}
    $evidence=[ordered]@{Id='REST-03';Status='PASS';Scope='SyntheticPrivateConfigOnly';Algorithm=$first.Algorithm;Kdf=$first.Kdf;Iterations=$first.Iterations
        BackupRelativePath=$first.BackupRelativePath;CiphertextBytes=$first.CiphertextBytes;CiphertextSha256=$first.CiphertextSha256;SecondBackupRelativePath=$second.BackupRelativePath
        OutsideWindowsPartition=$true;DistinctPhysicalPartitionVerified=$true;SourceAclVerified=$first.SourceAclVerified;BackupAclVerified=$first.BackupAclVerified
        RoundTripVerified=$true;WrongPassphraseRefused=$true;TamperRefused=$true;FreshNonceSaltAndNoOverwrite=$true;SourceUnchanged=$true
        ProtectedSentinelUnchanged=$true;NoPlaintextBackupWritten=$true;SeparatePassphrase=$true;PassphrasePersisted=$false;NoRemoteUpload=$true;NoRcloneExecute=$true;RealConfigRead=$false}
    Write-Output ('ACTUAL REST-03 PASS: '+(ConvertTo-Json -InputObject $evidence -Depth 8 -Compress))
}finally{
    if($null -ne $sourceGuard){$sourceGuard.Dispose()}
    $passphrase.Dispose();$wrongPassphrase.Dispose()
    if($null -ne $base -and [IO.Directory]::Exists($base)){[IO.Directory]::Delete($base,$true)}
}
Write-Output 'PASS REST-03: actual protected encrypted synthetic backup outside Windows partition; no real account or key storage.'
