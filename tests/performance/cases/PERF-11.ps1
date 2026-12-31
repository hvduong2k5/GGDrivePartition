#requires -Version 7.2
# PERF-11: genuine local NTFS sparse-fixture allocation measurement only.
# No arbitrary cache path, cache enumeration, Rclone executable or mount.
. (Join-Path $PSScriptRoot '../../../scripts/components/pkg/PKG-01.ps1')
# The accepted PKG-01 loader supplies COM-13, ENV-09/10 and PATCH-02.
$script:Perf11FixtureRegistry=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
function Get-Perf11NativeAllocationType {
    if (-not ('GGDP.Perf11.NativeAllocation' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Diagnostics;
using Microsoft.Win32.SafeHandles;

namespace GGDP.Perf11 {
    public sealed class Observation {
        public bool Supported;
        public bool Sparse;
        public long LogicalBytes;
        public long AllocatedBytes;
        public long AllocatedRangeBytes;
        public int AllocatedRangeCount;
        public uint VolumeSerial;
        public ulong FileIndex;
    }
    public static class NativeAllocation {
        private const uint ATTR_DIRECTORY=0x10, ATTR_SPARSE=0x200, ATTR_REPARSE=0x400;
        private const uint ATTR_COMPRESSED=0x800, ATTR_ENCRYPTED=0x4000;
        private const uint SUPPORTS_SPARSE=0x40, OPEN_REPARSE_POINT=0x00200000;
        private const uint GENERIC_READ=0x80000000, GENERIC_WRITE=0x40000000;
        private const uint CREATE_NEW=1, OPEN_EXISTING=3, FILE_SHARE_READ=1;
        private const uint SET_SPARSE=0x000900C4, QUERY_ALLOCATED_RANGES=0x000940CF;
        private const long LogicalLength=8L*1024L*1024L;
        private static readonly byte[] Marker=Encoding.ASCII.GetBytes("GGDP-PERF11-SYNTHETIC-v1");
        [StructLayout(LayoutKind.Sequential)]
        private struct FileInfo {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
            public uint VolumeSerial, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct StandardInfo {
            public long AllocationSize, EndOfFile;
            public uint NumberOfLinks;
            [MarshalAs(UnmanagedType.U1)] public bool DeletePending;
            [MarshalAs(UnmanagedType.U1)] public bool Directory;
        }
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true,EntryPoint="CreateFileW")]
        private static extern SafeFileHandle Open(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll",SetLastError=true)]
        private static extern uint GetFileType(SafeFileHandle h);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle h,out FileInfo info);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandleEx(SafeFileHandle h,int cls,out StandardInfo info,uint size);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="GetVolumeInformationByHandleW")]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetVolumeInformationByHandle(SafeFileHandle h,IntPtr name,uint nameSize,out uint serial,out uint maxComponent,out uint fsFlags,StringBuilder fsName,uint fsNameSize);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool DeviceIoControl(SafeFileHandle h,uint code,IntPtr input,uint inputSize,IntPtr output,uint outputSize,out uint bytes,IntPtr overlapped);
        [DllImport("kernel32.dll",SetLastError=true,EntryPoint="DeviceIoControl")]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool QueryRanges(SafeFileHandle h,uint code,[In] byte[] input,uint inputSize,[Out] byte[] output,uint outputSize,out uint bytes,IntPtr overlapped);
        private static void AddAllocatedRanges(SafeFileHandle h,Observation result) {
            // FILE_ALLOCATED_RANGE_BUFFER is two signed 64-bit integers.
            // Request only this exact synthetic logical interval; fail on
            // partial/more-data responses or an unbounded/malformed range list.
            byte[] input=new byte[16]; byte[] output=new byte[16*16];
            Buffer.BlockCopy(BitConverter.GetBytes(result.LogicalBytes),0,input,8,8);
            uint n;
            if(!QueryRanges(h,QUERY_ALLOCATED_RANGES,input,(uint)input.Length,output,(uint)output.Length,out n,IntPtr.Zero))
                throw NativeFailure();
            if(n==0 || n>output.Length || n%16!=0) throw new IOException("Invalid allocated range evidence.");
            long priorEnd=0,sum=0;
            for(int pos=0;pos<(int)n;pos+=16) {
                long begin=BitConverter.ToInt64(output,pos), len=BitConverter.ToInt64(output,pos+8);
                if(begin<priorEnd || len<=0 || begin>=result.LogicalBytes || len>result.LogicalBytes-begin)
                    throw new IOException("Invalid or overlapping allocated ranges.");
                priorEnd=begin+len;
                sum+=len;
            }
            result.AllocatedRangeBytes=sum;
            result.AllocatedRangeCount=(int)(n/16);
        }
        private static Exception NativeFailure() { return new Win32Exception(Marshal.GetLastWin32Error()); }
        private static ulong FileIndex(FileInfo i) { return ((ulong)i.IndexHigh<<32)|i.IndexLow; }
        private static FileInfo Guard(SafeFileHandle h) {
            if(h.IsInvalid) throw NativeFailure();
            // Obtain handle identity first; do not inspect a length or allocation
            // if the handle is not a single-link, ordinary disk file.
            if(GetFileType(h)!=1) throw new IOException("Fixture is not a disk file.");
            FileInfo i;
            if(!GetFileInformationByHandle(h,out i)) throw NativeFailure();
            if(i.Links!=1 || (i.Attributes&(ATTR_DIRECTORY|ATTR_REPARSE|ATTR_COMPRESSED|ATTR_ENCRYPTED))!=0)
                throw new IOException("Unsafe fixture file type or links.");
            return i;
        }
        private static bool SupportsSparse(SafeFileHandle h,uint expectedSerial) {
            var fsName=new StringBuilder(32); uint serial,maxComponent,fsFlags;
            if(!GetVolumeInformationByHandle(h,IntPtr.Zero,0,out serial,out maxComponent,out fsFlags,fsName,(uint)fsName.Capacity))
                throw NativeFailure();
            if(serial!=expectedSerial || !String.Equals(fsName.ToString(),"NTFS",StringComparison.Ordinal))
                throw new IOException("Fixture file not on expected NTFS volume.");
            return (fsFlags&SUPPORTS_SPARSE)!=0;
        }
        private static Observation Snapshot(SafeFileHandle h,FileInfo original) {
            FileInfo i=Guard(h);
            if(i.VolumeSerial!=original.VolumeSerial || FileIndex(i)!=FileIndex(original))
                throw new IOException("Fixture identity changed.");
            StandardInfo s;
            // FileStandardInfo = 1; the allocation field is not EOF.
            if(!GetFileInformationByHandleEx(h,1,out s,(uint)Marshal.SizeOf<StandardInfo>()))
                throw NativeFailure();
            if(s.NumberOfLinks!=1 || s.DeletePending || s.Directory ||
                s.EndOfFile<0 || s.EndOfFile>LogicalLength || s.AllocationSize<0 ||
                (((ulong)i.SizeHigh<<32)|i.SizeLow)!=(ulong)s.EndOfFile)
                throw new IOException("Unsafe or inconsistent standard file information.");
            return new Observation {
                Supported=true, Sparse=(i.Attributes&ATTR_SPARSE)!=0,
                LogicalBytes=s.EndOfFile, AllocatedBytes=s.AllocationSize,
                VolumeSerial=i.VolumeSerial, FileIndex=FileIndex(i)
            };
        }
        private static void ConfirmLeaf(string path) {
            if(!String.Equals(Path.GetFileName(path),"synthetic-cache.sparse",StringComparison.Ordinal))
                throw new IOException("Unexpected fixture filename.");
        }
        private static Observation Create(string path,Stopwatch clock,int ms) {
            CheckDeadline(clock,ms);
            ConfirmLeaf(path);
            // No overwrite even if the leaf appeared after caller preflight.
            using(var h=Open(path,GENERIC_READ|GENERIC_WRITE,0,IntPtr.Zero,CREATE_NEW,OPEN_REPARSE_POINT|0x80,IntPtr.Zero)) {
                CheckDeadline(clock,ms);
                FileInfo original=Guard(h);
                CheckDeadline(clock,ms);
                if(!SupportsSparse(h,original.VolumeSerial))
                    return new Observation { Supported=false };
                CheckDeadline(clock,ms);
                uint returned;
                if(!DeviceIoControl(h,SET_SPARSE,IntPtr.Zero,0,IntPtr.Zero,0,out returned,IntPtr.Zero)) {
                    int error=Marshal.GetLastWin32Error();
                    if(error==1 || error==50) return new Observation { Supported=false };
                    throw new Win32Exception(error);
                }
                // Mark sparse before setting EOF. Only nonzero marker bytes are
                // written; no dense fill of the remaining logical range.
                CheckDeadline(clock,ms);
                using(var fs=new FileStream(h,FileAccess.ReadWrite)) {
                    fs.SetLength(LogicalLength);
                    CheckDeadline(clock,ms);
                    fs.Position=0;
                    fs.Write(Marker,0,Marker.Length);
                    CheckDeadline(clock,ms);
                    fs.Flush(true);
                    CheckDeadline(clock,ms);
                    Observation observed=Snapshot(h,original);
                    CheckDeadline(clock,ms);
                    return observed;
                }
            }
        }
        private static Observation Measure(string path,uint volume,ulong index,Stopwatch clock,int ms) {
            CheckDeadline(clock,ms);
            ConfirmLeaf(path);
            // No writes or delete sharing; no final-component reparse following.
            using(var h=Open(path,GENERIC_READ,FILE_SHARE_READ,IntPtr.Zero,OPEN_EXISTING,OPEN_REPARSE_POINT,IntPtr.Zero)) {
                CheckDeadline(clock,ms);
                FileInfo original=Guard(h);
                CheckDeadline(clock,ms);
                if(original.VolumeSerial!=volume || FileIndex(original)!=index)
                    throw new IOException("Fixture no longer has the created file identity.");
                if(!SupportsSparse(h,volume)) return new Observation { Supported=false };
                CheckDeadline(clock,ms);
                Observation before=Snapshot(h,original);
                CheckDeadline(clock,ms);
                if(!before.Sparse || before.LogicalBytes!=LogicalLength) throw new IOException("Fixture sparse identity or EOF changed.");
                AddAllocatedRanges(h,before);
                CheckDeadline(clock,ms);
                using(var fs=new FileStream(h,FileAccess.Read)) {
                    var actual=new byte[Marker.Length];
                    int offset=0;
                    while(offset<actual.Length) {
                        CheckDeadline(clock,ms);
                        int n=fs.Read(actual,offset,actual.Length-offset);
                        CheckDeadline(clock,ms);
                        if(n==0) throw new IOException("Fixture marker truncated.");
                        offset+=n;
                    }
                    for(int i=0;i<actual.Length;i++)
                        if(actual[i]!=Marker[i]) throw new IOException("Fixture marker changed.");
                    fs.Position=LogicalLength-1;
                    if(fs.ReadByte()!=0 || fs.ReadByte()!=-1) throw new IOException("Synthetic hole or EOF changed.");
                    CheckDeadline(clock,ms);
                    Observation after=Snapshot(h,original);
                    CheckDeadline(clock,ms);
                    AddAllocatedRanges(h,after);
                    CheckDeadline(clock,ms);
                    if(!after.Sparse || after.LogicalBytes!=before.LogicalBytes ||
                       after.AllocatedBytes!=before.AllocatedBytes || after.AllocatedRangeBytes!=before.AllocatedRangeBytes ||
                       after.AllocatedRangeCount!=before.AllocatedRangeCount)
                       throw new IOException("Fixture allocation changed while measured.");
                    return after;
                }
            }
        }
        private static void CheckDeadline(Stopwatch clock,int ms) {
            if(clock.ElapsedMilliseconds>=ms) throw new TimeoutException("Local synchronous fixture operation exceeded elapsed budget.");
        }
        private static Observation Bounded(Func<Stopwatch,int,Observation> operation,int ms) {
            if(ms<1 || ms>10000) throw new ArgumentOutOfRangeException("ms");
            // No background operation. Synchronous local OS calls cannot be
            // forcibly interrupted here; the owning CI process-tree deadline
            // is the hard outer bound. Check once more after handle disposal.
            Stopwatch clock=Stopwatch.StartNew();
            CheckDeadline(clock,ms);
            Observation result=operation(clock,ms);
            CheckDeadline(clock,ms);
            return result;
        }
        public static Observation CreateBounded(string path,int ms) { return Bounded((clock,budget)=>Create(path,clock,budget),ms); }
        public static Observation MeasureBounded(string path,uint volume,ulong index,int ms) { return Bounded((clock,budget)=>Measure(path,volume,index,clock,budget),ms); }
    }
}
'@
    }
    return [GGDP.Perf11.NativeAllocation]
}
function Get-Perf11CanonicalTemp {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if(-not $IsWindows){throw 'PERF-11 Windows fixture only.'}
    $temp=ConvertTo-Pkg01CanonicalRoot -Root ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath())))
    Assert-Pkg01ExistingRoot -Root $temp -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($temp))
    if($drive.DriveType -ne [IO.DriveType]::Fixed -or -not $drive.IsReady -or
       -not [string]::Equals($drive.DriveFormat,'NTFS',[StringComparison]::Ordinal)){throw 'Verified fixed NTFS fixture volume required.'}
    return $temp
}
function New-Perf11ExclusiveDirectory {
    param([string]$Parent,[string]$Leaf,[string]$Boundary,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    if($Leaf -cnotmatch '\A(?:GGDP-PERF11-[0-9a-f]{32}|lab|workspace|protected)\z'){throw 'Unexpected fixture directory leaf.'}
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $target=[IO.Path]::Combine($Parent,$Leaf)
    if($target.Length -gt 220 -or -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $Boundary)){throw 'Unsafe synthetic directory target.'}
    $native=Get-Pkg01NativeDirectoryType
    $native::CreateNew($target)
    $actual=Resolve-Patch02ExactChild -Parent $Parent -Name $Leaf -Directory $true
    if(-not [string]::Equals($actual,$target,[StringComparison]::Ordinal)){throw 'Fixture directory changed.'}
    $entries=[IO.Directory]::EnumerateFileSystemEntries($target).GetEnumerator()
    try {if($entries.MoveNext()){throw 'New fixture directory not empty.'}}finally{$entries.Dispose()}
    return $target
}
function New-Perf11ExactMarker {
    param([string]$Path,[string]$Boundary,[string]$Text)
    if(-not (Test-PathWithinWorkspace -Path $Path -WorkspaceRoot $Boundary)){throw 'Invalid synthetic marker path.'}
    $bytes=[Text.Encoding]::ASCII.GetBytes($Text)
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
}
function Assert-Perf11ExactMarker {
    param([string]$Parent,[string]$Leaf,[string]$Text)
    # Native single-link, no final reparse following; read only exact known marker.
    $path=Resolve-Patch02ExactChild -Parent $Parent -Name $Leaf -Directory $false
    $reader=Get-Patch02ReaderType
    $data=$reader::ReadBounded($path,256,3000)
    if(-not [string]::Equals([Text.Encoding]::ASCII.GetString($data),$Text,[StringComparison]::Ordinal)){throw 'Synthetic marker mismatch.'}
}
function Get-Perf11OperationBudget {
    param([Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $left=[long]($TimeoutSeconds*1000)-$Clock.ElapsedMilliseconds
    if($left -lt 1){throw 'Synthetic allocation deadline exceeded.'}
    return [int][Math]::Min(10000L,$left)
}
function Get-Perf11FixtureScope {
    param([string]$Id,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    # Registry is process-local. No external path or caller receipt accepted.
    if($Id -cnotmatch '\A[0-9a-f]{32}\z' -or -not $script:Perf11FixtureRegistry.ContainsKey($Id)){throw 'Unregistered fixture.'}
    $record=$script:Perf11FixtureRegistry[$Id]
    $temp=Get-Perf11CanonicalTemp -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    if(-not [string]::Equals($temp,$record.Temp,[StringComparison]::Ordinal)){throw 'Temp scope changed.'}
    $base=Resolve-Patch02ExactChild -Parent $temp -Name ('GGDP-PERF11-'+$Id) -Directory $true
    $lab=Resolve-Patch02ExactChild -Parent $base -Name 'lab' -Directory $true
    $workspace=Resolve-Patch02ExactChild -Parent $lab -Name 'workspace' -Directory $true
    $protected=Resolve-Patch02ExactChild -Parent $base -Name 'protected' -Directory $true
    if(-not [string]::Equals($base,$record.Base,[StringComparison]::Ordinal) -or
       -not [string]::Equals($workspace,$record.Workspace,[StringComparison]::Ordinal) -or
       -not [string]::Equals($protected,$record.Protected,[StringComparison]::Ordinal)){throw 'Fixture scope changed.'}
    Assert-Perf11ExactMarker -Parent $base -Leaf '.perf11-owner' -Text ('GGDP PERF-11 disposable '+$Id)
    Assert-Perf11ExactMarker -Parent $workspace -Leaf '.ggdrivepartition-workspace' -Text 'GGDrivePartition dedicated workspace v1'
    Assert-Perf11ExactMarker -Parent $protected -Leaf 'sentinel.txt' -Text 'GGDP PERF-11 synthetic protected sentinel'
    $verified=$null;$status=$null
    if(-not (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $lab -ProtectedRoots @($protected) -CanonicalPath ([ref]$verified) -Status ([ref]$status)) -or
       -not [string]::Equals($verified,$workspace,[StringComparison]::Ordinal) -or $status -cne 'Isolated'){throw 'Fixture isolation unverified.'}
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    return $record
}
function New-Perf11SyntheticAllocationFixture {
    [CmdletBinding()]
    param([switch]$ConfirmSyntheticFixtureOnly,[ValidateRange(10,90)][int]$TimeoutSeconds=45)
    if(-not $ConfirmSyntheticFixtureOnly){throw 'Explicit synthetic-only fixture confirmation required.'}
    if($script:Perf11FixtureRegistry.Count -ge 4){throw 'Synthetic fixture count bound.'}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $temp=Get-Perf11CanonicalTemp -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $id=[Guid]::NewGuid().ToString('N')
    $base=New-Perf11ExclusiveDirectory -Parent $temp -Leaf ('GGDP-PERF11-'+$id) -Boundary $temp -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $lab=New-Perf11ExclusiveDirectory -Parent $base -Leaf 'lab' -Boundary $base -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $workspace=New-Perf11ExclusiveDirectory -Parent $lab -Leaf 'workspace' -Boundary $base -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $protected=New-Perf11ExclusiveDirectory -Parent $base -Leaf 'protected' -Boundary $base -Clock $clock -TimeoutSeconds $TimeoutSeconds
    New-Perf11ExactMarker -Path ([IO.Path]::Combine($base,'.perf11-owner')) -Boundary $base -Text ('GGDP PERF-11 disposable '+$id)
    New-Perf11ExactMarker -Path ([IO.Path]::Combine($workspace,'.ggdrivepartition-workspace')) -Boundary $workspace -Text 'GGDrivePartition dedicated workspace v1'
    New-Perf11ExactMarker -Path ([IO.Path]::Combine($protected,'sentinel.txt')) -Boundary $protected -Text 'GGDP PERF-11 synthetic protected sentinel'
    $record=[pscustomobject]@{Temp=$temp;Base=$base;Workspace=$workspace;Protected=$protected;VolumeSerial=$null;FileIndex=$null;Ready=$false}
    $script:Perf11FixtureRegistry.Add($id,$record)
    # Verify scope and owner before any sparse file write.
    $null=Get-Perf11FixtureScope -Id $id -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $path=[IO.Path]::Combine($workspace,'synthetic-cache.sparse')
    if($path.Length -gt 240 -or -not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $workspace)){throw 'Unsafe sparse fixture path.'}
    $native=Get-Perf11NativeAllocationType
    $created=$native::CreateBounded($path,(Get-Perf11OperationBudget -Clock $clock -TimeoutSeconds $TimeoutSeconds))
    $record.VolumeSerial=$created.VolumeSerial;$record.FileIndex=$created.FileIndex
    $record.Ready=($created.Supported -and $created.Sparse -and $created.LogicalBytes -eq 8MB)
    Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
    return [pscustomobject]@{Id='PERF-11';Status='BLOCKED';FixtureId=$id;SyntheticFixtureCreated=$record.Ready;SparseSupportObserved=$created.Supported;ActualCacheMeasured=$false;NoRcloneExecutableRun=$true;NoMount=$true}
}
function Measure-CacheDiskAllocation {
    [CmdletBinding()]
    param([object]$FixtureId,[switch]$ConfirmSyntheticFixtureOnly,[ValidateRange(10,90)][int]$TimeoutSeconds=45)
    $r=[ordered]@{Id='PERF-11';Status='BLOCKED';ActualAcceptance='BLOCKED';Reason='Explicit registered synthetic fixture required';LocalFixtureMeasured=$false;LogicalBytes=$null;AllocatedBytes=$null;AllocatedRangeBytes=$null;AllocatedRangeCount=$null;SparseAttributeObserved=$false;IdentityVerified=$false;AllocationDistinguished=$false;Method='GetFileInformationByHandleEx(FileStandardInfo) with FSCTL_QUERY_ALLOCATED_RANGES';ActualCacheMeasured=$false;ActualRuntimeVerified=$false;NoRealCacheScan=$true;NoRcloneExecutableRun=$true;NoMount=$true;NoNetwork=$true;NoWrites=$true}
    if(-not $ConfirmSyntheticFixtureOnly -or $FixtureId -isnot [string] -or $FixtureId -cnotmatch '\A[0-9a-f]{32}\z'){return [pscustomobject]$r}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    try {
        $record=Get-Perf11FixtureScope -Id $FixtureId -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not $record.Ready){$r.Reason='Sparse fixture unsupported or incomplete';return [pscustomobject]$r}
        $path=Resolve-Patch02ExactChild -Parent $record.Workspace -Name 'synthetic-cache.sparse' -Directory $false
        if(-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $record.Workspace)){throw 'Synthetic file outside scope.'}
        $native=Get-Perf11NativeAllocationType
        $result=$native::MeasureBounded($path,[uint32]$record.VolumeSerial,[uint64]$record.FileIndex,(Get-Perf11OperationBudget -Clock $clock -TimeoutSeconds $TimeoutSeconds))
        Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
        if(-not $result.Supported -or -not $result.Sparse -or $result.LogicalBytes -ne 8MB){throw 'Sparse measurement unsupported or unexpected.'}
        # No allocation win inferred without an actual nonzero, smaller byte count.
        if($result.AllocatedBytes -le 0 -or $result.AllocatedBytes -ge $result.LogicalBytes -or
           $result.AllocatedRangeBytes -le 0 -or $result.AllocatedRangeBytes -ge $result.LogicalBytes -or $result.AllocatedRangeCount -lt 1){$r.Reason='Native allocation not distinguished from logical length';return [pscustomobject]$r}
        $r.LogicalBytes=[long]$result.LogicalBytes;$r.AllocatedBytes=[long]$result.AllocatedBytes
        $r.AllocatedRangeBytes=[long]$result.AllocatedRangeBytes;$r.AllocatedRangeCount=[int]$result.AllocatedRangeCount
        $r.SparseAttributeObserved=$true;$r.IdentityVerified=$true;$r.AllocationDistinguished=$true;$r.LocalFixtureMeasured=$true
        $r.Reason='Local synthetic sparse allocation observed; actual mount/cache acceptance still blocked'
    }catch{$r.Reason='Synthetic scope, identity or native measurement refused'}
    return [pscustomobject]$r
}
