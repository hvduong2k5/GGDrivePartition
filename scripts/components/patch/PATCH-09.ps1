#requires -Version 7.2
# Exact guarded gofmt over both already-patched work registries only.
# The generated Go is already canonical: run verified gofmt on the exact
# bytes and require byte-identical output. If a formatter would change them,
# block for review; never format upstream, another file, or use gofmt -w.
# Official reviewed portable toolchain: https://go.dev/dl/
function Get-Patch09NativeType {
    if (-not ('Ggdp.Patch09.SafeFormatter' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.ComponentModel;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Patch09 {
    public static class SafeFormatter {
        [StructLayout(LayoutKind.Sequential)]
        private struct FileInfoNative {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
            public uint VolumeSerial, SizeHigh, SizeLow, Links, IndexHigh, IndexLow;
        }
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="CreateFileW")]
        private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        [DllImport("kernel32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle file,out FileInfoNative info);
        [DllImport("kernel32.dll",SetLastError=true)]
        private static extern uint GetFileType(SafeFileHandle file);
        // Caller verifies exact local path and all ancestors first. Keep a
        // read/share-read-only handle open to prevent writes/deletes during use.
        public static FileStream OpenReadGuard(string path,long cap) {
            var handle=CreateFile(path,0x80000000u,1u,IntPtr.Zero,3u,0x00200000u,IntPtr.Zero);
            try {
                if(handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
                FileInfoNative info;
                if(!GetFileInformationByHandle(handle,out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
                ulong size=((ulong)info.SizeHigh<<32)|info.SizeLow;
                if(info.Links!=1 || (info.Attributes&0x410u)!=0 || GetFileType(handle)!=1u || size==0 || size>(ulong)cap)
                    throw new IOException("Unsafe or oversize file handle.");
                return new FileStream(handle,FileAccess.Read);
            } catch {handle.Dispose();throw;}
        }
        private static async Task<byte[]> ReadBounded(Stream stream,int cap,CancellationToken token) {
            using(var buffer=new MemoryStream()) {
                byte[] chunk=new byte[4096];
                for(;;) {
                    int n=await stream.ReadAsync(chunk,0,chunk.Length,token).ConfigureAwait(false);
                    if(n==0) break;
                    if(buffer.Length+n>cap) throw new IOException("Formatter stream exceeds bound.");
                    buffer.Write(chunk,0,n);
                }
                return buffer.ToArray();
            }
        }
        private static async Task Feed(Stream stream,byte[] bytes,CancellationToken token) {
            try { await stream.WriteAsync(bytes,0,bytes.Length,token).ConfigureAwait(false); }
            finally {stream.Dispose();}
        }
        public sealed class Result {
            public int ExitCode {get;set;}
            public byte[] Stdout {get;set;}
            public int StderrBytes {get;set;}
        }
        // Environment.SystemDirectory is obtained from Windows rather than
        // inherited PATH/SystemRoot variables. PrivateLab was verified by
        // the caller as its dedicated fixed-local non-reparse lab root.
        // This exact map is used to replace, not augment, the child's env.
        public static Dictionary<string,string> GetChildEnvironment(string privateLab) {
            string systemDir=Environment.SystemDirectory;
            if(!Path.IsPathFullyQualified(systemDir) || !String.Equals(Path.GetFileName(systemDir),"System32",StringComparison.OrdinalIgnoreCase) ||
                !Path.IsPathFullyQualified(privateLab) || !Directory.Exists(privateLab))
                throw new IOException("Required system/private lab directory unavailable.");
            var windowsDir=Directory.GetParent(systemDir);
            if(windowsDir==null || !Path.IsPathFullyQualified(windowsDir.FullName))
                throw new IOException("Required Windows root unavailable.");
            return new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase) {
                {"SystemRoot",windowsDir.FullName},{"WINDIR",windowsDir.FullName},{"PATH",systemDir},
                {"HOME",privateLab},{"USERPROFILE",privateLab},{"APPDATA",privateLab},{"LOCALAPPDATA",privateLab},
                {"TEMP",privateLab},{"TMP",privateLab},
                {"GOTOOLCHAIN","local"},{"GOENV","off"},{"GOWORK","off"},{"GO111MODULE","off"},
                {"GOPROXY","off"},{"GOSUMDB","off"},{"GONOPROXY","none"},{"GONOSUMDB","none"},
                {"GOFLAGS",""},{"GOTELEMETRY","off"}
            };
        }
        // Explicit verified gofmt.exe, no shell, no path/flags or -w;
        // stdin contains only one bounded source file. No module invocation.
        public static Result Format(string executable,string cwd,string privateLab,byte[] bytes,int ms) {
            if(bytes==null || bytes.Length<1 || bytes.Length>65536 || ms<1000 || ms>30000) throw new IOException("Formatter input/time bound.");
            using(var proc=new Process()) using(var deadline=new CancellationTokenSource(ms)) {
                proc.StartInfo.FileName=executable;
                proc.StartInfo.WorkingDirectory=cwd;
                proc.StartInfo.UseShellExecute=false;
                proc.StartInfo.CreateNoWindow=true;
                proc.StartInfo.RedirectStandardInput=true;
                proc.StartInfo.RedirectStandardOutput=true;
                proc.StartInfo.RedirectStandardError=true;
                proc.StartInfo.Environment.Clear();
                foreach(var item in GetChildEnvironment(privateLab)) proc.StartInfo.Environment[item.Key]=item.Value;
                if(!proc.Start()) throw new IOException("Formatter start refused.");
                try {
                    var stdout=ReadBounded(proc.StandardOutput.BaseStream,65536,deadline.Token);
                    var stderr=ReadBounded(proc.StandardError.BaseStream,4096,deadline.Token);
                    var input=Feed(proc.StandardInput.BaseStream,bytes,deadline.Token);
                    var exited=proc.WaitForExitAsync(deadline.Token);
                    if(!Task.WaitAll(new Task[]{stdout,stderr,input,exited},ms)) throw new TimeoutException("Formatter deadline.");
                    return new Result{ExitCode=proc.ExitCode,Stdout=stdout.GetAwaiter().GetResult(),StderrBytes=stderr.GetAwaiter().GetResult().Length};
                } finally {
                    deadline.Cancel();
                    if(!proc.HasExited) {
                        try {proc.Kill(true);} catch{}
                        if(!proc.WaitForExit(2000)) throw new TimeoutException("Formatter termination not confirmed.");
                    }
                }
            }
        }
    }
}
'@
    }
    return [Ggdp.Patch09.SafeFormatter]
}
function Get-Patch09StreamHash {
    param([IO.Stream]$Stream,[long]$ExactBytes,[long]$Cap)
    if ($ExactBytes -lt 1 -or $ExactBytes -gt $Cap) { throw 'Hash length outside approved bound.' }
    $hasher=[Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
    try {
        $chunk=[byte[]]::new(65536);[long]$count=0
        while (($n=$Stream.Read($chunk,0,$chunk.Length)) -gt 0) {
            $count+=$n
            if ($count -gt $ExactBytes -or $count -gt $Cap) { throw 'Stream exceeds exact approved length.' }
            $hasher.AppendData($chunk,0,$n)
        }
        if ($count -ne $ExactBytes) { throw 'Stream length mismatch.' }
        return [Convert]::ToHexString($hasher.GetHashAndReset()).ToLowerInvariant()
    } finally { $hasher.Dispose() }
}
function Get-Patch09ZipMember {
    param([IO.Compression.ZipArchive]$Zip,[ValidateSet('go/bin/go.exe','go/bin/gofmt.exe')][string]$Name)
    if ($Zip.Entries.Count -lt 1 -or $Zip.Entries.Count -gt 50000) { throw 'Toolchain ZIP entry count exceeds bounds.' }
    $entries=@($Zip.Entries | Where-Object { [string]::Equals($_.FullName,$Name,[StringComparison]::OrdinalIgnoreCase) })
    if ($entries.Count -ne 1 -or $entries[0].FullName -cne $Name) { throw 'Missing or ambiguous exact official ZIP executable member.' }
    $entry=$entries[0];$mode=($entry.ExternalAttributes -shr 16) -band 0xF000;$dos=$entry.ExternalAttributes -band 0xFFFF
    if ($mode -notin @(0,0x8000) -or ($dos -band 0x450) -ne 0 -or $entry.Length -lt 1 -or $entry.Length -gt 64MB) { throw 'Unsafe official ZIP executable member.' }
    $stream=$entry.Open()
    try {
        return [pscustomobject]@{Name=$Name;Bytes=$entry.Length;SHA256=(Get-Patch09StreamHash -Stream $stream -ExactBytes $entry.Length -Cap 64MB)}
    } finally { $stream.Dispose() }
}
function Close-Patch09Toolchain {
    param([AllowNull()][object]$Tools)
    if ($null -eq $Tools) { return }
    foreach ($guard in @($Tools.FormatGuard,$Tools.GoGuard,$Tools.ZipGuard)) { if ($null -ne $guard) { [void]$guard.Dispose() } }
}
function Get-Patch09VerifiedToolchain {
    # Explicit already-provisioned portable ZIP and Go root only. The caller
    # has established fixed-local private workspace/lab and distinct protected
    # roots. This function does not download, extract, install, change PATH or
    # use host/go fallback. Keep all three verified file handles until done.
    param([string]$LabRoot,[string]$GoArchivePath,[string]$GoRoot,[ValidateRange(1,20)][int]$TimeoutSeconds=8)
    $archiveName='go1.27.5.windows-amd64.zip';$archivePin='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847'
    $lab=ConvertTo-Src05LocalPath -RawPath $LabRoot
    if ($lab -cne $LabRoot -or -not (Test-GgdpWorkspaceLocalVolume -Letter $lab.Substring(0,2).ToUpperInvariant())) { throw 'Verified fixed local Go lab only.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($lab))
    $toolRoot=Resolve-Patch02ExactChild -Parent $lab -Name 'toolchain' -Directory $true
    $archivePath=Resolve-Patch02ExactChild -Parent $toolRoot -Name $archiveName -Directory $false
    $extractRoot=Resolve-Patch02ExactChild -Parent $toolRoot -Name 'extracted' -Directory $true
    $rootDir=Resolve-Patch02ExactChild -Parent $extractRoot -Name 'go' -Directory $true
    $binDir=Resolve-Patch02ExactChild -Parent $rootDir -Name 'bin' -Directory $true
    $goExe=Resolve-Patch02ExactChild -Parent $binDir -Name 'go.exe' -Directory $false
    $formatExe=Resolve-Patch02ExactChild -Parent $binDir -Name 'gofmt.exe' -Directory $false
    if ((ConvertTo-Src05LocalPath -RawPath $GoArchivePath) -cne $archivePath -or $GoArchivePath -cne $archivePath -or
        (ConvertTo-Src05LocalPath -RawPath $GoRoot) -cne $rootDir -or $GoRoot -cne $rootDir -or
        -not (Test-PathWithinWorkspace -Path $archivePath -WorkspaceRoot $lab) -or -not (Test-PathWithinWorkspace -Path $goExe -WorkspaceRoot $lab) -or
        -not (Test-PathWithinWorkspace -Path $formatExe -WorkspaceRoot $lab)) { throw 'Use exact approved portable Go lab paths.' }
    $native=Get-Patch09NativeType
    $guard=[pscustomobject]@{ZipGuard=$null;GoGuard=$null;FormatGuard=$null;GoExe=$goExe;FormatExe=$formatExe;Bin=$binDir;PrivateLab=$lab
        ArchiveSHA256=$null;ArchiveBytes=$null;GoMember=$null;FormatMember=$null;Version=$null;Platform=$null}
    $success=$false
    try {
        $guard.ZipGuard=$native::OpenReadGuard($archivePath,256MB)
        if ($guard.ZipGuard.Length -ne 79174232) { throw 'Portable Go archive exact size changed.' }
        $guard.ArchiveBytes=$guard.ZipGuard.Length
        $guard.ArchiveSHA256=Get-Patch09StreamHash -Stream $guard.ZipGuard -ExactBytes 79174232 -Cap 256MB
        if ($guard.ArchiveSHA256 -cne $archivePin) { throw 'Portable Go ZIP SHA256 disagrees with official published pin.' }
        $guard.ZipGuard.Position=0
        $zip=[IO.Compression.ZipArchive]::new($guard.ZipGuard,[IO.Compression.ZipArchiveMode]::Read,$true)
        try {
            $guard.GoMember=Get-Patch09ZipMember -Zip $zip -Name 'go/bin/go.exe'
            $guard.FormatMember=Get-Patch09ZipMember -Zip $zip -Name 'go/bin/gofmt.exe'
        } finally { $zip.Dispose() }
        $guard.GoGuard=$native::OpenReadGuard($goExe,64MB)
        $guard.FormatGuard=$native::OpenReadGuard($formatExe,64MB)
        if ($guard.GoGuard.Length -ne $guard.GoMember.Bytes -or
            (Get-Patch09StreamHash -Stream $guard.GoGuard -ExactBytes $guard.GoMember.Bytes -Cap 64MB) -cne $guard.GoMember.SHA256 -or
            $guard.FormatGuard.Length -ne $guard.FormatMember.Bytes -or
            (Get-Patch09StreamHash -Stream $guard.FormatGuard -ExactBytes $guard.FormatMember.Bytes -Cap 64MB) -cne $guard.FormatMember.SHA256) { throw 'Portable executable bytes differ from verified official ZIP member.' }
        # SRC13/PATCH04 helpers use go from PATH. Require it to already select
        # this exact verified exe before any helper/probe; no fallback or PATH
        # changes by the formatter.
        $selected=Get-Command go -CommandType Application -ErrorAction Stop | Select-Object -First 1
        if ($selected.Source -cne $goExe) { throw 'Process PATH must select the exact verified portable Go.' }
        $probe=Test-PinnedToolchain -RequiredVersion '1.26.0' -PinnedVersion '1.27.5' -TimeoutSeconds $TimeoutSeconds
        if ($probe.Id -cne 'SRC-10' -or $probe.Status -cne 'PASS' -or -not $probe.CanBuild -or
            $probe.ProbeToolchain -cne 'local' -or $probe.Executable -cne $goExe -or $probe.ActualVersion -cne '1.27.5' -or $probe.Platform -cne 'windows/amd64') { throw 'Exact pinned portable Go version probe failed.' }
        $guard.Version=$probe.ActualVersion;$guard.Platform=$probe.Platform;$success=$true
        return $guard
    } finally { if (-not $success) { Close-Patch09Toolchain -Tools $guard } }
}
function Invoke-Patch09GofmtBytes {
    # Internal primitive for verified toolchain guard + exact source bytes.
    # No raw source path/arguments passed to the process, no writes to file.
    param([object]$Tools,[byte[]]$Bytes,[ValidateRange(1,30)][int]$TimeoutSeconds=10)
    if ($null -eq $Tools.FormatGuard -or -not $Tools.FormatGuard.CanRead -or $Tools.ArchiveSHA256 -cne 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847' -or
        $Tools.Version -cne '1.27.5' -or $Tools.Platform -cne 'windows/amd64' -or $Bytes.Length -lt 1 -or $Bytes.Length -gt 64KB) { throw 'Verified formatter guard or input is invalid.' }
    if ((ConvertTo-Src05LocalPath -RawPath $Tools.PrivateLab) -cne $Tools.PrivateLab -or
        -not (Test-GgdpWorkspaceLocalVolume -Letter $Tools.PrivateLab.Substring(0,2).ToUpperInvariant())) { throw 'Formatter private environment root is unsafe.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($Tools.PrivateLab))
    $native=Get-Patch09NativeType
    return $native::Format($Tools.FormatExe,$Tools.Bin,$Tools.PrivateLab,$Bytes,$TimeoutSeconds*1000)
}
function Format-GoSource {
    <#
    .SYNOPSIS
    Run verified pinned official gofmt on both exact PATCH-08 work registries
    with stdin/stdout only. Canonical generated bytes must already be formatted;
    refuse drift rather than overwrite unexpected output. No install, path
    fallback, upstream formatting, module resolution, source build, or writes
    to any registry. Require the explicitly provisioned private Go lab.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string[]]$Path,
        [Parameter(Mandatory)][ValidateNotNull()][object]$Manifest,
        [Parameter(Mandatory)][ValidateNotNull()][object]$PatchEvidence,
        [Parameter(Mandatory)][ValidateNotNull()][object]$VerifiedCopy,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][string]$GoArchivePath,
        [Parameter(Mandatory)][string]$GoRoot,
        [ValidateRange(5,20)][int]$VerificationTimeoutSeconds=12,
        [ValidateRange(10,100)][int]$HelperTimeoutSeconds=60,
        [ValidateRange(1,30)][int]$FormatterTimeoutSeconds=10,
        [ValidateRange(10,60)][int]$ParserTimeoutSeconds=25,
        [ValidateRange(90,300)][int]$TotalTimeoutSeconds=180
    )
    $r=[ordered]@{Id='PATCH-09';Status='BLOCKED';Stage='input';Profile=$null;Version='v1.76.1';SourceCommit=$null;AuthenticatedDigest=$null
        ToolchainVersion=$null;ToolchainPlatform=$null;GoArchiveSHA256=$null;GoSHA256=$null;GofmtSHA256=$null;GofmtBytes=$null
        FormattedCount=0;Files=@();OriginalUnchanged=$false;ScopeUnchanged=$false;NoRegistryWrite=$true;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
    $tools=$null;$formatted=[Collections.Generic.List[object]]::new()
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $savedPath=$env:PATH
    try {
        if (-not $IsWindows -or $Path.Count -ne 2) { throw 'Both exact patched Windows work registries are required.' }
        $backend=Generate-BackendImportBlock -Manifest $Manifest;$command=Generate-CommandImportBlock -Manifest $Manifest
        $r.Profile=$backend.Profile
        if ($PatchEvidence.Id -cne 'PATCH-08' -or $PatchEvidence.Status -cne 'PASS' -or $PatchEvidence.Stage -cne 'complete' -or
            $PatchEvidence.Profile -cne $r.Profile -or $PatchEvidence.Version -cne $backend.Version -or $PatchEvidence.SourceCommit -cne $backend.SourceCommit -or
            $PatchEvidence.AuthenticatedDigest -cne $backend.AuthenticatedDigest -or $PatchEvidence.PublishedCount -ne 2 -or $PatchEvidence.CommitAttempts -ne 2 -or
            $PatchEvidence.OnlyImportBlocksChanged -ne $true -or $PatchEvidence.OriginalUnchanged -ne $true -or $PatchEvidence.PartialOrUnknown -ne $false -or $PatchEvidence.NoBuild -ne $true -or
            $PatchEvidence.Files.Count -ne 2 -or $VerifiedCopy.Id -cne 'SRC-12' -or $VerifiedCopy.Status -cne 'PASS' -or $VerifiedCopy.Profile -cne $r.Profile -or
            $VerifiedCopy.Commit -cne $backend.SourceCommit -or $VerifiedCopy.AuthenticatedDigest -cne $backend.AuthenticatedDigest) { throw 'Successful matching PATCH-08 pair and SRC-12 receipt required.' }
        $workspace=ConvertTo-Src05LocalPath -RawPath $WorkspaceRoot
        $work=[IO.Path]::Combine($workspace,'work',$r.Profile,'v1.76.1')
        $original=[IO.Path]::Combine($workspace,'upstream','v1.76.1')
        if ($VerifiedCopy.Destination -cne $work -or $VerifiedCopy.Source -cne $original) { throw 'Work copy receipt path changed.' }
        $backendPath=[IO.Path]::Combine($work,'backend','all','all.go')
        $commandPath=[IO.Path]::Combine($work,'cmd','all','all.go')
        if ($Path -cnotcontains $backendPath -or $Path -cnotcontains $commandPath) { throw 'Only exact patched work registry pair permitted.' }
        $r.Stage='isolation'
        $canonical=$null;$isolationStatus=$null
        if (-not (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) -or
            $canonical -cne $workspace -or $isolationStatus -cne 'Isolated') { throw 'Private fixed-local workspace required.' }
        $r.Stage='toolchain'
        $tools=Get-Patch09VerifiedToolchain -LabRoot $LabRoot -GoArchivePath $GoArchivePath -GoRoot $GoRoot -TimeoutSeconds 8
        $r.ToolchainVersion=$tools.Version;$r.ToolchainPlatform=$tools.Platform;$r.GoArchiveSHA256=$tools.ArchiveSHA256
        $r.GoSHA256=$tools.GoMember.SHA256;$r.GofmtSHA256=$tools.FormatMember.SHA256;$r.GofmtBytes=$tools.FormatMember.Bytes
        $r.SourceCommit=$backend.SourceCommit;$r.AuthenticatedDigest=$backend.AuthenticatedDigest
        $r.Stage='scope-before'
        $relativePaths=[string[]]@('backend/all/all.go','cmd/all/all.go')
        $helperBudget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $HelperTimeoutSeconds -Min 10 -Reserve ($VerificationTimeoutSeconds+25) -Divisor 2
        $scopeBefore=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName $r.Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $VerifiedCopy -IncludeRelativeChanges -VerificationTimeoutSeconds $VerificationTimeoutSeconds -HelperTimeoutSeconds $helperBudget
        Assert-Patch08Scope -Comparison $scopeBefore -ExpectedContentPaths $relativePaths
        $r.Stage='registry-proof'
        $plans=[Collections.Generic.List[object]]::new()
        foreach ($spec in @(@{Kind='backend';Path=$backendPath;Generated=$backend},@{Kind='cmd';Path=$commandPath;Generated=$command})) {
            $stock=Get-Patch05PinnedLayout -Kind $spec.Kind
            $layout=New-Patch05Layout -PackageComment $stock.PackageComment -ImportComment $stock.ImportComment -Imports $spec.Generated.ImportPaths
            $prior=@($PatchEvidence.Files | Where-Object RelativePath -CEQ $spec.Generated.RelativePath)
            if ($prior.Count -ne 1 -or $prior[0].Published -ne $true -or $prior[0].Verified -ne $true -or
                $prior[0].BeforeSHA256 -cne $stock.SHA256 -or $prior[0].AfterSHA256 -cne $layout.SHA256 -or
                $prior[0].Bytes -ne $layout.Bytes -or $prior[0].ImportCount -ne $spec.Generated.ImportCount -or
                $prior[0].EnvelopeSHA256 -cne $spec.Generated.EnvelopeSha256 -or $prior[0].BlockSHA256 -cne $spec.Generated.BlockSha256 -or $prior[0].ImportListSHA256 -cne $spec.Generated.ImportListSha256 -or
                $layout.Group -cne $spec.Generated.Block -or (Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $spec.Kind) -cne $spec.Path) { throw 'PATCH-08 registry proof differs from fresh exact selected layout.' }
            $budget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $ParserTimeoutSeconds -Min 1 -Reserve 25
            $shape=Assert-Patch05RegistryShape -Path $spec.Path -Layout $layout -FileDigest $layout.SHA256 -FileBytes $layout.Bytes -TimeoutSeconds $budget
            $plans.Add([pscustomobject]@{Path=$spec.Path;Kind=$spec.Kind;Generated=$spec.Generated;Layout=$layout;Shape=$shape})
        }
        $r.Stage='gofmt'
        $native=Get-Patch09NativeType
        foreach ($plan in $plans) {
            if ((Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $plan.Kind) -cne $plan.Path) { throw 'Registry path changed before gofmt.' }
            $guard=$native::OpenReadGuard($plan.Path,64KB)
            try {
                $inputDigest=Get-Patch09StreamHash -Stream $guard -ExactBytes $plan.Layout.Bytes -Cap 64KB
                if ($inputDigest -cne $plan.Layout.SHA256) { throw 'Registry bytes changed before gofmt.' }
                $guard.Position=0
                $bytes=[byte[]]::new($plan.Layout.Bytes)
                $offset=0
                while ($offset -lt $bytes.Length) {
                    $got=$guard.Read($bytes,$offset,$bytes.Length-$offset)
                    if ($got -le 0) { throw 'Registry read truncated.' };$offset+=$got
                }
                if ($guard.ReadByte() -ne -1) { throw 'Registry read grew.' }
                $budget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $FormatterTimeoutSeconds -Min 1 -Reserve 25
                $result=Invoke-Patch09GofmtBytes -Tools $tools -Bytes $bytes -TimeoutSeconds $budget
                if ($result.ExitCode -ne 0 -or $result.StderrBytes -ne 0) { throw 'Verified gofmt returned failure.' }
                if ($result.Stdout.Length -ne $bytes.Length -or [Convert]::ToBase64String($result.Stdout) -cne [Convert]::ToBase64String($bytes)) {
                    throw 'Verified gofmt would change reviewed exact registry bytes; refuse rather than write.'
                }
                $guard.Position=0
                if ((Get-Patch09StreamHash -Stream $guard -ExactBytes $plan.Layout.Bytes -Cap 64KB) -cne $inputDigest) { throw 'Registry changed during gofmt.' }
            } finally { [void]$guard.Dispose() }
            $budget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $ParserTimeoutSeconds -Min 1 -Reserve 25
            $afterShape=Assert-Patch05RegistryShape -Path $plan.Path -Layout $plan.Layout -FileDigest $plan.Layout.SHA256 -FileBytes $plan.Layout.Bytes -TimeoutSeconds $budget
            if ($afterShape.RegistrySha256 -cne $plan.Shape.RegistrySha256 -or $afterShape.ImportListSha256 -cne $plan.Shape.ImportListSha256 -or
                $afterShape.EnvelopeSha256 -cne $plan.Shape.EnvelopeSha256 -or $afterShape.ImportCount -ne $plan.Shape.ImportCount) { throw 'Registry AST or byte envelope changed.' }
            $formatted.Add([pscustomobject]@{RelativePath=$plan.Generated.RelativePath;ExitCode=0;StderrBytes=0;InputSHA256=$inputDigest;OutputSHA256=$afterShape.RegistrySha256
                ImportListSHA256=$afterShape.ImportListSha256;EnvelopeSHA256=$afterShape.EnvelopeSha256;ImportCount=$afterShape.ImportCount;Bytes=$afterShape.Bytes;ByteIdentical=$true;AstUnchanged=$true})
            $r.FormattedCount++
        }
        $r.Stage='scope-after'
        $helperBudget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $HelperTimeoutSeconds -Min 10 -Reserve $VerificationTimeoutSeconds -Divisor 2
        $scopeAfter=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName $r.Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $VerifiedCopy -IncludeRelativeChanges -VerificationTimeoutSeconds $VerificationTimeoutSeconds -HelperTimeoutSeconds $helperBudget
        Assert-Patch08Scope -Comparison $scopeAfter -ExpectedContentPaths $relativePaths
        if ($scopeBefore.WorkContentHash -cne $scopeAfter.WorkContentHash -or $scopeBefore.WorkMetadataHash -cne $scopeAfter.WorkMetadataHash -or
            $scopeBefore.SourceAfterContentHash -cne $scopeAfter.SourceAfterContentHash -or $scopeBefore.SourceAfterMetadataHash -cne $scopeAfter.SourceAfterMetadataHash -or
            $env:PATH -cne $savedPath -or $timer.Elapsed.TotalSeconds -ge $TotalTimeoutSeconds) { throw 'Source/work or environment changed during formatter checks.' }
        $r.OriginalUnchanged=$true;$r.ScopeUnchanged=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Pinned formatter refused or failed; see Stage. No registry write, no build.'
    } finally {
        Close-Patch09Toolchain -Tools $tools
        $r.Files=$formatted.ToArray()
        if ($env:PATH -cne $savedPath) { $r.Status='BLOCKED';$r.Reason='Formatter environment unexpectedly changed.' }
    }
    return [pscustomobject]$r
}
