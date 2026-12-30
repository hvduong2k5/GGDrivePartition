#requires -Version 7.2
# Microsoft PE/COFF format: https://learn.microsoft.com/windows/win32/debug/pe-format
# Read-only exact PE32+ AMD64 header and same-handle SHA256, never execute EXE.
. (Join-Path $PSScriptRoot '../com/COM-13.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-10.ps1')
function Resolve-Build10ExactChild {
    param([string]$Parent,[string]$Name,[bool]$Directory)
    $found=[Collections.Generic.List[string]]::new();$count=0
    foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($Parent)){
        $count++
        if($count -gt 4096){throw 'Artifact directory enumeration exceeded bound.'}
        if([IO.Path]::GetFileName($entry).Equals($Name,[StringComparison]::OrdinalIgnoreCase)){$found.Add($entry)}
    }
    if($found.Count -ne 1 -or [IO.Path]::GetFileName($found[0]) -cne $Name){throw 'Artifact path missing, ambiguous or case-aliased.'}
    $attributes=[IO.File]::GetAttributes($found[0])
    if(($attributes -band [IO.FileAttributes]::ReparsePoint) -or ([bool]($attributes -band [IO.FileAttributes]::Directory) -ne $Directory)){
        throw 'Artifact path has unsafe link or entry type.'
    }
    return $found[0]
}
function Invoke-Build10PeReader {
    param([string]$Path,[string]$ExpectedSHA256,[long]$ExpectedBytes,[ValidateRange(1,30)][int]$TimeoutSeconds=15)
    if(-not $IsWindows -or $ExpectedSHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or $ExpectedBytes -lt 1 -or $ExpectedBytes -gt 512MB){
        throw 'Invalid bounded artifact identity.'
    }
    if(-not ('Ggdp.Build10.PeReader' -as [type])){
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Build10 {
    public sealed class PeIdentity {
        public string Machine {get;set;}
        public string Format {get;set;}
        public long Bytes {get;set;}
        public string Sha256 {get;set;}
        public uint PeOffset {get;set;}
        public ushort Sections {get;set;}
        public ushort OptionalMagic {get;set;}
        public ushort MachineCode {get;set;}
        public ushort Subsystem {get;set;}
    }
    public static class PeReader {
        [StructLayout(LayoutKind.Sequential)]
        private struct FileInformation {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Created,Accessed,Written;
            public uint VolumeSerial,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
        }
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateFileW")]
        private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle file,out FileInformation info);
        [DllImport("kernel32.dll",SetLastError=true)]
        private static extern uint GetFileType(SafeFileHandle file);
        private static void Require(bool value,string message){if(!value)throw new InvalidDataException(message);}
        private static ushort U16(BinaryReader r,long offset){r.BaseStream.Position=offset;return r.ReadUInt16();}
        private static uint U32(BinaryReader r,long offset){r.BaseStream.Position=offset;return r.ReadUInt32();}
        private static PeIdentity Read(string path,long expectedBytes,string expectedSha) {
            // OPEN_EXISTING, GENERIC_READ, FILE_SHARE_READ, OPEN_REPARSE_POINT.
            using(var h=CreateFile(path,0x80000000u,1u,IntPtr.Zero,3u,0x00200000u,IntPtr.Zero)){
                if(h.IsInvalid)throw new Win32Exception(Marshal.GetLastWin32Error());
                FileInformation f;
                if(!GetFileInformationByHandle(h,out f))throw new Win32Exception(Marshal.GetLastWin32Error());
                Require(f.Links==1 && (f.Attributes&0x410u)==0 && GetFileType(h)==1u,"Unsafe artifact file handle.");
                ulong length=((ulong)f.SizeHigh<<32)|f.SizeLow;
                Require(length>0&&length<=512UL*1024*1024&&length==(ulong)expectedBytes,"Artifact bytes disagree with accepted identity.");
                using(var stream=new FileStream(h,FileAccess.Read))
                using(var r=new BinaryReader(stream,System.Text.Encoding.UTF8,true)){
                    Require(stream.Length==expectedBytes&&length>=64,"Truncated DOS header.");
                    Require(U16(r,0)==0x5a4d,"Missing MZ signature.");
                    uint pe=U32(r,0x3c);
                    Require(pe>=64&&pe<=1024*1024&&((ulong)pe+24)<=length,"Invalid bounded e_lfanew.");
                    Require(U32(r,pe)==0x00004550,"Missing PE signature.");
                    ushort machine=U16(r,(long)pe+4);
                    ushort sections=U16(r,(long)pe+6);
                    ushort optSize=U16(r,(long)pe+20);
                    ushort flags=U16(r,(long)pe+22);
                    Require(machine==0x8664,"Not IMAGE_FILE_MACHINE_AMD64.");
                    Require(sections>=1&&sections<=96,"Invalid section count.");
                    Require((flags&0x0002)!=0&&(flags&0x2100)==0,"Not an executable AMD64 image.");
                    ulong opt=(ulong)pe+24;
                    Require(optSize>=112&&optSize<=4096&&opt+optSize<=length,"Invalid PE optional header size.");
                    ushort magic=U16(r,(long)opt);
                    Require(magic==0x020b,"Not PE32+ (PE32 or other magic rejected).");
                    uint entry=U32(r,(long)opt+16);
                    uint sectionAlignment=U32(r,(long)opt+32);
                    uint fileAlignment=U32(r,(long)opt+36);
                    uint imageSize=U32(r,(long)opt+56);
                    uint headersSize=U32(r,(long)opt+60);
                    ushort subsystem=U16(r,(long)opt+68);
                    uint dirs=U32(r,(long)opt+108);
                    ulong table=opt+optSize;
                    ulong tableEnd=table+40UL*sections;
                    Require(dirs<=16&&112UL+8UL*dirs<=optSize,"Invalid data-directory count or size.");
                    Require(tableEnd<=length&&headersSize>=tableEnd&&headersSize<=length&&imageSize>=headersSize,
                        "Truncated or invalid section/header extent.");
                    Require(sectionAlignment>0&&fileAlignment>0&&entry>0&&entry<imageSize,"Invalid PE image alignment or entry point.");
                    bool entrySection=false;
                    for(int i=0;i<sections;i++){
                        long row=(long)table+40L*i;
                        uint virtualSize=U32(r,row+8);
                        uint address=U32(r,row+12);
                        uint rawSize=U32(r,row+16);
                        uint rawOffset=U32(r,row+20);
                        uint characteristics=U32(r,row+36);
                        if(rawSize>0)Require(rawOffset>=headersSize&&(ulong)rawOffset+rawSize<=length,"Section data outside file.");
                        ulong span=Math.Max((ulong)virtualSize,(ulong)rawSize);
                        if(span>0)Require(address>0&&(ulong)address+span<=imageSize,"Section data outside image.");
                        if((characteristics&0x20000000u)!=0&&entry>=address&&(ulong)entry<(ulong)address+span)entrySection=true;
                    }
                    Require(entrySection,"Entry point not in an executable section.");
                    // Hash the exact same locked, non-link ordinary file. No
                    // launch/load, no reliance on an earlier path-only hash.
                    stream.Position=0;
                    string digest=Convert.ToHexString(SHA256.HashData(stream)).ToLowerInvariant();
                    Require(stream.Length==expectedBytes&&digest==expectedSha,"Artifact digest disagrees with accepted identity.");
                    FileInformation after;
                    if(!GetFileInformationByHandle(h,out after))throw new Win32Exception(Marshal.GetLastWin32Error());
                    Require(after.Links==1&&(after.Attributes&0x410u)==0&&after.VolumeSerial==f.VolumeSerial&&after.IndexHigh==f.IndexHigh&&after.IndexLow==f.IndexLow,"Artifact file identity changed.");
                    return new PeIdentity {Machine="amd64",Format="PE32+",Bytes=stream.Length,Sha256=digest,
                        PeOffset=pe,Sections=sections,OptionalMagic=magic,MachineCode=machine,Subsystem=subsystem};
                }
            }
        }
        public static PeIdentity ReadBounded(string path,long bytes,string sha,int ms) {
            var task=Task.Run(()=>Read(path,bytes,sha));
            if(!task.Wait(ms))throw new TimeoutException("PE inspection timed out.");
            return task.GetAwaiter().GetResult();
        }
    }
}
'@
    }
    # Metadata + read-only hash in bounded caller wait. OS-stalled read cannot
    # be force-cancelled; caller uses dedicated private Windows lab only.
    return [Ggdp.Build10.PeReader]::ReadBounded($Path,$ExpectedBytes,$ExpectedSHA256,$TimeoutSeconds*1000)
}
function Get-BinaryArchitecture {
    <#
    .SYNOPSIS
    Inspect a physically present accepted BUILD-08 dist artifact. Revalidate
    workspace and direct BUILD-08 receipt, then parse same-handle exact SHA256.
    Returns static PE32+ AMD64 identity; not a runtime/execution claim.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(1,30)][int]$TimeoutSeconds=15
    )
    if(-not $IsWindows -or $Path -cnotmatch '\A[A-Za-z]:[\\/]' -or
        $Path.Substring(2) -match '[:<>"|?*\p{Cc}]|(^|[\\/])\.\.?([\\/]|$)|~[0-9]+'){throw 'Ordinary local exact artifact path required.'}
    # Use the exact dependency's own physical-local workspace and path guards
    # before enumerating any descendants (accepted candidate BUILD-08).
    $workspace=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    if($workspace -cne $WorkspaceRoot){throw 'Canonical reviewed workspace required.'}
    $target=Resolve-Build08Path -Path $Path -WorkspaceRoot $workspace
    $name=[IO.Path]::GetFileName($Path)
    $profileByName=[ordered]@{'rclone-stock.exe'='stock';'rclone-lite-core.exe'='core';'rclone-lite-plus.exe'='plus'}
    if(@($profileByName.Keys) -cnotcontains $name){throw 'Only exact stock/Core/Plus artifact names are supported.'}
    $expected=[IO.Path]::Combine($workspace,'dist',$name)
    if($Path -cne $expected -or -not (Test-PathWithinWorkspace -Path $expected -WorkspaceRoot $workspace)){
        throw 'Artifact is outside exact selected dist path or unsafe.'
    }
    $dist=Resolve-Build10ExactChild -Parent $workspace -Name 'dist' -Directory $true
    $actualPath=Resolve-Build10ExactChild -Parent $dist -Name $name -Directory $false
    if($actualPath -cne $expected){throw 'Artifact path spelling differs.'}
    # Accepted #88 owns provenance and actual file existence/length/hash.
    # Obtain direct fresh receipt, not a caller-forged object or stored path.
    $receipt=Test-ExecutableExists -Path $actualPath -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
    if($null -eq $receipt -or $receipt.Id -cne 'BUILD-08' -or $receipt.Status -cne 'PASS' -or
        $receipt.Profile -cne $target.Profile -or $receipt.Profile -cne $profileByName[$name] -or $receipt.Path -cne $actualPath -or $receipt.Artifact -cne ('dist/'+$name) -or
        ($receipt.Bytes -isnot [int] -and $receipt.Bytes -isnot [long]) -or $receipt.Bytes -lt 1 -or $receipt.Bytes -gt 512MB -or
        $receipt.Sha256 -isnot [string] -or $receipt.Sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or $receipt.NoExecution -isnot [bool] -or -not $receipt.NoExecution -or $receipt.RuntimeVerified -isnot [bool] -or $receipt.RuntimeVerified -or
        [string]$receipt.RunId -cnotmatch '\A[1-9][0-9]*\z' -or $receipt.TestedHead -cnotmatch '\A[0-9a-f]{40}\z' -or
        $receipt.DispatchHead -cnotmatch '\A[0-9a-f]{40}\z' -or [string]$receipt.ArtifactId -cnotmatch '\A[1-9][0-9]*\z' -or
        $receipt.ArtifactName -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._-]{0,199}\z' -or $receipt.ArchiveSha256 -cnotmatch '\A(?:sha256:)?[0-9a-f]{64}\z' -or
        ($receipt.ArchiveBytes -isnot [int] -and $receipt.ArchiveBytes -isnot [long]) -or $receipt.ArchiveBytes -lt 1 -or $receipt.ArchiveBytes -gt 512MB -or
        $receipt.Tag -cne 'v1.76.1' -or $receipt.Commit -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b'){
        throw 'Fresh accepted BUILD-08 artifact identity/refusal unavailable.'
    }
    # Recheck after provenance verification; private lab prevents concurrent
    # ancestor swaps, handle additionally denies final links/write/delete.
    $distAgain=Resolve-Build10ExactChild -Parent $workspace -Name 'dist' -Directory $true
    $pathAgain=Resolve-Build10ExactChild -Parent $distAgain -Name $name -Directory $false
    if($pathAgain -cne $actualPath -or -not (Test-PathWithinWorkspace -Path $pathAgain -WorkspaceRoot $workspace)){throw 'Artifact path changed.'}
    $pe=Invoke-Build10PeReader -Path $pathAgain -ExpectedSHA256 $receipt.Sha256 -ExpectedBytes $receipt.Bytes -TimeoutSeconds $TimeoutSeconds
    return [pscustomobject][ordered]@{
        Id='BUILD-10';Status='PASS';Profile=$receipt.Profile;Path=$pathAgain;Artifact=$receipt.Artifact
        Format=$pe.Format;Machine=$pe.Machine;MachineCode=('0x{0:x4}' -f $pe.MachineCode);OptionalMagic=('0x{0:x4}' -f $pe.OptionalMagic)
        PeOffset=$pe.PeOffset;Sections=$pe.Sections;Subsystem=$pe.Subsystem;Bytes=$pe.Bytes;Sha256=$pe.Sha256
        Tag=$receipt.Tag;Commit=$receipt.Commit;RunId=$receipt.RunId;TestedHead=$receipt.TestedHead;DispatchHead=$receipt.DispatchHead
        ArtifactId=$receipt.ArtifactId;ArtifactName=$receipt.ArtifactName;ArchiveSha256=$receipt.ArchiveSha256;ArchiveBytes=$receipt.ArchiveBytes
        RuntimeVerified=$false;NoExecution=$true;BuildExecuted=$false
    }
}
