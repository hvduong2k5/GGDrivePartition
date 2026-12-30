#requires -Version 7.2
# No Rclone build or execution. Exact Windows amd64 dependency inventory
# only for fresh authenticated private stock/Core/Plus work trees.
$script:Mod09RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Mod09Approval {
    return ($IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:GITHUB_EVENT_NAME -ceq 'workflow_dispatch' -and
        $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and $env:GITHUB_REF -ceq 'refs/heads/main' -and
        $env:GGDP_RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:GGDP_DEPS_LAB_APPROVED -ceq 'true' -and
        $env:GGDP_DEPS_LAB_BRANCH -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GGDP_DEPS_LAB_BRANCH -cmatch '-078(?:-|\z)' -and
        $env:GGDP_DEPS_LAB_SHA -cmatch '\A[0-9a-f]{40}\z' -and [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq [Runtime.InteropServices.Architecture]::X64)
}
function Get-Mod09Arguments {
    param([object]$Profile,[object]$Target)
    if ($Profile -isnot [string] -or !(@('stock','core','plus') | Where-Object {[string]::Equals($_,$Profile,[StringComparison]::Ordinal)}) -or
        $Target -isnot [string] -or ![string]::Equals($Target,'windows/amd64',[StringComparison]::Ordinal)) { throw 'MOD-09 exact reviewed profile and Windows amd64 target required.' }
    return ,([string[]]@('list','-deps','-mod=vendor','-tags','cmount','-f','{{.ImportPath}}','.'))
}
function ConvertTo-Mod09PackageList {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text) -or [Text.Encoding]::UTF8.GetByteCount($Text) -gt 1MB) { throw 'MOD-09 empty or oversized dependency output.' }
    $lines=$Text -split '\r?\n'
    if ($lines[-1] -ceq '') { $lines=@($lines[0..($lines.Count-2)]) }
    if ($lines.Count -lt 1 -or $lines.Count -gt 20000) { throw 'MOD-09 package count outside bound.' }
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $packages=[Collections.Generic.List[string]]::new()
    foreach ($line in $lines) {
        if ($line.Length -gt 512 -or $line -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._~+-]*(?:/[A-Za-z0-9][A-Za-z0-9._~+-]*)*\z' -or
            $line -cmatch '(^|/)\.{1,2}(/|$)' -or !$seen.Add($line)) { throw 'MOD-09 invalid or duplicate/case-aliased import path.' }
        $packages.Add($line)
    }
    $packages.Sort([StringComparer]::Ordinal)
    return ,([string[]]$packages.ToArray())
}
function Assert-Mod09ProfilePackages {
    param([string[]]$Packages,[string]$Profile,[object]$Manifest)
    $set=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($package in $Packages) { [void]$set.Add($package) }
    $root='github.com/rclone/rclone'
    foreach ($requiredPackage in @($root,"$root/backend/all","$root/cmd/all","$root/backend/drive","$root/backend/local","$root/cmd/cmount")) {
        if (!$set.Contains($requiredPackage)) { throw 'MOD-09 required package missing from actual graph.' }
    }
    if ($Profile -ceq 'stock') {
        foreach ($requiredPackage in @("$root/backend/crypt","$root/backend/union","$root/cmd/sync")) {
            if (!$set.Contains($requiredPackage)) { throw 'MOD-09 stock graph missing expected baseline package.' }
        }
        return
    }
    if ($null -eq $Manifest -or ![string]::Equals($Manifest.profile,$Profile,[StringComparison]::Ordinal)) { throw 'MOD-09 exact profile manifest required.' }
    foreach ($backend in $Manifest.backends) { if (!$set.Contains("$root/backend/$backend")) { throw 'MOD-09 requested backend package missing.' } }
    foreach ($command in $Manifest.commands) { if (!$set.Contains("$root/cmd/$command")) { throw 'MOD-09 requested command package missing.' } }
    # Do not confuse shared fs/sync, fs/operations, libs or other transitive
    # support packages with command registrations. Reject prohibited command
    # packages themselves, not generic matching substrings.
    foreach ($package in $Packages) {
        if ($package -cmatch '\Agithub\.com/rclone/rclone/cmd/(?:sync|bisync|purge|selfupdate|serve)(?:/|\z)') { throw 'MOD-09 excluded command package reachable in Lite graph.' }
    }
}
function Compare-Mod09PackageLists {
    param([string[]]$Stock,[string[]]$Core,[string[]]$Plus)
    $s=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $p=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($package in $Stock) { [void]$s.Add($package) }
    foreach ($package in $Plus) { [void]$p.Add($package) }
    foreach ($package in $Core) { if (!$p.Contains($package)) { throw 'MOD-09 Core contains package absent from Plus.' } }
    foreach ($package in $Plus) { if (!$s.Contains($package)) { throw 'MOD-09 Plus contains package absent from stock.' } }
    if ($Stock.Count -le $Plus.Count -or $Plus.Count -le $Core.Count) { throw 'MOD-09 expected strict profile package-count reduction not observed.' }
    return [pscustomobject]@{CoreSubsetPlus=$true;PlusSubsetStock=$true;RemovedFromStockCore=$Stock.Count-$Core.Count;RemovedFromStockPlus=$Stock.Count-$Plus.Count;AddedPlusVsCore=$Plus.Count-$Core.Count}
}
function Assert-Mod09CoreReport {
    param([object]$Report,[object]$Lock,[string]$ReportGitBlob)
    # Exact reviewed accepted historical #77 actual evidence. Workflow
    # source/test blob identities refer to THAT run, not a later CI revision.
    if ($ReportGitBlob -cne 'dcc05b6bde15b0ef1812056d6e6701f1aca1dd49' -or
        $Report.id -cne 'PATCH-12' -or $Report.issue -ne 77 -or $Report.status -cne 'PASS' -or
        $Report.tested_head -cne '230aa732b0d22b0313e6557ecde6cae5d4cb7983' -or
        $Report.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52790411660' -or
        $Report.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52790411660/job/163401868891' -or
        $Report.tested_blob_shas['scripts/components/patch/PATCH-12.ps1'] -cne '404050e4f579138cc593c70cb1dbf333f1796732' -or
        $Report.tested_blob_shas['tests/unit/PATCH-12.Tests.ps1'] -cne '803af36ebaa348e521b26a30ac983f30c1ac5b8d' -or
        $Report.tested_blob_shas['.github/workflows/windows-unit.yml'] -cne '9cf0e502fe44f3edd7657f9450261b7a3e899dfc' -or
        $Report.artifact.id -ne 18258281512 -or $Report.artifact.digest -cne 'sha256:98d161caca7bc62db72fd2b5daa2f5c06a316a08258502f0edc1f1bcd5cb9c0b') {
        throw 'MOD-09 exact accepted PATCH-12 source/run/report/blob/artifact proof missing.'
    }
    $actual=$Report.actualVerifiedMetadata
    if ($actual.Id -cne 'PATCH-12' -or $actual.Status -cne 'PASS' -or $actual.Stage -cne 'complete' -or $actual.Profile -cne 'core' -or
        $actual.Version -cne $Lock.tag -or $actual.SourceCommit -cne $Lock.commit -or $actual.AuthenticatedDigest -cne $Lock.sha256 -or
        $actual.DiffSHA256 -cne '97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa' -or
        $actual.ReferenceContentHash -cne '4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f' -or $actual.OriginalContentHash -cne $actual.ReferenceContentHash -or
        $actual.WorkContentHash -cne '8cdca827cffa9b78438722336418d3f7faf4b558ff0441218988cf350ef3a587' -or
        $actual.SourceFiles -ne 2850 -or $actual.SourceDirectories -ne 562 -or $actual.SourceBytes -ne 41878722 -or
        $actual.ChangedCount -ne 2 -or $actual.ProtectedCount -ne 11 -or $actual.ProtectedChecks.Count -ne 11 -or $actual.RegistryChecks.Count -ne 2) {
        throw 'MOD-09 accepted actual Core scope proof disagrees with exact pin.'
    }
    foreach ($fieldName in @('Valid','OriginalUnchanged','CoreSourceUnchanged','SourceScopeRechecked','OnlyImportBlocksChanged','FreshTamperScopeCompleted','ActualWorkTamperRefused','OriginalUnaffectedByWorkTamper','NoPatch','NoBuild')) {
        if ($actual[$fieldName] -isnot [bool] -or !$actual[$fieldName]) { throw 'MOD-09 accepted actual Core positive/tamper proof missing.' }
    }
    foreach ($fieldName in @('FormatterRerun','RuntimeVerified')) {
        if ($actual[$fieldName] -isnot [bool] -or $actual[$fieldName]) { throw 'MOD-09 Core proof scope inconsistent.' }
    }
    $actualPaths=@($actual.ObservedUnauthorizedProtectedChanges)
    if ($actualPaths.Count -ne 3 -or @('backend/drive/drive.go','lib/oauthutil/oauthutil.go','vfs/vfs.go' | Where-Object {$actualPaths -cnotcontains $_}).Count -ne 0) { throw 'MOD-09 accepted actual tamper path proof mismatch.' }
    foreach ($check in $actual.ProtectedChecks) {
        if ($check.Unchanged -isnot [bool] -or !$check.Unchanged -or $check.OriginalSHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or $check.WorkSHA256 -cne $check.OriginalSHA256) { throw 'MOD-09 protected file proof inconsistent.' }
    }
    return [pscustomobject]@{ReportGitBlob=$ReportGitBlob;TestedHead=$Report.tested_head;RunUrl=$Report.run_url;JobUrl=$Report.job_url;ArtifactId=$Report.artifact.id;ArtifactDigest=$Report.artifact.digest;DiffSHA256=$actual.DiffSHA256;WorkContentHash=$actual.WorkContentHash;FreshTamperScopeCompleted=$true;ActualWorkTamperRefused=$true;OriginalUnaffectedByWorkTamper=$true}
}
function Get-Mod09PinnedCoreBytes {
    param([byte[]]$Bytes)
    # Accepted PATCH-10 byte-oriented normalizer permits only the complete
    # reviewed LF text or its full CRLF checkout transformation. Both exact
    # strong SHA-256 and Git blob pins must match; no permissive fallback.
    return ,(ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $Bytes -ExpectedBytes 15146 -Newlines 327 -ExpectedBlob 'dcc05b6bde15b0ef1812056d6e6701f1aca1dd49' -ExpectedSHA256 'ba0fa9b4e62336a61114211738e20c07501f7c25b2d8e12db5cdf0095147106b' -Kind 'MOD09-PATCH12-report')
}
function Read-Mod09CoreProof {
    param([object]$Lock)
    $repoRoot=Resolve-Build01Root -Root $script:Mod09RepoRoot
    $path=Join-Path $repoRoot 'reports/patch/PATCH-12.json'
    if (!(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repoRoot)) { throw 'MOD-09 accepted protected-source report unsafe.' }
    $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or $item.Length -notin @(15146,15473) -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'MOD-09 accepted Core report missing or unsafe.' }
    # Read and parse exactly the same guarded byte snapshot, avoiding any
    # second file open and Windows checkout line-ending ambiguity.
    $file=[IO.File]::Open($path,'Open','Read','Read')
    try {
        if ($file.Length -ne $item.Length -or $file.Length -notin @(15146,15473)) { throw 'MOD-09 accepted Core report changed.' }
        $raw=[byte[]]::new([int]$file.Length)
        $position=0
        while ($position -lt $raw.Length) {
            $got=$file.Read($raw,$position,$raw.Length-$position)
            if ($got -eq 0) { throw 'MOD-09 accepted Core report truncated.' }
            $position+=$got
        }
        if ($file.ReadByte() -ne -1) { throw 'MOD-09 accepted Core report grew.' }
        $canonical=Get-Mod09PinnedCoreBytes -Bytes $raw
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($canonical)
        $report=ConvertFrom-Json -InputObject $text -AsHashtable -Depth 40 -ErrorAction Stop
        Assert-Mod09CoreReport -Report $report -Lock $Lock -ReportGitBlob 'dcc05b6bde15b0ef1812056d6e6701f1aca1dd49'
    } finally { $file.Dispose() }
}
function New-Mod09PrivateEnvironment {
    param([string]$WorkspaceRoot,[string]$Profile,[string]$GoExe)
    $null=Get-Mod09Arguments -Profile $Profile -Target 'windows/amd64'
    $private=Join-Path $WorkspaceRoot "work/deps-$Profile-process"
    if (!(Test-PathWithinWorkspace -Path $private -WorkspaceRoot $WorkspaceRoot) -or (Test-Path -LiteralPath $private)) { throw 'MOD-09 private process root must be new.' }
    [void][IO.Directory]::CreateDirectory($private)
    foreach ($name in @('home','appdata','localappdata','gopath','gomodcache','gocache','tmp')) { [void][IO.Directory]::CreateDirectory((Join-Path $private $name)) }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($private))
    $systemDir=[Environment]::SystemDirectory
    $windowsRoot=[IO.Path]::GetDirectoryName($systemDir)
    $homeDir=Join-Path $private 'home';$tmpDir=Join-Path $private 'tmp'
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
function Write-Mod09PackageList {
    param([string]$WorkspaceRoot,[string]$Profile,[string[]]$Packages)
    $null=Get-Mod09Arguments -Profile $Profile -Target 'windows/amd64'
    $workspace=Resolve-Build04Workspace -Root $WorkspaceRoot
    if ($workspace -cne $WorkspaceRoot) { throw 'MOD-09 exact marked workspace required for report.' }
    $canonical=ConvertTo-Mod09PackageList -Text ($Packages -join [char]10)
    if ((ConvertTo-Json -InputObject $canonical -Compress) -cne (ConvertTo-Json -InputObject $Packages -Compress)) { throw 'MOD-09 report requires canonical sorted unique package list.' }
    $reportParent=Join-Path $WorkspaceRoot 'reports'
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($reportParent))
    $deps=Join-Path $reportParent 'deps'
    if (!(Test-PathWithinWorkspace -Path $deps -WorkspaceRoot $WorkspaceRoot)) { throw 'MOD-09 unsafe dependency report directory.' }
    if (!(Test-GgdpWorkspaceDirectory -Path $deps)) { [void][IO.Directory]::CreateDirectory($deps) }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($deps))
    $dest=Join-Path $deps "$Profile.txt"
    if (!(Test-PathWithinWorkspace -Path $dest -WorkspaceRoot $WorkspaceRoot) -or (Test-Path -LiteralPath $dest)) { throw 'MOD-09 report output must be fresh.' }
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($Packages -join [char]10)+[char]10)
    if ($bytes.Length -lt 1 -or $bytes.Length -gt 1MB) { throw 'MOD-09 dependency report byte limit.' }
    $stream=[IO.File]::Open($dest,'CreateNew','Write','None')
    try { $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true) } finally {$stream.Dispose()}
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    if ((Get-Build05FileHash -Path $dest) -cne $digest) { throw 'MOD-09 report readback digest mismatch.' }
    return [pscustomobject]@{RelativePath="reports/deps/$Profile.txt";SHA256=$digest;Bytes=$bytes.Length;Count=$Packages.Count}
}
function Get-Mod09PackageLog {
    # Public package names only. Emit exact canonical bytes as small Base64
    # chunks so the reviewed runner log is an independent reconstruction path
    # even if artifact ZIP download/extraction is unavailable to reviewer.
    param([string]$Profile,[byte[]]$Content,[object]$Report)
    $null=Get-Mod09Arguments -Profile $Profile -Target 'windows/amd64'
    if ($Content.Length -lt 1 -or $Content.Length -gt 768KB -or $Report.RelativePath -cne "reports/deps/$Profile.txt" -or
        $Report.Bytes -ne $Content.Length -or $Report.SHA256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'MOD-09 package log outside exact bounded report.' }
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Content)).ToLowerInvariant()
    if ($digest -cne $Report.SHA256) { throw 'MOD-09 package log byte digest mismatch.' }
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($Content)
    $canonical=ConvertTo-Mod09PackageList -Text $text
    $canonicalBytes=[Text.UTF8Encoding]::new($false).GetBytes(($canonical -join [char]10)+[char]10)
    if ($canonical.Count -ne $Report.Count -or [Convert]::ToBase64String($canonicalBytes) -cne [Convert]::ToBase64String($Content)) {
        throw 'MOD-09 package log is not exact canonical package-name bytes.'
    }
    $chunkSize=6144
    $chunkCount=[int][Math]::Ceiling($Content.Length/[double]$chunkSize)
    $lines=[Collections.Generic.List[string]]::new()
    $lines.Add("MOD-09 LIST BEGIN profile=$Profile bytes=$($Content.Length) count=$($Report.Count) sha256=$digest chunks=$chunkCount")
    for ($i=0;$i -lt $chunkCount;$i++) {
        $offset=$i*$chunkSize;$count=[Math]::Min($chunkSize,$Content.Length-$offset)
        $encoded=[Convert]::ToBase64String($Content,$offset,$count)
        $lines.Add("MOD-09 LIST DATA profile=$Profile index=$($i+1) total=$chunkCount base64=$encoded")
    }
    $lines.Add("MOD-09 LIST END profile=$Profile bytes=$($Content.Length) count=$($Report.Count) sha256=$digest chunks=$chunkCount")
    return ,([string[]]$lines.ToArray())
}
function Get-DependencyList {
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][object]$Profile,[Parameter(Mandatory,Position=1)][object]$Target,
        [Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,[Parameter(Mandatory)][object]$VerifiedExtraction,
        [Parameter(Mandatory)][string]$GoArchivePath,[Parameter(Mandatory)][string]$GoRoot)
    $r=[ordered]@{Id='MOD-09';Status='BLOCKED';Stage='approval';Reason=$null;Profile=$null;Target=$null;Tag=$null;Commit=$null;SourceSHA256=$null;VendorSHA256=$null;GoModSHA256=$null;GoVersion=$null;GoSHA256=$null;GofmtSHA256=$null
        PriorCoreProof=$null;PatchProof=$null;VendorFiles=$null;VendorDirectories=$null;VendorBytes=$null;RequiredModules=$null;VendorModules=$null;VendorPackages=$null
        Arguments=$null;ChildSettings=$null;ListAttempted=$false;ListInvoked=$false;ListExitCode=$null;ListStdoutBytes=$null;ListStderrBytes=$null;ElapsedMilliseconds=$null
        SourceBefore=$null;SourceAfter=$null;ArchivesUnchanged=$false;Report=$null;Dependencies=$null;NoRcloneBuild=$true;NoRcloneExecution=$true;ModuleDownloadDisabled=$true;RuntimeVerified=$false}
    if (!(Test-Mod09Approval)) { $r.Reason='Explicit hosted Windows manual dependency-list lab required.';return [pscustomobject]$r }
    $tools=$null;$sourceGuard=$null;$vendorGuard=$null
    try {
        $r.Stage='input'
        $vector=Get-Mod09Arguments -Profile $Profile -Target $Target
        $r.Profile=$Profile;$r.Target=$Target
        $workspace=$null;$isolation=$null
        if (!(Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$workspace) -Status ([ref]$isolation)) -or
            $isolation -cne 'Isolated' -or $workspace -cne $WorkspaceRoot -or [IO.Path]::GetDirectoryName($workspace) -cne $LabRoot) { throw 'MOD-09 exact private workspace required.' }
        $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
        if ([IO.Path]::GetDirectoryName($LabRoot) -cne $runnerTemp -or [IO.Path]::GetFileName($LabRoot) -cnotmatch '\Aggdp-mod09-[0-9a-f]{32}\z') { throw 'MOD-09 exact hosted lab root required.' }
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $workspace
        $r.Tag=$lock.tag;$r.Commit=$lock.commit;$r.SourceSHA256=$lock.sha256
        $r.PriorCoreProof=Read-Mod09CoreProof -Lock $lock
        $original=Join-Path $workspace "upstream/$($lock.tag)"
        if ($VerifiedExtraction.Id -cne 'SRC-08' -or $VerifiedExtraction.Status -cne 'PASS' -or $VerifiedExtraction.Stage -cne 'complete' -or $null -ne $VerifiedExtraction.Reason -or
            $null -ne $VerifiedExtraction.Diagnostic -or $VerifiedExtraction.Version -cne $lock.tag -or $VerifiedExtraction.Archive -cne $lock.sourceArchive -or
            $VerifiedExtraction.AuthenticatedDigest -cne $lock.sha256 -or $VerifiedExtraction.Destination -cne $original -or
            $VerifiedExtraction.Files -ne 2850 -or $VerifiedExtraction.Directories -ne 562 -or $VerifiedExtraction.Bytes -ne 41878722) { throw 'MOD-09 actual original extraction mismatch.' }
        $r.Stage='toolchain'
        $tools=Get-Patch09VerifiedToolchain -LabRoot $LabRoot -GoArchivePath $GoArchivePath -GoRoot $GoRoot -TimeoutSeconds 8
        $r.GoVersion=$tools.Version;$r.GoSHA256=$tools.GoMember.SHA256;$r.GofmtSHA256=$tools.FormatMember.SHA256
        if ($tools.Version -cne $lock.toolchain.goVersion -or $tools.Platform -cne $Target -or $tools.ArchiveSHA256 -cne $lock.toolchain.sha256) { throw 'MOD-09 exact verified Go mismatch.' }
        $private=New-Mod09PrivateEnvironment -WorkspaceRoot $workspace -Profile $Profile -GoExe $tools.GoExe
        $r.Stage='signed-inputs'
        $sourceAsset=$lock.sourceArchive;$vendorAsset="rclone-$($lock.tag)-vendor.tar.gz"
        $sourcePath=Join-Path $workspace "upstream/downloads/$sourceAsset"
        $vendorPath=Join-Path $workspace "upstream/downloads/$vendorAsset"
        foreach ($candidate in @($sourcePath,$vendorPath,$original)) { if (!(Test-PathWithinWorkspace -Path $candidate -WorkspaceRoot $workspace)) { throw 'MOD-09 unsafe authenticated input path.' } }
        $sourceInfo=Get-Src07CheckedArchive -Path $sourcePath
        $vendorInfo=Get-Src07CheckedArchive -Path $vendorPath
        if ($sourceInfo.Length -ne $lock.sourceArchiveBytes -or $vendorInfo.Length -ne 17562899) { throw 'MOD-09 expected archive length mismatch.' }
        $sourceGuard=[IO.File]::Open($sourceInfo.Path,'Open','Read','Read')
        $vendorGuard=[IO.File]::Open($vendorInfo.Path,'Open','Read','Read')
        $vendorReport=Read-Build04Report -Relative 'reports/build/BUILD-03.json'
        if ($vendorReport.id -cne 'BUILD-03' -or $vendorReport.status -cne 'PASS') { throw 'MOD-09 accepted vendor evidence unavailable.' }
        $priorVendor=$vendorReport.actualVerifiedMetadata
        if ($priorVendor.status -cne 'PASS' -or $priorVendor.stage -cne 'complete' -or $priorVendor.sourceDigest -cne $lock.sha256 -or
            $priorVendor.sourceSigner -cne $lock.primaryFingerprint -or $priorVendor.vendorSigner -cne $lock.primaryFingerprint -or
            $priorVendor.vendorDigest -cne 'ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e' -or !$priorVendor.metadataConsistent) { throw 'MOD-09 accepted vendor provenance mismatch.' }
        $ordinaryProof=Verify-SourceArchive -Path $sourceInfo.Path -Hash $lock.sha256 -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $ordinaryProof -Tag $lock.tag -Asset $sourceAsset -Digest $lock.sha256 -Primary $lock.primaryFingerprint -Bytes $sourceGuard.Length
        if ($ordinaryProof.SignerFingerprint -cne $lock.signerFingerprint -or $ordinaryProof.SignatureHashAlgorithm -cne $lock.signatureHashAlgorithm) { throw 'MOD-09 signed source identity differs.' }
        $vendorProof=Verify-SourceArchive -Path $vendorInfo.Path -Hash $priorVendor.vendorDigest -TimeoutSeconds 15
        Assert-Build05SignedAsset -Proof $vendorProof -Tag $lock.tag -Asset $vendorAsset -Digest $priorVendor.vendorDigest -Primary $priorVendor.vendorSigner -Bytes $vendorGuard.Length
        $r.VendorSHA256=$vendorProof.ExpectedHash
        $r.Stage='profile-proof'
        $manifest=$null
        if ($Profile -ceq 'stock') {
            $workParent=Join-Path $workspace 'work/stock'
            if (!(Test-PathWithinWorkspace -Path $workParent -WorkspaceRoot $workspace) -or (Test-Path -LiteralPath $workParent)) { throw 'MOD-09 fresh stock work required.' }
            [void][IO.Directory]::CreateDirectory($workParent)
            $work=Join-Path $workParent $lock.tag
            [void][IO.Directory]::CreateDirectory($work)
            $ordinary=Invoke-Build05Extractor -GoExe $tools.GoExe -Archive $sourceInfo.Path -Destination $work -Prefix "rclone-$($lock.tag)" -Private $private
            if ($ordinary.Prefix -cne "rclone-$($lock.tag)" -or $ordinary.Files -ne $VerifiedExtraction.Files -or $ordinary.Directories -ne $VerifiedExtraction.Directories -or $ordinary.Bytes -ne $VerifiedExtraction.Bytes) { throw 'MOD-09 stock materialization mismatch.' }
            $r.PatchProof=[ordered]@{Mode='FreshSignedStock';NoRegistryPatch=$true;Files=$ordinary.Files;Directories=$ordinary.Directories;Bytes=$ordinary.Bytes}
        } else {
            $manifestPath=Join-Path $script:Mod09RepoRoot "config/modules-$Profile.json"
            if (!(Test-PathWithinWorkspace -Path $manifestPath -WorkspaceRoot $script:Mod09RepoRoot)) { throw 'MOD-09 unsafe module manifest.' }
            $manifest=Read-ModuleManifest -Path $manifestPath
            if (![string]::Equals($manifest.profile,$Profile,[StringComparison]::Ordinal)) { throw 'MOD-09 manifest profile mismatch.' }
            $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName $Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 100
            if ($copied.Status -cne 'PASS' -or $copied.Profile -cne $Profile -or $copied.AuthenticatedDigest -cne $lock.sha256) { throw 'MOD-09 fresh authenticated work copy failed.' }
            $work=$copied.Destination
            $paths=@((Join-Path $work 'backend/all/all.go'),(Join-Path $work 'cmd/all/all.go'))
            $backend=Generate-BackendImportBlock -Manifest $manifest;$command=Generate-CommandImportBlock -Manifest $manifest
            $patch=Replace-RegistryImportBlock -Path $paths -Block @($backend,$command) -Manifest $manifest -WorkspaceRoot $workspace -VerifiedCopy $copied -VerifiedExtraction $VerifiedExtraction -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90 -ParserTimeoutSeconds 30 -TotalTimeoutSeconds 180
            if ($patch.Status -cne 'PASS' -or !$patch.OriginalUnchanged -or !$patch.OnlyImportBlocksChanged -or $patch.PartialOrUnknown) { throw 'MOD-09 fresh deterministic registry patch failed.' }
            $formatted=Format-GoSource -Path $paths -Manifest $manifest -PatchEvidence $patch -VerifiedCopy $copied -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -GoArchivePath $GoArchivePath -GoRoot $GoRoot -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90 -TotalTimeoutSeconds 270
            if ($formatted.Status -cne 'PASS' -or $formatted.Profile -cne $Profile -or $formatted.FormattedCount -ne 2 -or !$formatted.OriginalUnchanged -or !$formatted.ScopeUnchanged -or !$formatted.NoRegistryWrite) { throw 'MOD-09 fresh exact pinned formatter proof failed.' }
            $diff=Get-SourceDiff -Original $original -Modified $work -Manifest $manifest -WorkspaceRoot $workspace -VerifiedCopy $copied -PatchEvidence $patch -FormatEvidence $formatted -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 120 -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90
            if ($diff.Status -cne 'PASS' -or $diff.FormatEvidenceMode -cne 'DirectSuccessfulReceipt' -or !$diff.SourceScopeRechecked) { throw 'MOD-09 fresh exact diff failed.' }
            $allowed=Test-AllowedChangedPaths -Diff $diff -Manifest $manifest
            if ($allowed.Status -cne 'PASS' -or !$allowed.Valid -or $allowed.ChangedCount -ne 2 -or $allowed.AddedLines -ne 0) { throw 'MOD-09 allowed registry-only scope failed.' }
            $protectedCount=$null
            if ($Profile -ceq 'core') {
                $coreProof=Test-CoreSourceUnchanged -WorkspaceRoot $workspace -Manifest $manifest -VerifiedCopy $copied -Diff $diff -AllowedEvidence $allowed -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 120 -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 90
                if ($coreProof.Status -cne 'PASS' -or !$coreProof.Valid -or !$coreProof.CoreSourceUnchanged -or !$coreProof.OriginalUnchanged -or $coreProof.ProtectedCount -ne 11 -or
                    $coreProof.DiffSha256 -cne $r.PriorCoreProof.DiffSHA256 -or $coreProof.WorkContentHash -cne $r.PriorCoreProof.WorkContentHash) { throw 'MOD-09 fresh Core protected scope failed.' }
                $protectedCount=$coreProof.ProtectedCount
            } else {
                # Plus is independently fresh verified scope, not claimed as
                # the earlier Core-only PATCH-12 actual receipt.
                $scope=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName plus -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $copied -IncludeRelativeChanges -VerificationTimeoutSeconds 15 -HelperTimeoutSeconds 100
                Assert-Patch12Scope -Scope $scope -Copy $copied -Allowed $allowed
            }
            $r.PatchProof=[ordered]@{Mode=if ($Profile -ceq 'core') {'FreshCorePATCH12'} else {'FreshPlusIndependentSignedScope'};ManifestSHA256=(Get-Build05FileHash -Path $manifestPath);DiffSHA256=$allowed.DiffSha256;WorkContentHash=$allowed.WorkContentHash;ChangedPaths=$allowed.ChangedPaths;OriginalUnchanged=$true;OnlyRegistryChanges=$true;FreshFormatterCount=$formatted.FormattedCount;ProtectedCount=$protectedCount;RegistryChecks=@($formatted.Files | ForEach-Object {[ordered]@{RelativePath=$_.RelativePath;InputSHA256=$_.InputSHA256;OutputSHA256=$_.OutputSHA256;ByteIdentical=$_.ByteIdentical;AstUnchanged=$_.AstUnchanged}})}
        }
        $r.Stage='vendor-materialization'
        if (!(Test-PathWithinWorkspace -Path $work -WorkspaceRoot $workspace)) { throw 'MOD-09 work path invalid.' }
        $vendorRoot=Join-Path $work 'vendor'
        if (Test-Path -LiteralPath $vendorRoot) { throw 'MOD-09 refuses vendor overlay.' }
        [void][IO.Directory]::CreateDirectory($vendorRoot)
        $vendorExtraction=Invoke-Build05Extractor -GoExe $tools.GoExe -Archive $vendorInfo.Path -Destination $vendorRoot -Prefix 'vendor' -Private $private
        if ($vendorExtraction.Prefix -cne 'vendor' -or $vendorExtraction.Files -ne $priorVendor.vendorFiles -or $vendorExtraction.Directories -ne $priorVendor.vendorDirectories -or $vendorExtraction.Bytes -ne $priorVendor.vendorBytes) { throw 'MOD-09 exact vendor materialization mismatch.' }
        $r.VendorFiles=$vendorExtraction.Files;$r.VendorDirectories=$vendorExtraction.Directories;$r.VendorBytes=$vendorExtraction.Bytes
        $r.GoModSHA256=Get-Build05FileHash -Path (Join-Path $work 'go.mod')
        if ($r.GoModSHA256 -cne $priorVendor.authenticatedGoModDigest) { throw 'MOD-09 go.mod differs from authenticated metadata.' }
        $catalog=Test-Build03VendorConsistency -Source $work -WorkspaceRoot $workspace -TimeoutSeconds 90
        if (!$catalog.MetadataConsistent -or $catalog.GoVersion -cne $lock.toolchain.requiredGoVersion -or $catalog.RequiredModules -ne $priorVendor.requiredModules -or $catalog.VendorModules -ne $priorVendor.vendorModules -or $catalog.VendorPackages -ne $priorVendor.vendorPackages) { throw 'MOD-09 freshly materialized vendor catalog mismatch.' }
        $r.RequiredModules=$catalog.RequiredModules;$r.VendorModules=$catalog.VendorModules;$r.VendorPackages=$catalog.VendorPackages
        $r.SourceBefore=Get-Build05TreeDigest -Root $work
        $r.Stage='go-list'
        # Same ZIP/executable held read-only by the accepted toolchain guard;
        # rerun actual version selection immediately before dependency listing.
        $probe=Test-PinnedToolchain -RequiredVersion $lock.toolchain.requiredGoVersion -PinnedVersion $lock.toolchain.goVersion -TimeoutSeconds 8
        if ($probe.Status -cne 'PASS' -or $probe.Executable -cne $tools.GoExe -or $probe.ActualVersion -cne $tools.Version -or $probe.Platform -cne $Target -or $probe.ProbeToolchain -cne 'local') { throw 'MOD-09 exact selected Go changed.' }
        $r.Arguments=$vector;$r.ListAttempted=$true
        $observed=Invoke-Build05BoundedChild -Exe $tools.GoExe -Arguments $vector -WorkingDirectory $work -Settings $private.Settings -TimeoutSeconds 300 -MaxOutputBytes 1048576
        $r.ListInvoked=$true;$r.ListExitCode=$observed.ExitCode;$r.ListStdoutBytes=$observed.StdOutBytes;$r.ListStderrBytes=$observed.StdErrBytes;$r.ElapsedMilliseconds=$observed.ElapsedMilliseconds;$r.ChildSettings=$observed.ObservedEnvironment
        if ($observed.ExitCode -ne 0 -or $observed.StdErrBytes -ne 0) { throw 'MOD-09 go list failed; no partial list accepted.' }
        $packages=ConvertTo-Mod09PackageList -Text $observed.StdOut
        Assert-Mod09ProfilePackages -Packages $packages -Profile $Profile -Manifest $manifest
        $r.Stage='unchanged'
        $r.SourceAfter=Get-Build05TreeDigest -Root $work
        if ($r.SourceBefore.Sha256 -cne $r.SourceAfter.Sha256 -or $r.SourceBefore.Files -ne $r.SourceAfter.Files -or $r.SourceBefore.Directories -ne $r.SourceAfter.Directories -or $r.SourceBefore.Bytes -ne $r.SourceAfter.Bytes -or
            (Get-Build05FileHash -Path $sourceInfo.Path) -cne $lock.sha256 -or (Get-Build05FileHash -Path $vendorInfo.Path) -cne $priorVendor.vendorDigest) { throw 'MOD-09 source/vendor changed during metadata-only operation.' }
        $r.ArchivesUnchanged=$true
        $r.Stage='report'
        $r.Report=Write-Mod09PackageList -WorkspaceRoot $workspace -Profile $Profile -Packages $packages
        $r.Dependencies=$packages;$r.Stage='complete';$r.Status='PASS'
    } catch { $r.Reason='Pinned dependency inventory blocked at '+$r.Stage+' ('+$_.Exception.GetType().Name+'). No partial list acceptance.' }
    finally {
        if ($null -ne $sourceGuard) {$sourceGuard.Dispose()}
        if ($null -ne $vendorGuard) {$vendorGuard.Dispose()}
        Close-Patch09Toolchain -Tools $tools
    }
    return [pscustomobject]$r
}
