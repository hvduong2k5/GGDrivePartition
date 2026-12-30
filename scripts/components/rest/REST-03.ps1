#requires -Version 7.2
. (Join-Path $PSScriptRoot '../env/ENV-10.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-08.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-14.ps1')
. (Join-Path $PSScriptRoot '../mnt/MNT-02.ps1')
. (Join-Path $PSScriptRoot '../mnt/MNT-03.ps1')
. (Join-Path $PSScriptRoot '../mnt/MNT-04.ps1')
. (Join-Path $PSScriptRoot '../mnt/MNT-08.ps1')
. (Join-Path $PSScriptRoot '../auth/AUTH-01.ps1')
$script:Rest03RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
. (Join-Path $PSScriptRoot 'REST-03.Dependencies.ps1')
function Get-Rest03PartitionIdentity {
    param([string]$Letter,[ValidateRange(1,15)][int]$TimeoutSeconds=5)
    if($Letter -cnotmatch '\A[A-Z]:\z' -or -not (Test-GgdpWorkspaceLocalVolume -Letter $Letter -TimeoutSeconds $TimeoutSeconds)){
        throw 'Verified local physical partition required.'
    }
    $disk=@(Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$Letter'" -Property DeviceID,DriveType,ProviderName -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
    if($disk.Count -ne 1 -or $disk[0].DeviceID -cne $Letter -or $disk[0].DriveType -ne 3 -or $disk[0].ProviderName){throw 'Exact fixed logical disk identity unavailable.'}
    $partition=@(Get-CimAssociatedInstance -InputObject $disk[0] -Association Win32_LogicalDiskToPartition -ResultClassName Win32_DiskPartition -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
    if($partition.Count -ne 1 -or $null -eq $partition[0].DiskIndex -or $null -eq $partition[0].Index -or
       [long]$partition[0].DiskIndex -lt 0 -or [long]$partition[0].Index -lt 0){throw 'Unambiguous Windows disk-partition association required.'}
    return [pscustomobject]@{Disk=[long]$partition[0].DiskIndex;Partition=[long]$partition[0].Index}
}
function Test-Rest03OutsideWindowsPartition {
    param([string]$Path,[ValidateRange(1,15)][int]$TimeoutSeconds=5)
    if(-not $IsWindows -or $Path -cnotmatch '\A[A-Za-z]:\\'){return $false}
    try{
        $systemLetter=[IO.Path]::GetPathRoot([Environment]::SystemDirectory).Substring(0,2).ToUpperInvariant()
        $os=@(Get-CimInstance -ClassName Win32_OperatingSystem -Property SystemDrive -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
        if($os.Count -ne 1 -or $os[0].SystemDrive -cne $systemLetter){return $false}
        $destinationLetter=$Path.Substring(0,2).ToUpperInvariant()
        if($destinationLetter -ceq $systemLetter){return $false}
        $sys=Get-Rest03PartitionIdentity -Letter $systemLetter -TimeoutSeconds $TimeoutSeconds
        $dst=Get-Rest03PartitionIdentity -Letter $destinationLetter -TimeoutSeconds $TimeoutSeconds
        if(([IO.DriveInfo]::new($destinationLetter)).DriveFormat -cne 'NTFS'){return $false}
        return ($sys.Disk -ne $dst.Disk -or $sys.Partition -ne $dst.Partition)
    }catch{return $false}
}
function Get-Rest03EnvelopeType {
    if(-not ('Ggdp.Rest03.Envelope' -as [type])){
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Diagnostics;
using System.Text;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using System.Buffers.Binary;
#pragma warning disable SYSLIB0053
namespace Ggdp.Rest03 {
    public static class Envelope {
        private const int Iterations=600000, Header=44, Tag=16, Cap=1024*1024;
        private static readonly byte[] Magic=Encoding.ASCII.GetBytes("GGDPCFG1");
        private static void Clear(byte[] data){if(data!=null)CryptographicOperations.ZeroMemory(data);}
        private static byte[] Derive(SecureString passphrase,byte[] salt) {
            if(passphrase==null||passphrase.Length<20||passphrase.Length>256)
                throw new ArgumentException("Separate strong passphrase required.");
            IntPtr pointer=IntPtr.Zero;char[] chars=null;byte[] bytes=null;
            try {
                pointer=Marshal.SecureStringToGlobalAllocUnicode(passphrase);
                chars=new char[passphrase.Length];Marshal.Copy(pointer,chars,0,chars.Length);
                bytes=new UTF8Encoding(false,true).GetBytes(chars);
                return Rfc2898DeriveBytes.Pbkdf2(bytes,salt,Iterations,HashAlgorithmName.SHA256,32);
            }finally{
                Clear(bytes);if(chars!=null)Array.Clear(chars,0,chars.Length);
                if(pointer!=IntPtr.Zero)Marshal.ZeroFreeGlobalAllocUnicode(pointer);
            }
        }
        private static byte[] ReadPlain(Stream stream,Stopwatch timer,int ms) {
            long length=stream.Length;
            if(length<1||length>Cap)throw new IOException("Source size outside exact bound.");
            byte[] plain=new byte[(int)length];stream.Position=0;int pos=0;
            try {
                while(pos<plain.Length){
                    if(timer.ElapsedMilliseconds>=ms)throw new TimeoutException("Backup deadline.");
                    int n=stream.Read(plain,pos,Math.Min(65536,plain.Length-pos));
                    if(n<=0)throw new IOException("Source changed.");
                    pos+=n;
                }
                if(stream.ReadByte()!=-1||stream.Length!=length||timer.ElapsedMilliseconds>=ms)
                    throw new IOException("Source length or deadline changed.");
                return plain;
            }catch{Clear(plain);throw;}
        }
        private static byte[] Decode(byte[] envelope,SecureString passphrase) {
            if(envelope==null||envelope.Length<Header+Tag+1||envelope.Length>Header+Tag+Cap||
               !envelope.AsSpan(0,8).SequenceEqual(Magic)||
               BinaryPrimitives.ReadInt32LittleEndian(envelope.AsSpan(8,4))!=Iterations)
                throw new CryptographicException("Invalid backup format.");
            int plainSize=BinaryPrimitives.ReadInt32LittleEndian(envelope.AsSpan(12,4));
            if(plainSize<1||plainSize>Cap||envelope.Length!=Header+Tag+plainSize)
                throw new CryptographicException("Invalid backup length.");
            byte[] salt=envelope.AsSpan(16,16).ToArray(),key=null,decoded=new byte[plainSize];
            try{
                key=Derive(passphrase,salt);
                using(var cipher=new AesGcm(key)){
                    cipher.Decrypt(envelope.AsSpan(32,12),envelope.AsSpan(Header,plainSize),
                        envelope.AsSpan(Header+plainSize,Tag),decoded,envelope.AsSpan(0,Header));
                }
                return decoded;
            }catch{Clear(decoded);throw;}finally{Clear(key);}
        }
        public static byte[] Encrypt(Stream source,SecureString passphrase,int ms) {
            var timer=Stopwatch.StartNew();byte[] plain=null,key=null,decoded=null;
            try {
                plain=ReadPlain(source,timer,ms);
                byte[] envelope=new byte[Header+plain.Length+Tag];
                Magic.CopyTo(envelope,0);
                BinaryPrimitives.WriteInt32LittleEndian(envelope.AsSpan(8,4),Iterations);
                BinaryPrimitives.WriteInt32LittleEndian(envelope.AsSpan(12,4),plain.Length);
                RandomNumberGenerator.Fill(envelope.AsSpan(16,16));
                RandomNumberGenerator.Fill(envelope.AsSpan(32,12));
                key=Derive(passphrase,envelope.AsSpan(16,16).ToArray());
                using(var cipher=new AesGcm(key)){
                    cipher.Encrypt(envelope.AsSpan(32,12),plain,envelope.AsSpan(Header,plain.Length),
                        envelope.AsSpan(Header+plain.Length,Tag),envelope.AsSpan(0,Header));
                }
                decoded=Decode(envelope,passphrase);
                if(!CryptographicOperations.FixedTimeEquals(plain,decoded)||timer.ElapsedMilliseconds>=ms)
                    throw new CryptographicException("Backup round trip or deadline failed.");
                return envelope; // ciphertext only crosses managed caller boundary.
            }finally{Clear(plain);Clear(key);Clear(decoded);}
        }
        public static byte[] ReadCiphertext(Stream stream,int length,int ms) {
            if(length<Header+Tag+1||length>Header+Tag+Cap||stream.Length!=length)throw new IOException("Ciphertext size bound.");
            var timer=Stopwatch.StartNew();byte[] bytes=new byte[length];stream.Position=0;int pos=0;
            while(pos<length){
                if(timer.ElapsedMilliseconds>=ms)throw new TimeoutException("Ciphertext read deadline.");
                int n=stream.Read(bytes,pos,Math.Min(65536,length-pos));if(n<=0)throw new IOException("Short ciphertext read.");pos+=n;
            }
            if(stream.ReadByte()!=-1||stream.Length!=length||timer.ElapsedMilliseconds>=ms)throw new IOException("Ciphertext length/deadline changed.");
            return bytes;
        }
        public static bool CipherEquals(byte[] a,byte[] b) { return a!=null&&b!=null&&CryptographicOperations.FixedTimeEquals(a,b); }
        public static bool VerifyAgainst(Stream source,byte[] envelope,SecureString passphrase,int ms) {
            var timer=Stopwatch.StartNew();byte[] actual=null,decoded=null;
            try{
                decoded=Decode(envelope,passphrase);actual=ReadPlain(source,timer,ms);
                return CryptographicOperations.FixedTimeEquals(actual,decoded)&&timer.ElapsedMilliseconds<ms;
            }catch{return false;}finally{Clear(actual);Clear(decoded);}
        }
    }
}
'@
    }
    return [Ggdp.Rest03.Envelope]
}
function Assert-Rest03BackupAcl {
    param([string]$Path,[bool]$Directory,[Security.Principal.WindowsIdentity]$Identity,[int]$TimeoutSeconds)
    $sid=$Identity.User.Value
    $sids=@($sid)+@($Identity.Groups|ForEach-Object Value)
    $reader=Get-Mnt08AclReader
    $raw=$reader::ReadBounded($Path,$Directory,$TimeoutSeconds*1000)
    $desc=[Security.AccessControl.RawSecurityDescriptor]::new($raw,0)
    $decision=Get-Mnt08AclDecision -Descriptor $desc -CurrentSid $sid -TokenSids $sids -Directory $Directory
    if(-not $decision.Allowed){throw 'Private backup ACL refused.'}
    if(-not $Directory -and -not $decision.InheritanceProtected){throw 'Backup file ACL inheritance not protected.'}
}
function New-Rest03EncryptedFile {
    param([string]$Path,[byte[]]$Envelope,[Security.Principal.WindowsIdentity]$Identity)
    if($Envelope.Length -lt 61 -or $Envelope.Length -gt 1048636){throw 'Encrypted envelope size outside bound.'}
    $security=[Security.AccessControl.FileSecurity]::new()
    $security.SetOwner($Identity.User);$security.SetAccessRuleProtection($true,$false)
    foreach($who in @($Identity.User,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'))){
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($who,[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow)
        $security.AddAccessRule($rule)
    }
    $rights=[Security.AccessControl.FileSystemRights]::Write
    $stream=[IO.FileSystemAclExtensions]::Create([IO.FileInfo]::new($Path),[IO.FileMode]::CreateNew,$rights,[IO.FileShare]::None,65536,[IO.FileOptions]::WriteThrough,$security)
    try{$stream.Write($Envelope,0,$Envelope.Length);$stream.Flush($true)}finally{$stream.Dispose()}
}
function Backup-EncryptedConfig {
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Profile,
        [Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][string]$BackupWorkspaceRoot,[Parameter(Mandatory)][string]$BackupLabRoot,
        [Parameter(Mandatory)][Security.SecureString]$Passphrase,[switch]$ApprovedPrivateBackup,[ValidateRange(5,15)][int]$TimeoutSeconds=10)
    $r=[ordered]@{Id='REST-03';Status='BLOCKED';Stage='approval';Reason=$null;BackupRelativePath=$null;CiphertextBytes=$null;CiphertextSha256=$null
        Format='GGDPCFG1';Algorithm='AES-256-GCM';Kdf='PBKDF2-SHA256';Iterations=600000;OutsideWindowsPartition=$false;SourceAclVerified=$false;BackupAclVerified=$false
        RoundTripVerified=$false;SourceUnchanged=$false;NoOverwrite=$true;NoPlaintextBackupWritten=$true;SeparatePassphrase=$true;PassphrasePersisted=$false
        NoRemoteUpload=$true;NoRcloneExecute=$true;NoAmbientConfigRead=$true;RuntimePathReobserved=$false}
    if(-not $ApprovedPrivateBackup -or -not $IsWindows -or $null -eq $Passphrase -or $Passphrase.Length -lt 20 -or $Passphrase.Length -gt 256){
        $r.Reason='Approval and separate strong passphrase required.';return [pscustomobject]$r
    }
    $sourceGuard=$null;$cipherGuard=$null;$identity=$null
    $envelope=$null;$copied=$null;$finalBytes=$null
    try{
        $r.Stage='dependency'
        Assert-Rest03AcceptedDependencies
        $r.Stage='scope'
        if($Profile.config -cne $Path -or -not (Test-Mnt04PathSyntax -Path $Path) -or
           -not (Test-Mnt04PathSyntax -Path $BackupWorkspaceRoot) -or -not (Test-Mnt04PathSyntax -Path $Profile.cacheDir)){throw 'Exact selected profile config and local backup workspace required.'}
        $sourceRoot=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $backupRoot=Resolve-Build08Scope -WorkspaceRoot $BackupWorkspaceRoot -LabRoot $BackupLabRoot -ProtectedRoots $ProtectedRoots
        $cache=[IO.Path]::GetFullPath([string]$Profile.cacheDir)
        if($sourceRoot -cne $WorkspaceRoot -or $backupRoot -cne $BackupWorkspaceRoot -or
           (Test-GgdpIsolationOverlap -First $sourceRoot -Second $backupRoot) -or
           (Test-GgdpIsolationOverlap -First $backupRoot -Second $cache) -or
           (Test-GgdpIsolationOverlap -First $backupRoot -Second $script:Rest03RepositoryRoot) -or
           $backupRoot.Substring(0,2).ToUpperInvariant() -ceq ([string]$Profile.letter).ToUpperInvariant()){throw 'Backup scope overlaps source/cache/repository/mount.'}
        if(-not (Test-Rest03OutsideWindowsPartition -Path $backupRoot -TimeoutSeconds $TimeoutSeconds)){
            $r.Stage='partition';throw 'Distinct non-Windows local physical partition unavailable.'
        }
        $r.OutsideWindowsPartition=$true
        $backupParent=Resolve-Patch02ExactChild -Parent $backupRoot -Name 'work' -Directory $true
        if($backupParent -cne [IO.Path]::Combine($backupRoot,'work')){throw 'Exact private backup parent required.'}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        Assert-Rest03BackupAcl -Path $backupRoot -Directory $true -Identity $identity -TimeoutSeconds $TimeoutSeconds
        Assert-Rest03BackupAcl -Path $backupParent -Directory $true -Identity $identity -TimeoutSeconds $TimeoutSeconds
        $r.Stage='config metadata'
        $plan=Resolve-Auth01ExplicitPlan -WorkspaceRoot $sourceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ConfigPath $Path
        if(-not $plan.Exists -or $plan.ConfigPath -cne $Path -or $plan.ConfigContentRead -or $plan.ConfigWritten){throw 'Explicit existing private config plan unavailable.'}
        $status=$null;$detail=$null
        if(-not (Test-ConfigPermissions -Path $Path -Profile $Profile -WorkspaceRoot $sourceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds -Status ([ref]$status) -Details ([ref]$detail)) -or $status -cne 'Allowed'){
            throw 'Selected config ACL not approved.'
        }
        $r.SourceAclVerified=$true
        $sourceGuard=Open-Build14ArtifactGuard -Path $Path
        Assert-Build08SingleLinkHandle -Stream $sourceGuard
        $r.Stage='encrypt in memory'
        $crypto=Get-Rest03EnvelopeType
        $envelope=$crypto::Encrypt($sourceGuard,$Passphrase,$TimeoutSeconds*1000)
        $id=[guid]::NewGuid().ToString('N')
        $temp=[IO.Path]::Combine($backupParent,"config-backup-$id.partial")
        $final=[IO.Path]::Combine($backupParent,"config-backup-$id.ggdpcfg")
        foreach($candidate in @($temp,$final)){
            if(-not (Test-PathWithinWorkspace -Path $candidate -WorkspaceRoot $backupRoot) -or (Test-Path -LiteralPath $candidate)){throw 'Fresh exclusive backup target required.'}
        }
        $r.Stage='ciphertext write'
        New-Rest03EncryptedFile -Path $temp -Envelope $envelope -Identity $identity
        Assert-Rest03BackupAcl -Path $temp -Directory $false -Identity $identity -TimeoutSeconds $TimeoutSeconds
        $cipherGuard=Open-Build14ArtifactGuard -Path $temp
        if($cipherGuard.Length -ne $envelope.Length){throw 'Ciphertext length mismatch.'}
        $copied=$crypto::ReadCiphertext($cipherGuard,$envelope.Length,$TimeoutSeconds*1000)
        if(-not $crypto::CipherEquals($copied,$envelope) -or
           -not $crypto::VerifyAgainst($sourceGuard,$copied,$Passphrase,$TimeoutSeconds*1000)){throw 'Actual encrypted file authentication/round trip failed.'}
        $r.RoundTripVerified=$true
        $cipherGuard.Dispose();$cipherGuard=$null
        $r.Stage='final checks'
        if(-not (Test-ConfigPermissions -Path $Path -Profile $Profile -WorkspaceRoot $sourceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds -Status ([ref]$status) -Details ([ref]$detail))){
            throw 'Source ACL changed.'
        }
        if(-not (Test-Rest03OutsideWindowsPartition -Path $backupRoot -TimeoutSeconds $TimeoutSeconds) -or
           -not (Test-PathWithinWorkspace -Path $final -WorkspaceRoot $backupRoot)){throw 'Backup destination scope changed.'}
        Assert-Rest03BackupAcl -Path $backupParent -Directory $true -Identity $identity -TimeoutSeconds $TimeoutSeconds
        [IO.File]::Move($temp,$final,$false)
        Assert-Rest03BackupAcl -Path $final -Directory $false -Identity $identity -TimeoutSeconds $TimeoutSeconds
        $cipherGuard=Open-Build14ArtifactGuard -Path $final
        if($cipherGuard.Length -ne $envelope.Length){throw 'Final backup identity length differs.'}
        $finalBytes=$crypto::ReadCiphertext($cipherGuard,$envelope.Length,$TimeoutSeconds*1000)
        if(-not $crypto::CipherEquals($finalBytes,$copied)){throw 'Final ciphertext bytes differ.'}
        $cipherHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($finalBytes)).ToLowerInvariant()
        if($cipherHash -cne ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($envelope)).ToLowerInvariant())){throw 'Final ciphertext identity differs.'}
        if(-not $crypto::VerifyAgainst($sourceGuard,$copied,$Passphrase,$TimeoutSeconds*1000)){throw 'Final authentication failed.'}
        $r.BackupRelativePath="work/config-backup-$id.ggdpcfg"
        $r.CiphertextBytes=$envelope.Length;$r.CiphertextSha256=$cipherHash;$r.SourceUnchanged=$true;$r.BackupAclVerified=$true
        $r.Status='PASS';$r.Stage='complete'
    }catch{$r.Reason='Private backup refused; any partial is private ciphertext.'}
    finally{
        if($null -ne $cipherGuard){$cipherGuard.Dispose()};if($null -ne $sourceGuard){$sourceGuard.Dispose()}
        if($null -ne $identity){$identity.Dispose()}
        if($null -ne $envelope){[Array]::Clear($envelope,0,$envelope.Length)}
        if($null -ne $copied){[Array]::Clear($copied,0,$copied.Length)}
        if($null -ne $finalBytes){[Array]::Clear($finalBytes,0,$finalBytes.Length)}
    }
    return [pscustomobject]$r
}
