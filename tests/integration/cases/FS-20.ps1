#requires -Version 7.2
# FS-20 local fixture only. No mount, remote or executable invocation.
function Get-Fs20ReaderType {
    if (-not ('Ggdp.Fs20.LocalReaders' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Fs20 {
 public sealed class Observation {
   public int Reader {get;set;}
   public int Bytes {get;set;}
   public int Offset {get;set;}
   public string Sha256 {get;set;}
   public string RangeHex {get;set;}
   public string Identity {get;set;}
   public bool OpenBarrierPassed {get;set;}
 }
 public static class LocalReaders {
   [StructLayout(LayoutKind.Sequential)]
   private struct Info {
     public uint Attributes;
     public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
     public uint Serial, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
   }
   [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="CreateFileW")]
   private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
   [DllImport("kernel32.dll", SetLastError=true)]
   [return:MarshalAs(UnmanagedType.Bool)]
   private static extern bool GetFileInformationByHandle(SafeFileHandle h,out Info info);
   [DllImport("kernel32.dll", SetLastError=true)]
   private static extern uint GetFileType(SafeFileHandle h);
   private static Info Check(SafeFileHandle h) {
     Info i;
     if (h.IsInvalid || !GetFileInformationByHandle(h,out i) || GetFileType(h)!=1 ||
         (i.Attributes & 0x410)!=0 || i.Links!=1 || i.SizeHigh!=0 || i.SizeLow!=16)
       throw new IOException("Unsafe local reader handle.");
     return i;
   }
   private static string Id(Info i) {return i.Serial.ToString("x8")+i.IndexHigh.ToString("x8")+i.IndexLow.ToString("x8");}
   private static void CheckFixturePath(string path) {
     if(string.IsNullOrEmpty(path) || path.Length>240 || path.IndexOf('\0')>=0 ||
        !Path.IsPathFullyQualified(path) || !String.Equals(path,Path.GetFullPath(path),StringComparison.Ordinal))
       throw new IOException("Noncanonical local fixture path.");
     string temp=Path.TrimEndingDirectorySeparator(Path.GetFullPath(Path.GetTempPath()));
     string boundary=temp+Path.DirectorySeparatorChar;
     if(!path.StartsWith(boundary,StringComparison.Ordinal) ||
        !Regex.IsMatch(path.Substring(boundary.Length),@"\Aggdp-fs20-case-[0-9a-f]{32}\\lab\\workspace\\fixture\.bin\z",RegexOptions.CultureInvariant))
       throw new IOException("Exact owned fixture path required.");
     string volume=Path.GetPathRoot(path);
     if(!Regex.IsMatch(volume,@"\A[A-Za-z]:\\\z",RegexOptions.CultureInvariant))
       throw new IOException("Fixed local volume required.");
     var drive=new DriveInfo(volume);
     if(drive.DriveType!=DriveType.Fixed || !drive.IsReady || !String.Equals(drive.DriveFormat,"NTFS",StringComparison.OrdinalIgnoreCase))
       throw new IOException("Fixed local NTFS required.");
     // Check all existing parents top-down before opening any fixture file.
     string parent=Path.GetDirectoryName(path), current=volume;
     foreach(string part in parent.Substring(volume.Length).Split(Path.DirectorySeparatorChar)) {
       current=Path.Combine(current,part);
       var attrs=File.GetAttributes(current);
       if((attrs & FileAttributes.ReparsePoint)!=0 || (attrs & FileAttributes.Directory)==0)
         throw new IOException("Unsafe fixture ancestor.");
     }
     // Only the exact known marker beneath this fixture workspace may be read.
     string marker=Path.Combine(parent,".ggdrivepartition-workspace");
     byte[] expected=Encoding.ASCII.GetBytes("GGDrivePartition dedicated workspace v1");
     using(var h=CreateFile(marker,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero)) {
       Info i;
       if(h.IsInvalid || !GetFileInformationByHandle(h,out i) || GetFileType(h)!=1 ||
          (i.Attributes & 0x410)!=0 || i.Links!=1 || i.SizeHigh!=0 || i.SizeLow!=(uint)expected.Length)
         throw new IOException("Unsafe workspace marker handle.");
       using(var f=new FileStream(h,FileAccess.Read)) {
         var actual=new byte[expected.Length];
         int pos=0;
         while(pos<actual.Length) {int n=f.Read(actual,pos,actual.Length-pos);if(n<=0)throw new IOException("Fixture marker truncated.");pos+=n;}
         if(f.ReadByte()!=-1 || !CryptographicOperations.FixedTimeEquals(actual,expected))
           throw new IOException("Unverified fixture marker.");
       }
     }
   }
   private static void Deadline(Stopwatch clock,int ms) {
     if (clock.ElapsedMilliseconds>=ms) throw new TimeoutException("Local reader deadline.");
   }
   private static void ReadExactly(FileStream stream,byte[] bytes,Stopwatch clock,int ms) {
     int pos=0;
     while(pos<bytes.Length) {
       Deadline(clock,ms);int n=stream.Read(bytes,pos,bytes.Length-pos);Deadline(clock,ms);
       if(n<=0)throw new IOException("Short local fixture read.");
       pos+=n;
     }
   }
   private static Observation ReadOne(string path,int n,Barrier barrier,Stopwatch clock,int ms,string expectedIdentity) {
     Deadline(clock,ms);
     using(var h=CreateFile(path,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero)) {
       var before=Check(h);
       if(!String.Equals(Id(before),expectedIdentity,StringComparison.Ordinal))throw new IOException("Unexpected anchored fixture identity.");
       using(var fs=new FileStream(h,FileAccess.Read)) {
         // Four independent handles are all simultaneously open before any read.
         int left=ms-(int)clock.ElapsedMilliseconds;
         if(left<=0 || !barrier.SignalAndWait(left))throw new TimeoutException("Reader open barrier timed out.");
         byte[] full=new byte[16], range=new byte[4];
         ReadExactly(fs,full,clock,ms);
         if(fs.ReadByte()!=-1)throw new IOException("Unexpected local fixture growth.");
         int offset=n*4;
         if(fs.Seek(offset,SeekOrigin.Begin)!=offset)throw new IOException("Unexpected local seek position.");
         ReadExactly(fs,range,clock,ms);
         var after=Check(h);
         if(Id(before)!=Id(after))throw new IOException("Local reader identity changed.");
         Deadline(clock,ms);
         return new Observation{Reader=n,Bytes=16,Offset=offset,Sha256=Convert.ToHexString(SHA256.HashData(full)).ToLowerInvariant(),
             RangeHex=Convert.ToHexString(range).ToLowerInvariant(),Identity=Id(after),OpenBarrierPassed=true};
       }
     }
   }
   public static Observation[] ReadFour(string path,int ms) {
     if(ms<1000 || ms>20000)throw new ArgumentException("Invalid byte-reader deadline.");
     var clock=Stopwatch.StartNew();
     CheckFixturePath(path);
     Deadline(clock,ms);
     // Hold an independently checked anchor handle throughout worker reads;
     // shared-read only disallows delete/replacement of the fixture meanwhile.
     using(var anchor=CreateFile(path,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero)) {
     string expectedIdentity=Id(Check(anchor));
     using(var barrier=new Barrier(4)) {
       var tasks=new Task<Observation>[4];int started=0;
       try {
         for(int i=0;i<4;i++) {
           int n=i;
           tasks[i]=Task.Factory.StartNew(()=>ReadOne(path,n,barrier,clock,ms,expectedIdentity),
             CancellationToken.None,TaskCreationOptions.LongRunning,TaskScheduler.Default);
           started++;
         }
       } finally {
         // Always join all started workers. Bounded data and barrier, deadline
         // checked around synchronous I/O; OS-level I/O may not be cancellable.
         // The owning hosted CI hard process timeout is the enclosing last resort.
         for(int i=0;i<started;i++) {
           try {tasks[i].GetAwaiter().GetResult();} catch { /* observed below */ }
         }
       }
       var result=new Observation[4];
       for(int i=0;i<4;i++)result[i]=tasks[i].GetAwaiter().GetResult();
       if(!String.Equals(Id(Check(anchor)),expectedIdentity,StringComparison.Ordinal))throw new IOException("Anchored fixture identity changed.");
       Deadline(clock,ms);
       return result;
     }
     }
   }
 }
}
'@
    }
    return [Ggdp.Fs20.LocalReaders]
}
function Test-ConcurrentReaders {
    [CmdletBinding()]
    param([switch]$FixtureOnly,[ValidateRange(15,60)][int]$TimeoutSeconds=40)
    if (-not $FixtureOnly -or -not $IsWindows) { throw 'Explicit Windows synthetic local fixture only.' }
    $clock=[Diagnostics.Stopwatch]::StartNew()
    # Load trusted accepted helpers only inside the explicit fixture action.
    $repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
    . (Join-Path $repo 'scripts/components/com/COM-13.ps1')
    . (Join-Path $repo 'scripts/components/pkg/PKG-01.ps1')
    $temp=ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath())))
    Assert-Pkg01ExistingRoot -Root $temp -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $vol=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($temp))
    if ($vol.DriveType -ne [IO.DriveType]::Fixed -or -not $vol.IsReady -or -not [string]::Equals($vol.DriveFormat,'NTFS',[StringComparison]::OrdinalIgnoreCase)) { throw 'Fixed local NTFS required.' }
    $case=[IO.Path]::Combine($temp,'ggdp-fs20-case-'+[Guid]::NewGuid().ToString('N'))
    $lab=[IO.Path]::Combine($case,'lab')
    $root=[IO.Path]::Combine($lab,'workspace')
    $protected=[IO.Path]::Combine($case,'protected')
    if ($protected.Length -gt 220 -or $root.Length -gt 220) { throw 'Fixture path exceeds bound.' }
    $native=Get-Pkg01NativeDirectoryType
    foreach ($d in @($case,$lab,$root,$protected)) {
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $native::CreateNew($d)
        if (-not (Test-GgdpWorkspaceDirectory -Path $d) -or
            -not [string]::Equals((Get-Item -LiteralPath $d -Force).FullName,$d,[StringComparison]::Ordinal)) { throw 'Fresh directory identity mismatch.' }
    }
    $marker=[IO.Path]::Combine($root,'.ggdrivepartition-workspace')
    $fixture=[IO.Path]::Combine($root,'fixture.bin')
    $sentinel=[IO.Path]::Combine($protected,'sentinel.bin')
    $fixtureBytes=[byte[]]@(60,94,129,180,12,94,198,142,4,163,64,108,151,214,60,251)
    $markerBytes=[Text.Encoding]::ASCII.GetBytes('GGDrivePartition dedicated workspace v1')
    $sentinelBytes=[Text.Encoding]::ASCII.GetBytes('fs20-owned-protected-sentinel')
    foreach ($entry in @(@{Path=$marker;Bytes=$markerBytes},@{Path=$sentinel;Bytes=$sentinelBytes})) {
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        $stream=[IO.File]::Open($entry.Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {$stream.Write($entry.Bytes,0,$entry.Bytes.Length);$stream.Flush($true)} finally {$stream.Dispose()}
    }
    $verified=$null;$state=$null
    if (-not (Test-WorkspaceIsolation -Workspace $root -LabRoot $lab -ProtectedRoots @($protected) -CanonicalPath ([ref]$verified) -Status ([ref]$state)) -or
        -not [string]::Equals($root,$verified,[StringComparison]::Ordinal) -or -not [string]::Equals('Isolated',$state,[StringComparison]::Ordinal) -or
        -not (Test-PathWithinWorkspace -Path $fixture -WorkspaceRoot $root)) { throw 'Marked private fixture isolation refused.' }
    $stream=[IO.File]::Open($fixture,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {$stream.Write($fixtureBytes,0,$fixtureBytes.Length);$stream.Flush($true)} finally {$stream.Dispose()}
    $actual=Resolve-Patch02ExactChild -Parent $root -Name 'fixture.bin' -Directory $false
    if (-not [string]::Equals($fixture,$actual,[StringComparison]::Ordinal) -or -not (Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $root)) { throw 'Fixture identity mismatch.' }
    $reader=Get-Patch02ReaderType
    $expected='4a3723bd34dbdcf2357046ec7960c3abb5cb95721d554c3fa612de92f2d39078'
    $first=$reader::ReadBounded($fixture,16,5000)
    $before=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($first)).ToLowerInvariant()
    $oldBefore=$reader::ReadBounded($sentinel,64,5000)
    if (-not [string]::Equals($before,$expected,[StringComparison]::Ordinal)) { throw 'Synthetic fixture hash differs.' }
    $type=Get-Fs20ReaderType
    $remaining=[Math]::Min(20000,[int](($TimeoutSeconds-$clock.Elapsed.TotalSeconds)*1000))
    if ($remaining -lt 1000) { throw 'Insufficient local reader budget.' }
    $rows=@($type::ReadFour($fixture,$remaining))
    $ranges=@('3c5e81b4','0c5ec68e','04a3406c','97d63cfb')
    if ($rows.Count -ne 4) { throw 'Reader count mismatch.' }
    for($n=0;$n -lt 4;$n++){
        $r=$rows[$n]
        if ($r.Reader -ne $n -or $r.Bytes -ne 16 -or $r.Offset -ne $n*4 -or -not $r.OpenBarrierPassed -or
            -not [string]::Equals($r.Sha256,$expected,[StringComparison]::Ordinal) -or
            -not [string]::Equals($r.RangeHex,$ranges[$n],[StringComparison]::Ordinal) -or
            $r.Identity -cnotmatch '\A[0-9a-f]{24}\z' -or -not [string]::Equals($r.Identity,$rows[0].Identity,[StringComparison]::Ordinal)) { throw 'Independent local reader mismatch.' }
    }
    $last=$reader::ReadBounded($fixture,16,5000)
    $oldAfter=$reader::ReadBounded($sentinel,64,5000)
    if (-not [string]::Equals([Convert]::ToHexString($first),[Convert]::ToHexString($last),[StringComparison]::Ordinal) -or
        -not [string]::Equals([Convert]::ToHexString($oldBefore),[Convert]::ToHexString($oldAfter),[StringComparison]::Ordinal) -or
        -not [string]::Equals([Convert]::ToHexString($oldAfter),[Convert]::ToHexString($sentinelBytes),[StringComparison]::Ordinal)) { throw 'Fixture or protected sentinel changed.' }
    Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
    # No raw paths or file identity emitted. No cleanup, no remote or mount.
    [pscustomobject]@{Id='FS-20';Status='BLOCKED';LocalPortion='PASS';Scope='SyntheticLocalNTFSOnly';ReaderCount=4
        AllFourHandlesOpenConcurrently=$true;WorkersJoined=$true;SeparateReadResults=$true;BytesPerReader=16;ExpectedSHA256=$expected
        Readers=@(foreach($r in $rows){[pscustomobject]@{Reader=$r.Reader;Bytes=$r.Bytes;Offset=$r.Offset;SHA256=$r.Sha256;RangeHex=$r.RangeHex}})
        SameFileIdentity=$true;SourceUnchanged=$true;ProtectedSentinelUnchanged=$true;NoDelete=$true
        MountRuntimeVerified=$false;RemoteUploadVerified=$false;IndependentRemoteReadbackVerified=$false;RuntimeVerified=$false}
}
