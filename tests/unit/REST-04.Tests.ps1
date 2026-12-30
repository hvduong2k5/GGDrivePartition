#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (!$IsWindows) {throw 'BLOCKED: Windows REST-04 private fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
. (Join-Path $repo 'scripts/backup-config.ps1')
function Assert-Rest04Case([bool]$Condition,[string]$Label) {if (!$Condition) {throw "REST-04 fixture failed: $Label"}}
function New-Rest04SyntheticPassphrase([char]$TestPrefix) {
    $random=[Security.Cryptography.RandomNumberGenerator]::GetBytes(40)
    $alphabet='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#%+=-_'
    $secret=[Security.SecureString]::new()
    try {
        $secret.AppendChar($TestPrefix)
        foreach ($b in $random) {$secret.AppendChar($alphabet[$b % $alphabet.Length])}
        $secret.MakeReadOnly()
        return $secret
    } finally {[Array]::Clear($random,0,$random.Length)}
}
function Assert-Rest04MemoryRefusal([byte[]]$Envelope,[Security.SecureString]$Secret) {
    $memory=[IO.MemoryStream]::new($Envelope,$false)
    $refused=$false
    try {$null=[Ggdp.Rest04.Readable]::Authenticate($memory,$Secret,15000)}catch{$refused=$true}
    finally{$memory.Dispose()}
    Assert-Rest04Case $refused 'authentication/unknown content refused without names'
}
function New-Rest04SyntheticEnvelope([string]$KnownFixture,[Security.SecureString]$Secret) {
    $payloadBytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($KnownFixture)
    $inputStream=[IO.MemoryStream]::new($payloadBytes,$false)
    try {
        $type=Get-Rest03EnvelopeType
        # Exact accepted REST-03 crypto producer, in-memory source only.
        return ,($type::Encrypt($inputStream,$Secret,15000))
    } finally {$inputStream.Dispose();[Array]::Clear($payloadBytes,0,$payloadBytes.Length)}
}
function Protect-Rest04FixtureDir([string]$Path,[Security.Principal.WindowsIdentity]$Identity) {
    $acl=[Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($Identity.User);$acl.SetAccessRuleProtection($true,$false)
    $inherit=[Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
    foreach ($who in @($Identity.User,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'))) {
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($who,[Security.AccessControl.FileSystemRights]::FullControl,$inherit,[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}
Assert-Rest04Case ($null -ne (Get-Command Test-ConfigBackupReadable -CommandType Function -ErrorAction SilentlyContinue)) 'documented backup-config facade'
$dependency=Get-Rest04AcceptedDependency
Initialize-Rest04ReadableType
$secret=New-Rest04SyntheticPassphrase -TestPrefix 'A'
$wrongSecret=New-Rest04SyntheticPassphrase -TestPrefix 'B'
$encrypted=$null;$wrongContent=$null;$tampered=$null;$truncated=$null;$header=$null;$memory=$null;$identity=$null
try {
    $fixture='[rest03-fixture]'+[char]10+'type = local'+[char]10
    [byte[]]$encrypted=New-Rest04SyntheticEnvelope -KnownFixture $fixture -Secret $secret
    Assert-Rest04Case ($encrypted.Length -eq 90 -and $encrypted.Length -eq [Text.Encoding]::UTF8.GetByteCount($fixture)+60) 'accepted REST-03 envelope length'
    $memory=[IO.MemoryStream]::new($encrypted,$false)
    try {
        Assert-Rest04Case ([string]::Equals([Ggdp.Rest04.Readable]::Authenticate($memory,$secret,15000),'rest03-fixture:',[StringComparison]::Ordinal)) 'authenticated exact local name only'
    } finally {$memory.Dispose();$memory=$null}
    Assert-Rest04MemoryRefusal -Envelope $encrypted -Secret $wrongSecret
    $tampered=[byte[]]$encrypted.Clone();$tampered[$tampered.Length-1]=$tampered[$tampered.Length-1] -bxor 1
    Assert-Rest04MemoryRefusal -Envelope $tampered -Secret $secret
    $header=[byte[]]$encrypted.Clone();$header[8]=$header[8] -bxor 1
    Assert-Rest04MemoryRefusal -Envelope $header -Secret $secret
    $truncated=[byte[]]::new($encrypted.Length-1);[Array]::Copy($encrypted,$truncated,$truncated.Length)
    Assert-Rest04MemoryRefusal -Envelope $truncated -Secret $secret
    foreach ($bad in @('[other-fixture]'+[char]10+'type = local'+[char]10,($fixture+'token = deliberately-synthetic-forbidden'+[char]10),($fixture+'[extra]'+[char]10+'type = local'+[char]10),($fixture+[char]0),$fixture.Replace('local','drive'))) {
        [byte[]]$wrongContent=New-Rest04SyntheticEnvelope -KnownFixture $bad -Secret $secret
        try {Assert-Rest04MemoryRefusal -Envelope $wrongContent -Secret $secret}
        finally {[Array]::Clear($wrongContent,0,$wrongContent.Length);$wrongContent=$null}
    }
    $unapproved=Test-ConfigBackupReadable -Path 'not-approved' -BackupWorkspaceRoot 'not-approved' -BackupLabRoot 'not-approved' -ProtectedRoots @('not-approved') -ExpectedCiphertextBytes 61 -ExpectedCiphertextSha256 ('0'*64) -Passphrase $secret
    Assert-Rest04Case ($unapproved.Status -ceq 'BLOCKED' -and $unapproved.Stage -ceq 'approval' -and !$unapproved.AuthenticationAttempted -and $unapproved.RemoteNames.Count -eq 0) 'approval before any supplied path metadata'
    Write-Output 'FIXTURE REST-04 PASS: actual REST-03 memory crypto interoperability, exact synthetic names-only, incorrect key/header/tag/truncated/unknown content refused.'
    if (!(Test-Rest04HostedScope)) {
        Write-Output 'LIVE SKIP REST-04: actual external-file proof requires separately approved exact task175 hosted Windows PR scope.'
        return
    }
    Assert-Rest04Case (!(Test-Rest03OutsideWindowsPartition -Path ([Environment]::SystemDirectory))) 'system partition refused'
    $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
    if (!(Test-Rest03OutsideWindowsPartition -Path $runnerTemp)) {
        Write-Output 'ACTUAL REST-04 BLOCKED: distinct non-Windows fixed NTFS runner temp not independently verified.'
        throw 'REST-04 actual external-volume unavailable; no format, mount, or fallback.'
    }
    $base=[IO.Directory]::CreateDirectory((Join-Path $runnerTemp ('GGDP-REST04-'+[guid]::NewGuid().ToString('N')))).FullName
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=[IO.Path]::Combine($protected,'sentinel.txt');[IO.File]::WriteAllText($sentinel,'synthetic protected unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'backup-workspace')
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    Protect-Rest04FixtureDir -Path $workspace -Identity $identity
    $work=[IO.Path]::Combine($workspace,'work')
    Protect-Rest04FixtureDir -Path $work -Identity $identity
    $relative='work/config-backup-'+[guid]::NewGuid().ToString('N')+'.ggdpcfg'
    $file=[IO.Path]::GetFullPath((Join-Path $workspace $relative))
    # The fixture is encrypted by REST-03 before this write; no plaintext
    # config file exists at any time in this REST-04 lab.
    New-Rest03EncryptedFile -Path $file -Envelope $encrypted -Identity $identity
    $expectedHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($encrypted)).ToLowerInvariant()
    $initialAcl=(Get-Acl -LiteralPath $file).Sddl
    $paramMap=@{Path=$relative;BackupWorkspaceRoot=$workspace;BackupLabRoot=$lab;ProtectedRoots=@($protected);ExpectedCiphertextBytes=[long]$encrypted.Length;ExpectedCiphertextSha256=$expectedHash;ApprovedPrivateRead=$true;TimeoutSeconds=15}
    $good=Test-ConfigBackupReadable @paramMap -Passphrase $secret
    if ($good.Status -cne 'PASS') {Write-Output ('ACTUAL REST-04 REFUSED: stage='+$good.Stage+' status='+$good.Status)}
    Assert-Rest04Case ($good.Status -ceq 'PASS' -and $good.Stage -ceq 'complete' -and $good.OutsideWindowsPartition -and $good.BackupAclVerified -and
        $good.CiphertextVerified -and $good.AuthenticationAttempted -and $good.Authenticated -and $good.RemoteNames.Count -eq 1 -and
        [string]::Equals($good.RemoteNames[0],'rest03-fixture:',[StringComparison]::Ordinal) -and $good.BackupUnchanged -and
        $good.NoPlaintextFileWritten -and $good.MemoryOnly -and $good.SeparatePassphrase -and !$good.PassphrasePersisted -and $good.NoRestore -and
        $good.NoRcloneExecute -and !$good.HumanUserPassphraseEntered -and $good.SecureTempInterpretation -ceq 'memory-only' -and $good.NoUserConfig -and $good.NoUserData -and $good.NoRemoteConnection -and $good.NoRemoteUpload -and $good.NoSecretLog -and !$good.RuntimeRemoteVerified) 'actual existing encrypted file, correct separate secret and exact local name'
    $bad=Test-ConfigBackupReadable @paramMap -Passphrase $wrongSecret
    Assert-Rest04Case ($bad.Status -ceq 'FAIL' -and $bad.Stage -ceq 'authenticate' -and $bad.CiphertextVerified -and $bad.AuthenticationAttempted -and !$bad.Authenticated -and
        $bad.RemoteNames.Count -eq 0 -and !$bad.BackupRelativePath) 'actual wrong secret rejected without names or path'
    $paramMap.ExpectedCiphertextSha256='0'*64
    $badHash=Test-ConfigBackupReadable @paramMap -Passphrase $secret
    Assert-Rest04Case ($badHash.Status -ceq 'BLOCKED' -and $badHash.Stage -ceq 'ciphertext' -and !$badHash.AuthenticationAttempted -and $badHash.RemoteNames.Count -eq 0) 'ciphertext pin mismatch pre-authentication'
    $paramMap.ExpectedCiphertextSha256=$expectedHash
    $paramMap.Path='work/../config-backup-'+[guid]::NewGuid().ToString('N')+'.ggdpcfg'
    $denied=Test-ConfigBackupReadable @paramMap -Passphrase $secret
    Assert-Rest04Case ($denied.Status -ceq 'BLOCKED' -and $denied.Stage -ceq 'scope' -and !$denied.AuthenticationAttempted) 'relative escape denied before path metadata'
    Assert-Rest04Case ([string]::Equals((Get-Sha256 -Path $file),$expectedHash,[StringComparison]::Ordinal) -and
        [string]::Equals((Get-Acl -LiteralPath $file).Sddl,$initialAcl,[StringComparison]::Ordinal) -and [IO.File]::ReadAllText($sentinel) -ceq 'synthetic protected unchanged' -and
        @([IO.Directory]::EnumerateFileSystemEntries($work)).Count -eq 1 -and [IO.FileInfo]::new($file).Length -eq $good.CiphertextBytes) 'preexisting encrypted file, ACL, sentinel and directory unchanged; no extra/plaintext backup'
    $evidence=[ordered]@{Id='REST-04';Status='PASS';Scope='SyntheticPrivateEncryptedConfigOnly';Dependency=$dependency
        Format=$good.Format;Algorithm=$good.Algorithm;Kdf=$good.Kdf;Iterations=$good.Iterations;BackupRelativePath=$good.BackupRelativePath;CiphertextBytes=$good.CiphertextBytes;CiphertextSha256=$good.CiphertextSha256
        OutsideWindowsPartition=$good.OutsideWindowsPartition;BackupAclVerified=$good.BackupAclVerified;CiphertextVerified=$good.CiphertextVerified
        CorrectSeparatePassphraseAuthenticated=$good.Authenticated;RemoteNames=$good.RemoteNames;NamesOnly=$good.NamesOnly;WrongPassphraseRefused=$true
        BadIdentityRefused=$true;UnsafePathRefused=$true;AuthenticatedTamperRefused=$true;UnexpectedDecryptedContentRefused=$true
        BackupUnchanged=$good.BackupUnchanged;ProtectedSentinelUnchanged=$true;NoPlaintextFileWritten=$good.NoPlaintextFileWritten
        MemoryOnly=$good.MemoryOnly;SecureTempInterpretation=$good.SecureTempInterpretation;HumanUserPassphraseEntered=$good.HumanUserPassphraseEntered;CallerSuppliedSyntheticPassphrase=$true;SeparatePassphrase=$good.SeparatePassphrase;PassphrasePersisted=$good.PassphrasePersisted;NoRestore=$good.NoRestore;NoRcloneExecute=$good.NoRcloneExecute
        NoUserConfig=$good.NoUserConfig;NoUserData=$good.NoUserData;NoRemoteConnection=$good.NoRemoteConnection;NoRemoteUpload=$good.NoRemoteUpload;NoSecretLog=$good.NoSecretLog;RuntimeRemoteVerified=$good.RuntimeRemoteVerified}
    Write-Output ('ACTUAL REST-04 PASS: '+(ConvertTo-Json -InputObject $evidence -Depth 8 -Compress))
} finally {
    if ($null -ne $memory) {$memory.Dispose()}
    if ($null -ne $identity) {$identity.Dispose()}
    $secret.Dispose();$wrongSecret.Dispose()
    foreach ($buffer in @($encrypted,$tampered,$header,$truncated,$wrongContent)) {if ($null -ne $buffer) {[Array]::Clear($buffer,0,$buffer.Length)}}
    # Fresh separately marked scope lives only on ephemeral hosted runner.
    # No recursive deletion or cleanup from a caller-supplied path.
}
Write-Output 'PASS REST-04: actual private external encrypted synthetic fixture authenticated in memory; no real config, plaintext on disk, remote or restore.'
