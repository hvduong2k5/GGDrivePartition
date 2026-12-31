#requires -Version 7.2
# REST-05 actual local synthetic fixture only; no public input config/backup path or passphrase.
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-10.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-08.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-14.ps1')
. (Join-Path $PSScriptRoot '../mnt/MNT-08.ps1')
. (Join-Path $PSScriptRoot 'REST-03.ps1')
. (Join-Path $PSScriptRoot 'REST-04.ps1')
. (Join-Path $PSScriptRoot 'REST-05.Synthetic.ps1')
$script:Rest05RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Rest05ApprovedSyntheticLab {
    $eq=[StringComparison]::Ordinal
    return ($IsWindows -and [string]::Equals($env:GITHUB_ACTIONS,'true',$eq) -and [string]::Equals($env:GITHUB_EVENT_NAME,'pull_request',$eq) -and
        [string]::Equals($env:GITHUB_REPOSITORY,'hvduong2k5/GGDrivePartition',$eq) -and [string]::Equals($env:GITHUB_BASE_REF,'main',$eq) -and
        [string]::Equals($env:RUNNER_ENVIRONMENT,'github-hosted',$eq) -and [string]::Equals($env:RUNNER_OS,'Windows',$eq) -and
        [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq [Runtime.InteropServices.Architecture]::X64 -and
        $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-177(?:-|\z)')
}
function Assert-Rest05HistoricalSyntheticDependencies {
    # #175 remained OPEN; these pins attest only the merged synthetic memory proof.
    # They must NEVER be treated as an accepted REST-04 issue closure.
    $null=Get-Rest04AcceptedDependency
    $repo=Resolve-Build01Root -Root $script:Rest05RepositoryRoot
    $pins=@(
        @{Kind='REST-04-partial-report';Path='reports/rest/REST-04.json';Blob='b8239c955d781c8690a0f88c076c99f3b60fcefa';Sha256='41b772d76420e0c25be5d1afe3cbcdd39b5f4652c295aca66d507f1e1bea4c78';Bytes=5198;LF=91},
        @{Kind='REST-04-partial-source';Path='scripts/components/rest/REST-04.ps1';Blob='d99248103126b79885c655e0f93eac9299bd9875';Sha256='764a17d27100dc21cd6a2e9efbef34807f4ee9b6ae8ec5a4821904285940b0dc';Bytes=20473;LF=276},
        @{Kind='REST-04-partial-test';Path='tests/unit/REST-04.Tests.ps1';Blob='335a6ecda21d4e1bd6a722b0d05f218db0cff2b3';Sha256='0856cf46b3c9e883320dfac7748ec6b3683b194ec5d6f6cc0e4dc3025140d6f3';Bytes=12605;LF=142}
    )
    $canonical=Read-Rest04TrackedPin -Root $repo -Pin $pins[0]
    $report=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($canonical)) -Depth 40 -AsHashtable
    $p=$report.actualVerifiedMetadata;$eq=[StringComparison]::Ordinal
    if(-not [string]::Equals($report.id,'REST-04',$eq) -or $report.issue -ne 175 -or -not [string]::Equals($report.status,'PASS',$eq) -or
       -not [string]::Equals($report.tested_head,'9fb233e782501fd5895a330a62cdb2bea5aeb2de',$eq) -or
       -not [string]::Equals($p.Scope,'SyntheticPrivateEncryptedConfigOnly',$eq) -or
       -not [string]::Equals($p.Format,'GGDPCFG1',$eq) -or $p.Iterations -ne 600000 -or $p.CiphertextBytes -ne 90 -or
       -not [string]::Equals($p.SecureTempInterpretation,'memory-only',$eq) -or $p.RemoteNames.Count -ne 1 -or
       -not [string]::Equals($p.RemoteNames[0],'rest03-fixture:',$eq)){throw 'Exact partial historical proof differs.'}
    foreach($flag in @('OutsideWindowsPartition','BackupAclVerified','CiphertextVerified','CorrectSeparatePassphraseAuthenticated','NamesOnly','WrongPassphraseRefused','AuthenticatedTamperRefused','UnexpectedDecryptedContentRefused','BackupUnchanged','ProtectedSentinelUnchanged','NoPlaintextFileWritten','MemoryOnly','CallerSuppliedSyntheticPassphrase','SeparatePassphrase','NoRestore','NoRcloneExecute','NoUserConfig','NoUserData','NoRemoteConnection','NoRemoteUpload','NoSecretLog')){
        if($p[$flag] -isnot [bool] -or -not $p[$flag]){throw 'Historical synthetic safety flag absent.'}
    }
    foreach($flag in @('HumanUserPassphraseEntered','PassphrasePersisted','RuntimeRemoteVerified')){
        if($p[$flag] -isnot [bool] -or $p[$flag]){throw 'Historical limitation changed.'}
    }
    if($report.limitations.humanUserPassphraseEntered -isnot [bool] -or $report.limitations.humanUserPassphraseEntered -or
       $report.limitations.actualRcloneRemoteRuntimeVerified -isnot [bool] -or $report.limitations.actualRcloneRemoteRuntimeVerified){throw 'Historical limitation absent.'}
    foreach($pin in $pins[1..2]){
        if(-not [string]::Equals($report.tested_blob_shas[$pin.Path],$pin.Blob,$eq)){throw 'Historical source identity differs.'}
        $null=Read-Rest04TrackedPin -Root $repo -Pin $pin
    }
}
function Restore-ConfigToTestProfile {
    [CmdletBinding()]
    param([switch]$ApprovedSyntheticRestore)
    $r=[ordered]@{Id='REST-05';Status='BLOCKED';ActualAcceptance='BLOCKED';SyntheticFunctionalProof='BLOCKED';Stage='approval';
        HistoricalPartialProofVerified=$false;DependencyIssue175Accepted=$false;OutsideWindowsPartition=$false
        AuthenticatedKnownSynthetic=$false;RestoredExactSynthetic=$false;RestoredConfigAclVerified=$false;FreshPrivateRootVerified=$false;EmptyNewCache=$false
        BackupUnchanged=$false;PriorSyntheticCacheUnchanged=$false;ProtectedSentinelUnchanged=$false
        WrongPassphraseRefusedBeforeOutput=$false;TamperedEnvelopeRefusedBeforeOutput=$false;OtherAuthenticatedSyntheticAliasRefusedBeforeOutput=$false
        ActualSyntheticRestoreVerified=$false;ActualUserRestoreVerified=$false;ActualHumanPassphraseEntered=$false;ActualRcloneRuntimeVerified=$false
        NoExternalInput=$true;NoSourceConfigRead=$true;NoOverwrite=$true;NoDeletion=$true;NoRealConfig=$true;NoRemote=$true;NoRcloneExecute=$true
        NoMount=$true;NoSecretLog=$true;PassphrasePersisted=$false;PrivateSyntheticFixtureRetained=$false}
    if(-not $ApprovedSyntheticRestore -or -not (Test-Rest05ApprovedSyntheticLab)){return [pscustomobject]$r}
    function New-Rest05PrivateDirectorySecurity {
        param([Security.Principal.WindowsIdentity]$Identity)
        $acl=[Security.AccessControl.DirectorySecurity]::new()
        $acl.SetOwner($Identity.User);$acl.SetAccessRuleProtection($true,$false)
        $inherit=[Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
        foreach($who in @($Identity.User,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'))){
            $rule=[Security.AccessControl.FileSystemAccessRule]::new($who,[Security.AccessControl.FileSystemRights]::FullControl,$inherit,[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
            $acl.AddAccessRule($rule)
        }
        return $acl
    }
    function Assert-Rest05StrictDirectory {
        param([string]$Path,[Security.Principal.WindowsIdentity]$Identity,[int]$TimeoutSeconds)
        $reader=Get-Mnt08AclReader
        $raw=$reader::ReadBounded($Path,$true,$TimeoutSeconds*1000)
        $descriptor=[Security.AccessControl.RawSecurityDescriptor]::new($raw,0)
        $sid=$Identity.User.Value;$groups=@($sid)+@($Identity.Groups|ForEach-Object Value)
        # Require both directory mutation/traverse rights policy AND no
        # unapproved effective read grant. The latter uses strict file bit
        # masks (read-data/list-directory share the same Windows bit).
        $dir=Get-Mnt08AclDecision -Descriptor $descriptor -CurrentSid $sid -TokenSids $groups -Directory $true
        $strict=Get-Mnt08AclDecision -Descriptor $descriptor -CurrentSid $sid -TokenSids $groups -Directory $false
        if(-not $dir.Allowed -or -not $strict.Allowed){throw 'Strict private restore directory ACL required.'}
    }
    function Protect-Rest05NewEmptyDirectory {
        param([string]$Path,[string]$NewWorkspace,[Security.Principal.WindowsIdentity]$Identity,[int]$TimeoutSeconds)
        # Only the exact just-created config/work skeleton under the UUID root.
        # No existing stage or foreign ACL change; empty before owning adjustment.
        $name=[IO.Path]::GetFileName($Path)
        if((-not [string]::Equals($name,'config',[StringComparison]::Ordinal) -and -not [string]::Equals($name,'work',[StringComparison]::Ordinal)) -or
           -not [string]::Equals([IO.Path]::GetDirectoryName($Path),$NewWorkspace,[StringComparison]::Ordinal) -or
           -not (Test-PathWithinWorkspace -Path $Path -WorkspaceRoot $NewWorkspace) -or -not (Test-GgdpWorkspaceDirectory -Path $Path)){
            throw 'Exact new restore skeleton required.'
        }
        $entries=[IO.Directory]::EnumerateFileSystemEntries($Path).GetEnumerator()
        try{if($entries.MoveNext()){throw 'New restore skeleton unexpectedly nonempty.'}}finally{$entries.Dispose()}
        [IO.FileSystemAclExtensions]::SetAccessControl([IO.DirectoryInfo]::new($Path),(New-Rest05PrivateDirectorySecurity -Identity $Identity))
        Assert-Rest05StrictDirectory -Path $Path -Identity $Identity -TimeoutSeconds $TimeoutSeconds
    }
    function Open-Rest05NewSyntheticFile {
        param([string]$Path,[Security.Principal.WindowsIdentity]$Identity)
        $security=[Security.AccessControl.FileSecurity]::new()
        $security.SetOwner($Identity.User);$security.SetAccessRuleProtection($true,$false)
        foreach($who in @($Identity.User,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'))){
            $rule=[Security.AccessControl.FileSystemAccessRule]::new($who,[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow)
            $security.AddAccessRule($rule)
        }
        # Restrictive DACL applied on CreateNew, before any authenticated
        # synthetic plaintext; no replacement or ACL change of an existing file.
        return ,([IO.FileSystemAclExtensions]::Create([IO.FileInfo]::new($Path),[IO.FileMode]::CreateNew,([Security.AccessControl.FileSystemRights]::Write -bor [Security.AccessControl.FileSystemRights]::ReadAttributes),[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough,$security))
    }

    $overall=[Diagnostics.Stopwatch]::StartNew()
    function Assert-Rest05FixtureDeadline {if($overall.Elapsed.TotalSeconds -ge 100){throw 'Fixture budget expired.'}}
    $identity=$null;$secret=$null;$wrong=$null;$cipherGuard=$null;$scope=$null;$mem=$null;$scratch=$null
    [byte[]]$known=$null;[byte[]]$other=$null;[byte[]]$encrypted=$null;[byte[]]$foreign=$null;[byte[]]$tampered=$null;[byte[]]$before=$null;[byte[]]$after=$null;[byte[]]$random=$null
    try{
        $eq=[StringComparison]::Ordinal
        Assert-Rest05FixtureDeadline
        $r.Stage='historical proof'
        Assert-Rest05HistoricalSyntheticDependencies
        $r.HistoricalPartialProofVerified=$true
        Assert-Rest05FixtureDeadline
        $r.Stage='partition'
        $temp=Resolve-Build01Root -Root $env:RUNNER_TEMP
        if(-not [string]::Equals($temp,$env:RUNNER_TEMP,$eq) -or
           (Test-GgdpIsolationOverlap -First $temp -Second $script:Rest05RepositoryRoot) -or
           -not (Test-GgdpIsolationDirectoryChain -Path $temp) -or
           -not (Test-Rest03OutsideWindowsPartition -Path $temp -TimeoutSeconds 15)){throw 'Verified distinct fixed NTFS hosted partition required.'}
        $r.OutsideWindowsPartition=$true
        Assert-Rest05FixtureDeadline
        $r.Stage='generate invented fixture'
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        # No user input or key persistence. Separate new random synthetic secrets, guaranteed distinct prefixes.
        $secret=[Security.SecureString]::new();$wrong=[Security.SecureString]::new()
        foreach($pair in @(@($secret,'A'),@($wrong,'B'))){
            $pair[0].AppendChar([char]$pair[1]);$random=[Security.Cryptography.RandomNumberGenerator]::GetBytes(40)
            $alphabet='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#%+=-_'
            foreach($b in $random){$pair[0].AppendChar($alphabet[$b % $alphabet.Length])}
            $pair[0].MakeReadOnly();[Array]::Clear($random,0,$random.Length);$random=$null
        }
        $known=[Text.UTF8Encoding]::new($false,$true).GetBytes('[rest03-fixture]'+[char]10+'type = local'+[char]10)
        $other=[Text.UTF8Encoding]::new($false,$true).GetBytes('[rest03-otherxx]'+[char]10+'type = local'+[char]10)
        if($known.Length -ne 30 -or $other.Length -ne 30){throw 'Exact invented payload size.'}
        $envelope=Get-Rest03EnvelopeType
        $mem=[IO.MemoryStream]::new($known,$false);$encrypted=$envelope::Encrypt($mem,$secret,15000);$mem.Dispose();$mem=$null
        $mem=[IO.MemoryStream]::new($other,$false);$foreign=$envelope::Encrypt($mem,$secret,15000);$mem.Dispose();$mem=$null
        if($encrypted.Length -ne 90 -or $foreign.Length -ne 90){throw 'Expected synthetic envelope.'}
        $tampered=[byte[]]$encrypted.Clone();$tampered[89]=$tampered[89] -bxor 1
        Initialize-Rest04ReadableType
        $native=Get-Rest05SyntheticRestoreType
        Assert-Rest05FixtureDeadline
        $r.Stage='private owned fixture'
        # Native capability chooses the UUID and guards every owned directory itself.
        $scope=$native::CreateOwnedScope()
        $base=$scope.BasePath
        if(-not (Test-PathWithinWorkspace -Path $base -WorkspaceRoot $temp)){throw 'Synthetic base escaped.'}
        $r.PrivateSyntheticFixtureRetained=$true
        Assert-Rest05StrictDirectory -Path $base -Identity $identity -TimeoutSeconds 15
        $backupLab=[IO.Path]::Combine($base,'backup-lab');$restoreLab=[IO.Path]::Combine($base,'restore-lab')
        $protected=[IO.Path]::Combine($base,'protected');$priorCache=[IO.Path]::Combine($base,'prior-synthetic-cache')
        foreach($row in @(@('BackupLab',$backupLab),@('RestoreLab',$restoreLab),@('Protected',$protected),@('PriorCache',$priorCache))){
            $dir=$scope.CreateChild($row[0])
            if(-not [string]::Equals($dir,$row[1],$eq)){throw 'Native owned directory differs.'}
            Assert-Rest05StrictDirectory -Path $dir -Identity $identity -TimeoutSeconds 15
        }
        $sentinel=[IO.Path]::Combine($protected,'sentinel.txt');$prior=[IO.Path]::Combine($priorCache,'old.txt')
        foreach($entry in @(@($sentinel,'protected synthetic unchanged'),@($prior,'prior synthetic cache unchanged'))){
            $scratch=Open-Rest05NewSyntheticFile -Path $entry[0] -Identity $identity
            try{$marker=[Text.Encoding]::UTF8.GetBytes($entry[1]);$scratch.Write($marker,0,$marker.Length);$scratch.Flush($true)}
            finally{$scratch.Dispose();$scratch=$null}
            Assert-Rest03BackupAcl -Path $entry[0] -Directory $false -Identity $identity -TimeoutSeconds 15
        }
        $workspace=$scope.CreateChild('BackupWorkspace')
        if(-not [string]::Equals($workspace,$scope.BackupWorkspacePath,$eq) -or -not [string]::Equals($workspace,[IO.Path]::Combine($backupLab,'workspace'),$eq)){throw 'Native backup workspace differs.'}
        $created=New-Workspace -Root $workspace
        if(-not [string]::Equals($created,$workspace,$eq)){throw 'Fresh workspace mismatch.'}
        $null=Resolve-Build08Scope -WorkspaceRoot $workspace -LabRoot $backupLab -ProtectedRoots @($protected,$priorCache)
        $work=Resolve-Patch02ExactChild -Parent $workspace -Name 'work' -Directory $true
        Protect-Rest05NewEmptyDirectory -Path $work -NewWorkspace $workspace -Identity $identity -TimeoutSeconds 15
        Assert-Rest03BackupAcl -Path $workspace -Directory $true -Identity $identity -TimeoutSeconds 15
        Assert-Rest03BackupAcl -Path $work -Directory $true -Identity $identity -TimeoutSeconds 15
        $cipherPath=$scope.CipherPath
        if(-not [string]::Equals([IO.Path]::GetDirectoryName($cipherPath),$work,$eq) -or [IO.Path]::GetFileName($cipherPath) -cnotmatch '\Aconfig-backup-[0-9a-f]{32}\.ggdpcfg\z'){throw 'Native ciphertext path differs.'}
        New-Rest03EncryptedFile -Path $cipherPath -Envelope $encrypted -Identity $identity
        $cipherName=[IO.Path]::GetFileName($cipherPath)
        if(-not [string]::Equals((Resolve-Patch02ExactChild -Parent $work -Name $cipherName -Directory $false),$cipherPath,$eq)){throw 'Cipher path differs.'}
        Assert-Rest03BackupAcl -Path $cipherPath -Directory $false -Identity $identity -TimeoutSeconds 15
        $cipherGuard=Open-Build14ArtifactGuard -Path $cipherPath
        $before=$envelope::ReadCiphertext($cipherGuard,90,15000)
        if(-not $envelope::CipherEquals($encrypted,$before)){throw 'Fresh ciphertext mismatch.'}
        Assert-Rest05FixtureDeadline
        $r.Stage='refusals before restore output'
        # Negative checks use only internally generated ciphertexts and secrets; no caller data.
        $refused=$false
        try{$null=[Ggdp.Rest04.Readable]::Authenticate($cipherGuard,$wrong,15000)}catch{$refused=$true}
        if(-not $refused){throw 'Wrong synthetic key accepted.'}
        $r.WrongPassphraseRefusedBeforeOutput=$true
        foreach($row in @(@($tampered,'tamper'),@($foreign,'foreign'))){
            $scratch=[IO.MemoryStream]::new([byte[]]$row[0],$false);$refused=$false
            try{$null=[Ggdp.Rest04.Readable]::Authenticate($scratch,$secret,15000)}catch{$refused=$true}
            finally{$scratch.Dispose();$scratch=$null}
            if(-not $refused){throw 'Invented negative payload accepted.'}
            if([string]::Equals($row[1],'tamper',$eq)){$r.TamperedEnvelopeRefusedBeforeOutput=$true}
            else{$r.OtherAuthenticatedSyntheticAliasRefusedBeforeOutput=$true}
        }
        if(@([IO.Directory]::EnumerateFileSystemEntries($restoreLab)).Count -ne 0){throw 'Restore scope not empty after refusals.'}
        $cipherGuard.Position=0
        if(-not [string]::Equals([Ggdp.Rest04.Readable]::Authenticate($cipherGuard,$secret,15000),'rest03-fixture:',$eq)){throw 'Known synthetic authentication refused.'}
        $r.AuthenticatedKnownSynthetic=$true
        Assert-Rest05FixtureDeadline
        $r.Stage='new private restore'
        $newRoot=$scope.CreateChild('RestoreWorkspace')
        if(-not [string]::Equals($newRoot,$scope.RestoreWorkspacePath,$eq) -or -not (Test-PathWithinWorkspace -Path $newRoot -WorkspaceRoot $restoreLab)){throw 'Restore scope escaped.'}
        $created=New-Workspace -Root $newRoot
        if(-not [string]::Equals($created,$newRoot,$eq)){throw 'Restore workspace changed.'}
        $null=Resolve-Build08Scope -WorkspaceRoot $newRoot -LabRoot $restoreLab -ProtectedRoots @($protected,$priorCache,$backupLab)
        $config=Resolve-Patch02ExactChild -Parent $newRoot -Name 'config' -Directory $true
        $cacheParent=Resolve-Patch02ExactChild -Parent $newRoot -Name 'work' -Directory $true
        foreach($dir in @($config,$cacheParent)){Protect-Rest05NewEmptyDirectory -Path $dir -NewWorkspace $newRoot -Identity $identity -TimeoutSeconds 15}
        $cache=$scope.CreateChild('Cache')
        if(-not [string]::Equals($cache,[IO.Path]::Combine($cacheParent,'rest05-cache'),$eq) -or -not [string]::Equals($cache,$scope.CachePath,$eq)){throw 'Native cache path differs.'}
        Assert-Rest05StrictDirectory -Path $cache -Identity $identity -TimeoutSeconds 15
        $target=$scope.TargetPath
        if(-not [string]::Equals($target,[IO.Path]::Combine($config,'restored-fixture.conf'),$eq) -or -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $newRoot)){throw 'Restore target escaped.'}
        $r.FreshPrivateRootVerified=$true
        # No caller stream/path/descriptor crosses native restore boundary; outer source read lock remains held.
        $scope.RestoreVerified($secret,15000)
        if(-not [string]::Equals((Resolve-Patch02ExactChild -Parent $config -Name 'restored-fixture.conf' -Directory $false),$target,$eq)){throw 'Restored path differs.'}
        if(-not $scope.VerifyOwnOutput(15000)){throw 'Restored invented payload differs.'}
        $r.RestoredExactSynthetic=$true
        Assert-Rest03BackupAcl -Path $target -Directory $false -Identity $identity -TimeoutSeconds 15
        $r.RestoredConfigAclVerified=$true
        Assert-Rest05FixtureDeadline
        $r.Stage='postcheck'
        if(@([IO.Directory]::EnumerateFileSystemEntries($cache)).Count -ne 0 -or
           @([IO.Directory]::EnumerateFileSystemEntries($restoreLab)).Count -ne 1 -or
           @([IO.Directory]::EnumerateFileSystemEntries($work)).Count -ne 1){throw 'Unexpected fixture entries.'}
        $r.EmptyNewCache=$true
        $after=$envelope::ReadCiphertext($cipherGuard,90,15000)
        if(-not $envelope::CipherEquals($before,$after) -or -not $envelope::CipherEquals($encrypted,$after)){throw 'Original ciphertext changed.'}
        Assert-Rest03BackupAcl -Path $cipherPath -Directory $false -Identity $identity -TimeoutSeconds 15
        if(-not (Test-Rest03OutsideWindowsPartition -Path $workspace -TimeoutSeconds 15)){throw 'Partition proof changed.'}
        $r.BackupUnchanged=$true
        $reader=Get-Patch02ReaderType
        foreach($entry in @(@($sentinel,'protected synthetic unchanged'),@($prior,'prior synthetic cache unchanged'))){
            $marker=$reader::ReadBounded($entry[0],128,5000)
            if(-not [string]::Equals([Text.UTF8Encoding]::new($false,$true).GetString($marker),$entry[1],$eq)){throw 'Prior owned fixture changed.'}
            Assert-Rest03BackupAcl -Path $entry[0] -Directory $false -Identity $identity -TimeoutSeconds 15
        }
        $r.PriorSyntheticCacheUnchanged=$true;$r.ProtectedSentinelUnchanged=$true
        Assert-Rest05FixtureDeadline
        $r.ActualSyntheticRestoreVerified=$true;$r.SyntheticFunctionalProof='PASS';$r.Stage='complete'
    }catch{
        # No exception, path, passphrase, plaintext, or ciphertext logging. Leave owned fixture on disposable runner.
        $r.SyntheticFunctionalProof='BLOCKED';$r.ActualSyntheticRestoreVerified=$false
    }finally{
        foreach($stream in @($cipherGuard,$mem,$scratch,$scope)){if($null -ne $stream){$stream.Dispose()}}
        foreach($value in @($secret,$wrong,$identity)){if($null -ne $value){$value.Dispose()}}
        foreach($value in @($known,$other,$encrypted,$foreign,$tampered,$before,$after,$random)){if($null -ne $value){[Array]::Clear($value,0,$value.Length)}}
    }
    return [pscustomobject]$r
}
