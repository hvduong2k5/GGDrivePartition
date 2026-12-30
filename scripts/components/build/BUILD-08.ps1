#requires -Version 7.2
# BUILD-08 read-only existence/size/digest checks of the three actual
# accepted build artifacts, not execution, PE parsing or runtime validation.
# https://github.com/rclone/rclone/releases
# Accepted dependency #85 and #86/#87 (PR333 merged ed6799ff1238f46a2cd5aa6bac5281328bb2ed47).
# The source-run artifact pins bind exact committed source receipts.
. (Join-Path $PSScriptRoot '../patch/PATCH-10.ps1')
$script:Build08RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))

function Get-Build08ReviewedPin {
    param([ValidateSet('stock','core','plus',IgnoreCase=$false)][string]$Profile)
    # Exact independently reviewed #85 and corrected #86/#87 source receipts.
    # PR333 accepted unchanged; final acceptance runs separately confirmed stable EXE SHA/size.
    # Distinguish dispatch main head from exact task head; ZIP from EXE SHA.
    if ($Profile -ceq 'stock') {
        return [pscustomobject]@{
            Profile='stock';Id='BUILD-05';Issue=85;ResultKey='StockBuild';ReportGitBlob='fa3a1e2052e30dda528aea53f901c6a042017f5e';ReportBytes=8929;ReportLF=185;ReportSha256='f7542ed49af31920cb5c142652d203f82fe190e750a02f1d992294b572d444cd'
            Artifact='dist/rclone-stock.exe';Tag='v1.76.1';Commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b'
            TestedHead='591e9ce813e05ed80330687c553b60e7aa5a9c0d';DispatchHead='89aa3973927aa62a926b1d526a4528891b62510e'
            RunId='52778544880';JobUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52778544880/job/163361214613'
            ArtifactId='18251199063';ArtifactName='build05-stock-rclone-591e9ce813e05ed80330687c553b60e7aa5a9c0d'
            ArchiveBytes=[long]29662912;ArchiveSha256='5048cb0df26d0f3523b2ff56c92b9c7ddcba3dd4a37ea9c6d87b90bf4d5b29dd'
            Bytes=[long]84347392;Sha256='b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d'
            SourceSha256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2';VendorSha256='ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e'
            GoZipSha256='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847';GoExeSha256='cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109';GoVersion='1.27.5'
            Target='windows/amd64';Version='rclone v1.76.1';Format='PE32+';Machine='amd64'
            ArgVector=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags','-s -X github.com/rclone/rclone/fs.Version=v1.76.1','-o','dist/rclone-stock.exe','.')
        }
    }
    if ($Profile -ceq 'core') {
        return [pscustomobject]@{
            Profile='core';Id='BUILD-06';Issue=86;ResultKey='LiteBuild';ReportGitBlob='0712b63d90535c9c1d44f13e78708134ba1b77cc';ReportBytes=20231;ReportLF=444;ReportSha256='13509d69c4dad9567ae7cc8f9362643be7ef0add48972b1df6e22933f631422f'
            Artifact='dist/rclone-lite-core.exe';Tag='v1.76.1';Commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b'
            TestedHead='c58eeef2b98804b0442b3e30571bfe1fe8023265';DispatchHead='081c7029b5f154ecce3cd9ecfae5f5458f6b75fe'
            RunId='52804085882';JobUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52804085882/job/163448756852'
            ArtifactId='18263312802';ArtifactName='lite-rclone-core-c58eeef2b98804b0442b3e30571bfe1fe8023265'
            ArchiveBytes=[long]10118831;ArchiveSha256='ee5b6a79fd4eed4463567dc0a7306e1f1a9ef1f61962936e9cc8f67a4581ddb1'
            Bytes=[long]26610688;Sha256='a76f24c8a8e344fca8a3bb16469c2aa579fbebf9b9cea4245e5616f7a5689a06'
            SourceSha256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2';VendorSha256='ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e'
            GoZipSha256='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847';GoExeSha256='cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109';GoVersion='1.27.5'
            Target='windows/amd64';Version='rclone v1.76.1-lite-core';Format='PE32+';Machine='amd64'
            ArgVector=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags','-s -X github.com/rclone/rclone/fs.Version=v1.76.1-lite-core','-o','dist/rclone-lite-core.exe','.')
        }
    }
    if ($Profile -ceq 'plus') {
        return [pscustomobject]@{
            Profile='plus';Id='BUILD-07';Issue=87;ResultKey='LiteBuild';ReportGitBlob='c5d6c4592db82f12e80604e7d7a95d10b8c0ebde';ReportBytes=20415;ReportLF=440;ReportSha256='f640858422b6630ae6e98875030b75d658028731bb91c3fcb00b92a15def0728'
            Artifact='dist/rclone-lite-plus.exe';Tag='v1.76.1';Commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b'
            TestedHead='c58eeef2b98804b0442b3e30571bfe1fe8023265';DispatchHead='081c7029b5f154ecce3cd9ecfae5f5458f6b75fe'
            RunId='52804144988';JobUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52804144988/job/163448956608'
            ArtifactId='18261389592';ArtifactName='lite-rclone-plus-c58eeef2b98804b0442b3e30571bfe1fe8023265'
            ArchiveBytes=[long]10212146;ArchiveSha256='0de2b15c3a7a31a6c42b8a2bba61dd7552fa93624f4a25841c74557c5e266f98'
            Bytes=[long]26883584;Sha256='f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c'
            SourceSha256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2';VendorSha256='ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e'
            GoZipSha256='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847';GoExeSha256='cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109';GoVersion='1.27.5'
            Target='windows/amd64';Version='rclone v1.76.1-lite-plus';Format='PE32+';Machine='amd64'
            ArgVector=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags','-s -X github.com/rclone/rclone/fs.Version=v1.76.1-lite-plus','-o','dist/rclone-lite-plus.exe','.')
        }
    }
    throw 'Unexpected build profile.'
}
function Get-Build08ProfilePath {
    param([ValidateSet('stock','core','plus',IgnoreCase=$false)][string]$Profile)
    switch -CaseSensitive ($Profile) {
        'stock' { return 'dist/rclone-stock.exe' }
        'core' { return 'dist/rclone-lite-core.exe' }
        'plus' { return 'dist/rclone-lite-plus.exe' }
    }
}
function Resolve-Build08Scope {
    param([string]$WorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots)
    # Accepted physical-local root and top-down guard before any workspace
    # child metadata. Reuse accepted dedicated marked workspace & dist.
    $canonical=Resolve-Build01Root -Root $WorkspaceRoot
    if ($canonical -cne $WorkspaceRoot) { throw 'Canonical Windows workspace required.' }
    $resolved=$null;$isolation=$null
    if (-not (Test-WorkspaceIsolation -Workspace $canonical -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$resolved) -Status ([ref]$isolation)) -or
        $resolved -cne $canonical -or $isolation -cne 'Isolated') { throw 'Approved isolated build artifact lab required.' }
    $root=Resolve-Build04Workspace -Root $canonical
    if ($root -cne $canonical) { throw 'Dedicated build workspace mismatch.' }
    return $root
}
function Resolve-Build08Path {
    param([string]$Path,[string]$WorkspaceRoot)
    # Caller has already verified local volume and existing marked workspace.
    Assert-Build01PathSyntax -Value $Path
    if ([IO.Path]::GetFullPath($Path) -cne $Path) { throw 'Build artifact path is not canonical.' }
    foreach ($name in @('stock','core','plus')) {
        $expected=[IO.Path]::GetFullPath((Join-Path $WorkspaceRoot (Get-Build08ProfilePath -Profile $name)))
        if ($Path -ceq $expected) {
            if (-not (Test-PathWithinWorkspace -Path $Path -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe artifact path.' }
            return [pscustomobject]@{Profile=$name;Path=$Path}
        }
    }
    throw 'Expected one exact reviewed dist executable path.'
}
function Get-Build08AcceptedArtifact {
    param([ValidateSet('stock','core','plus',IgnoreCase=$false)][string]$Profile)
    $pin=Get-Build08ReviewedPin -Profile $Profile
    $trustedRoot=Resolve-Build01Root -Root $script:Build08RepositoryRoot
    $reportPath=[IO.Path]::GetFullPath((Join-Path $trustedRoot "reports/build/$($pin.Id).json"))
    if (-not (Test-PathWithinWorkspace -Path $reportPath -WorkspaceRoot $trustedRoot)) { throw 'Unsafe accepted build report path.' }
    $file=Get-Item -LiteralPath $reportPath -Force -ErrorAction Stop
    if ($file -isnot [IO.FileInfo] -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -lt 1 -or $file.Length -gt 1MB) {
        throw 'Accepted build report unavailable.'
    }
    # Exact reviewed Git blob identity (in addition to all strong artifact
    # SHA-256 pins). Read under a shared lock, never arbitrary report input.
    $reportStream=[IO.File]::Open($reportPath,'Open','Read','Read')
    try {
        Assert-Build08SingleLinkHandle -Stream $reportStream
        if ($reportStream.Length -lt 1 -or $reportStream.Length -gt ($pin.ReportBytes+$pin.ReportLF)) { throw 'Reviewed report byte bound.' }
        $reportBytes=[byte[]]::new([int]$reportStream.Length);$offset=0
        while ($offset -lt $reportBytes.Length) {
            $count=$reportStream.Read($reportBytes,$offset,$reportBytes.Length-$offset)
            if ($count -eq 0) { throw 'Reviewed report interrupted.' }
            $offset+=$count
        }
        # Windows checkout may convert all LF to CRLF. Only exact raw LF
        # or complete CRLF of independently pinned canonical bytes accepted.
        # Canonical strong SHA256 + Git blob, no partial/mixed normalization.
        $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $reportBytes -ExpectedBytes $pin.ReportBytes -Newlines $pin.ReportLF -ExpectedBlob $pin.ReportGitBlob -ExpectedSHA256 $pin.ReportSha256 -Kind $pin.Id
        $reportText=[Text.UTF8Encoding]::new($false,$true).GetString($canonical)
        # Parse the verified canonical in-memory bytes, never reopen the file.
        $params=@{InputObject=$reportText;AsHashtable=$true;Depth=40;ErrorAction='Stop'}
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $params.DateKind='String' }
        $report=ConvertFrom-Json @params
    } finally { $reportStream.Dispose() }
    if ($report -isnot [Collections.IDictionary] -or $report.id -cne $pin.Id -or $report.issue -ne $pin.Issue -or
        $report.status -cne 'PASS' -or $report.tested_head -cne $pin.TestedHead -or
        $report.manualLab -isnot [Collections.IDictionary] -or $report.actualVerifiedMetadata -isnot [Collections.IDictionary]) {
        throw 'Accepted dependency report mismatch.'
    }
    $lab=$report.manualLab;$verified=$report.actualVerifiedMetadata
    $runUrl="https://github.com/hvduong2k5/GGDrivePartition/actions/runs/$($pin.RunId)"
    if ($lab.run_url -cne $runUrl -or $lab.job_url -cne $pin.JobUrl -or $lab.dispatchMain -cne $pin.DispatchHead -or
        $verified.Id -cne $pin.Id -or $verified.Status -cne 'PASS' -or $verified.Stage -cne 'complete' -or
        $verified.Head -cne $pin.TestedHead -or $verified.RunId -cne $pin.RunId -or $verified.ExactCheckoutVerified -isnot [bool] -or
        -not $verified.ExactCheckoutVerified -or $verified.BuildExecuted -isnot [bool] -or -not $verified.BuildExecuted) {
        throw 'Accepted exact checkout and actual manual build evidence mismatch.'
    }
    $artifacts=@($lab.artifacts | Where-Object { $_.name -ceq $pin.ArtifactName })
    if ($artifacts.Count -ne 1) { throw 'Exact retained EXE archive unavailable.' }
    $asset=$artifacts[0]
    if ([string]$asset.id -cne $pin.ArtifactId -or $asset.size -ne $pin.ArchiveBytes -or
        $asset.digest -cne ('sha256:'+$pin.ArchiveSha256) -or $asset.url -cne "$runUrl/artifacts/$($pin.ArtifactId)") {
        throw 'Accepted artifact archive evidence mismatch.'
    }
    $built=$verified[$pin.ResultKey]
    if ($built -isnot [Collections.IDictionary] -or $built.Id -cne $pin.Id -or $built.Status -cne 'PASS' -or $built.Stage -cne 'complete' -or
        $built.Tag -cne $pin.Tag -or $built.Commit -cne $pin.Commit -or $built.Artifact -cne $pin.Artifact -or
        $built.ArtifactSha256 -cne $pin.Sha256 -or $built.ArtifactBytes -ne $pin.Bytes -or
        $built.Target -cne 'windows/amd64' -or $built.Machine -cne 'amd64' -or $built.Format -cne 'PE32+' -or
        $built.BuildExitCode -ne 0 -or $built.VersionExitCode -ne 0 -or $built.ArtifactPathValidated -isnot [bool] -or -not $built.ArtifactPathValidated) {
        throw 'Accepted actual executable metadata mismatch.'
    }
    if ($pin.Profile -cne 'stock' -and $built.Profile -cne $pin.Profile) { throw 'Accepted Lite profile mismatch.' }
    foreach ($key in @('SourceSha256','VendorSha256','GoZipSha256','GoExeSha256','GoVersion','Target','Version','Format','Machine')) {
        if ($built[$key] -cne $pin.$key) { throw 'Reviewed actual build provenance mismatch.' }
    }
    if ($built.ArgVector -isnot [array] -or $built.ArgVector.Count -ne $pin.ArgVector.Count) { throw 'Reviewed typed build vector mismatch.' }
    for ($index=0;$index -lt $pin.ArgVector.Count;$index++) {
        if ($built.ArgVector[$index] -cne $pin.ArgVector[$index]) { throw 'Reviewed typed build vector mismatch.' }
    }
    return $pin
}
function Assert-Build08SingleLinkHandle {
    param([IO.FileStream]$Stream)
    if (-not $IsWindows) { throw 'Native Windows file identity required.' }
    if (-not ('GGDP.Build08FileIdentity' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace GGDP {
    public static class Build08FileIdentity {
        [StructLayout(LayoutKind.Sequential)]
        private struct Information {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME CreationTime;
            public System.Runtime.InteropServices.ComTypes.FILETIME LastAccessTime;
            public System.Runtime.InteropServices.ComTypes.FILETIME LastWriteTime;
            public uint VolumeSerial;
            public uint FileSizeHigh;
            public uint FileSizeLow;
            public uint NumberOfLinks;
            public uint FileIndexHigh;
            public uint FileIndexLow;
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out Information info);
        public static bool IsOrdinarySingleLink(SafeFileHandle handle) {
            Information info;
            if (!GetFileInformationByHandle(handle, out info)) throw new Win32Exception(Marshal.GetLastWin32Error());
            return info.NumberOfLinks == 1 && (info.Attributes & (0x10u | 0x400u)) == 0;
        }
    }
}
'@ -ErrorAction Stop
    }
    if (-not [GGDP.Build08FileIdentity]::IsOrdinarySingleLink($Stream.SafeFileHandle)) { throw 'Artifact is not an ordinary single-link file.' }
}
function Get-Build08FileFacts {
    param([string]$Path,[string]$WorkspaceRoot,[long]$ExpectedBytes,[string]$ExpectedSha256,[ValidateRange(1,45)][int]$TimeoutSeconds=20)
    # Internal bounded data-only inspection. A fixture can exercise this
    # helper; it is NOT actual artifact acceptance. Public entry pins reports.
    if ($ExpectedBytes -lt 1 -or $ExpectedBytes -gt 512MB -or $ExpectedSha256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid expected file facts.' }
    $resolved=Resolve-Build08Path -Path $Path -WorkspaceRoot $WorkspaceRoot
    try { $attributes=[IO.File]::GetAttributes($resolved.Path) }
    catch [IO.FileNotFoundException] { return [pscustomobject]@{Exists=$false;Bytes=0L;Sha256=$null;Match=$false} }
    if ($attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe executable file entry.' }
    if (-not (Test-RequiredFile -Path $resolved.Path)) { throw 'Required executable file check failed.' }
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $stream=[IO.FileStream]::new($resolved.Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read,1048576,$true)
    $hasher=$null
    try {
        Assert-Build08SingleLinkHandle -Stream $stream
        $length=$stream.Length
        if ($length -ne $ExpectedBytes) { return [pscustomobject]@{Exists=$true;Bytes=$length;Sha256=$null;Match=$false} }
        $hasher=[Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
        $buffer=[byte[]]::new(1048576);[long]$readTotal=0
        while ($readTotal -lt $length) {
            $remaining=[int]([Math]::Max(0,$TimeoutSeconds*1000-$timer.ElapsedMilliseconds))
            if ($remaining -le 0) { throw 'Artifact hash deadline exceeded.' }
            $countLimit=[int]([Math]::Min($buffer.Length,$length-$readTotal))
            $pending=$stream.ReadAsync($buffer,0,$countLimit)
            if (-not $pending.Wait($remaining)) { throw 'Artifact read deadline exceeded.' }
            $count=$pending.GetAwaiter().GetResult()
            if ($count -le 0) { throw 'Artifact interrupted during bounded read.' }
            $readTotal+=$count;$hasher.AppendData($buffer,0,$count)
        }
        if ($stream.Length -ne $length -or $readTotal -ne $length -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Artifact changed or hash deadline exceeded.' }
        Assert-Build08SingleLinkHandle -Stream $stream
        $digest=([Convert]::ToHexString($hasher.GetHashAndReset())).ToLowerInvariant()
        return [pscustomobject]@{Exists=$true;Bytes=$length;Sha256=$digest;Match=($digest -ceq $ExpectedSha256)}
    } finally {
        if ($null -ne $hasher) { $hasher.Dispose() }
        $stream.Dispose()
    }
}
function Test-ExecutableExists {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [ValidateRange(1,45)][int]$TimeoutSeconds=20
    )
    $result=[ordered]@{Id='BUILD-08';Status='BLOCKED';Stage='scope';Reason=$null;Profile=$null;Path=$null;Artifact=$null;Bytes=$null;Sha256=$null
        RunId=$null;TestedHead=$null;DispatchHead=$null;ArtifactId=$null;ArtifactName=$null;ArchiveBytes=$null;ArchiveSha256=$null;Tag=$null;Commit=$null;Machine=$null;NoExecution=$true;RuntimeVerified=$false}
    try {
        $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $target=Resolve-Build08Path -Path $Path -WorkspaceRoot $root
        $result.Profile=$target.Profile;$result.Stage='accepted-evidence'
        $receipt=Get-Build08AcceptedArtifact -Profile $target.Profile
        if ($receipt.Artifact -cne (Get-Build08ProfilePath -Profile $target.Profile)) { throw 'Artifact path/profile differs from pin.' }
        foreach ($key in @('Artifact','RunId','TestedHead','DispatchHead','ArtifactId','ArtifactName','ArchiveBytes','ArchiveSha256','Tag','Commit')) { $result[$key]=$receipt.$key }
        $result.Path=$target.Path;$result.Machine='amd64' # accepted build receipt only, not locally parsed
        $result.Stage='file'
        $facts=Get-Build08FileFacts -Path $target.Path -WorkspaceRoot $root -ExpectedBytes $receipt.Bytes -ExpectedSha256 $receipt.Sha256 -TimeoutSeconds $TimeoutSeconds
        $result.Bytes=$facts.Bytes;$result.Sha256=$facts.Sha256
        if (-not $facts.Exists -or -not $facts.Match -or $facts.Bytes -lt 1) {
            $result.Status='FAIL';$result.Reason='Actual required artifact absent, empty or size/digest mismatch.'
        } else { $result.Status='PASS';$result.Stage='complete' }
    } catch { $result.Status='BLOCKED';$result.Reason='Approved isolated path, accepted build receipt, or bounded file verification unavailable.' }
    return [pscustomobject]$result
}
function Test-Build08Artifacts {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,[ValidateRange(1,45)][int]$TimeoutSeconds=20)
    # Require all three actual files, independently. No short-circuit or
    # substitute file, no execution. Group PASS only with complete receipts.
    $records=@(foreach ($name in @('stock','core','plus')) {
        $path=[IO.Path]::Combine($WorkspaceRoot,(Get-Build08ProfilePath -Profile $name).Replace('/','\'))
        Test-ExecutableExists -Path $path -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
    })
    $status=if (@($records | Where-Object Status -ceq 'BLOCKED').Count -gt 0) {'BLOCKED'} elseif (@($records | Where-Object Status -ceq 'PASS').Count -eq 3) {'PASS'} else {'FAIL'}
    [pscustomobject]@{Id='BUILD-08';Status=$status;Artifacts=$records;NoExecution=$true;RuntimeVerified=$false}
}

function Get-Build08SafeExceptionClass {
    param([Exception]$Exception)
    # Classify only a fixed taxonomy. Never echo raw exception messages,
    # inner messages, response bodies, file paths, request URI or token.
    $current=$Exception
    $observed='other'
    for ($index=0;$index -lt 6 -and $null -ne $current;$index++) {
        if ($current -is [OperationCanceledException] -or $current -is [TimeoutException]) { return 'deadline' }
        if ($current -is [Net.Http.HttpRequestException]) { return 'http-transport' }
        if ($current -is [UnauthorizedAccessException]) { return 'access-denied' }
        if ($current -is [ObjectDisposedException]) { return 'stream-disposed' }
        if ($current -is [IO.IOException]) { $observed='io' }
        elseif ($current -is [ArgumentException] -and $observed -ceq 'other') { $observed='argument' }
        elseif ($current -is [InvalidOperationException] -and $observed -ceq 'other') { $observed='invalid-operation' }
        $current=$current.InnerException
    }
    return $observed
}
function Get-Build08CopyDiagnostic {
    param([Exception]$Exception)
    $current=$Exception
    for ($index=0;$index -lt 6 -and $null -ne $current;$index++) {
        $data=$current.Data
        if ($data.Contains('GGDPBuild08CopyV1') -and $data['GGDPBuild08CopyV1'] -eq $true) {
            $phase=[string]$data['Phase'];$code=[string]$data['Code'];$kind=[string]$data['Kind']
            $expected=[long]$data['ExpectedBytes'];$read=[long]$data['ReadBytes'];$written=[long]$data['WrittenBytes']
            $expectedSha=[string]$data['ExpectedSha256'];$actualSha=$data['ActualSha256']
            if ($phase -cnotin @('read','hash','write','eof','digest','flush','receipt') -or
                $code -cnotin @('stream-error','short-input','long-input','invalid-count','digest-mismatch') -or
                $kind -cnotin @('other','deadline','http-transport','access-denied','stream-disposed','io','argument','invalid-operation') -or
                $expected -lt 1 -or $expected -gt 512MB -or $read -lt 0 -or $read -gt $expected -or $written -lt 0 -or $written -gt $read -or
                $expectedSha -cnotmatch '\A[0-9a-f]{64}\z' -or
                ($null -ne $actualSha -and ($actualSha -isnot [string] -or $actualSha -cnotmatch '\A[0-9a-f]{64}\z' -or $read -ne $expected))) {
                return $null
            }
            return [pscustomobject]@{Phase=$phase;Code=$code;Kind=$kind;ExpectedBytes=$expected;ReadBytes=$read;WrittenBytes=$written;ExpectedSha256=$expectedSha;ActualSha256=$actualSha}
        }
        $current=$current.InnerException
    }
    return $null
}
function Copy-Build08ExactStream {
    param([IO.Stream]$InputStream,[IO.Stream]$OutputStream,[long]$ExpectedBytes,[string]$ExpectedSha256,[Threading.CancellationToken]$CancellationToken)
    # Only exact bytes, bounded by known reviewed length + one EOF probe.
    # Never emit async void task results into the PowerShell success pipeline.
    if ($ExpectedBytes -lt 1 -or $ExpectedBytes -gt 512MB -or $ExpectedSha256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Unsafe copy bound.' }
    $hash=[Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
    [long]$readTotal=0;[long]$writtenTotal=0
    $phase='read';$code='stream-error';$actualDigest=$null
    try {
        $buffer=[byte[]]::new(1048576)
        while ($readTotal -lt $ExpectedBytes) {
            $phase='read'
            [void]$CancellationToken.ThrowIfCancellationRequested()
            $limit=[int][Math]::Min($buffer.Length,$ExpectedBytes-$readTotal)
            $count=$InputStream.ReadAsync($buffer,0,$limit,$CancellationToken).GetAwaiter().GetResult()
            if ($count -eq 0) { $code='short-input';throw 'Actual bytes shorter than reviewed amount.' }
            if ($count -isnot [int] -or $count -lt 0 -or $count -gt $limit) { $code='invalid-count';throw 'Invalid bounded stream read count.' }
            $readTotal+=$count
            $phase='hash'
            [void]$hash.AppendData($buffer,0,$count)
            $phase='write'
            [void]$OutputStream.WriteAsync($buffer,0,$count,$CancellationToken).GetAwaiter().GetResult()
            $writtenTotal+=$count
        }
        $phase='eof'
        $extra=$InputStream.ReadAsync($buffer,0,1,$CancellationToken).GetAwaiter().GetResult()
        if ($extra -ne 0) { $code='long-input';throw 'Actual bytes exceed reviewed amount.' }
        $phase='digest'
        $actualDigest=([Convert]::ToHexString($hash.GetHashAndReset())).ToLowerInvariant()
        if ($actualDigest -cne $ExpectedSha256) { $code='digest-mismatch';throw 'Actual copied digest differs from reviewed artifact.' }
        $phase='flush'
        [void]$OutputStream.FlushAsync($CancellationToken).GetAwaiter().GetResult()
        $phase='receipt'
        return [pscustomobject]@{Bytes=$writtenTotal;Sha256=$actualDigest}
    } catch {
        # Sanitized machine diagnostics only. Actual hash is set ONLY after
        # complete exact-length bytes plus EOF; never a digest of partial data.
        $safe=[IO.IOException]::new('Bounded exact artifact copy failed.')
        $safe.Data['GGDPBuild08CopyV1']=$true
        $safe.Data['Phase']=$phase;$safe.Data['Code']=$code;$safe.Data['Kind']=(Get-Build08SafeExceptionClass -Exception $_.Exception)
        $safe.Data['ExpectedBytes']=$ExpectedBytes;$safe.Data['ReadBytes']=$readTotal;$safe.Data['WrittenBytes']=$writtenTotal
        $safe.Data['ExpectedSha256']=$ExpectedSha256;$safe.Data['ActualSha256']=$actualDigest
        throw $safe
    } finally { $hash.Dispose() }
}
function Expand-Build08VerifiedZip {
    param([string]$ZipPath,[string]$WorkspaceRoot,[object]$Pin,[ValidateRange(5,90)][int]$TimeoutSeconds=60)
    # Internal only: caller must establish physical isolated workspace and
    # obtain actual Pin from Get-Build08AcceptedArtifact. Fixture may exercise
    # ZIP safety separately with synthetic bytes, never actual acceptance.
    $zipExpected=[IO.Path]::GetFullPath((Join-Path $WorkspaceRoot "work/artifact-zips/$($Pin.Profile).zip"))
    $output=[IO.Path]::GetFullPath((Join-Path $WorkspaceRoot $Pin.Artifact))
    if ($ZipPath -cne $zipExpected -or -not (Test-PathWithinWorkspace -Path $ZipPath -WorkspaceRoot $WorkspaceRoot)) { throw 'Unexpected archive path.' }
    $resolved=Resolve-Build08Path -Path $output -WorkspaceRoot $WorkspaceRoot
    if ($resolved.Profile -cne $Pin.Profile) { throw 'Unexpected archive output profile.' }
    if ($Pin.ArchiveBytes -lt 1 -or $Pin.ArchiveBytes -gt 128MB -or $Pin.ArchiveSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        $Pin.Bytes -lt 1 -or $Pin.Bytes -gt 512MB -or $Pin.Sha256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid verified archive bounds.' }
    $archiveStream=[IO.File]::Open($ZipPath,'Open','Read','Read')
    $zip=$null;$cts=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($TimeoutSeconds))
    try {
        Assert-Build08SingleLinkHandle -Stream $archiveStream
        if ($archiveStream.Length -ne $Pin.ArchiveBytes) { throw 'Archive size differs from reviewed.' }
        $archiveFacts=Copy-Build08ExactStream -InputStream $archiveStream -OutputStream ([IO.Stream]::Null) -ExpectedBytes $Pin.ArchiveBytes -ExpectedSha256 $Pin.ArchiveSha256 -CancellationToken $cts.Token
        if (@($archiveFacts).Count -ne 1 -or $archiveFacts -isnot [pscustomobject]) { throw 'Invalid archive copy receipt.' }
        $archiveStream.Position=0
        $zip=[IO.Compression.ZipArchive]::new($archiveStream,[IO.Compression.ZipArchiveMode]::Read,$true)
        if ($zip.Entries.Count -ne 1) { throw 'Expected exactly one archive member.' }
        $entry=$zip.Entries[0];$basename=[IO.Path]::GetFileName($output)
        $unixType=($entry.ExternalAttributes -shr 16) -band 0xF000
        if ($entry.FullName -cne $basename -or $entry.Name -cne $basename -or
            ($entry.ExternalAttributes -band (0x10 -bor 0x400)) -or $unixType -notin @(0,0x8000) -or
            $entry.Length -ne $Pin.Bytes -or $entry.CompressedLength -lt 1 -or $entry.CompressedLength -gt $Pin.ArchiveBytes) {
            throw 'Unexpected archive member path, kind or size.'
        }
        # Do not use ExtractToDirectory or overwrite. Exact one member only.
        $memberStream=$entry.Open();$targetStream=$null
        try {
            $targetStream=[IO.File]::Open($output,'CreateNew','Write','None')
            Assert-Build08SingleLinkHandle -Stream $targetStream
            $facts=Copy-Build08ExactStream -InputStream $memberStream -OutputStream $targetStream -ExpectedBytes $Pin.Bytes -ExpectedSha256 $Pin.Sha256 -CancellationToken $cts.Token
            if (@($facts).Count -ne 1 -or $facts -isnot [pscustomobject]) { throw 'Invalid member copy receipt.' }
            $targetStream.Flush($true)
        } finally {
            if ($null -ne $targetStream) { $targetStream.Dispose() }
            $memberStream.Dispose()
        }
        [pscustomobject]@{Profile=$Pin.Profile;Artifact=$Pin.Artifact;ArchiveId=$Pin.ArtifactId;ArchiveBytes=$archiveFacts.Bytes;ArchiveSha256=$archiveFacts.Sha256;Member=$basename;Bytes=$facts.Bytes;Sha256=$facts.Sha256;NoExecution=$true}
    } finally { if ($null -ne $zip) { $zip.Dispose() };$archiveStream.Dispose();$cts.Dispose() }
}
