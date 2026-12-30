#requires -Version 7.2
# BUILD-05 only runs in explicitly approved disposable Windows hosted lab.
# No source patch, module downloads, user machine/cache/config or mount.
$script:Build05RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Build05ApprovedLab {
    return ($IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:GITHUB_EVENT_NAME -ceq 'workflow_dispatch' -and
        $env:GGDP_RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:GGDP_BUILD05_APPROVED -ceq 'true' -and
        $env:GITHUB_REF -ceq 'refs/heads/main' -and $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and
        $env:GGDP_GO_LAB_BRANCH -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GGDP_GO_LAB_BRANCH -cmatch '-085(?:-|\z)' -and
        $env:GGDP_GO_LAB_SHA -cmatch '\A[0-9a-f]{40}\z' -and [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq [Runtime.InteropServices.Architecture]::X64)
}
function Get-Build05FileHash {
    param([string]$Path)
    $item=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'BUILD-05 unsafe regular file.' }
    (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Get-Build05VerifiedGo {
    param([string]$ToolchainRoot,[object]$Lock)
    $root=Resolve-Build01Root -Root $ToolchainRoot
    $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
    if ([IO.Path]::GetDirectoryName($root) -cne $runnerTemp -or [IO.Path]::GetFileName($root) -cnotmatch '\Aggdp-build05-[0-9a-f]{32}\z') { throw 'BUILD-05 exact disposable Go lab required.' }
    $zipPath=Join-Path $root $Lock.toolchain.archive
    $candidate=Join-Path $root 'extracted/go/bin/go.exe'
    if (!(Test-PathWithinWorkspace -Path $zipPath -WorkspaceRoot $root) -or !(Test-PathWithinWorkspace -Path $candidate -WorkspaceRoot $root)) { throw 'BUILD-05 unsafe Go ZIP or executable.' }
    $zipItem=Get-Item -LiteralPath $zipPath -Force -ErrorAction Stop
    if ($zipItem -isnot [IO.FileInfo] -or $zipItem.Length -lt 1 -or $zipItem.Length -gt 256MB -or ($zipItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'BUILD-05 invalid portable ZIP.' }
    $zipStream=[IO.File]::Open($zipPath,'Open','Read','Read')
    $zip=$null
    try {
        if ((Get-FileHash -InputStream $zipStream -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Lock.toolchain.sha256) { throw 'BUILD-05 portable ZIP digest mismatch.' }
        $zipStream.Position=0
        $zip=[IO.Compression.ZipArchive]::new($zipStream,[IO.Compression.ZipArchiveMode]::Read,$true)
        $entries=@($zip.Entries | Where-Object FullName -ceq 'go/bin/go.exe')
        if ($entries.Count -ne 1 -or $entries[0].Length -lt 1 -or $entries[0].Length -gt 64MB) { throw 'BUILD-05 exact portable executable unavailable.' }
        $entryStream=$entries[0].Open()
        try { $entryDigest=(Get-FileHash -InputStream $entryStream -Algorithm SHA256).Hash.ToLowerInvariant() } finally { $entryStream.Dispose() }
    } finally { if ($null -ne $zip) {$zip.Dispose()}; $zipStream.Dispose() }
    $verified=ConvertTo-Src10VerifiedExecutable -Path $candidate
    if ((Get-Build05FileHash -Path $verified) -cne $entryDigest) { throw 'BUILD-05 extracted Go executable differs from verified ZIP.' }
    $actual=Test-PinnedToolchain -RequiredVersion $Lock.toolchain.requiredGoVersion -PinnedVersion $Lock.toolchain.goVersion -TimeoutSeconds 8
    if ($actual.Status -cne 'PASS' -or !$actual.CanBuild -or $actual.Platform -cne 'windows/amd64' -or $actual.ActualVersion -cne $Lock.toolchain.goVersion -or
        $actual.ProbeToolchain -cne 'local' -or ![string]::Equals($actual.Executable,$verified,[StringComparison]::OrdinalIgnoreCase)) { throw 'BUILD-05 actual verified Go not selected.' }
    return [pscustomobject]@{Executable=$verified;ExecutableSha256=$entryDigest;Version=$actual.ActualVersion;Platform=$actual.Platform;Receipt=$actual}
}
function New-Build05PrivateEnvironment {
    param([string]$WorkspaceRoot,[string]$GoExe)
    # Fresh subdirectories only. Child gets an allowlist, not inherited
    # credentials/proxy/config/cache or user PATH. No machine/env mutations.
    $private=Join-Path $WorkspaceRoot 'work/stock-process'
    if (!(Test-PathWithinWorkspace -Path $private -WorkspaceRoot $WorkspaceRoot) -or (Test-Path -LiteralPath $private)) { throw 'BUILD-05 private process tree must be new.' }
    [void][IO.Directory]::CreateDirectory($private)
    foreach ($name in @('home','appdata','localappdata','gopath','gomodcache','gocache','tmp')) { [void][IO.Directory]::CreateDirectory((Join-Path $private $name)) }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($private))
    $systemDir=[Environment]::SystemDirectory
    $windowsRoot=[IO.Path]::GetDirectoryName($systemDir)
    $homeDir=Join-Path $private 'home'
    $tmpDir=Join-Path $private 'tmp'
    $settings=[ordered]@{
        SystemRoot=$windowsRoot; WINDIR=$windowsRoot; ComSpec=(Join-Path $systemDir 'cmd.exe')
        PATH=([IO.Path]::GetDirectoryName($GoExe)+';'+$systemDir+';'+$windowsRoot)
        TEMP=$tmpDir; TMP=$tmpDir; USERPROFILE=$homeDir; HOME=$homeDir
        APPDATA=(Join-Path $private 'appdata'); LOCALAPPDATA=(Join-Path $private 'localappdata')
        XDG_CONFIG_HOME=(Join-Path $private 'appdata')
        GOPATH=(Join-Path $private 'gopath'); GOMODCACHE=(Join-Path $private 'gomodcache'); GOCACHE=(Join-Path $private 'gocache'); GOTMPDIR=$tmpDir
        GOTOOLCHAIN='local'; GOPROXY='off'; GOSUMDB='off'; GONOPROXY='none'; GONOSUMDB='none'; GOVCS='*:off'
        GOENV='off'; GOWORK='off'; GOTELEMETRY='off'; GOFLAGS=''; GO111MODULE='on'; GOAMD64='v1'
        GOOS='windows'; GOARCH='amd64'; CGO_ENABLED='0'
    }
    return [pscustomobject]@{Root=$private;Home=$homeDir;Settings=$settings}
}
function Invoke-Build05BoundedChild {
    param([string]$Exe,[string[]]$Arguments,[string]$WorkingDirectory,[System.Collections.IDictionary]$Settings,[ValidateRange(1,1200)][int]$TimeoutSeconds,[ValidateRange(1024,1048576)][int]$MaxOutputBytes=262144)
    # Internal COM-11-style child runner extended for explicit cwd/env and
    # bounded separate streams. No shell, no raw command string, no stdin.
    $proc=[Diagnostics.Process]::new()
    $out=[IO.MemoryStream]::new();$err=[IO.MemoryStream]::new()
    try {
        $psi=$proc.StartInfo
        $psi.FileName=$Exe;$psi.WorkingDirectory=$WorkingDirectory
        $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
        $psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true;$psi.RedirectStandardInput=$true
        $psi.Environment.Clear()
        foreach ($keyName in $Settings.Keys) { $psi.Environment[$keyName]=[string]$Settings[$keyName] }
        foreach ($argValue in $Arguments) { $psi.ArgumentList.Add($argValue) }
        # Record only non-sensitive architecture/offline settings as placed in
        # this actual child ProcessStartInfo. Do not retain PATH/home/cache data.
        $observedEnvironment=[ordered]@{}
        foreach ($keyName in @('GOOS','GOARCH','CGO_ENABLED','GOTOOLCHAIN','GOPROXY','GOSUMDB','GOVCS')) {
            if ($psi.Environment.ContainsKey($keyName)) { $observedEnvironment[$keyName]=$psi.Environment[$keyName] }
        }
        if (!$proc.Start()) { throw 'BUILD-05 child failed to start.' }
        $proc.StandardInput.Close()
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $outBuffer=[byte[]]::new(8192);$errBuffer=[byte[]]::new(8192)
        $outRead=$proc.StandardOutput.BaseStream.ReadAsync($outBuffer,0,$outBuffer.Length)
        $errRead=$proc.StandardError.BaseStream.ReadAsync($errBuffer,0,$errBuffer.Length)
        while ($null -ne $outRead -or $null -ne $errRead) {
            if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw [TimeoutException]::new('BUILD-05 bounded child timed out.') }
            $progressed=$false
            if ($null -ne $outRead -and $outRead.IsCompleted) {
                $count=$outRead.GetAwaiter().GetResult();$progressed=$true
                if ($count -eq 0) {$outRead=$null} else {
                    if ($out.Length+$count -gt $MaxOutputBytes) { throw 'BUILD-05 stdout cap exceeded.' }
                    $out.Write($outBuffer,0,$count)
                    $outRead=$proc.StandardOutput.BaseStream.ReadAsync($outBuffer,0,$outBuffer.Length)
                }
            }
            if ($null -ne $errRead -and $errRead.IsCompleted) {
                $count=$errRead.GetAwaiter().GetResult();$progressed=$true
                if ($count -eq 0) {$errRead=$null} else {
                    if ($err.Length+$count -gt $MaxOutputBytes) { throw 'BUILD-05 stderr cap exceeded.' }
                    $err.Write($errBuffer,0,$count)
                    $errRead=$proc.StandardError.BaseStream.ReadAsync($errBuffer,0,$errBuffer.Length)
                }
            }
            if (!$progressed) { Start-Sleep -Milliseconds 15 }
        }
        $remaining=[int]([Math]::Max(1,$TimeoutSeconds*1000-$timer.ElapsedMilliseconds))
        if (!$proc.WaitForExit($remaining)) { throw [TimeoutException]::new('BUILD-05 child exit timed out.') }
        $utf8=[Text.UTF8Encoding]::new($false,$false)
        return [pscustomobject]@{ExitCode=$proc.ExitCode;StdOut=$utf8.GetString($out.ToArray());StdErr=$utf8.GetString($err.ToArray());StdOutBytes=$out.Length;StdErrBytes=$err.Length;ElapsedMilliseconds=$timer.ElapsedMilliseconds;ObservedEnvironment=$observedEnvironment}
    } finally {
        try { if (!$proc.HasExited) { $proc.Kill($true); [void]$proc.WaitForExit(5000) } } catch {}
        $proc.Dispose();$out.Dispose();$err.Dispose()
    }
}
function Get-Build05TreeDigest {
    param([string]$Root,[ValidateRange(5,240)][int]$TimeoutSeconds=180)
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($Root))
    $rootPath=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Root))
    $boundary=$rootPath+[IO.Path]::DirectorySeparatorChar
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $queue=[Collections.Generic.Queue[string]]::new();$queue.Enqueue($rootPath)
    $records=[Collections.Generic.List[string]]::new()
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [long]$bytes=0;[int]$files=0;[int]$directories=0
    # Fast bounded top-down walk of exclusive, freshly authenticated staging.
    # Each directory is checked again before enumeration, each immediate child
    # is normed/confined and checked for reparse, and each file is held read-only
    # while hashing. No repeated per-file PowerShell/CIM traversal. This is not
    # protection against hostile concurrent renames of an exclusive lab.
    while ($queue.Count -gt 0) {
        if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'BUILD-05 manifest timed out.' }
        $current=$queue.Dequeue()
        $currentAttr=[IO.File]::GetAttributes($current)
        if (!($currentAttr -band [IO.FileAttributes]::Directory) -or ($currentAttr -band [IO.FileAttributes]::ReparsePoint)) { throw 'BUILD-05 source directory became unsafe.' }
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($current)) {
            if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds -or $records.Count -ge 100000) { throw 'BUILD-05 source tree manifest bound exceeded.' }
            $absolute=[IO.Path]::GetFullPath($entry)
            if (!$absolute.StartsWith($boundary,[StringComparison]::Ordinal) -or [IO.Path]::GetDirectoryName($absolute) -cne $current) { throw 'BUILD-05 source member escaped parent.' }
            $relative=[IO.Path]::GetRelativePath($rootPath,$absolute).Replace('\','/')
            if (!$seen.Add($relative) -or $relative -match '[\p{Cc}]' -or $relative -match '(^|/)\.\.(/|$)') { throw 'BUILD-05 unsafe source tree member.' }
            $attributes=[IO.File]::GetAttributes($absolute)
            if ($attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'BUILD-05 source reparse refused.' }
            if ($attributes -band [IO.FileAttributes]::Directory) {
                $directories++;$records.Add("D "+$relative);$queue.Enqueue($absolute);continue
            }
            $fileStream=[IO.File]::Open($absolute,'Open','Read','Read')
            try {
                $length=$fileStream.Length
                if ($length -gt 256MB -or $bytes+$length -gt 768MB) { throw 'BUILD-05 source file outside bound.' }
                $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($fileStream)).ToLowerInvariant()
                if ($fileStream.Length -ne $length -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'BUILD-05 source file changed or manifest deadline exceeded.' }
                $files++;$bytes+=$length
                $records.Add("F "+$relative+" "+$length+" "+$digest)
            } finally {$fileStream.Dispose()}
        }
    }
    $records.Sort([StringComparer]::Ordinal)
    $stream=[IO.MemoryStream]::new([Text.UTF8Encoding]::new($false).GetBytes(($records -join [char]10)))
    try { $digest=(Get-FileHash -InputStream $stream -Algorithm SHA256).Hash.ToLowerInvariant() } finally {$stream.Dispose()}
    return [pscustomobject]@{Sha256=$digest;Files=$files;Directories=$directories;Bytes=$bytes}
}
function Get-Build05PeIdentity {
    param([string]$Path)
    $item=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -lt 1024 -or $item.Length -gt 512MB) { throw 'BUILD-05 executable absent, unsafe or outside bound.' }
    $stream=[IO.File]::Open($item.FullName,'Open','Read','Read')
    $reader=[IO.BinaryReader]::new($stream)
    try {
        if ($reader.ReadUInt16() -ne 0x5a4d) { throw 'BUILD-05 missing DOS signature.' }
        $stream.Position=0x3c;$offset=$reader.ReadUInt32()
        if ($offset -lt 0x40 -or $offset -gt ($stream.Length-26)) { throw 'BUILD-05 invalid PE header offset.' }
        $stream.Position=$offset
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) { throw 'BUILD-05 not PE AMD64.' }
        $sections=$reader.ReadUInt16()
        $stream.Position=$offset+20
        $optionalSize=$reader.ReadUInt16();$characteristics=$reader.ReadUInt16()
        if ($sections -lt 1 -or $sections -gt 96 -or $optionalSize -lt 112 -or $offset+24+$optionalSize -gt $stream.Length -or
            !($characteristics -band 0x0002) -or ($characteristics -band 0x2000) -or $reader.ReadUInt16() -ne 0x20b) { throw 'BUILD-05 not an ordinary PE32+ AMD64 executable.' }
        $stream.Position=0
        $hash=(Get-FileHash -InputStream $stream -Algorithm SHA256).Hash.ToLowerInvariant()
        return [pscustomobject]@{Machine='amd64';Format='PE32+';Bytes=$stream.Length;Sha256=$hash}
    } finally { $reader.Dispose();$stream.Dispose() }
}
function Assert-Build05SignedAsset {
    param([object]$Proof,[string]$Tag,[string]$Asset,[string]$Digest,[string]$Primary,[long]$Bytes)
    if ($Proof.Id -cne 'SRC-07' -or $Proof.Status -cne 'PASS' -or $Proof.Reason -ne $null -or
        $Proof.Version -cne $Tag -or $Proof.Artifact -cne $Asset -or $Proof.ExpectedHash -cne $Digest -or
        $Proof.HashVerified -isnot [bool] -or !$Proof.HashVerified -or $Proof.PrimaryFingerprint -cne $Primary -or
        $Proof.SourceUrl -cne "https://downloads.rclone.org/$Tag/SHA256SUMS" -or $Proof.Bytes -ne $Bytes -or
        [string]$Proof.SignatureHashAlgorithm -cnotin @('8','9','10','11')) { throw 'BUILD-05 fresh signed asset proof disagrees with accepted provenance.' }
}
function Invoke-Build05Extractor {
    param([string]$GoExe,[string]$Archive,[string]$Destination,[string]$Prefix,[object]$Private)
    $helper=$script:Src08GoHelper
    if (!(Test-PathWithinWorkspace -Path $helper -WorkspaceRoot $script:Build05RepoRoot)) { throw 'BUILD-05 trusted extractor path invalid.' }
    $helperEnv=[ordered]@{}
    foreach ($keyName in $Private.Settings.Keys) {$helperEnv[$keyName]=$Private.Settings[$keyName]}
    $helperEnv.GO111MODULE='off'
    $result=Invoke-Build05BoundedChild -Exe $GoExe -Arguments @('run',$helper,'-archive',$Archive,'-stage',$Destination,'-prefix',$Prefix) -WorkingDirectory $Private.Root -Settings $helperEnv -TimeoutSeconds 180 -MaxOutputBytes 16384
    if ($result.ExitCode -ne 0 -or $result.StdErrBytes -ne 0) { throw 'BUILD-05 trusted extractor failed.' }
    ConvertFrom-Json -InputObject $result.StdOut -ErrorAction Stop
}
function Build-StockRclone {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Source,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [Parameter(Mandatory)][string]$ToolchainRoot
    )
    # Public entry deliberately not a general compiler endpoint.
    $r=[ordered]@{Id='BUILD-05';Status='BLOCKED';Stage='approval';Reason=$null;Tag=$null;Commit=$null;SourceSha256=$null;VendorSha256=$null;SourceSigner=$null;VendorSigner=$null;GoVersion=$null;GoExeSha256=$null;GoZipSha256=$null;Target='windows/amd64';BuildAttempted=$false;BuildExecuted=$false;ArgVectorChecked=$false;ArgVectorExecuted=$false;ArgVector=$null;ChildSettingsObserved=$false;ChildSettings=$null;OrdinaryExtraction=$null;VendorExtraction=$null;RequiredModules=$null;VendorModules=$null;BuildExitCode=$null;VersionExitCode=$null;Version=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null;Format=$null;Machine=$null;SourceTreeBefore=$null;SourceTreeAfter=$null;ArchivesUnchanged=$false;VendorPackages=$null;GoModSha256=$null;StdoutBytes=$null;StderrBytes=$null;BuildElapsedMilliseconds=$null;LogPath=$null;NoUserConfig=$true;ModuleDownloadDisabled=$true;NoPatch=$true}
    if (!(Test-Build05ApprovedLab)) { $r.Reason='Explicit approved hosted Windows stock-build workflow required; no build.';return [pscustomobject]$r }
    $ordinaryGuard=$null;$vendorGuard=$null
    try {
        $r.Stage='isolation'
        $canonical=$null;$isolation=$null
        if (!(Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolation)) -or $isolation -cne 'Isolated' -or $canonical -cne $WorkspaceRoot) { throw 'BUILD-05 isolated workspace required.' }
        if ([IO.Path]::GetDirectoryName($LabRoot) -cne $ToolchainRoot -or [IO.Path]::GetDirectoryName($canonical) -cne $LabRoot) { throw 'BUILD-05 workspace not under exact portable lab.' }
        $repoRoot=Resolve-Build01Root -Root $script:Build05RepoRoot
        $comProofPath=Join-Path $repoRoot 'reports/com/COM-11.json'
        if (!(Test-PathWithinWorkspace -Path $comProofPath -WorkspaceRoot $repoRoot)) { throw 'BUILD-05 unsafe COM-11 prerequisite report.' }
        $comProof=Read-Build01ExactJson -Path $comProofPath -MaxBytes 1MB
        if ($comProof.id -cne 'COM-11' -or $comProof.issue -ne 41 -or $comProof.status -cne 'PASS' -or !(Get-Command Invoke-CheckedCommand -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-05 COM-11 prerequisite unavailable.' }
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $canonical
        $profile=Read-BuildProfile -Path (Join-Path $canonical 'config/build.json') -WorkspaceRoot $canonical
        if ($profile.Profile -cne 'stock' -or $profile.Tag -cne $lock.tag -or $profile.ModuleManifest -ne $null -or $profile.VersionSuffix -cne '') { throw 'BUILD-05 stock profile required.' }
        $r.Tag=$lock.tag;$r.Commit=$lock.commit;$r.GoZipSha256=$lock.toolchain.sha256
        $vector=New-BuildFlags -Profile $profile -WorkspaceRoot $canonical
        if ($vector -isnot [string[]] -or $vector.Count -ne 11) { throw 'BUILD-05 invalid reviewed argument vector.' }
        $outPath=$vector[9]
        $vendorReport=Read-Build04Report -Relative 'reports/build/BUILD-03.json'
        $vendorProof=$vendorReport.actualVerifiedMetadata
        $r.VendorSha256=$vendorProof.vendorDigest
        $r.Stage='toolchain'
        $go=Get-Build05VerifiedGo -ToolchainRoot $ToolchainRoot -Lock $lock
        $r.GoVersion=$go.Version;$r.GoExeSha256=$go.ExecutableSha256
        $private=New-Build05PrivateEnvironment -WorkspaceRoot $canonical -GoExe $go.Executable

        $r.Stage='signed-archives'
        $expectedSource=Join-Path $canonical "upstream/downloads/$($lock.sourceArchive)"
        $vendorAsset="rclone-$($lock.tag)-vendor.tar.gz"
        $vendorPath=Join-Path $canonical "upstream/downloads/$vendorAsset"
        if ($Source -cne $expectedSource -or !(Test-PathWithinWorkspace -Path $Source -WorkspaceRoot $canonical) -or !(Test-PathWithinWorkspace -Path $vendorPath -WorkspaceRoot $canonical)) { throw 'BUILD-05 only exact published locked archive paths accepted.' }
        $ordinary=Get-Src07CheckedArchive -Path $Source
        $vendor=Get-Src07CheckedArchive -Path $vendorPath
        if ($ordinary.Length -ne $lock.sourceArchiveBytes -or $vendor.Length -ne 17562899) { throw 'BUILD-05 signed archive byte counts mismatch.' }
        $ordinaryGuard=[IO.File]::Open($ordinary.Path,'Open','Read','Read')
        $vendorGuard=[IO.File]::Open($vendor.Path,'Open','Read','Read')
        $ordinaryProof=Verify-SourceArchive -Path $ordinary.Path -Hash $lock.sha256 -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $ordinaryProof -Tag $lock.tag -Asset $lock.sourceArchive -Digest $lock.sha256 -Primary $lock.primaryFingerprint -Bytes $ordinaryGuard.Length
        if ($ordinaryProof.SignerFingerprint -cne $lock.signerFingerprint -or $ordinaryProof.SignatureHashAlgorithm -cne $lock.signatureHashAlgorithm) { throw 'BUILD-05 signed source identity differs.' }
        $freshVendor=Verify-SourceArchive -Path $vendor.Path -Hash $vendorProof.vendorDigest -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $freshVendor -Tag $lock.tag -Asset $vendorAsset -Digest $vendorProof.vendorDigest -Primary $vendorProof.vendorSigner -Bytes $vendorGuard.Length
        $r.SourceSha256=$ordinaryProof.ExpectedHash;$r.SourceSigner=$ordinaryProof.PrimaryFingerprint;$r.VendorSigner=$freshVendor.PrimaryFingerprint
        $r.Stage='stock-materialization'
        $stockRoot=Join-Path $canonical 'work/stock'
        if (!(Test-PathWithinWorkspace -Path $stockRoot -WorkspaceRoot $canonical) -or (Test-Path -LiteralPath $stockRoot)) { throw 'BUILD-05 fresh stock work required.' }
        [void][IO.Directory]::CreateDirectory($stockRoot)
        $ordinaryExtraction=Invoke-Build05Extractor -GoExe $go.Executable -Archive $ordinary.Path -Destination $stockRoot -Prefix "rclone-$($lock.tag)" -Private $private
        if ($ordinaryExtraction.Prefix -cne "rclone-$($lock.tag)" -or $ordinaryExtraction.Files -ne 2850 -or $ordinaryExtraction.Directories -ne 562 -or $ordinaryExtraction.Bytes -ne 41878722) { throw 'BUILD-05 authenticated stock extraction mismatch.' }
        $r.OrdinaryExtraction=[ordered]@{Files=$ordinaryExtraction.Files;Directories=$ordinaryExtraction.Directories;Bytes=$ordinaryExtraction.Bytes}
        $vendorRoot=Join-Path $stockRoot 'vendor'
        if (Test-Path -LiteralPath $vendorRoot) { throw 'BUILD-05 refusing vendor overlay.' }
        [void][IO.Directory]::CreateDirectory($vendorRoot)
        $vendorExtraction=Invoke-Build05Extractor -GoExe $go.Executable -Archive $vendor.Path -Destination $vendorRoot -Prefix 'vendor' -Private $private
        if ($vendorExtraction.Prefix -cne 'vendor' -or $vendorExtraction.Files -ne $vendorProof.vendorFiles -or $vendorExtraction.Directories -ne $vendorProof.vendorDirectories -or $vendorExtraction.Bytes -ne $vendorProof.vendorBytes) { throw 'BUILD-05 authenticated vendor extraction mismatch.' }
        $r.VendorExtraction=[ordered]@{Files=$vendorExtraction.Files;Directories=$vendorExtraction.Directories;Bytes=$vendorExtraction.Bytes}
        $r.GoModSha256=Get-Build05FileHash -Path (Join-Path $stockRoot 'go.mod')
        if ($r.GoModSha256 -cne $vendorProof.authenticatedGoModDigest) { throw 'BUILD-05 stock go.mod digest mismatch.' }
        $catalog=Test-Build03VendorConsistency -Source $stockRoot -WorkspaceRoot $canonical -TimeoutSeconds 60
        if (!$catalog.MetadataConsistent -or $catalog.GoVersion -cne $lock.toolchain.requiredGoVersion -or $catalog.RequiredModules -ne $vendorProof.requiredModules -or
            $catalog.VendorModules -ne $vendorProof.vendorModules -or $catalog.VendorPackages -ne $vendorProof.vendorPackages) { throw 'BUILD-05 freshly materialized dependency metadata mismatch.' }
        $r.RequiredModules=$catalog.RequiredModules;$r.VendorModules=$catalog.VendorModules;$r.VendorPackages=$catalog.VendorPackages
        $before=Get-Build05TreeDigest -Root $stockRoot
        $r.SourceTreeBefore=$before
        $r.Stage='build'
        # Reverify exact portable binary immediately before invocation and
        # regenerate guarded vector; no alternate executable or flags.
        $goAgain=Get-Build05VerifiedGo -ToolchainRoot $ToolchainRoot -Lock $lock
        if ($goAgain.ExecutableSha256 -cne $go.ExecutableSha256 -or $goAgain.Executable -cne $go.Executable) { throw 'BUILD-05 Go changed before build.' }
        $again=New-BuildFlags -Profile $profile -WorkspaceRoot $canonical
        if ((ConvertTo-Json -InputObject $again -Compress) -cne (ConvertTo-Json -InputObject $vector -Compress)) { throw 'BUILD-05 argument vector changed.' }
        # The repeated reviewed vector already revalidated the exact guarded
        # absent output. Preserve the actual typed tokens, replacing only
        # that absolute output token with its known reviewed relative path.
        $receiptVector=[string[]]$again.Clone();$receiptVector[9]=$profile.Output
        $r.ArgVector=$receiptVector;$r.ArgVectorChecked=$true
        $r.BuildAttempted=$true
        $build=Invoke-Build05BoundedChild -Exe $go.Executable -Arguments $vector -WorkingDirectory $stockRoot -Settings $private.Settings -TimeoutSeconds 1200 -MaxOutputBytes 1048576
        $r.BuildExecuted=$true;$r.ArgVectorExecuted=$true;$r.ChildSettingsObserved=$true;$r.ChildSettings=$build.ObservedEnvironment;$r.BuildExitCode=$build.ExitCode;$r.StdoutBytes=$build.StdOutBytes;$r.StderrBytes=$build.StdErrBytes;$r.BuildElapsedMilliseconds=$build.ElapsedMilliseconds
        # Store only bounded diagnostics in the private lab. Child environment
        # is clean and input is public signed source; redact known absolute roots.
        $logParent=Join-Path $canonical 'reports/build'
        if (!(Test-PathWithinWorkspace -Path $logParent -WorkspaceRoot $canonical)) { throw 'BUILD-05 log directory unsafe.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($logParent))
        $logPath=Join-Path $logParent 'BUILD-05.native.json'
        if (!(Test-PathWithinWorkspace -Path $logPath -WorkspaceRoot $canonical) -or (Test-Path -LiteralPath $logPath)) { throw 'BUILD-05 fresh safe log path required.' }
        $safeOut=$build.StdOut.Replace($ToolchainRoot,'<LAB>',[StringComparison]::OrdinalIgnoreCase).Replace($script:Build05RepoRoot,'<REPO>',[StringComparison]::OrdinalIgnoreCase)
        $safeErr=$build.StdErr.Replace($ToolchainRoot,'<LAB>',[StringComparison]::OrdinalIgnoreCase).Replace($script:Build05RepoRoot,'<REPO>',[StringComparison]::OrdinalIgnoreCase)
        Write-JsonFile -Path $logPath -Data ([ordered]@{ExitCode=$build.ExitCode;StdOut=$safeOut;StdErr=$safeErr;ElapsedMilliseconds=$build.ElapsedMilliseconds})
        $r.LogPath=$logPath
        if ($build.ExitCode -ne 0) { throw 'BUILD-05 compiler exit nonzero.' }
        $r.Stage='verify-executable'
        if (!(Test-PathWithinWorkspace -Path $outPath -WorkspaceRoot $canonical)) { throw 'BUILD-05 output escaped workspace.' }
        $pe=Get-Build05PeIdentity -Path $outPath
        $r.ArtifactSha256=$pe.Sha256;$r.ArtifactBytes=$pe.Bytes;$r.Format=$pe.Format;$r.Machine=$pe.Machine
        # Fixed local version command only, private nonexistent config. No
        # Google Drive authentication, mount, API or user rclone.conf.
        $configProbe=Join-Path $private.Home 'stock-version.conf'
        $versionResult=Invoke-Build05BoundedChild -Exe $outPath -Arguments @('--config',$configProbe,'version') -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 30 -MaxOutputBytes 16384
        $r.VersionExitCode=$versionResult.ExitCode
        $firstLine=($versionResult.StdOut -split '\r?\n')[0]
        if ($versionResult.ExitCode -ne 0 -or $firstLine -cne "rclone $($lock.tag)" -or (Get-Build05FileHash -Path $outPath) -cne $pe.Sha256) { throw 'BUILD-05 compiled executable version or integrity mismatch.' }
        $r.Version=$firstLine;$r.Artifact=$outPath
        $r.Stage='source-unchanged'
        $after=Get-Build05TreeDigest -Root $stockRoot
        $r.SourceTreeAfter=$after
        if ($after.Sha256 -cne $before.Sha256 -or $after.Files -ne $before.Files -or $after.Directories -ne $before.Directories -or $after.Bytes -ne $before.Bytes) { throw 'BUILD-05 source tree changed.' }
        if ((Get-Build05FileHash -Path $ordinary.Path) -cne $lock.sha256 -or (Get-Build05FileHash -Path $vendor.Path) -cne $vendorProof.vendorDigest) { throw 'BUILD-05 signed archives changed.' }
        $r.ArchivesUnchanged=$true;$r.Stage='complete';$r.Status='PASS'
    } catch {
        $r.Reason='Stock build blocked at '+$r.Stage+' ('+$_.Exception.GetType().Name+').'
    } finally {
        if ($null -ne $ordinaryGuard) {$ordinaryGuard.Dispose()}
        if ($null -ne $vendorGuard) {$vendorGuard.Dispose()}
    }
    return [pscustomobject]$r
}
