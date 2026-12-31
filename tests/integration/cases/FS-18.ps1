#requires -Version 7.2
# FS-18 local synthetic Office-style save only; no user path or mount.
function Get-Fs18ReplaceType {
    if (-not ('Ggdp.Fs18.OwnedReplace' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Collections.Generic;
using System.Security.Principal;
using System.Security.AccessControl;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Fs18 {
 public sealed class Snapshot {
   public string Identity {get;set;}
   public uint Volume {get;set;}
   public string Sha256 {get;set;}
   public int Bytes {get;set;}
 }
 public sealed class Result {
   public Snapshot BeforeTarget {get;set;}
   public Snapshot BeforeTemp {get;set;}
   public Snapshot AfterTarget {get;set;}
   public Snapshot AfterBackup {get;set;}
 }
 public sealed class OwnedReplace : IDisposable {
   private readonly object gate=new object();
   private readonly List<SafeFileHandle> held;
   private bool attempted,disposed;
   public string CaseRoot {get;}
   public string LabRoot {get;}
   public string WorkspaceRoot {get;}
   public string ProtectedRoot {get;}
   private OwnedReplace(string cell,string lab,string workspace,string protectedRoot,List<SafeFileHandle> handles) {
      CaseRoot=cell;LabRoot=lab;WorkspaceRoot=workspace;ProtectedRoot=protectedRoot;held=handles;
   }
   public void Dispose() {
      lock(gate) {
         if(disposed)return;disposed=true;
         for(int n=held.Count-1;n>=0;n--)held[n].Dispose();
      }
   }
   [StructLayout(LayoutKind.Sequential)]
   private struct Info {
     public uint Attributes;
     public System.Runtime.InteropServices.ComTypes.FILETIME Created,Accessed,Written;
     public uint Volume,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
   }
   [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateFileW")]
   private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
   [DllImport("kernel32.dll",SetLastError=true)]
   [return:MarshalAs(UnmanagedType.Bool)]
   private static extern bool GetFileInformationByHandle(SafeFileHandle h,out Info info);
   [DllImport("kernel32.dll",SetLastError=true)]
   private static extern uint GetFileType(SafeFileHandle h);
   [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="ReplaceFileW")]
   [return:MarshalAs(UnmanagedType.Bool)]
   private static extern bool ReplaceFile(string target,string replacement,string backup,uint flags,IntPtr exclude,IntPtr reserved);
   [StructLayout(LayoutKind.Sequential)]
   private struct SecurityAttributes { public int Length;public IntPtr Descriptor;public int Inherit; }
   [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateDirectoryW")]
   [return:MarshalAs(UnmanagedType.Bool)]
   private static extern bool CreateDirectory(string path,ref SecurityAttributes attributes);
   [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="ConvertStringSecurityDescriptorToSecurityDescriptorW")]
   [return:MarshalAs(UnmanagedType.Bool)]
   private static extern bool ConvertSddl(string text,uint revision,out IntPtr security,out uint size);
   [DllImport("advapi32.dll",SetLastError=true)]
   private static extern uint GetSecurityInfo(SafeFileHandle handle,uint objectType,uint info,out IntPtr owner,out IntPtr group,out IntPtr dacl,out IntPtr sacl,out IntPtr security);
   [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="ConvertSecurityDescriptorToStringSecurityDescriptorW")]
   [return:MarshalAs(UnmanagedType.Bool)]
   private static extern bool SecurityToSddl(IntPtr security,uint revision,uint info,out IntPtr text,out uint size);
   [DllImport("kernel32.dll")]
   private static extern IntPtr LocalFree(IntPtr pointer);
   [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="GetFinalPathNameByHandleW")]
   private static extern uint GetFinalPathNameByHandle(SafeFileHandle handle,StringBuilder path,uint size,uint flags);
   private static void CheckFinal(SafeFileHandle handle,string expected) {
     var name=new StringBuilder(1024);
     uint n=GetFinalPathNameByHandle(handle,name,(uint)name.Capacity,0);
     if(n==0 || n>=(uint)name.Capacity || !String.Equals(name.ToString(),@"\\?\"+expected,StringComparison.Ordinal))
       throw new IOException("Exact native handle path mismatch.");
   }
   private static string CurrentSid() {
     using(var identity=WindowsIdentity.GetCurrent()) {
       if(identity.User==null)throw new IOException("Current local identity unavailable.");
       return identity.User.Value;
     }
   }
   private static void CheckHost() {
     if(!OperatingSystem.IsWindows() ||
        Environment.GetEnvironmentVariable("GITHUB_ACTIONS")!="true" ||
        Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT")!="github-hosted" ||
        Environment.GetEnvironmentVariable("RUNNER_OS")!="Windows" ||
        Environment.GetEnvironmentVariable("GITHUB_REPOSITORY")!="hvduong2k5/GGDrivePartition" ||
        Environment.GetEnvironmentVariable("GITHUB_EVENT_NAME")!="pull_request" ||
        Environment.GetEnvironmentVariable("GITHUB_BASE_REF")!="main" ||
        !Regex.IsMatch(Environment.GetEnvironmentVariable("GITHUB_HEAD_REF")??"", @"\Abatch/[0-9]{8}(?:-[0-9]{3})*-150(?:-[0-9]{3})*\z",RegexOptions.CultureInvariant))
       throw new IOException("Exact owning hosted fixture required.");
   }
   private static void CheckAcl(SafeFileHandle handle,bool directory) {
     IntPtr owner,group,dacl,sacl,security=IntPtr.Zero,text=IntPtr.Zero;
     try {
       if(GetSecurityInfo(handle,1,5,out owner,out group,out dacl,out sacl,out security)!=0 || security==IntPtr.Zero || dacl==IntPtr.Zero)
         throw new IOException("Private ACL query failed.");
       uint size;
       if(!SecurityToSddl(security,1,5,out text,out size) || text==IntPtr.Zero || size>4096)
         throw new IOException("Private ACL descriptor failed.");
       var descriptor=new RawSecurityDescriptor(Marshal.PtrToStringUni(text));
       string user=CurrentSid();
       if(descriptor.Owner==null || descriptor.Owner.Value!=user || descriptor.DiscretionaryAcl==null ||
          (descriptor.ControlFlags&ControlFlags.DiscretionaryAclProtected)==0 ||
          descriptor.DiscretionaryAcl.Count!=2)throw new IOException("Private owner/DACL refused.");
       var sids=new HashSet<string>(StringComparer.Ordinal);
       foreach(GenericAce generic in descriptor.DiscretionaryAcl) {
         var ace=generic as CommonAce;
         if(ace==null || ace.IsCallback || ace.AceQualifier!=AceQualifier.AccessAllowed ||
            ace.AccessMask!=0x1f01ff || (ace.AceFlags&AceFlags.InheritOnly)!=0 ||
            ace.AceFlags!=(directory?(AceFlags.ContainerInherit|AceFlags.ObjectInherit):AceFlags.None) ||
            !sids.Add(ace.SecurityIdentifier.Value))throw new IOException("Unexpected private ACL entry.");
       }
       if(!sids.SetEquals(new[]{user,"S-1-5-18"}))throw new IOException("Private ACL principals refused.");
     } finally {
       if(text!=IntPtr.Zero)LocalFree(text);
       if(security!=IntPtr.Zero)LocalFree(security);
     }
   }
   private static SafeFileHandle PinDirectory(string path,bool owned) {
     var h=CreateFile(path,owned?0x20080u:0x80u,3,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
     try {
       Info i;
       if(h.IsInvalid || !GetFileInformationByHandle(h,out i) || (i.Attributes&0x410)!=0x10)
         throw new IOException("Unsafe pinned directory handle.");
       CheckFinal(h,path);
       if(owned)CheckAcl(h,true);
       return h;
     } catch {h.Dispose();throw;}
   }
   private static List<SafeFileHandle> PinChain(string root,string caseRoot,Stopwatch clock,int ms) {
     var handles=new List<SafeFileHandle>();
     try {
       string volume=Path.GetPathRoot(root),current=volume;
       handles.Add(PinDirectory(current,false));
       foreach(string part in root.Substring(volume.Length).Split(Path.DirectorySeparatorChar)) {
         Deadline(clock,ms);current=Path.Combine(current,part);
         bool owned=String.Equals(current,caseRoot,StringComparison.Ordinal)||current.StartsWith(caseRoot+"\\",StringComparison.Ordinal);
         handles.Add(PinDirectory(current,owned));
       }
       return handles;
     } catch {
       for(int n=handles.Count-1;n>=0;n--)handles[n].Dispose();
       throw;
     }
   }
   public static OwnedReplace CreateOwnedCase(int ms) {
     CheckHost();
     if(ms<1000 || ms>15000)throw new ArgumentException("Invalid setup deadline.");
     var clock=Stopwatch.StartNew();
     string temp=Path.TrimEndingDirectorySeparator(Path.GetFullPath(Path.GetTempPath()));
     if(!Regex.IsMatch(temp,@"\A[A-Za-z]:\\[^<>""|?*\x00-\x1f]+\z",RegexOptions.CultureInvariant))
       throw new IOException("Canonical process temp required.");
     var drive=new DriveInfo(Path.GetPathRoot(temp));
     if(drive.DriveType!=DriveType.Fixed || !drive.IsReady || !String.Equals(drive.DriveFormat,"NTFS",StringComparison.OrdinalIgnoreCase))
       throw new IOException("Fixed NTFS process temp required.");
     string root=Path.Combine(temp,"ggdp-fs18-case-"+Guid.NewGuid().ToString("N"));
     string lab=Path.Combine(root,"lab"),workspace=Path.Combine(lab,"workspace"),protectedRoot=Path.Combine(root,"protected");
     if(workspace.Length>220 || protectedRoot.Length>220)throw new IOException("Private path exceeds bound.");
     var parents=PinChain(temp,root,clock,ms);
     IntPtr sd=IntPtr.Zero;bool transferred=false;
     try {
       string sid=CurrentSid();uint size;
       if(!ConvertSddl("O:"+sid+"D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;"+sid+")",1,out sd,out size)||sd==IntPtr.Zero)
         throw new IOException("Private directory security construction failed.");
       var sa=new SecurityAttributes{Length=Marshal.SizeOf<SecurityAttributes>(),Descriptor=sd,Inherit=0};
       foreach(string path in new[]{root,lab,workspace,protectedRoot}) {
         Deadline(clock,ms);
         if(!CreateDirectory(path,ref sa))throw new IOException("Exclusive private directory creation failed.");
         parents.Add(PinDirectory(path,true));
       }
       var owned=new OwnedReplace(root,lab,workspace,protectedRoot,parents);
       transferred=true;
       return owned;
     } finally {
       if(sd!=IntPtr.Zero)LocalFree(sd);
       if(!transferred)for(int n=parents.Count-1;n>=0;n--)parents[n].Dispose();
     }
   }
   private static string Id(Info i) {return i.Volume.ToString("x8")+i.IndexHigh.ToString("x8")+i.IndexLow.ToString("x8");}
   private static void Deadline(Stopwatch clock,int ms) {
     if(clock.ElapsedMilliseconds>=ms)throw new TimeoutException("Local replace deadline exceeded.");
   }
   private static Info CheckFile(SafeFileHandle h,int len) {
     Info i;
     if(h.IsInvalid || !GetFileInformationByHandle(h,out i) || GetFileType(h)!=1 ||
        (i.Attributes & 0x410)!=0 || i.Links!=1 || i.SizeHigh!=0 || i.SizeLow!=(uint)len)
       throw new IOException("Unsafe synthetic file handle.");
     return i;
   }
   private static Snapshot ReadExact(string p,byte[] expected,Stopwatch clock,int ms) {
     Deadline(clock,ms);
     using(var h=CreateFile(p,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero)) {
       Info before=CheckFile(h,expected.Length);
       CheckFinal(h,p);
       CheckAcl(h,false);
       using(var stream=new FileStream(h,FileAccess.Read)) {
         byte[] actual=new byte[expected.Length];int pos=0;
         while(pos<actual.Length) {
           Deadline(clock,ms);int n=stream.Read(actual,pos,actual.Length-pos);Deadline(clock,ms);
           if(n<=0)throw new IOException("Short synthetic read.");
           pos+=n;
         }
         if(stream.ReadByte()!=-1 || !CryptographicOperations.FixedTimeEquals(actual,expected))
           throw new IOException("Unexpected synthetic bytes.");
         Info after=CheckFile(h,expected.Length);
         CheckFinal(h,p);
         if(Id(before)!=Id(after))throw new IOException("Native file identity changed.");
         return new Snapshot{Identity=Id(after),Volume=after.Volume,Bytes=actual.Length,
            Sha256=Convert.ToHexString(SHA256.HashData(actual)).ToLowerInvariant()};
       }
     }
   }
   private static void CheckRoot(string root,Stopwatch clock,int ms) {
     if(string.IsNullOrEmpty(root) || root.Length>220 || root.IndexOf('\0')>=0 ||
        !Path.IsPathFullyQualified(root) || !String.Equals(root,Path.GetFullPath(root),StringComparison.Ordinal))
       throw new IOException("Noncanonical synthetic root.");
     string temp=Path.TrimEndingDirectorySeparator(Path.GetFullPath(Path.GetTempPath()));
     string boundary=temp+Path.DirectorySeparatorChar;
     if(!root.StartsWith(boundary,StringComparison.Ordinal) ||
        !Regex.IsMatch(root.Substring(boundary.Length),@"\Aggdp-fs18-case-[0-9a-f]{32}\\lab\\workspace\z",RegexOptions.CultureInvariant))
       throw new IOException("Exact owned replace root required.");
     string volume=Path.GetPathRoot(root);
     if(!Regex.IsMatch(volume,@"\A[A-Za-z]:\\\z",RegexOptions.CultureInvariant))throw new IOException("Fixed local drive required.");
     var drive=new DriveInfo(volume);
     if(drive.DriveType!=DriveType.Fixed || !drive.IsReady || !String.Equals(drive.DriveFormat,"NTFS",StringComparison.OrdinalIgnoreCase))
       throw new IOException("Fixed local NTFS required.");
     string current=volume;
     foreach(string seg in root.Substring(volume.Length).Split(Path.DirectorySeparatorChar)) {
       Deadline(clock,ms);current=Path.Combine(current,seg);
       var attrs=File.GetAttributes(current);
       if((attrs&FileAttributes.ReparsePoint)!=0 || (attrs&FileAttributes.Directory)==0)throw new IOException("Unsafe fixture ancestor.");
     }
   }
   private static void ExactEntries(string root,string[] names,Stopwatch clock,int ms) {
     var set=new System.Collections.Generic.HashSet<string>(names,StringComparer.Ordinal);
     int count=0;
     foreach(string entry in Directory.EnumerateFileSystemEntries(root)) {
       Deadline(clock,ms);
       if(++count>names.Length || !set.Remove(Path.GetFileName(entry)))throw new IOException("Unexpected or occupied fixture entry.");
       var attrs=File.GetAttributes(entry);
       if((attrs&(FileAttributes.ReparsePoint|FileAttributes.Directory))!=0)throw new IOException("Unsafe fixture entry.");
     }
     if(set.Count!=0)throw new IOException("Missing fixture entry.");
   }
   public Result Apply(int ms) {
     lock(gate) {
       if(disposed || attempted)throw new IOException("Owned replacement already attempted or disposed.");
       attempted=true; // one attempt even if preflight fails; never retry
       CheckHost();
       if(ms<1000 || ms>15000)throw new ArgumentException("Invalid replace deadline.");
       var clock=Stopwatch.StartNew();
       string root=WorkspaceRoot;
       CheckRoot(root,clock,ms);
       // Use only this capability's originally retained native handles.
       var parent=held[held.Count-2];
       CheckFinal(held[held.Count-4],CaseRoot);
       CheckFinal(held[held.Count-3],LabRoot);
       CheckFinal(parent,WorkspaceRoot);
       CheckFinal(held[held.Count-1],ProtectedRoot);
       CheckAcl(held[held.Count-4],true);CheckAcl(held[held.Count-3],true);
       CheckAcl(parent,true);CheckAcl(held[held.Count-1],true);
       Info parentBefore;
       if(parent.IsInvalid || !GetFileInformationByHandle(parent,out parentBefore) ||
          (parentBefore.Attributes&0x410)!=0x10)throw new IOException("Unsafe workspace directory handle.");
       string marker=Path.Combine(root,".ggdrivepartition-workspace");
       string target=Path.Combine(root,"document.bin"), replacement=Path.Combine(root,"save.tmp"), backup=Path.Combine(root,"original.bak");
       var a=Encoding.ASCII.GetBytes("GGDP-FS18-OLD-A\n");
       var b=Encoding.ASCII.GetBytes("GGDP-FS18-NEW-B\n");
       ExactEntries(root,new[]{".ggdrivepartition-workspace","document.bin","save.tmp"},clock,ms);
       var markerBefore=ReadExact(marker,Encoding.ASCII.GetBytes("GGDrivePartition dedicated workspace v1"),clock,ms);
       var old=ReadExact(target,a,clock,ms);var fresh=ReadExact(replacement,b,clock,ms);
       if(old.Volume!=fresh.Volume || old.Volume!=parentBefore.Volume || old.Volume!=markerBefore.Volume ||
          old.Identity==fresh.Identity)throw new IOException("Same-volume distinct files required.");
       Deadline(clock,ms);
       // ReplaceFileW requires the original and replacement handles to permit
       // its access; close verification handles before one exact API call.
       // Backup was proven absent. No retries, fallback rename or cleanup.
       if(!ReplaceFile(target,replacement,backup,0,IntPtr.Zero,IntPtr.Zero))
         throw new IOException("Native replace failed; preserve all observed fixture state.");
       Deadline(clock,ms);
       ExactEntries(root,new[]{".ggdrivepartition-workspace","document.bin","original.bak"},clock,ms);
       var current=ReadExact(target,b,clock,ms);var preserved=ReadExact(backup,a,clock,ms);
       var markerAfter=ReadExact(marker,Encoding.ASCII.GetBytes("GGDrivePartition dedicated workspace v1"),clock,ms);
       Info parentAfter;
       if(!GetFileInformationByHandle(parent,out parentAfter) || Id(parentBefore)!=Id(parentAfter) ||
          current.Identity!=fresh.Identity || preserved.Identity!=old.Identity ||
          markerAfter.Identity!=markerBefore.Identity)throw new IOException("Native replacement identity mismatch.");
       CheckFinal(parent,WorkspaceRoot);
       Deadline(clock,ms);
       return new Result{BeforeTarget=old,BeforeTemp=fresh,AfterTarget=current,AfterBackup=preserved};
     }
   }
 }
}
'@
    }
    return [Ggdp.Fs18.OwnedReplace]
}
function Test-OfficeStyleSave {
    [CmdletBinding()]
    param([switch]$FixtureOnly,[ValidateRange(15,60)][int]$TimeoutSeconds=40)
    if (-not $FixtureOnly -or -not $IsWindows -or
        -not [string]::Equals($env:GITHUB_ACTIONS,'true',[StringComparison]::Ordinal) -or
        -not [string]::Equals($env:RUNNER_ENVIRONMENT,'github-hosted',[StringComparison]::Ordinal) -or
        -not [string]::Equals($env:RUNNER_OS,'Windows',[StringComparison]::Ordinal) -or
        -not [string]::Equals($env:GITHUB_REPOSITORY,'hvduong2k5/GGDrivePartition',[StringComparison]::Ordinal) -or
        -not [string]::Equals($env:GITHUB_EVENT_NAME,'pull_request',[StringComparison]::Ordinal) -or
        -not [string]::Equals($env:GITHUB_BASE_REF,'main',[StringComparison]::Ordinal) -or
        $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-150(?:-[0-9]{3})*\z') {throw 'Explicit exact owning hosted synthetic local fixture only.'}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
    . (Join-Path $repo 'scripts/components/com/COM-13.ps1')
    . (Join-Path $repo 'scripts/components/pkg/PKG-01.ps1')
    $temp=ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath())))
    Assert-Pkg01ExistingRoot -Root $temp -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $vol=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($temp))
    if ($vol.DriveType -ne [IO.DriveType]::Fixed -or -not $vol.IsReady -or -not [string]::Equals($vol.DriveFormat,'NTFS',[StringComparison]::OrdinalIgnoreCase)) { throw 'Fixed local NTFS required.' }
    $type=Get-Fs18ReplaceType
    $remainingSetup=[Math]::Min(15000,[int](($TimeoutSeconds-$clock.Elapsed.TotalSeconds)*1000))
    if($remainingSetup -lt 1000){throw 'Insufficient setup budget.'}
    $owned=$type::CreateOwnedCase($remainingSetup)
    try {
    $case=$owned.CaseRoot
    if(-not [string]::Equals([IO.Path]::GetDirectoryName($case),$temp,[StringComparison]::Ordinal) -or [IO.Path]::GetFileName($case) -cnotmatch '\Aggdp-fs18-case-[0-9a-f]{32}\z'){throw 'Native private case identity mismatch.'}
    $lab=$owned.LabRoot;$root=$owned.WorkspaceRoot;$protected=$owned.ProtectedRoot
    if(-not [string]::Equals($lab,[IO.Path]::Combine($case,'lab'),[StringComparison]::Ordinal) -or
       -not [string]::Equals($root,[IO.Path]::Combine($lab,'workspace'),[StringComparison]::Ordinal) -or
       -not [string]::Equals($protected,[IO.Path]::Combine($case,'protected'),[StringComparison]::Ordinal)){throw 'Native capability scope mismatch.'}
    foreach ($d in @($case,$lab,$root,$protected)) {
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-GgdpWorkspaceDirectory -Path $d) -or
            -not [string]::Equals((Get-Item -LiteralPath $d -Force).FullName,$d,[StringComparison]::Ordinal)) { throw 'Fresh directory identity mismatch.' }
    }
    $marker=[IO.Path]::Combine($root,'.ggdrivepartition-workspace')
    $sentinel=[IO.Path]::Combine($protected,'sentinel.bin')
    $oldBytes=[Text.Encoding]::ASCII.GetBytes("GGDP-FS18-OLD-A"+[char]10)
    $newBytes=[Text.Encoding]::ASCII.GetBytes("GGDP-FS18-NEW-B"+[char]10)
    $sentinelBytes=[Text.Encoding]::ASCII.GetBytes('fs18-owned-protected-sentinel')
    # Explicit protected file ACL at exclusive creation, not default inherited
    # owner (an elevated token may default to Administrators).
    $who=[Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $fileSecurity=[Security.AccessControl.FileSecurity]::new()
        $fileSecurity.SetOwner($who.User);$fileSecurity.SetAccessRuleProtection($true,$false)
        foreach($principal in @($who.User,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'))){
            $rule=[Security.AccessControl.FileSystemAccessRule]::new($principal,[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow)
            $fileSecurity.AddAccessRule($rule)
        }
    } finally {$who.Dispose()}
    foreach ($entry in @(@{Path=$marker;Bytes=[Text.Encoding]::ASCII.GetBytes('GGDrivePartition dedicated workspace v1')},@{Path=$sentinel;Bytes=$sentinelBytes})) {
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $stream=[IO.FileSystemAclExtensions]::Create([IO.FileInfo]::new($entry.Path),[IO.FileMode]::CreateNew,[Security.AccessControl.FileSystemRights]::Write,[IO.FileShare]::None,65536,[IO.FileOptions]::WriteThrough,$fileSecurity)
        try {$stream.Write($entry.Bytes,0,$entry.Bytes.Length);$stream.Flush($true)} finally {$stream.Dispose()}
    }
    $verified=$null;$state=$null
    if (-not (Test-WorkspaceIsolation -Workspace $root -LabRoot $lab -ProtectedRoots @($protected) -CanonicalPath ([ref]$verified) -Status ([ref]$state)) -or
        -not [string]::Equals($root,$verified,[StringComparison]::Ordinal) -or -not [string]::Equals('Isolated',$state,[StringComparison]::Ordinal)) { throw 'Marked private fixture isolation refused.' }
    $target=[IO.Path]::Combine($root,'document.bin');$replacement=[IO.Path]::Combine($root,'save.tmp');$backup=[IO.Path]::Combine($root,'original.bak')
    foreach ($p in @($target,$replacement,$backup)) {
        if(-not (Test-PathWithinWorkspace -Path $p -WorkspaceRoot $root)){throw 'Fixture path refused.'}
    }
    foreach($entry in @(@{Path=$target;Bytes=$oldBytes},@{Path=$replacement;Bytes=$newBytes})) {
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $stream=[IO.FileSystemAclExtensions]::Create([IO.FileInfo]::new($entry.Path),[IO.FileMode]::CreateNew,[Security.AccessControl.FileSystemRights]::Write,[IO.FileShare]::None,65536,[IO.FileOptions]::WriteThrough,$fileSecurity)
        try {$stream.Write($entry.Bytes,0,$entry.Bytes.Length);$stream.Flush($true)} finally {$stream.Dispose()}
    }
    $reader=Get-Patch02ReaderType
    $oldSentinel=$reader::ReadBounded($sentinel,64,5000)
    $type=Get-Fs18ReplaceType
    $remaining=[Math]::Min(15000,[int](($TimeoutSeconds-$clock.Elapsed.TotalSeconds)*1000))
    if($remaining -lt 1000){throw 'Insufficient replace budget.'}
    $actual=$owned.Apply($remaining)
    # Check final named files independently through accepted native reader.
    $expectedOld=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($oldBytes)).ToLowerInvariant()
    $expectedNew=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($newBytes)).ToLowerInvariant()
    $oldAfter=$reader::ReadBounded($backup,64,5000);$newAfter=$reader::ReadBounded($target,64,5000)
    if(-not [string]::Equals([Convert]::ToHexString($oldAfter),[Convert]::ToHexString($oldBytes),[StringComparison]::Ordinal) -or
       -not [string]::Equals([Convert]::ToHexString($newAfter),[Convert]::ToHexString($newBytes),[StringComparison]::Ordinal) -or
       $actual.BeforeTarget.Sha256 -cne $expectedOld -or $actual.AfterBackup.Sha256 -cne $expectedOld -or
       $actual.BeforeTemp.Sha256 -cne $expectedNew -or $actual.AfterTarget.Sha256 -cne $expectedNew){throw 'Local final bytes differ.'}
    # The capability is consumed by its first Apply, even on failure.
    # A second call cannot perform another replacement.
    $repeatRefused=$false
    try{ $null=$owned.Apply(5000) }catch{
        if($_.Exception.ToString() -notmatch 'Owned replacement already attempted or disposed'){throw 'Repeat refusal was not the one-shot capability guard.'}
        $repeatRefused=$true
    }
    if(-not $repeatRefused){throw 'Repeated replacement was not refused.'}
    $lastOld=$reader::ReadBounded($backup,64,5000);$lastNew=$reader::ReadBounded($target,64,5000)
    $newSentinel=$reader::ReadBounded($sentinel,64,5000)
    if(-not [string]::Equals([Convert]::ToHexString($lastOld),[Convert]::ToHexString($oldBytes),[StringComparison]::Ordinal) -or
       -not [string]::Equals([Convert]::ToHexString($lastNew),[Convert]::ToHexString($newBytes),[StringComparison]::Ordinal) -or
       -not [string]::Equals([Convert]::ToHexString($newSentinel),[Convert]::ToHexString($oldSentinel),[StringComparison]::Ordinal) -or
       -not [string]::Equals([Convert]::ToHexString($newSentinel),[Convert]::ToHexString($sentinelBytes),[StringComparison]::Ordinal)){throw 'Repeat or protected sentinel changed.'}
    Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
    [pscustomobject]@{Id='FS-18';Status='BLOCKED';LocalPortion='PASS';Scope='SyntheticLocalNTFSOnly'
        NativeReplaceFileWUsed=$true;SameVolume=$true;NonZeroFinalBytes=$newAfter.Length;OriginalBackupBytes=$oldAfter.Length
        OriginalSHA256=$expectedOld;ReplacementSHA256=$expectedNew;TempNameAbsent=$true;NativeIdentityVerified=$true;PrivateOwnerSystemDaclVerified=$true;AncestorNoDeleteHandlesHeld=$true
        OldContentPreserved=$true;OneShotRepeatRefused=$true;BackupInitiallyAbsent=$true;ProtectedSentinelUnchanged=$true;NoManualDelete=$true
        OpenFileHandleDuringReplaceVerified=$false;MountRuntimeVerified=$false;RemoteUploadVerified=$false
        IndependentRemoteReadbackVerified=$false;RuntimeVerified=$false}
    } finally {$owned.Dispose()}
}
