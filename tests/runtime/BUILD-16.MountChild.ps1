#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ArtifactPath,[Parameter(Mandatory)][string]$WorkspaceRoot,
    [Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][string]$ProtectedRoot,
    [Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Config,[Parameter(Mandatory)][string]$Name,
    [Parameter(Mandatory)][string]$ExpectedSha256,[Parameter(Mandatory)][int]$ExpectedBytes,[Parameter(Mandatory)][string]$Letter,
    [Parameter(Mandatory)][string]$Label,[Parameter(Mandatory)][string]$ArtifactSha256,[Parameter(Mandatory)][long]$ArtifactBytes,
    [Parameter(Mandatory)][string]$EvidencePath
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
# Dedicated child only, no personal system/console. Parent verified exact
# reviewed checkout and supervises entire child tree with a strict deadline.
if(-not $IsWindows -or $env:GGDP_BUILD16_HELPER -cne 'true' -or $env:GGDP_BUILD16_APPROVED -cne 'true' -or
   $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
   $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
   $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_RUNTIME_LAB_TASK -cne '096' -or
   $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '-096(?:-|\z)' -or
   $env:GGDP_RUNTIME_LAB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or $env:RUNNER_OS -cne 'Windows' -or
   [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64'){throw 'BLOCKED: private #096 helper only.'}
if(Test-Path Env:GGDP_ARTIFACT_READ_TOKEN){throw 'Credential environment refused.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
$workspace=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots @($ProtectedRoot)
$target=Resolve-Build08Path -Path $ArtifactPath -WorkspaceRoot $workspace
$pin=Get-Build08AcceptedArtifact -Profile $target.Profile
if($pin.Sha256 -cne $ArtifactSha256 -or $pin.Bytes -ne $ArtifactBytes -or $ArtifactSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
   (Get-Sha256 -Path $ArtifactPath) -cne $pin.Sha256 -or ([IO.FileInfo]::new($ArtifactPath)).Length -ne $pin.Bytes){throw 'Exact retained artifact mismatch.'}
$private=[IO.Path]::GetDirectoryName($Source)
if($private -cne [IO.Path]::GetFullPath($private) -or [IO.Path]::GetDirectoryName($private) -cne [IO.Path]::Combine($workspace,'work') -or
   [IO.Path]::GetFileName($private) -cnotmatch '\Abuild14-version-[0-9a-f]{32}\z' -or $Source -cne [IO.Path]::Combine($private,'local-source') -or
   $Config -cne [IO.Path]::Combine($private,'home','rclone-version.conf') -or $EvidencePath -cne [IO.Path]::Combine($private,'mount.actual.json') -or
   $Name -cnotmatch '\Aggdp-[0-9a-f]{32}\.bin\z' -or $ExpectedBytes -lt 1 -or $ExpectedBytes -gt 1024 -or
   $ExpectedSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or $Letter -cnotmatch '\A[D-Y]:\z' -or $Label -cnotmatch '\AGGDP[A-F0-9]{8}\z'){
    throw 'Exact private fixture scope refused.'
}
$fixturePath=[IO.Path]::Combine($Source,$Name)
foreach($path in @($private,$Source,$Config,$EvidencePath,$fixturePath)){
    if(-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $workspace)){throw 'Unsafe fixture path.'}
}
if((Test-Path -LiteralPath $EvidencePath) -or ([IO.FileInfo]::new($Config)).Length -ne 0 -or
   $env:RCLONE_CONFIG -cne $Config -or @([IO.Directory]::EnumerateFileSystemEntries($Source)).Count -ne 1 -or
   ([IO.FileInfo]::new($fixturePath)).Length -ne $ExpectedBytes -or (Get-Sha256 -Path $fixturePath) -cne $ExpectedSha256){
    throw 'Fresh empty config / immutable one-file fixture required.'
}
Assert-Build16WinFsp
if(-not (Test-DriveLetterAvailable -Letter $Letter -TimeoutSeconds 5)){throw 'Unused letter preflight refused.'}
Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.ComponentModel;
using System.Text;
namespace Ggdp.Build16 {
    // Dedicated helper allocates its own console, never touches parent or other
    // sessions. A nonzero process group receives CTRL_BREAK_EVENT only.
    public sealed class MountProcess : IDisposable {
        [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
        private struct StartInfo {
            public uint cb;
            public string reserved,desktop,title;
            public uint x,y,xSize,ySize,xChars,yChars,fill,flags;
            public ushort show, reserved2;
            public IntPtr reservedPtr,input,output,error;
        }
        [StructLayout(LayoutKind.Sequential)] private struct Info {
            public IntPtr process,thread; public uint pid,tid;
        }
        [DllImport("kernel32.dll", SetLastError=true)] private static extern bool FreeConsole();
        [DllImport("kernel32.dll", SetLastError=true)] private static extern bool AllocConsole();
        [DllImport("kernel32.dll", SetLastError=true)] private static extern bool GenerateConsoleCtrlEvent(uint evt,uint group);
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="CreateProcessW")]
        private static extern bool CreateProcess(string app,StringBuilder args,IntPtr tsa,IntPtr psa,bool inherit,uint flags,IntPtr env,string cwd,ref StartInfo si,out Info pi);
        [DllImport("kernel32.dll", SetLastError=true)] private static extern uint WaitForSingleObject(IntPtr h,uint ms);
        [DllImport("kernel32.dll", SetLastError=true)] private static extern bool GetExitCodeProcess(IntPtr h,out uint code);
        [DllImport("kernel32.dll", SetLastError=true)] private static extern bool CloseHandle(IntPtr h);
        [DllImport("kernel32.dll", SetLastError=true)] private static extern bool TerminateProcess(IntPtr h,uint code);
        private IntPtr handle; private uint pid; private bool console;
        private MountProcess(){}
        // Microsoft CRT argv quoting: double backslashes before a quote or
        // terminal delimiter. No shell and lpApplicationName is fixed.
        private static string Quote(string value) {
            var b=new StringBuilder("\""); int slash=0;
            foreach(char c in value) {
                if(c=='\\'){slash++;continue;}
                if(c=='"'){b.Append('\\',2*slash+1); b.Append('"');slash=0;continue;}
                b.Append('\\',slash);slash=0;b.Append(c);
            }
            b.Append('\\',2*slash);b.Append('"');return b.ToString();
        }
        public static MountProcess Start(string exe,string[] argv,string cwd) {
            var p=new MountProcess();
            // Only this disposable helper detaches its inherited console.
            FreeConsole();
            if(!AllocConsole())throw new Win32Exception(Marshal.GetLastWin32Error());
            p.console=true;
            try {
                var cmd=new StringBuilder(Quote(exe));
                foreach(string v in argv)cmd.Append(' ').Append(Quote(v));
                var si=new StartInfo();si.cb=(uint)Marshal.SizeOf<StartInfo>(); Info info;
                // CREATE_NEW_PROCESS_GROUP, no inherited redirected handles,
                // no new console (which would ignore the process-group flag).
                if(!CreateProcess(exe,cmd,IntPtr.Zero,IntPtr.Zero,false,0x200u,IntPtr.Zero,cwd,ref si,out info))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                p.handle=info.process;p.pid=info.pid;CloseHandle(info.thread);
                return p;
            }catch{p.Dispose();throw;}
        }
        public bool Exited {get{return Wait(0);}}
        public bool Wait(uint ms) {
            uint result=WaitForSingleObject(handle,ms);
            if(result==0)return true;if(result==258)return false;
            throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        public uint ExitCode {get{uint code;if(!GetExitCodeProcess(handle,out code))throw new Win32Exception(Marshal.GetLastWin32Error());return code;}}
        public void Interrupt() {
            if(pid==0 || Exited || !GenerateConsoleCtrlEvent(1,pid))throw new InvalidOperationException("Targeted control-break failed.");
        }
        public bool ForceOwnProcess() {
            if(Exited)return true;
            return TerminateProcess(handle,1)&&Wait(5000);
        }
        public void Dispose(){
            if(handle!=IntPtr.Zero){CloseHandle(handle);handle=IntPtr.Zero;}
            if(console){FreeConsole();console=false;}
        }
    }
}
'@
$process=$null
$result=[ordered]@{Id='BUILD-16';Status='FAIL';Letter=$Letter;Label=$Label;FileSystem=$null;MountVisible=$false;ReadVerified=$false;ReadSHA256=$null;ReadBytes=$null;
    WriteRefused=$false;GracefulSignal=$false;UnmountVerified=$false;ExitCode=$null;ForcedCleanup=$false}
try{
    $argv=Get-Build16MountArgs -Config $Config -Source $Source -Letter $Letter -Label $Label
    if(-not (Test-DriveLetterAvailable -Letter $Letter -TimeoutSeconds 5)){throw 'Drive letter became occupied.'}
    $process=[Ggdp.Build16.MountProcess]::Start($ArtifactPath,[string[]]$argv,$private)
    $deadline=[DateTime]::UtcNow.AddSeconds(20)
    while([DateTime]::UtcNow -lt $deadline){
        if($process.Exited){throw 'Owned mount exited early.'}
        if([Environment]::GetLogicalDrives() -contains ($Letter+'\')){
            $volume=[IO.DriveInfo]::new($Letter)
            if($volume.IsReady){
                if($volume.DriveFormat -cne 'FUSE-rclone' -or $volume.VolumeLabel -cne $Label){throw 'Unexpected volume; do not access.'}
                $result.MountVisible=$true;$result.FileSystem=$volume.DriveFormat;break
            }
        }
        Start-Sleep -Milliseconds 200
    }
    if(-not $result.MountVisible){throw 'Mount readiness deadline.'}
    $root=$Letter+'\'
    function Assert-Build16Volume {
        if($process.Exited){throw 'Owned process exited.'}
        $vol=[IO.DriveInfo]::new($Letter)
        if(-not $vol.IsReady -or $vol.DriveFormat -cne 'FUSE-rclone' -or $vol.VolumeLabel -cne $Label){throw 'Owned volume changed.'}
    }
    Assert-Build16Volume
    $mounted=[IO.Path]::Combine($root,$Name)
    function Read-Build16MountedFixture {
        param([string]$File)
        $stream=[IO.File]::Open($File,'Open','Read','Read')
        try{
            if($stream.Length -ne $ExpectedBytes){throw 'Unexpected bounded mounted fixture length.'}
            $buffer=[byte[]]::new($ExpectedBytes);$offset=0
            while($offset -lt $buffer.Length){$count=$stream.Read($buffer,$offset,$buffer.Length-$offset);if($count -le 0){throw 'Mounted short read.'};$offset+=$count}
            if($stream.ReadByte() -ne -1){throw 'Mounted long read.'}
            return ,$buffer
        }finally{$stream.Dispose()}
    }
    $read=Read-Build16MountedFixture -File $mounted
    $result.ReadSHA256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($read)).ToLowerInvariant()
    $result.ReadBytes=$read.Length
    if($read.Length -ne $ExpectedBytes -or $result.ReadSHA256 -cne $ExpectedSha256){throw 'Mounted synthetic read mismatch.'}
    $result.ReadVerified=$true
    Assert-Build16Volume
    # Only a new synthetic filename on our verified private volume; no edit
    # of the original fixture. Require access denied/write protected, not
    # arbitrary I/O failure. Unexpected success fails the lab, no deletion.
    $writePath=[IO.Path]::Combine($root,('write-denied-'+[guid]::NewGuid().ToString('N')+'.bin'))
    $writer=$null
    try{
        $writer=[IO.File]::Open($writePath,'CreateNew','Write','None')
    }catch [UnauthorizedAccessException]{$result.WriteRefused=$true}
    catch [IO.IOException]{if(($_.Exception.HResult -band 0xffff) -in @(5,19)){$result.WriteRefused=$true}else{throw}}
    finally{if($null -ne $writer){$writer.Dispose()}}
    if(-not $result.WriteRefused){throw 'Read-only mount unexpectedly allowed creation.'}
    Assert-Build16Volume
    $readAgain=Read-Build16MountedFixture -File $mounted
    if([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($readAgain)).ToLowerInvariant() -cne $ExpectedSha256){throw 'Read after write refusal mismatch.'}
    $process.Interrupt();$result.GracefulSignal=$true
    if(-not $process.Wait(15000)){throw 'Targeted control-break shutdown deadline.'}
    $result.ExitCode=$process.ExitCode
    # Pinned Rclone atexit_other exits UncategorizedError=1 on Windows
    # interrupt; natural clean FUSE shutdown may return zero.
    if($result.ExitCode -notin @(0,1)){throw 'Unexpected shutdown exit.'}
    $deadline=[DateTime]::UtcNow.AddSeconds(10)
    while([DateTime]::UtcNow -lt $deadline){
        if(-not ([Environment]::GetLogicalDrives() -contains $root)){$result.UnmountVerified=$true;break}
        Start-Sleep -Milliseconds 200
    }
    if(-not $result.UnmountVerified -or -not (Test-DriveLetterAvailable -Letter $Letter -TimeoutSeconds 5)){throw 'Mount letter still present.'}
    if(@([IO.Directory]::EnumerateFileSystemEntries($Source)).Count -ne 1 -or (Get-Sha256 -Path $fixturePath) -cne $ExpectedSha256){throw 'Local source changed.'}
    $result.Status='PASS'
}catch{
    $result.Status='FAIL'
}finally{
    if($null -ne $process){
        try{
            if(-not $process.Exited){
                $result.ForcedCleanup=$true
                try{$process.Interrupt();$null=$process.Wait(5000)}catch{}
                if(-not $process.Exited){$null=$process.ForceOwnProcess()}
                $result.Status='FAIL'
            }
        }catch{$result.Status='FAIL';$result.ForcedCleanup=$true}
        finally{$process.Dispose()}
    }
}
# Evidence after console detach; parent consumes only private verified JSON.
Write-JsonFile -Path $EvidencePath -Data $result
if($result.Status -cne 'PASS'){exit 1}
exit 0
