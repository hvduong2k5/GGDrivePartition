#requires -Version 7.2
# Independent native owned-scope capability: no public caller path, descriptor or stream mutation API.
function Get-Rest05SyntheticRestoreType {
    if(-not ('Ggdp.Rest05.SyntheticRestore' -as [type])){
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Diagnostics;
using System.Text;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Principal;
using System.Security.Cryptography;
using System.Buffers.Binary;
using System.Collections.Generic;
using System.Globalization;
using System.Text.RegularExpressions;
using Microsoft.Win32.SafeHandles;
#pragma warning disable SYSLIB0053
namespace Ggdp.Rest05 {
    public sealed class SyntheticRestore : IDisposable {
        private const int Rounds=600000,Header=44,Tag=16;
        private const uint AttrDirectory=0x10,AttrReparse=0x400,ReadAttributes=0x80,GenericRead=0x80000000u,GenericWrite=0x40000000u;
        private const uint OpenExisting=3,CreateNew=1,OpenReparse=0x00200000u,BackupSemantics=0x02000000u,WriteThrough=0x80000000u;
        private static readonly byte[] Magic=Encoding.ASCII.GetBytes("GGDPCFG1");
        private static readonly byte[] Known=Encoding.ASCII.GetBytes("[rest03-fixture]\ntype = local\n");
        private readonly string temp,owner,basePath,backupWorkspace,restoreWorkspace,cipherPath,targetPath,cachePath;
        private readonly HashSet<string> created=new HashSet<string>(StringComparer.Ordinal);
        private bool restored,disposed;
        private readonly List<DirectoryChain> ownedGuards=new List<DirectoryChain>();
        public string BasePath {get{return basePath;}}
        public string BackupWorkspacePath {get{return backupWorkspace;}}
        public string RestoreWorkspacePath {get{return restoreWorkspace;}}
        public string CipherPath {get{return cipherPath;}}
        public string TargetPath {get{return targetPath;}}
        public string CachePath {get{return cachePath;}}
        [StructLayout(LayoutKind.Sequential)] private struct SA {
            public uint Length;public IntPtr Descriptor;
            [MarshalAs(UnmanagedType.Bool)] public bool InheritHandle;
        }
        [StructLayout(LayoutKind.Sequential)] private struct Info {
            public uint Attributes,CreationLow,CreationHigh,AccessLow,AccessHigh,WriteLow,WriteHigh,VolumeSerial,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
        }
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateDirectoryW")]
        [return:MarshalAs(UnmanagedType.Bool)] private static extern bool CreateDirectory(string path,ref SA sa);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateFileW")]
        private static extern SafeFileHandle OpenNative(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateFileW")]
        private static extern SafeFileHandle CreatePrivateFile(string path,uint access,uint share,ref SA security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll",SetLastError=true)] [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle,out Info info);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="GetFinalPathNameByHandleW")]
        private static extern uint FinalPath(SafeFileHandle handle,StringBuilder path,uint capacity,uint flags);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,EntryPoint="GetDriveTypeW")]
        private static extern uint DriveType(string root);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="GetVolumeNameForVolumeMountPointW")]
        [return:MarshalAs(UnmanagedType.Bool)] private static extern bool VolumeName(string root,StringBuilder name,uint capacity);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="GetVolumeInformationW")]
        [return:MarshalAs(UnmanagedType.Bool)] private static extern bool VolumeInfo(string root,StringBuilder label,uint labelSize,out uint serial,out uint maxComponent,out uint flags,StringBuilder fs,uint fsSize);
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="ConvertStringSecurityDescriptorToSecurityDescriptorW")]
        [return:MarshalAs(UnmanagedType.Bool)] private static extern bool ConvertDescriptor(string sddl,uint revision,out IntPtr descriptor,out uint size);
        [DllImport("kernel32.dll")] private static extern IntPtr LocalFree(IntPtr memory);
        private static IOException Refused(){return new IOException("Owned synthetic scope refused.");}
        private static bool Eq(string a,string b){return String.Equals(a,b,StringComparison.Ordinal);}
        private static string Env(string name){return Environment.GetEnvironmentVariable(name);}
        private static void CheckHost(){
            string branch=Env("GITHUB_HEAD_REF")??"";
            if(!RuntimeInformation.IsOSPlatform(OSPlatform.Windows)||RuntimeInformation.OSArchitecture!=Architecture.X64||
               !Eq(Env("GITHUB_ACTIONS"),"true")||!Eq(Env("GITHUB_EVENT_NAME"),"pull_request")||
               !Eq(Env("GITHUB_REPOSITORY"),"hvduong2k5/GGDrivePartition")||!Eq(Env("GITHUB_BASE_REF"),"main")||
               !Eq(Env("RUNNER_ENVIRONMENT"),"github-hosted")||!Eq(Env("RUNNER_OS"),"Windows")||
               !Regex.IsMatch(branch,@"\Abatch/[0-9]{8}(?:-[0-9]{3})+\z",RegexOptions.CultureInvariant)||
               !Regex.IsMatch(branch,@"-177(?:-|\z)",RegexOptions.CultureInvariant))throw Refused();
        }
        private static void Canonical(string path) {
            if(String.IsNullOrEmpty(path)||path.Length>240||path.Length<3||path[0]<'A'||path[0]>'Z'||path[1]!=':'||path[2]!='\\'||
                !Eq(path,Path.GetFullPath(path))||path.IndexOf('/')>=0||(path.Length>3&&path.EndsWith("\\",StringComparison.Ordinal)))throw Refused();
            foreach(char c in path){var u=CharUnicodeInfo.GetUnicodeCategory(c);if(u==UnicodeCategory.Control||u==UnicodeCategory.Format||u==UnicodeCategory.LineSeparator||u==UnicodeCategory.ParagraphSeparator)throw Refused();}
            foreach(string part in path.Substring(3).Split('\\')){
                if(part.Length==0){if(path.Length!=3)throw Refused();continue;}
                if(Eq(part,".")||Eq(part,"..")||part.EndsWith(".",StringComparison.Ordinal)||part.EndsWith(" ",StringComparison.Ordinal)||part.IndexOfAny(Path.GetInvalidFileNameChars())>=0)throw Refused();
            }
        }
        private static string CurrentOwner(){using(var id=WindowsIdentity.GetCurrent()){if(id.User==null)throw Refused();return id.User.Value;}}
        private static string GetVolume(string root){
            var name=new StringBuilder(128);var label=new StringBuilder(260);var fs=new StringBuilder(32);
            uint serial,max,flags;
            if(DriveType(root)!=3||!VolumeName(root,name,(uint)name.Capacity)||!VolumeInfo(root,label,(uint)label.Capacity,out serial,out max,out flags,fs,(uint)fs.Capacity)||!Eq(fs.ToString(),"NTFS"))throw Refused();
            return name.ToString();
        }
        private static void CheckTemp(string t){
            CheckHost();Canonical(t);
            if(t.Length==3||!Eq(t,Env("RUNNER_TEMP")))throw Refused();
            string root=Path.GetPathRoot(t),systemRoot=Path.GetPathRoot(Environment.SystemDirectory);
            if(String.Equals(root,systemRoot,StringComparison.OrdinalIgnoreCase)||
               String.Equals(GetVolume(root),GetVolume(systemRoot),StringComparison.OrdinalIgnoreCase))throw Refused();
        }
        private static void CheckHandle(SafeFileHandle handle,string expected,bool directory){
            if(handle==null||handle.IsInvalid||handle.IsClosed)throw Refused();
            Info info;var path=new StringBuilder(1024);
            uint count=FinalPath(handle,path,(uint)path.Capacity,0);
            if(count==0||count>=(uint)path.Capacity||!Eq(path.ToString(),"\\\\?\\"+expected)||
               !GetFileInformationByHandle(handle,out info)||(info.Attributes&AttrReparse)!=0||
               ((info.Attributes&AttrDirectory)!=0)!=directory||(!directory&&info.Links!=1))throw Refused();
        }
        private sealed class DirectoryChain:IDisposable{
            private readonly List<SafeFileHandle> handles=new List<SafeFileHandle>();
            public DirectoryChain(string path){
                Canonical(path);
                string root=Path.GetPathRoot(path),current=root;
                try{
                    Lock(current);
                    if(path.Length>3)foreach(string part in path.Substring(3).Split('\\')){current=Path.Combine(current,part);Lock(current);}
                }catch{Dispose();throw;}
            }
            private void Lock(string path){
                var h=OpenNative(path,ReadAttributes,3,IntPtr.Zero,OpenExisting,OpenReparse|BackupSemantics,IntPtr.Zero);
                try{CheckHandle(h,path,true);handles.Add(h);}
                catch{h.Dispose();throw;}
            }
            public void Dispose(){for(int i=handles.Count-1;i>=0;i--)handles[i].Dispose();handles.Clear();}
        }
        private static SA MakeSecurity(string sid,bool directory){
            // Descriptor is constructed internally: protected owner/current user + SYSTEM only.
            string rights=directory?"OICI":"";
            string sddl="O:"+sid+"D:P(A;"+rights+";FA;;;"+sid+")"+(Eq(sid,"S-1-5-18")?"":"(A;"+rights+";FA;;;SY)");
            IntPtr p;uint length;
            if(!ConvertDescriptor(sddl,1,out p,out length)||p==IntPtr.Zero||length<20||length>65536){if(p!=IntPtr.Zero)LocalFree(p);throw Refused();}
            return new SA{Length=(uint)Marshal.SizeOf<SA>(),Descriptor=p,InheritHandle=false};
        }
        private void CheckScope(string path){
            if(disposed||!path.StartsWith(basePath+"\\",StringComparison.Ordinal))throw Refused();
            Canonical(path);CheckTemp(temp);
            if(!Eq(owner,CurrentOwner()))throw Refused();
        }
        private static void CreateDirectoryOwned(string path,string sid){
            Canonical(path);
            using(var chain=new DirectoryChain(Path.GetDirectoryName(path))){
                SA sa=MakeSecurity(sid,true);
                try{if(!CreateDirectory(path,ref sa))throw Refused();}
                finally{LocalFree(sa.Descriptor);}
                using(var created=new DirectoryChain(path)){}
            }
        }
        private SyntheticRestore(string t,string sid){
            temp=t;owner=sid;
            basePath=Path.Combine(temp,"GGDP-REST05-"+Guid.NewGuid().ToString("N"));
            backupWorkspace=Path.Combine(basePath,"backup-lab","workspace");
            restoreWorkspace=Path.Combine(basePath,"restore-lab","restore-"+Guid.NewGuid().ToString("N"));
            cipherPath=Path.Combine(backupWorkspace,"work","config-backup-"+Guid.NewGuid().ToString("N")+".ggdpcfg");
            targetPath=Path.Combine(restoreWorkspace,"config","restored-fixture.conf");
            cachePath=Path.Combine(restoreWorkspace,"work","rest05-cache");
            // All descendant paths are immutable, exact internal UUID layout.
            foreach(string path in new[]{basePath,backupWorkspace,restoreWorkspace,cipherPath,targetPath,cachePath})Canonical(path);
            CreateDirectoryOwned(basePath,owner);
            ownedGuards.Add(new DirectoryChain(basePath));
        }
        public static SyntheticRestore CreateOwnedScope(){
            CheckHost();
            string t=Env("RUNNER_TEMP");CheckTemp(t);
            return new SyntheticRestore(t,CurrentOwner());
        }
        public string CreateChild(string role){
            // No public caller path or descriptor, and unknown role refused before metadata.
            string path,parentRole=null;
            switch(role){
                case "BackupLab":path=Path.Combine(basePath,"backup-lab");break;
                case "RestoreLab":path=Path.Combine(basePath,"restore-lab");break;
                case "Protected":path=Path.Combine(basePath,"protected");break;
                case "PriorCache":path=Path.Combine(basePath,"prior-synthetic-cache");break;
                case "BackupWorkspace":path=backupWorkspace;parentRole="BackupLab";break;
                case "RestoreWorkspace":path=restoreWorkspace;parentRole="RestoreLab";break;
                case "Cache":path=cachePath;parentRole="RestoreWorkspace";break;
                default:throw Refused();
            }
            CheckScope(path);
            if(created.Contains(role)||(parentRole!=null&&!created.Contains(parentRole)))throw Refused();
            CreateDirectoryOwned(path,owner);ownedGuards.Add(new DirectoryChain(path));created.Add(role);return path;
        }
        private static void Clear(byte[] b){if(b!=null)CryptographicOperations.ZeroMemory(b);}
        private static byte[] Derive(SecureString passphrase,byte[] salt) {
            if(passphrase==null||passphrase.Length<20||passphrase.Length>256)throw Refused();
            IntPtr pointer=IntPtr.Zero;char[] chars=null;byte[] bytes=null;
            try{
                pointer=Marshal.SecureStringToGlobalAllocUnicode(passphrase);
                chars=new char[passphrase.Length];Marshal.Copy(pointer,chars,0,chars.Length);
                bytes=new UTF8Encoding(false,true).GetBytes(chars);
                return Rfc2898DeriveBytes.Pbkdf2(bytes,salt,Rounds,HashAlgorithmName.SHA256,32);
            }finally{Clear(bytes);if(chars!=null)Array.Clear(chars,0,chars.Length);if(pointer!=IntPtr.Zero)Marshal.ZeroFreeGlobalAllocUnicode(pointer);}
        }
        private static byte[] ReadExact(FileStream stream,int length,Stopwatch timer,int ms) {
            if(stream.Length!=length)throw Refused();
            byte[] bytes=new byte[length];stream.Position=0;int position=0;
            try{
                while(position<length){
                    if(timer.ElapsedMilliseconds>=ms)throw Refused();
                    int n=stream.Read(bytes,position,length-position);if(n<=0)throw Refused();position+=n;
                }
                if(stream.ReadByte()!=-1||stream.Length!=length||timer.ElapsedMilliseconds>=ms)throw Refused();
                return bytes;
            }catch{Clear(bytes);throw;}
        }
        public void RestoreVerified(SecureString passphrase,int ms){
            if(disposed||restored||!created.Contains("BackupWorkspace")||!created.Contains("RestoreWorkspace")||!created.Contains("Cache")||ms<1||ms>15000)throw Refused();
            CheckScope(cipherPath);CheckScope(targetPath);
            var timer=Stopwatch.StartNew();byte[] cipher=null,key=null,plain=null,salt=null;
            // No caller file/stream. Exact immutable input/output paths and handles independently guarded.
            using(var inputChain=new DirectoryChain(Path.GetDirectoryName(cipherPath)))
            using(var outputChain=new DirectoryChain(Path.GetDirectoryName(targetPath)))
            using(var sourceHandle=OpenNative(cipherPath,GenericRead,1,IntPtr.Zero,OpenExisting,OpenReparse,IntPtr.Zero)){
                CheckHandle(sourceHandle,cipherPath,false);
                using(var source=new FileStream(sourceHandle,FileAccess.Read,4096,false)){
                    try{
                        cipher=ReadExact(source,Header+Known.Length+Tag,timer,ms);
                        if(!cipher.AsSpan(0,8).SequenceEqual(Magic)||BinaryPrimitives.ReadInt32LittleEndian(cipher.AsSpan(8,4))!=Rounds||
                           BinaryPrimitives.ReadInt32LittleEndian(cipher.AsSpan(12,4))!=Known.Length)throw Refused();
                        salt=cipher.AsSpan(16,16).ToArray();key=Derive(passphrase,salt);plain=new byte[Known.Length];
                        using(var gcm=new AesGcm(key)){gcm.Decrypt(cipher.AsSpan(32,12),cipher.AsSpan(Header,Known.Length),cipher.AsSpan(Header+Known.Length,Tag),plain,cipher.AsSpan(0,Header));}
                        if(!CryptographicOperations.FixedTimeEquals(plain,Known)||timer.ElapsedMilliseconds>=ms)throw Refused();
                        CheckHandle(sourceHandle,cipherPath,false);
                        SA sa=MakeSecurity(owner,false);
                        SafeFileHandle destinationHandle;
                        try{destinationHandle=CreatePrivateFile(targetPath,GenericWrite|ReadAttributes,0,ref sa,CreateNew,OpenReparse|WriteThrough,IntPtr.Zero);}
                        finally{LocalFree(sa.Descriptor);}
                        using(destinationHandle){
                            CheckHandle(destinationHandle,targetPath,false);
                            using(var destination=new FileStream(destinationHandle,FileAccess.Write,4096,false)){
                                if(destination.Length!=0||!destination.CanWrite)throw Refused();
                                destination.Write(plain,0,plain.Length);destination.Flush(true);
                                if(destination.Length!=Known.Length||timer.ElapsedMilliseconds>=ms)throw Refused();
                                CheckHandle(destinationHandle,targetPath,false);
                            }
                        }
                        restored=true;
                    }finally{Clear(cipher);Clear(key);Clear(plain);Clear(salt);}
                }
            }
        }
        public bool VerifyOwnOutput(int ms){
            CheckScope(targetPath);
            if(!restored||ms<1||ms>15000)return false;
            byte[] actual=null;
            using(var chain=new DirectoryChain(Path.GetDirectoryName(targetPath)))
            using(var h=OpenNative(targetPath,GenericRead,1,IntPtr.Zero,OpenExisting,OpenReparse,IntPtr.Zero)){
                CheckHandle(h,targetPath,false);
                using(var f=new FileStream(h,FileAccess.Read,4096,false)){
                    try{actual=ReadExact(f,Known.Length,Stopwatch.StartNew(),ms);CheckHandle(h,targetPath,false);return CryptographicOperations.FixedTimeEquals(actual,Known);}
                    finally{Clear(actual);}
                }
            }
        }
        public void Dispose(){if(disposed)return;disposed=true;for(int i=ownedGuards.Count-1;i>=0;i--)ownedGuards[i].Dispose();ownedGuards.Clear();}
        // Pure memory-only policy check; no caller stream or file API.
        public static bool IsExactSyntheticMemory(byte[] value){return value!=null&&value.Length==Known.Length&&CryptographicOperations.FixedTimeEquals(value,Known);}
    }
}
'@
    }
    return [Ggdp.Rest05.SyntheticRestore]
}
