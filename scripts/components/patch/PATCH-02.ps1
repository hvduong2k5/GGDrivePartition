#requires -Version 7.2
# Locate only the exact copied, pristine command registry for the accepted
# v1.76.1 lock. No patching, source execution, build or download here.
# Official byte pins verified from GitHub blobs at the locked commit:
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/all/all.go
# and cmd/mount/mount.go, cmd/cmount/mount.go. MOD-07 evidence supplies
# static Linux/Windows command relationship, not runtime proof.
. (Join-Path $PSScriptRoot '../com/COM-13.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
. (Join-Path $PSScriptRoot '../env/ENV-10.ps1')
function Resolve-Patch02ExactChild {
    param([string]$Parent,[string]$Name,[bool]$Directory)
    # Parent has already been verified in traversal order. Enumerate names
    # rather than open a case-insensitive alias. Never inspect unrelated bytes.
    $nameMatches=[Collections.Generic.List[string]]::new()
    $count=0
    foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($Parent)){
        $count++
        if($count -gt 4096){throw 'Command path enumeration exceeded safe bound.'}
        if([IO.Path]::GetFileName($entry).Equals($Name,[StringComparison]::OrdinalIgnoreCase)){$nameMatches.Add($entry)}
    }
    if($nameMatches.Count -ne 1 -or [IO.Path]::GetFileName($nameMatches[0]) -cne $Name){throw 'Command registry path missing, ambiguous or case-aliased.'}
    $attrs=[IO.File]::GetAttributes($nameMatches[0])
    if(($attrs -band [IO.FileAttributes]::ReparsePoint) -or ([bool]($attrs -band [IO.FileAttributes]::Directory) -ne $Directory)){
        throw 'Command registry path has unsafe link or entry type.'
    }
    return $nameMatches[0]
}
function Get-Patch02ReaderType {
    # Open only an existing local file, no reparse-follow final handle, and
    # reject hard links before reading any bytes. Bounded read caller wait.
    if(-not ('Ggdp.Patch02.ExactFile' -as [type])){
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Patch02 {
    public static class ExactFile {
        [StructLayout(LayoutKind.Sequential)]
        private struct FileInformation {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
            public uint VolumeSerial, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
        }
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="CreateFileW")]
        private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll", SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle file,out FileInformation info);
        [DllImport("kernel32.dll",SetLastError=true)]
        private static extern uint GetFileType(SafeFileHandle file);
        private static byte[] Read(string path,int cap) {
            using(var h=CreateFile(path,0x80000000u,1u,IntPtr.Zero,3u,0x00200000u,IntPtr.Zero)) {
                if(h.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
                FileInformation info;
                if(!GetFileInformationByHandle(h,out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
                if(info.Links!=1 || (info.Attributes & 0x410u)!=0 || GetFileType(h)!=1u)
                    throw new IOException("Unsafe registry file handle.");
                ulong length=((ulong)info.SizeHigh<<32)|info.SizeLow;
                if(length==0 || length>(ulong)cap) throw new IOException("Registry file exceeds byte bound.");
                using(var fs=new FileStream(h,FileAccess.Read)) {
                    var bytes=new byte[(int)length]; int pos=0;
                    while(pos<bytes.Length) {
                        int n=fs.Read(bytes,pos,bytes.Length-pos);
                        if(n==0) throw new IOException("Registry file truncated.");
                        pos+=n;
                    }
                    if(fs.ReadByte()!=-1) throw new IOException("Registry file grew.");
                    return bytes;
                }
            }
        }
        public static byte[] ReadBounded(string path,int cap,int ms) {
            var task=Task.Run(()=>Read(path,cap));
            if(!task.Wait(ms))throw new TimeoutException("Registry read timed out.");
            return task.GetAwaiter().GetResult();
        }
    }
}
'@
    }
    return [Ggdp.Patch02.ExactFile]
}
function Read-Patch02ExactFile {
    param([string]$Path,[string]$ExpectedSHA256,[int]$ExpectedBytes,[ValidateRange(1,10)][int]$TimeoutSeconds=5)
    if($ExpectedSHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or $ExpectedBytes -lt 1 -or $ExpectedBytes -gt 64KB){throw 'Invalid registry byte pin.'}
    $reader=Get-Patch02ReaderType
    # Local directory chain was already checked top down. File handle refuses
    # replacement/reparse/hardlink; caller requires private lab (not a path lock).
    $bytes=$reader::ReadBounded($Path,65536,$TimeoutSeconds*1000)
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    if($bytes.Length -ne $ExpectedBytes -or $digest -cne $ExpectedSHA256){throw 'Registry bytes differ from exact reviewed source pin.'}
    return [pscustomobject]@{SHA256=$digest;Bytes=$bytes.Length;Text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)}
}
function Locate-CommandRegistry {
    <#
    .SYNOPSIS
    Read-only locate of exact copied cmd/all/all.go. Requires the fresh direct
    SRC-12 copy result and independently chosen isolated lab. Returns Path,
    SHA256 and static mount facts. Never build or run upstream Go code.
    A copied receipt alone does not authenticate an arbitrary tree; all three
    relevant files are byte-pinned against the reviewed upstream commit.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Source,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][object]$VerifiedCopy,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(1,10)][int]$TimeoutSeconds=5
    )
    if(-not $IsWindows -or $VerifiedCopy -isnot [pscustomobject]){throw 'Fresh verified Windows SRC-12 copy required.'}
    foreach($key in @('Id','Status','Stage','Profile','Version','Archive','Commit','AuthenticatedDigest','Source','Destination','Files','Directories','Bytes','ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','DestinationContentHash','SourceBeforeMetadataHash','SourceAfterMetadataHash','DestinationMetadataHash','Reason')){
        if(@($VerifiedCopy.PSObject.Properties.Name) -cnotcontains $key){throw 'Incomplete SRC-12 copy receipt.'}
    }
    if($VerifiedCopy.Id -cne 'SRC-12' -or $VerifiedCopy.Status -cne 'PASS' -or $VerifiedCopy.Stage -cne 'complete' -or $null -ne $VerifiedCopy.Reason -or
        $VerifiedCopy.Profile -isnot [string] -or $VerifiedCopy.Profile -cnotin @('core','plus') -or $VerifiedCopy.Version -cne 'v1.76.1' -or
        $VerifiedCopy.Archive -cne 'rclone-v1.76.1.tar.gz' -or $VerifiedCopy.Commit -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -or
        $VerifiedCopy.AuthenticatedDigest -cne '94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2'){
        throw 'Copy receipt disagrees with exact reviewed source identity.'
    }
    foreach($key in @('Files','Directories','Bytes')){
        if(($VerifiedCopy.$key -isnot [int] -and $VerifiedCopy.$key -isnot [long]) -or $VerifiedCopy.$key -lt 1){throw 'Copy receipt counts invalid.'}
    }
    if($VerifiedCopy.Files -gt 100000 -or $VerifiedCopy.Directories -gt 100000 -or $VerifiedCopy.Bytes -gt 512MB){throw 'Copy receipt exceeds safe bounds.'}
    $contentKeys=@('ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','DestinationContentHash')
    $metadataKeys=@('SourceBeforeMetadataHash','SourceAfterMetadataHash','DestinationMetadataHash')
    foreach($key in ($contentKeys+$metadataKeys)){
        if($VerifiedCopy.$key -isnot [string] -or $VerifiedCopy.$key -cnotmatch '\A[0-9a-f]{64}\z'){throw 'Invalid copy manifest digest.'}
    }
    foreach($key in $contentKeys){if($VerifiedCopy.$key -cne $VerifiedCopy.ReferenceContentHash){throw 'Copy content manifest mismatch.'}}
    foreach($key in $metadataKeys){if($VerifiedCopy.$key -cne $VerifiedCopy.SourceBeforeMetadataHash){throw 'Copy metadata manifest mismatch.'}}
    $workspace=$null;$isolationStatus=$null
    if(-not (Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$workspace) -Status ([ref]$isolationStatus))){
        throw 'Verified dedicated source workspace isolation required.'
    }
    $expectedSource=[IO.Path]::Combine($workspace,'work',$VerifiedCopy.Profile,$VerifiedCopy.Version)
    $expectedOriginal=[IO.Path]::Combine($workspace,'upstream',$VerifiedCopy.Version)
    if($Source -cne $expectedSource -or $VerifiedCopy.Destination -cne $expectedSource -or $VerifiedCopy.Source -cne $expectedOriginal){
        throw 'Use the exact verified copied work tree, never the upstream tree.'
    }
    # No case collisions, aliases or links anywhere along the relevant chain.
    $work=Resolve-Patch02ExactChild -Parent $workspace -Name 'work' -Directory $true
    $profileDirectory=Resolve-Patch02ExactChild -Parent $work -Name $VerifiedCopy.Profile -Directory $true
    $copy=Resolve-Patch02ExactChild -Parent $profileDirectory -Name 'v1.76.1' -Directory $true
    if($copy -cne $expectedSource -or -not (Test-PathWithinWorkspace -Path $copy -WorkspaceRoot $workspace)){throw 'Unsafe copied source path.'}
    $cmd=Resolve-Patch02ExactChild -Parent $copy -Name 'cmd' -Directory $true
    $all=Resolve-Patch02ExactChild -Parent $cmd -Name 'all' -Directory $true
    $registry=Resolve-Patch02ExactChild -Parent $all -Name 'all.go' -Directory $false
    # Pinned cmd/all contains one Go source registry. Any alternate .go file,
    # differently cased alias, linked sibling, or unexpected subtree is refused.
    $entryCount=0
    foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($all)){
        $entryCount++
        if($entryCount -gt 64){throw 'Command registry directory exceeds safe bound.'}
        if([IO.Path]::GetFileName($entry) -cne 'all.go'){throw 'Unexpected alternate command registry entry.'}
    }
    $mountDir=Resolve-Patch02ExactChild -Parent $cmd -Name 'mount' -Directory $true
    $cmountDir=Resolve-Patch02ExactChild -Parent $cmd -Name 'cmount' -Directory $true
    $mountPath=Resolve-Patch02ExactChild -Parent $mountDir -Name 'mount.go' -Directory $false
    $cmountPath=Resolve-Patch02ExactChild -Parent $cmountDir -Name 'mount.go' -Directory $false
    $registryBytes=Read-Patch02ExactFile -Path $registry -ExpectedSHA256 '11e0282f2441fd9cde5dcc2944436a36ef23eee6ff1ea65deda4673f4652ebe5' -ExpectedBytes 3372 -TimeoutSeconds $TimeoutSeconds
    $mountBytes=Read-Patch02ExactFile -Path $mountPath -ExpectedSHA256 '78c92300cfedd22e0d8adbe1cd2e161ddeec5c69f11bb0e77712657a2faaf2df' -ExpectedBytes 2944 -TimeoutSeconds $TimeoutSeconds
    $cmountBytes=Read-Patch02ExactFile -Path $cmountPath -ExpectedSHA256 '0e3d83d65c545e38228a7746ccc656a5e82ec75dd3ed0a19b348658768ba140d' -ExpectedBytes 6528 -TimeoutSeconds $TimeoutSeconds
    # Exact bytes are authenticated against fixed code pins; inspect their
    # known static package, constraints and command registration patterns.
    $expectedCmount='cmount && ((linux && cgo) || (darwin && cgo) || (freebsd && cgo) || (openbsd && cgo) || windows)'
    if($registryBytes.Text -cnotmatch '(?m)^package all\r?$' -or $registryBytes.Text -cmatch '(?m)^//(?:go:build|\s*\+build)' -or
        $registryBytes.Text -cnotmatch '(?m)^\s*_\s+"github\.com/rclone/rclone/cmd/mount"\s*$' -or
        $registryBytes.Text -cnotmatch '(?m)^\s*_\s+"github\.com/rclone/rclone/cmd/cmount"\s*$' -or
        $mountBytes.Text -cnotmatch '(?m)^//go:build linux\r?$' -or $mountBytes.Text -cnotmatch '(?m)^package mount\r?$' -or
        $cmountBytes.Text -cnotmatch ('(?m)^//go:build '+[regex]::Escape($expectedCmount)+'\r?$') -or
        $cmountBytes.Text -cnotmatch '(?m)^package cmount\r?$' -or
        $cmountBytes.Text -cnotmatch 'github\.com/winfsp/cgofuse/fuse' -or
        $cmountBytes.Text -cnotmatch '(?m)^\s*cmountOnly := runtime\.GOOS != "linux"' -or
        $cmountBytes.Text -cnotmatch '(?m)^\s*name = "mount"\s*$' -or
        $cmountBytes.Text -cnotmatch '(?m)^\s*cmd\.Aliases = append\(cmd\.Aliases, "cmount"\)\s*$'){
        throw 'Reviewed command registry/static Windows registration relationship changed.'
    }
    return [pscustomobject][ordered]@{
        Id='PATCH-02';Status='PASS';Path=$registry;RelativePath='cmd/all/all.go';SHA256=$registryBytes.SHA256;Bytes=$registryBytes.Bytes
        Package='all';RegistryUnconditional=$true;Profile=$VerifiedCopy.Profile;Tag=$VerifiedCopy.Version
        UpstreamCommit=$VerifiedCopy.Commit;AuthenticatedDigest=$VerifiedCopy.AuthenticatedDigest;CopyContentManifestSHA256=$VerifiedCopy.DestinationContentHash
        MountBuild='linux';CmountBuild=$expectedCmount;MountSHA256=$mountBytes.SHA256;CmountSHA256=$cmountBytes.SHA256
        WindowsPrimaryCommand='mount';WindowsAlias='cmount';RuntimeVerified=$false;SourceMutated=$false;BuildExecuted=$false
    }
}
