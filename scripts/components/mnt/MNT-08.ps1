#requires -Version 7.2
# Read-only Windows config ACL policy. No config data/read/hash or ACL writes.
# https://learn.microsoft.com/windows/win32/api/aclapi/nf-aclapi-getsecurityinfo
# https://rclone.org/docs/#configuration-encryption
# https://rclone.org/commands/rclone_obscure/
. (Join-Path $PSScriptRoot '../env/ENV-10.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-02.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-08.ps1')
$script:Mnt08RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Mnt08AclReader {
    if(-not ('Ggdp.Mnt08.DescriptorReader' -as [type])){
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Mnt08 {
    public static class DescriptorReader {
        [StructLayout(LayoutKind.Sequential)]
        private struct FileInformation {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Created,Accessed,Written;
            public uint VolumeSerial,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
        }
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateFileW")]
        private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll",SetLastError=true)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle file,out FileInformation info);
        [DllImport("kernel32.dll",SetLastError=true)]
        private static extern uint GetFileType(SafeFileHandle file);
        [DllImport("advapi32.dll",SetLastError=true)]
        private static extern uint GetSecurityInfo(SafeFileHandle handle,uint objectType,uint secInfo,
            out IntPtr owner,out IntPtr group,out IntPtr dacl,out IntPtr sacl,out IntPtr descriptor);
        [DllImport("advapi32.dll",SetLastError=true)]
        private static extern uint GetSecurityDescriptorLength(IntPtr descriptor);
        [DllImport("kernel32.dll")] private static extern IntPtr LocalFree(IntPtr memory);
        private static byte[] Read(string path,bool directory) {
            // READ_CONTROL | FILE_READ_ATTRIBUTES only. Not GENERIC_READ or
            // FILE_READ_DATA. No content access. OPEN_REPARSE_POINT;
            // BACKUP_SEMANTICS only for directory handle, no privilege changes.
            uint flags=0x00200000u|(directory?0x02000000u:0u);
            using(var h=CreateFile(path,0x00020080u,1u,IntPtr.Zero,3u,flags,IntPtr.Zero)){
                if(h.IsInvalid)throw new Win32Exception(Marshal.GetLastWin32Error());
                FileInformation info;
                if(!GetFileInformationByHandle(h,out info))throw new Win32Exception(Marshal.GetLastWin32Error());
                if((info.Attributes&0x400u)!=0 || ((info.Attributes&0x10u)!=0)!=directory ||
                   (!directory && info.Links!=1) || GetFileType(h)!=1u)
                    throw new IOException("Unsafe ACL metadata handle.");
                IntPtr owner,group,dacl,sacl,descriptor;
                uint error=GetSecurityInfo(h,1u,5u,out owner,out group,out dacl,out sacl,out descriptor);
                if(error!=0)throw new Win32Exception((int)error);
                try{
                    if(descriptor==IntPtr.Zero)throw new IOException("Missing security descriptor.");
                    uint length=GetSecurityDescriptorLength(descriptor);
                    if(length<20||length>65536)throw new IOException("ACL descriptor outside bound.");
                    var data=new byte[(int)length];Marshal.Copy(descriptor,data,0,(int)length);
                    FileInformation after;
                    if(!GetFileInformationByHandle(h,out after) || (after.Attributes&0x400u)!=0 ||
                       (!directory && after.Links!=1) || after.VolumeSerial!=info.VolumeSerial ||
                       after.IndexHigh!=info.IndexHigh || after.IndexLow!=info.IndexLow)
                        throw new IOException("ACL handle identity changed.");
                    return data;
                }finally{if(descriptor!=IntPtr.Zero)LocalFree(descriptor);}
            }
        }
        public static byte[] ReadBounded(string path,bool directory,int ms) {
            var t=Task.Run(()=>Read(path,directory));
            if(!t.Wait(ms))throw new TimeoutException("ACL metadata deadline.");
            return t.GetAwaiter().GetResult();
        }
    }
}
'@
    }
    return [Ggdp.Mnt08.DescriptorReader]
}
function Get-Mnt08AclDecision {
    param([Security.AccessControl.RawSecurityDescriptor]$Descriptor,[string]$CurrentSid,[string[]]$TokenSids,[bool]$Directory)
    # Conservative, deterministic DACL policy. Current account and LocalSystem
    # only are trusted direct file grants; administrators may take ownership
    # under Windows privilege regardless of DACL, not an absolute guarantee.
    $r=[ordered]@{Allowed=$false;Status='UnsupportedAcl';InheritanceProtected=$false;BroadGrantCount=0;InheritedBroadGrantCount=0}
    if($null -eq $Descriptor -or $null -eq $Descriptor.Owner){return [pscustomobject]$r}
    $approved=@($CurrentSid,'S-1-5-18')
    if($Descriptor.Owner.Value -cnotin $approved){$r.Status='UntrustedOwner';return [pscustomobject]$r}
    $r.InheritanceProtected=[bool]($Descriptor.ControlFlags -band [Security.AccessControl.ControlFlags]::DiscretionaryAclProtected)
    if(-not ($Descriptor.ControlFlags -band [Security.AccessControl.ControlFlags]::DiscretionaryAclPresent) -or $null -eq $Descriptor.DiscretionaryAcl){
        $r.Status='NullDacl';return [pscustomobject]$r
    }
    if($Descriptor.DiscretionaryAcl.Count -gt 1024){return [pscustomobject]$r}
    # FILE_READ_DATA/LIST_DIRECTORY, FILE_READ_ATTRIBUTES, READ_CONTROL.
    # Directory also requires FILE_TRAVERSE; no write probe or refresh claim.
    [long]$required=0x20081
    if($Directory){$required=$required -bor 0x20}
    # Directory outsider write/create/delete-child/delete/change DACL/owner
    # would permit config replacement, even when the file DACL is narrow.
    [long]$parentMutation=0x000d0156
    [long]$allowedCurrent=0;[long]$denied=0
    foreach($ace in $Descriptor.DiscretionaryAcl){
        if($ace -isnot [Security.AccessControl.CommonAce] -or $ace.IsCallback -or
           $ace.AceQualifier -notin @([Security.AccessControl.AceQualifier]::AccessAllowed,[Security.AccessControl.AceQualifier]::AccessDenied)){
            return [pscustomobject]$r
        }
        $mask=[long]$ace.AccessMask -band 0xffffffffL
        # Unknown/generic masks in a raw ACL are not treated as a safe grant.
        if(($mask -band 0xf0000000L) -ne 0 -or $null -eq $ace.SecurityIdentifier){return [pscustomobject]$r}
        $sid=$ace.SecurityIdentifier.Value
        $inheritOnly=[bool]($ace.AceFlags -band [Security.AccessControl.AceFlags]::InheritOnly)
        if($ace.AceQualifier -eq [Security.AccessControl.AceQualifier]::AccessAllowed){
            # For a directory, inherited broad modification is unsafe even
            # if inherit-only (future children would inherit it). For a
            # file, an inherit-only ACE has no direct effect.
            if($sid -cnotin $approved -and (($Directory -and ($mask -band $parentMutation) -ne 0) -or (-not $Directory -and -not $inheritOnly -and $mask -ne 0))){
                $r.BroadGrantCount++
                if($ace.AceFlags -band [Security.AccessControl.AceFlags]::Inherited){$r.InheritedBroadGrantCount++}
            }
            if(-not $inheritOnly -and $sid -ceq $CurrentSid){$allowedCurrent=$allowedCurrent -bor $mask}
        }elseif(-not $inheritOnly -and $sid -cin $TokenSids){
            # Denial for any token group is a conservative refusal, even
            # where ACE ordering might grant the operation before the deny.
            $denied=$denied -bor $mask
        }
    }
    if($r.BroadGrantCount -gt 0){$r.Status=if($Directory){'BroadParentWrite'}else{'BroadFileAccess'};return [pscustomobject]$r}
    if(($denied -band $required) -ne 0 -or ($allowedCurrent -band $required) -ne $required){
        $r.Status='AccountAccessDenied';return [pscustomobject]$r
    }
    $r.Allowed=$true;$r.Status='Allowed'
    return [pscustomobject]$r
}
function Test-ConfigPermissions {
    <#
    .SYNOPSIS
    Check only ACL metadata of a selected existing private config file.
    No config contents, secret, ACL change, mount or executable.
    .DESCRIPTION
    Requires normalized MNT-01 profile and independently approved isolated
    workspace/lab/protected roots, matching AUTH-01's config path selection.
    Bool true is conservative read ACL preflight, not a claim of encryption,
    effective administrative isolation, token refresh or future rights.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Position=0)][AllowNull()][object]$Path,
        [System.Collections.IDictionary]$Profile,
        [string]$WorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots,
        [ValidateRange(1,15)][int]$TimeoutSeconds=5,[ref]$Status,[ref]$Details)
    $d=[ordered]@{Id='MNT-08';Status='Invalid';ConfigAclChecked=$false;ParentAclChecked=$false;WorkspaceAclChecked=$false;FileInheritanceProtected=$null
        BroadGrantCount=0;InheritedBroadGrantCount=0;EncryptionStatus='UnknownNotInspected';ConfigContentRead=$false;ConfigContentHashed=$false
        AclModified=$false;NoExecutableRun=$true;NoRemote=$true;Warnings=@('Rclone config encryption was not inspected; ACLs and obscured passwords do not prove encryption.')}
    $identity=$null;$success=$false
    try{
        if(-not $IsWindows -or $null -eq $Profile -or $Path -isnot [string] -or $Path.Length -gt 240 -or
           $Path -match '[\p{Cc}\p{Cf}]' -or -not (Test-Mnt04PathSyntax -Path $Path)){return $false}
        foreach($field in @('config','cacheDir','letter','remote','mode','sizes')){
            if(@($Profile.Keys) -cnotcontains $field){return $false}
        }
        if($Profile.config -isnot [string] -or $Path -cne $Profile.config -or -not (Test-DriveLetterFormat -Letter $Profile.letter) -or
           -not (Test-Mnt04PathSyntax -Path $Profile.cacheDir)){return $false}
        # Verify lexical containment before any candidate-specific filesystem I/O.
        if([IO.Path]::GetFullPath($Path) -cne $Path -or [IO.Path]::GetFullPath($WorkspaceRoot) -cne $WorkspaceRoot){return $false}
        $parent=[IO.Path]::Combine($WorkspaceRoot,'config')
        $name=[IO.Path]::GetFileName($Path)
        if($name -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_. -]{0,79}\.conf\z' -or $name -cmatch '[. ]\.conf\z' -or
           $Path -cne [IO.Path]::Combine($parent,$name)){$d.Status='UnsafePath';return $false}
        $cache=[IO.Path]::GetFullPath([string]$Profile.cacheDir)
        if((Test-Mnt04PathOverlap -First $WorkspaceRoot -Second $script:Mnt08RepositoryRoot) -or
           (Test-Mnt04PathOverlap -First $parent -Second $cache) -or
           $Path.Substring(0,2).ToUpperInvariant() -ceq ([string]$Profile.letter).ToUpperInvariant()){
            $d.Status='Overlap';return $false
        }
        $d.Status='UnsafePath'
        $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        if($root -cne $WorkspaceRoot -or ([IO.DriveInfo]::new($root.Substring(0,2))).DriveFormat -cne 'NTFS'){return $false}
        $actualParent=Resolve-Patch02ExactChild -Parent $root -Name 'config' -Directory $true
        if($actualParent -cne $parent -or -not (Test-PathWithinWorkspace -Path $Path -WorkspaceRoot $root)){return $false}
        $entriesFound=[Collections.Generic.List[string]]::new();$count=0
        foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($parent)){
            $count++
            if($count -gt 4096){return $false}
            if([IO.Path]::GetFileName($entry).Equals($name,[StringComparison]::OrdinalIgnoreCase)){$entriesFound.Add($entry)}
        }
        if($entriesFound.Count -eq 0){$d.Status='NotFound';return $false}
        if($entriesFound.Count -ne 1 -or $entriesFound[0] -cne $Path){return $false}
        $actual=Resolve-Patch02ExactChild -Parent $parent -Name $name -Directory $false
        if($actual -cne $Path){return $false}
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        $sid=$identity.User.Value
        $groups=@($sid)+@($identity.Groups|ForEach-Object Value)
        $reader=Get-Mnt08AclReader
        $d.Status='Blocked'
        # File first: native handle refuses hardlinks/reparse before querying
        # any security descriptor, and never asks file-data access.
        $raw=$reader::ReadBounded($actual,$false,$TimeoutSeconds*1000)
        $acl=[Security.AccessControl.RawSecurityDescriptor]::new($raw,0)
        $fileDecision=Get-Mnt08AclDecision -Descriptor $acl -CurrentSid $sid -TokenSids $groups -Directory $false
        $d.ConfigAclChecked=$true;$d.FileInheritanceProtected=$fileDecision.InheritanceProtected
        $d.BroadGrantCount=$fileDecision.BroadGrantCount;$d.InheritedBroadGrantCount=$fileDecision.InheritedBroadGrantCount
        if(-not $fileDecision.Allowed){$d.Status=$fileDecision.Status;return $false}
        foreach($entry in @($parent,$root)){
            $raw=$reader::ReadBounded($entry,$true,$TimeoutSeconds*1000)
            $acl=[Security.AccessControl.RawSecurityDescriptor]::new($raw,0)
            $decision=Get-Mnt08AclDecision -Descriptor $acl -CurrentSid $sid -TokenSids $groups -Directory $true
            if($entry -ceq $parent){$d.ParentAclChecked=$true}else{$d.WorkspaceAclChecked=$true}
            $d.BroadGrantCount+=$decision.BroadGrantCount;$d.InheritedBroadGrantCount+=$decision.InheritedBroadGrantCount
            if(-not $decision.Allowed){$d.Status=$decision.Status;return $false}
        }
        $d.Status='Allowed';$success=$true;return $true
    }catch{return $false}
    finally{
        if($null -ne $identity){$identity.Dispose()}
        if(-not $success -and $d.Status -cin @('BroadFileAccess','BroadParentWrite','NullDacl','UntrustedOwner')){
            $d.Warnings+=@('Broad or untrusted configuration ACL detected. Review permissions manually; no ACL change was attempted.')
        }
        if($null -ne $Status){$Status.Value=$d.Status}
        if($null -ne $Details){$Details.Value=[pscustomobject]$d}
        foreach($warning in $d.Warnings){Write-Warning $warning}
    }
}
