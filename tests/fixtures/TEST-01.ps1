#requires -Version 7.2
# TEST-01 local owned synthetic scope. Remote namespace not created.
function Get-Test01OwnedScopeType {
 if(-not ('Ggdp.Test01.OwnedScope' -as [type])){
 Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Security.Cryptography;
using System.Globalization;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Test01 {
 public sealed class OwnedScope : IDisposable {
  private readonly List<SafeFileHandle> held;
  private readonly Dictionary<string,SafeFileHandle> datasetPins=new Dictionary<string,SafeFileHandle>(StringComparer.Ordinal);
  private readonly string markerValue;
  private readonly object sync=new object();
  private bool disposed;
  public string CaseRoot {get;}
  public string WorkspaceRoot {get;}
  public string DataRoot {get;}
  public string ProtectedRoot {get;}
  public string Id {get;}
  public int Task {get;}
  private OwnedScope(string cell,string ws,string data,string outside,string id,int task,List<SafeFileHandle> handles,string marker) {
   CaseRoot=cell;WorkspaceRoot=ws;DataRoot=data;ProtectedRoot=outside;Id=id;Task=task;held=handles;markerValue=marker;
  }
  [StructLayout(LayoutKind.Sequential)] private struct SA {public int Length;public IntPtr Descriptor;public int Inherit;}
  [StructLayout(LayoutKind.Sequential)] private struct Info {
   public uint Attributes;public System.Runtime.InteropServices.ComTypes.FILETIME Created,Accessed,Written;
   public uint Volume,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
  }
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateDirectoryW")]
  [return:MarshalAs(UnmanagedType.Bool)] private static extern bool CreateDirectory(string p,ref SA sa);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateFileW")]
  private static extern SafeFileHandle Open(string p,uint access,uint share,IntPtr sa,uint disposition,uint flags,IntPtr template);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateFileW")]
  private static extern SafeFileHandle Create(string p,uint access,uint share,ref SA sa,uint disposition,uint flags,IntPtr template);
  [DllImport("kernel32.dll",SetLastError=true)] [return:MarshalAs(UnmanagedType.Bool)]
  private static extern bool GetFileInformationByHandle(SafeFileHandle h,out Info i);
  [DllImport("kernel32.dll",SetLastError=true)] private static extern uint GetFileType(SafeFileHandle h);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="GetFinalPathNameByHandleW")]
  private static extern uint Final(SafeFileHandle h,StringBuilder path,uint size,uint flags);
  [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="ConvertStringSecurityDescriptorToSecurityDescriptorW")]
  [return:MarshalAs(UnmanagedType.Bool)] private static extern bool Sddl(string text,uint version,out IntPtr sd,out uint size);
  [DllImport("advapi32.dll",SetLastError=true)] private static extern uint GetSecurityInfo(SafeFileHandle h,uint type,uint info,out IntPtr owner,out IntPtr group,out IntPtr dacl,out IntPtr sacl,out IntPtr sd);
  [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="ConvertSecurityDescriptorToStringSecurityDescriptorW")]
  [return:MarshalAs(UnmanagedType.Bool)] private static extern bool ToSddl(IntPtr sd,uint version,uint info,out IntPtr text,out uint size);
  [DllImport("kernel32.dll")] private static extern IntPtr LocalFree(IntPtr p);
  private static void Deadline(Stopwatch c,int ms){if(c.ElapsedMilliseconds>=ms)throw new TimeoutException("Fixture deadline.");}
  private static string Sid(){using(var who=WindowsIdentity.GetCurrent()){return who.User.Value;}}
  private static bool OwnHost(int task) {
   string head=Environment.GetEnvironmentVariable("GITHUB_HEAD_REF")??"";
   return OperatingSystem.IsWindows() && Environment.GetEnvironmentVariable("GITHUB_ACTIONS")=="true" &&
    Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT")=="github-hosted" && Environment.GetEnvironmentVariable("RUNNER_OS")=="Windows" &&
    Environment.GetEnvironmentVariable("GITHUB_REPOSITORY")=="hvduong2k5/GGDrivePartition" &&
    Environment.GetEnvironmentVariable("GITHUB_EVENT_NAME")=="pull_request" && Environment.GetEnvironmentVariable("GITHUB_BASE_REF")=="main" &&
    Regex.IsMatch(head,@"\Abatch/[0-9]{8}(?:-[0-9]{3})+\z",RegexOptions.CultureInvariant) &&
    (task==117||task==118||task==127||task==129||task==130||task==133) &&
    Regex.IsMatch(head,"-"+task.ToString(System.Globalization.CultureInfo.InvariantCulture)+@"(?:-|\z)",RegexOptions.CultureInvariant);
  }
  private static Info Check(SafeFileHandle h,string path,bool dir) {
   Info i;var name=new StringBuilder(1024);
   if(h.IsInvalid||!GetFileInformationByHandle(h,out i)||GetFileType(h)!=1||
      (i.Attributes&0x400)!=0||((i.Attributes&0x10)!=0)!=dir||(!dir&&i.Links!=1))
      throw new IOException("Unsafe native fixture handle.");
   uint n=Final(h,name,(uint)name.Capacity,0);
   if(n==0||n>=name.Capacity||name.ToString()!=@"\\?\"+path)throw new IOException("Native fixture path mismatch.");
   return i;
  }
  private static void Acl(SafeFileHandle h,bool dir) {
   IntPtr o,g,d,s,sd=IntPtr.Zero,t=IntPtr.Zero;uint n;
   try {
    if(GetSecurityInfo(h,1,5,out o,out g,out d,out s,out sd)!=0||sd==IntPtr.Zero||d==IntPtr.Zero||
       !ToSddl(sd,1,5,out t,out n)||t==IntPtr.Zero||n>4096)throw new IOException("Private ACL query failed.");
    var desc=new RawSecurityDescriptor(Marshal.PtrToStringUni(t));
    string user=Sid();
    if(desc.Owner==null||desc.Owner.Value!=user||desc.DiscretionaryAcl==null||
       (desc.ControlFlags&ControlFlags.DiscretionaryAclProtected)==0||desc.DiscretionaryAcl.Count!=2)
       throw new IOException("Private owner/DACL required.");
    var seen=new HashSet<string>(StringComparer.Ordinal);
    foreach(GenericAce x in desc.DiscretionaryAcl){
     var a=x as CommonAce;
     if(a==null||a.IsCallback||a.AceQualifier!=AceQualifier.AccessAllowed||a.AccessMask!=0x1f01ff||
       a.AceFlags!=(dir?(AceFlags.ContainerInherit|AceFlags.ObjectInherit):AceFlags.None)||!seen.Add(a.SecurityIdentifier.Value))
       throw new IOException("Private ACL rule refused.");
    }
    if(!seen.SetEquals(new[]{user,"S-1-5-18"}))throw new IOException("Private principals refused.");
   } finally{if(t!=IntPtr.Zero)LocalFree(t);if(sd!=IntPtr.Zero)LocalFree(sd);}
  }
  private static SafeFileHandle Pin(string p,bool owned){
   var h=Open(p,owned?0x20080u:0x80u,3,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
   try{Check(h,p,true);if(owned)Acl(h,true);return h;}catch{h.Dispose();throw;}
  }
  private static void WriteNew(string p,string value,ref SA sa) {
   using(var h=Create(p,0x40000000,0,ref sa,1,0x80200000,IntPtr.Zero)){
    if(h.IsInvalid)throw new IOException("Exclusive fixture marker creation failed.");
    using(var stream=new FileStream(h,FileAccess.Write)){
     var raw=Encoding.ASCII.GetBytes(value);stream.Write(raw,0,raw.Length);stream.Flush(true);
    }
   }
  }
  private static void ReadExact(SafeFileHandle h,string p,string value){
   var bytes=Encoding.ASCII.GetBytes(value);var i=Check(h,p,false);Acl(h,false);
   if(i.SizeHigh!=0||i.SizeLow!=(uint)bytes.Length)throw new IOException("Fixture marker size mismatch.");
   // Read on a separate locked native handle to leave retained marker handle intact.
   using(var check=Open(p,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero)){
    var j=Check(check,p,false);
    if(i.Volume!=j.Volume||i.IndexHigh!=j.IndexHigh||i.IndexLow!=j.IndexLow)throw new IOException("Marker identity mismatch.");
    using(var stream=new FileStream(check,FileAccess.Read)){
      for(int n=0;n<bytes.Length;n++)if(stream.ReadByte()!=bytes[n])throw new IOException("Marker bytes mismatch.");
      if(stream.ReadByte()!=-1)throw new IOException("Marker grew.");
    }
   }
  }
  public static OwnedScope CreateOwned(int task,int ms){
   if(!OwnHost(task)||ms<1000||ms>20000)throw new IOException("Owning hosted fixture required.");
   var clock=Stopwatch.StartNew();
   string temp=Path.TrimEndingDirectorySeparator(Path.GetFullPath(Path.GetTempPath()));
   if(!Regex.IsMatch(temp,@"\A[A-Za-z]:\\[^<>""|?*\x00-\x1f]+\z",RegexOptions.CultureInvariant))throw new IOException("Physical local temp required.");
   var drive=new DriveInfo(Path.GetPathRoot(temp));
   if(!drive.IsReady||drive.DriveType!=DriveType.Fixed||!String.Equals(drive.DriveFormat,"NTFS",StringComparison.OrdinalIgnoreCase))throw new IOException("Fixed NTFS required.");
   string uuid=Guid.NewGuid().ToString("N"),cell=Path.Combine(temp,"ggdp-test01-local-"+uuid),ws=Path.Combine(cell,"workspace"),data=Path.Combine(ws,"data"),outside=Path.Combine(cell,"protected");
   if(data.Length>180)throw new IOException("Fixture path bound.");
   var handles=new List<SafeFileHandle>();IntPtr ds=IntPtr.Zero,fs=IntPtr.Zero;bool transferred=false;
   try {
    string volume=Path.GetPathRoot(temp),cur=volume;handles.Add(Pin(cur,false));
    foreach(string segment in temp.Substring(volume.Length).Split(Path.DirectorySeparatorChar)){
     Deadline(clock,ms);cur=Path.Combine(cur,segment);handles.Add(Pin(cur,false));
    }
    string sid=Sid();uint size;
    if(!Sddl("O:"+sid+"D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;"+sid+")",1,out ds,out size)||
       !Sddl("O:"+sid+"D:P(A;;FA;;;SY)(A;;FA;;;"+sid+")",1,out fs,out size))throw new IOException("Fixture security construction failed.");
    var dsa=new SA{Length=Marshal.SizeOf<SA>(),Descriptor=ds};var fsa=new SA{Length=Marshal.SizeOf<SA>(),Descriptor=fs};
    foreach(string p in new[]{cell,ws,data,outside}){
      Deadline(clock,ms);if(!CreateDirectory(p,ref dsa))throw new IOException("Exclusive fixture root creation failed.");
      handles.Add(Pin(p,true));
    }
    string marker=Path.Combine(ws,".ggdp-synthetic-fixture"),value="GGDP-TEST01-LOCAL-v1:"+uuid;
    WriteNew(marker,value,ref fsa);
    var mark=Open(marker,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero);handles.Add(mark);
    ReadExact(mark,marker,value);
    WriteNew(Path.Combine(outside,"sentinel.bin"),"TEST01 synthetic protected sentinel",ref fsa);
    Deadline(clock,ms);
    var result=new OwnedScope(cell,ws,data,outside,uuid,task,handles,value);transferred=true;return result;
   } finally{
    if(ds!=IntPtr.Zero)LocalFree(ds);if(fs!=IntPtr.Zero)LocalFree(fs);
    if(!transferred)for(int i=handles.Count-1;i>=0;i--)handles[i].Dispose();
   }
  }
  private bool RolePath(string candidate) {
   if(Task==117)return candidate=="sample.bin";
   if(Task==133)return candidate=="new.bin"||candidate=="source.bin"||candidate=="linked.bin"||candidate=="junction"||candidate==@"junction\sentinel.bin";
   if(Task==118)return candidate=="fixture-a.bin"||candidate=="fixture-b.bin";
   if(Task==127)return candidate=="T\u1ec7p-\u0111\u1ecf.bin"||candidate=="T\u1ec7p c\u00f3 d\u1ea5u c\u00e1ch.bin"||candidate=="fixture-names.json";
   if(Task!=129&&Task!=130)return false;
   if(candidate=="tests"||candidate==@"tests\manifest.json")return Task==130;
   var parts=candidate.Split('\\');
   if(parts.Length<1||parts.Length>2||!Regex.IsMatch(parts[0],@"\Aset-(0[0-9]|1[0-9])\z",RegexOptions.CultureInvariant))return false;
   if(parts.Length==1)return true;
   if(parts[0]=="set-00"&&(parts[1]=="large-64m.bin"||parts[1]=="upload-32m.bin"))return true;
   if(!Regex.IsMatch(parts[1],@"\Asmall-[0-9]{4}\.bin\z",RegexOptions.CultureInvariant))return false;
   int folder=int.Parse(parts[0].Substring(4),System.Globalization.CultureInfo.InvariantCulture);
   int file=int.Parse(parts[1].Substring(6,4),System.Globalization.CultureInfo.InvariantCulture);
   return file<1000&&file/50==folder;
  }
  public void CreateDatasetDirectory(string relative,int ms) {
   lock(sync) {
    if((Task!=129&&Task!=130)||string.IsNullOrEmpty(relative)||relative.IndexOf('\\')>=0||!RolePath(relative)||
       !(relative=="tests"||Regex.IsMatch(relative,@"\Aset-(0[0-9]|1[0-9])\z",RegexOptions.CultureInvariant)))
     throw new IOException("Exact dataset directory role required.");
    CheckCandidate(relative,ms);
    var clock=Stopwatch.StartNew();IntPtr sd=IntPtr.Zero;
    try {
     uint size;string sid=Sid();
     if(!Sddl("O:"+sid+"D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;"+sid+")",1,out sd,out size)||sd==IntPtr.Zero)
      throw new IOException("Dataset directory security construction failed.");
     var sa=new SA{Length=Marshal.SizeOf<SA>(),Descriptor=sd};
     string path=Path.Combine(DataRoot,relative);
     Deadline(clock,ms);
     if(!CreateDirectory(path,ref sa))throw new IOException("Exclusive dataset directory creation failed.");
     var h=Pin(path,true);
     try{datasetPins.Add(relative,h);}catch{h.Dispose();throw;}
     Deadline(clock,ms);
    } finally {if(sd!=IntPtr.Zero)LocalFree(sd);}
   }
  }
  public bool CheckCandidate(string candidate,int ms){
   lock(sync){
    if(disposed||!OwnHost(Task)||ms<1000||ms>10000)throw new IOException("Live owned fixture required.");
    // Only simple relative components under the fixed data root; no absolute input.
    if(string.IsNullOrEmpty(candidate)||candidate.Length>100||!RolePath(candidate))
       throw new IOException("Relative fixture role path refused.");
    string[] parts=candidate.Split('\\');
    foreach(string part in parts)
      if(part.EndsWith(".")||Regex.IsMatch(part,@"\A(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|\z)",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant))
       throw new IOException("Ambiguous fixture name.");
    var clock=Stopwatch.StartNew();
    Check(held[held.Count-5],CaseRoot,true);Check(held[held.Count-4],WorkspaceRoot,true);
    Check(held[held.Count-3],DataRoot,true);Check(held[held.Count-2],ProtectedRoot,true);
    ReadExact(held[held.Count-1],Path.Combine(WorkspaceRoot,".ggdp-synthetic-fixture"),markerValue);
    string cur=DataRoot;var local=new List<SafeFileHandle>();
    try{
     for(int index=0;index<parts.Length;index++){
      Deadline(clock,ms);string name=parts[index],next=Path.Combine(cur,name),found=null;int count=0;
      foreach(string entry in Directory.EnumerateFileSystemEntries(cur)){
       Deadline(clock,ms);if(++count>4096)throw new IOException("Fixture enumeration bound.");
       if(String.Equals(Path.GetFileName(entry),name,StringComparison.OrdinalIgnoreCase)){
        if(found!=null||entry!=next)throw new IOException("Case-aliased fixture path.");found=entry;
       }
      }
      bool last=index==parts.Length-1;
      if(found==null){if(last)return true;throw new IOException("Missing fixture parent.");}
      FileAttributes attrs=File.GetAttributes(found);
      if((attrs&FileAttributes.ReparsePoint)!=0)throw new IOException("Fixture reparse refused.");
      if((attrs&FileAttributes.Directory)!=0){var h=Pin(found,true);local.Add(h);cur=next;if(last)return true;}
      else{
       if(!last)throw new IOException("Fixture parent is a file.");
       using(var h=Open(found,0x20080,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero)){Check(h,found,false);Acl(h,false);}
       return true;
      }
     }
     throw new IOException("Invalid fixture path.");
    }finally{for(int i=local.Count-1;i>=0;i--)local[i].Dispose();}
   }
  }
  private static int KnownRemaining(Stopwatch clock,int ms){
   int left=ms-(int)clock.ElapsedMilliseconds;
   if(left<1000)throw new TimeoutException("Known fixture remaining budget insufficient.");
   return Math.Min(10000,left);
  }
  public sealed class KnownFixtureObservation {
   public string RelativePath {get;} public int Bytes {get;} public string Sha256 {get;}
   public bool FileIdentityVerified {get;} public bool CreateNew {get;}
   internal KnownFixtureObservation(string leaf,int bytes,string hash){
    RelativePath=leaf;Bytes=bytes;Sha256=hash;FileIdentityVerified=true;CreateNew=true;
   }
  }
  private static byte[] KnownFixtureBytes(int size) {
   if(size<0||size>1048576)throw new IOException("Fixture size refused.");
   var bytes=new byte[size];for(int i=0;i<size;i++)bytes[i]=(byte)(((long)i*131+73)%251);
   return bytes;
  }
  private static string KnownFixtureHash(byte[] bytes){
   return Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(bytes)).ToLowerInvariant();
  }
  private static void KnownReadback(SafeFileHandle h,FileStream stream,string path,Info before,byte[] expected,Stopwatch clock,int ms){
   stream.Position=0;var actual=new byte[expected.Length];int offset=0;
   while(offset<actual.Length){
    Deadline(clock,ms);int n=stream.Read(actual,offset,actual.Length-offset);
    if(n==0)throw new IOException("Known fixture readback truncated.");offset+=n;
   }
   if(stream.ReadByte()!=-1||!System.Security.Cryptography.CryptographicOperations.FixedTimeEquals(actual,expected))
    throw new IOException("Known fixture bytes refused.");
   Deadline(clock,ms);var after=Check(h,path,false);Acl(h,false);
   if(before.Volume!=after.Volume||before.IndexHigh!=after.IndexHigh||before.IndexLow!=after.IndexLow||
      after.SizeHigh!=0||after.SizeLow!=(uint)expected.Length)
    throw new IOException("Known fixture identity or length changed.");
  }
  private KnownFixtureObservation WriteKnownFixture(string leaf,byte[] expected,Stopwatch clock,int ms) {
   // Called only by the role-bound entry points with private generated bytes.
   // CheckCandidate re-enters the same monitor, verifies retained capability.
   Deadline(clock,ms);CheckCandidate(leaf,KnownRemaining(clock,ms));
   string path=Path.Combine(DataRoot,leaf);IntPtr sd=IntPtr.Zero;uint bytes;
   try {
    string sid=Sid();
    if(!Sddl("O:"+sid+"D:P(A;;FA;;;SY)(A;;FA;;;"+sid+")",1,out sd,out bytes)||sd==IntPtr.Zero)
     throw new IOException("Known fixture security construction failed.");
    var sa=new SA{Length=Marshal.SizeOf<SA>(),Descriptor=sd};
    Deadline(clock,ms);
    // Exclusive CREATE_NEW and no-follow, explicit protected owner/SYSTEM ACL.
    using(var h=Create(path,0xC0000000,0,ref sa,1,0x00200080,IntPtr.Zero)){
     var before=Check(h,path,false);Acl(h,false);
     if(before.SizeHigh!=0||before.SizeLow!=0)throw new IOException("Known new file not empty.");
     Deadline(clock,ms);
     using(var stream=new FileStream(h,FileAccess.ReadWrite)){
      stream.Write(expected,0,expected.Length);Deadline(clock,ms);
      stream.Flush(true);Deadline(clock,ms);
      KnownReadback(h,stream,path,before,expected,clock,ms);
     }
    }
    Deadline(clock,ms);
    CheckCandidate(leaf,KnownRemaining(clock,ms));
    Deadline(clock,ms);
    return new KnownFixtureObservation(leaf,expected.Length,KnownFixtureHash(expected));
   }finally{if(sd!=IntPtr.Zero)LocalFree(sd);}
  }
  public KnownFixtureObservation CreateKnownFixture(string leaf,int size,int ms){
   lock(sync){
    if(disposed||!OwnHost(Task)||ms<1000||ms>10000||!RolePath(leaf)||size<0||size>1048576)
     throw new IOException("Known fixture capability refused.");
    if(Task==118){
     if(leaf!="fixture-a.bin"&&leaf!="fixture-b.bin")throw new IOException("Known fixture leaf refused.");
    }else if(Task==127){
     if(!((leaf=="T\u1ec7p-\u0111\u1ecf.bin"&&size==64)||(leaf=="T\u1ec7p c\u00f3 d\u1ea5u c\u00e1ch.bin"&&size==128)))
      throw new IOException("Known Vietnamese fixture exact name and size required.");
    }else throw new IOException("Known fixture role refused.");
    var clock=Stopwatch.StartNew();
    return WriteKnownFixture(leaf,KnownFixtureBytes(size),clock,ms);
   }
  }
  public KnownFixtureObservation CreateKnownNameManifest(int ms){
   lock(sync){
    if(disposed||Task!=127||!OwnHost(Task)||ms<1000||ms>10000)throw new IOException("Known name manifest role refused.");
    var clock=Stopwatch.StartNew();
    string[] names={"T\u1ec7p-\u0111\u1ecf.bin","T\u1ec7p c\u00f3 d\u1ea5u c\u00e1ch.bin"};
    var rows=new List<string>();
    for(int i=0;i<2;i++){
     int size=64*(i+1);string leaf=names[i],path=Path.Combine(DataRoot,leaf);
     byte[] expected=KnownFixtureBytes(size);
     Deadline(clock,ms);CheckCandidate(leaf,KnownRemaining(clock,ms));
     using(var h=Open(path,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero)){
      var before=Check(h,path,false);Acl(h,false);
      if(before.SizeHigh!=0||before.SizeLow!=(uint)size)throw new IOException("Known named file length refused.");
      using(var stream=new FileStream(h,FileAccess.Read))KnownReadback(h,stream,path,before,expected,clock,ms);
     }
     // All strings are fixed known literal names/counter/hex, no caller JSON.
     rows.Add("{\"RelativePath\":\""+leaf+"\",\"Bytes\":"+size.ToString(System.Globalization.CultureInfo.InvariantCulture)+
       ",\"Sha256\":\""+KnownFixtureHash(expected)+"\",\"FileIdentityVerified\":true,\"CreateNew\":true}");
    }
    string json="{\"Id\":\"TEST-03\",\"SyntheticOnly\":true,\"Encoding\":\"UTF-8\",\"Normalization\":\"NFC\",\"Files\":["+String.Join(",",rows)+"]}\n";
    return WriteKnownFixture("fixture-names.json",new UTF8Encoding(false,true).GetBytes(json),clock,ms);
   }
  }


  // TEST04/05 exact role-bound dataset, no caller path/bytes/seed/count.
  public sealed class DatasetRow {
   public string RelativePath {get;set;} public long Bytes {get;set;} public int Seed {get;set;}
   public string Category {get;set;} public string Sha256 {get;set;}
  }
  public sealed class DatasetManifestReceipt {
   public string Sha256 {get;set;} public long Bytes {get;set;} public long TotalBytes {get;set;} public int FileCount {get;set;}
  }
  private int DatasetRemaining(Stopwatch sw,int ms) {
   int remaining=ms-(int)sw.ElapsedMilliseconds;if(remaining<1000)throw new TimeoutException("Dataset deadline.");
   return Math.Min(5000,remaining);
  }
  private void DatasetGuard(string rel,Stopwatch sw,int ms){if(!CheckCandidate(rel,DatasetRemaining(sw,ms)))throw new IOException("Owned candidate refused.");}
  private static Info DatasetInfo(SafeFileHandle h,string path,long expected){
   var i=Check(h,path,false);Acl(h,false);
   if((((ulong)i.SizeHigh<<32)|i.SizeLow)!=(ulong)expected)throw new IOException("Dataset length changed.");
   return i;
  }
  private static void DatasetSameIdentity(Info before,Info after){
   if(before.Volume!=after.Volume||before.IndexHigh!=after.IndexHigh||before.IndexLow!=after.IndexLow)throw new IOException("Dataset file identity changed.");
  }
  static string DatasetHash(Stream fs,DatasetRow row,Stopwatch sw,int ms){
   byte[] buf=new byte[64256]; long pos=0;
   using(var hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256)){
    while(pos<row.Bytes){
     Deadline(sw,ms);int want=(int)Math.Min(buf.Length,row.Bytes-pos),got=0;
     while(got<want){int n=fs.Read(buf,got,want-got);if(n==0)throw new IOException("Truncated dataset.");got+=n;}
     for(int i=0;i<want;i++)if(buf[i]!=(byte)(((pos+i)*131+73+row.Seed)%251))throw new IOException("Synthetic content changed.");
     hash.AppendData(buf,0,want);pos+=want;
    }
    if(fs.ReadByte()!=-1)throw new IOException("Dataset grew.");
    Deadline(sw,ms);return Convert.ToHexString(hash.GetHashAndReset()).ToLowerInvariant();
   }
  }
  static List<DatasetRow> DatasetPlan(){
   var rows=new List<DatasetRow>();
   for(int i=0;i<1000;i++)rows.Add(new DatasetRow{RelativePath="set-"+(i/50).ToString("D2",CultureInfo.InvariantCulture)+"/small-"+i.ToString("D4",CultureInfo.InvariantCulture)+".bin",Bytes=128+i%257,Seed=i+1,Category="small"});
   rows.Add(new DatasetRow{RelativePath="set-00/large-64m.bin",Bytes=64L*1024*1024,Seed=1001,Category="large"});
   rows.Add(new DatasetRow{RelativePath="set-00/upload-32m.bin",Bytes=32L*1024*1024,Seed=1002,Category="upload"});
   return rows;
  }
  void ExactDatasetTree(List<DatasetRow> rows,Stopwatch sw,int ms){
   var expectedFolders=new HashSet<string>(StringComparer.Ordinal);
   for(int i=0;i<20;i++)expectedFolders.Add("set-"+i.ToString("D2",CultureInfo.InvariantCulture));
   var actualFolders=new HashSet<string>(StringComparer.Ordinal);
   foreach(string dir in Directory.EnumerateFileSystemEntries(DataRoot)){
    Deadline(sw,ms);string name=Path.GetFileName(dir);
    if(!expectedFolders.Contains(name)||!actualFolders.Add(name))throw new IOException("Unknown dataset root entry.");
   }
   if(actualFolders.Count!=20)throw new IOException("Missing dataset directory.");
   for(int i=0;i<20;i++){
    string folder="set-"+i.ToString("D2",CultureInfo.InvariantCulture);
    string first=folder+"\\small-"+(i*50).ToString("D4",CultureInfo.InvariantCulture)+".bin";DatasetGuard(first,sw,ms);
    var expected=new HashSet<string>(StringComparer.Ordinal); var actual=new HashSet<string>(StringComparer.Ordinal);
    foreach(var row in rows)if(row.RelativePath.StartsWith(folder+"/",StringComparison.Ordinal))expected.Add(row.RelativePath.Substring(folder.Length+1));
    foreach(string item in Directory.EnumerateFileSystemEntries(Path.Combine(DataRoot,folder))){
     Deadline(sw,ms);string name=Path.GetFileName(item);
     if(!expected.Contains(name)||!actual.Add(name))throw new IOException("Unknown dataset file entry.");
    }
    if(actual.Count!=expected.Count)throw new IOException("Incomplete dataset folder.");
   }
  }

  private DatasetRow[] RunDataset(bool create,Stopwatch sw,int ms){
   if(disposed||!OwnHost(Task)||(Task!=129&&Task!=130)||(!create&&Task!=130))throw new IOException("Exact owned dataset role required.");
   var rows=DatasetPlan();IntPtr sd=IntPtr.Zero;uint size;
   try{
    if(!Sddl("O:"+Sid()+"D:P(A;;FA;;;SY)(A;;FA;;;"+Sid()+")",1,out sd,out size)||sd==IntPtr.Zero)throw new IOException("Dataset ACL construction failed.");
    var sa=new SA{Length=Marshal.SizeOf<SA>(),Descriptor=sd};
    if(create)for(int i=0;i<20;i++)CreateDatasetDirectory("set-"+i.ToString("D2",CultureInfo.InvariantCulture),DatasetRemaining(sw,ms));
    if(!create)ExactDatasetTree(rows,sw,ms);
    foreach(var row in rows){
     string rel=row.RelativePath.Replace('/','\\');DatasetGuard(rel,sw,ms);string path=Path.Combine(DataRoot,rel);
     if(!RolePath(rel)||!path.StartsWith(DataRoot+"\\",StringComparison.Ordinal)||path.Length>240)throw new IOException("Dataset path escaped.");
     if(create){
      using(var h=Create(path,0xC0020000u,0u,ref sa,1u,0x00200000u,IntPtr.Zero)){
       var before=DatasetInfo(h,path,0);
       using(var fs=new FileStream(h,FileAccess.ReadWrite,65536,false)){
        byte[] chunk=new byte[64256];for(int j=0;j<chunk.Length;j++)chunk[j]=(byte)((j*131+73+row.Seed)%251);
        long left=row.Bytes;while(left>0){Deadline(sw,ms);int n=(int)Math.Min(chunk.Length,left);fs.Write(chunk,0,n);left-=n;}
        fs.Flush(true);DatasetSameIdentity(before,DatasetInfo(h,path,row.Bytes));fs.Position=0;row.Sha256=DatasetHash(fs,row,sw,ms);DatasetSameIdentity(before,DatasetInfo(h,path,row.Bytes));
       }
      }
     }else{
      using(var h=Open(path,0x80020000u,1u,IntPtr.Zero,3u,0x00200000u,IntPtr.Zero)){
       var before=DatasetInfo(h,path,row.Bytes);using(var fs=new FileStream(h,FileAccess.Read,65536,false)){row.Sha256=DatasetHash(fs,row,sw,ms);DatasetSameIdentity(before,DatasetInfo(h,path,row.Bytes));}
      }
     }
     DatasetGuard(rel,sw,ms);
    }
    ExactDatasetTree(rows,sw,ms);Deadline(sw,ms);return rows.ToArray();
   }finally{if(sd!=IntPtr.Zero)LocalFree(sd);}
  }
  public DatasetRow[] CreateDataset(int ms) {
   lock(sync){if(ms<1000||ms>90000)throw new IOException("Dataset bound.");return RunDataset(true,Stopwatch.StartNew(),ms);}
  }
  public DatasetManifestReceipt WriteDatasetManifest(int ms) {
   lock(sync){
    if(disposed||!OwnHost(Task)||Task!=130||ms<1000||ms>90000)throw new IOException("Exact manifest role required.");
    var sw=Stopwatch.StartNew();var rows=RunDataset(false,sw,ms);
    Array.Sort(rows,(a,b)=>StringComparer.Ordinal.Compare(a.RelativePath,b.RelativePath));
    long total=0;foreach(var r in rows)total+=r.Bytes;
    var sb=new StringBuilder();
    sb.Append("{\"schemaVersion\":1,\"syntheticOnly\":true,\"actualAcceptance\":\"BLOCKED\",\"dataset\":\"fixed-local-test04-v1\",\"fileCount\":1002,\"totalBytes\":").Append(total.ToString(CultureInfo.InvariantCulture)).Append(",\"files\":[");
    for(int i=0;i<rows.Length;i++){
     var r=rows[i];if(i>0)sb.Append(',');
     sb.Append("{\"relativePath\":\"").Append(r.RelativePath).Append("\",\"bytes\":").Append(r.Bytes.ToString(CultureInfo.InvariantCulture))
       .Append(",\"seed\":").Append(r.Seed.ToString(CultureInfo.InvariantCulture)).Append(",\"category\":\"").Append(r.Category)
       .Append("\",\"sha256\":\"").Append(r.Sha256).Append("\"}");
    }
    sb.Append("]}\n");byte[] bytes=new UTF8Encoding(false,true).GetBytes(sb.ToString());
    if(bytes.Length<1||bytes.Length>262144)throw new IOException("Manifest byte bound.");
    CreateDatasetDirectory("tests",DatasetRemaining(sw,ms));string rel="tests\\manifest.json";DatasetGuard(rel,sw,ms);string path=Path.Combine(DataRoot,rel);
    IntPtr sd=IntPtr.Zero;uint size;
    try{
     if(!Sddl("O:"+Sid()+"D:P(A;;FA;;;SY)(A;;FA;;;"+Sid()+")",1,out sd,out size)||sd==IntPtr.Zero)throw new IOException("Manifest ACL construction failed.");
     var sa=new SA{Length=Marshal.SizeOf<SA>(),Descriptor=sd};
     using(var h=Create(path,0xC0020000u,0u,ref sa,1u,0x00200000u,IntPtr.Zero)){
      var before=DatasetInfo(h,path,0);
      using(var fs=new FileStream(h,FileAccess.ReadWrite,65536,false)){
       Deadline(sw,ms);fs.Write(bytes,0,bytes.Length);fs.Flush(true);DatasetSameIdentity(before,DatasetInfo(h,path,bytes.Length));fs.Position=0;
       byte[] read=new byte[bytes.Length];int pos=0;
       while(pos<read.Length){Deadline(sw,ms);int n=fs.Read(read,pos,read.Length-pos);if(n==0)throw new IOException("Manifest truncated.");pos+=n;}
       if(fs.ReadByte()!=-1||!CryptographicOperations.FixedTimeEquals(read,bytes))throw new IOException("Manifest bytes changed.");
       DatasetSameIdentity(before,DatasetInfo(h,path,bytes.Length));
      }
     }
     DatasetGuard(rel,sw,ms);Deadline(sw,ms);
     return new DatasetManifestReceipt{Sha256=Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant(),Bytes=bytes.Length,TotalBytes=total,FileCount=rows.Length};
    }finally{if(sd!=IntPtr.Zero)LocalFree(sd);}
   }
  }

  public void Dispose(){lock(sync){if(disposed)return;disposed=true;foreach(var h in datasetPins.Values)h.Dispose();for(int i=held.Count-1;i>=0;i--)held[i].Dispose();}}
 }
}
'@
 }
 return [Ggdp.Test01.OwnedScope]
}
function New-IsolatedTestDirectory {
 [CmdletBinding()]param([switch]$FixtureOnly,[Parameter(Mandatory)][ValidateSet(117,118,127,129,130,133)][int]$Task,[ValidateRange(10,60)][int]$TimeoutSeconds=30)
 if(-not $FixtureOnly -or -not $IsWindows){throw 'Explicit Windows synthetic fixture only.'}
 $branch=$env:GITHUB_HEAD_REF
 if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_EVENT_NAME -cne 'pull_request' -or $env:GITHUB_BASE_REF -cne 'main' -or
    $branch -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $branch -cnotmatch ('-'+$Task.ToString([Globalization.CultureInfo]::InvariantCulture)+'(?:-|\z)')){throw 'Exact owning hosted fixture required.'}
 $clock=[Diagnostics.Stopwatch]::StartNew()
 $repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
 . (Join-Path $repo 'scripts/components/com/COM-13.ps1')
 . (Join-Path $repo 'scripts/components/pkg/PKG-01.ps1')
 $temp=ConvertTo-Pkg01CanonicalRoot ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath())))
 Assert-Pkg01ExistingRoot -Root $temp -Clock $clock -TimeoutSeconds $TimeoutSeconds
 $type=Get-Test01OwnedScopeType
 $ms=[Math]::Min(20000,[int](($TimeoutSeconds-$clock.Elapsed.TotalSeconds)*1000))
 if($ms -lt 1000){throw 'Fixture setup deadline.'}
 $scope=$type::CreateOwned($Task,$ms)
 try {
  if(-not (Test-PathWithinWorkspace -Path $scope.DataRoot -WorkspaceRoot $scope.WorkspaceRoot) -or
      (Test-GgdpIsolationOverlap -First $scope.WorkspaceRoot -Second $scope.ProtectedRoot)){throw 'Fixture isolation refused.'}
  [pscustomobject]@{Id='TEST-01';Status='BLOCKED';LocalPortion='PASS';OwnedScope=$scope;LocalRoot=$scope.DataRoot
   Uuid=$scope.Id;Task=$Task;RemoteNamespaceCreated=$false;Auth05Accepted=$false;NoDelete=$true;FixtureOnly=$true}
 } catch {$scope.Dispose();throw}
}
