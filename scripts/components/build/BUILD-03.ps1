#requires -Version 7.2
# Check actual pinned dependency metadata without Go dependency resolution or build.
# https://go.dev/ref/mod#vendoring
# Official vendor archive is accepted only via fresh SRC07 signed checksum and
# accepted SRC08 bounded extraction in an owned, disposable validation copy.
# Load trusted env/fetch/build facades first. No auto download/install/build/run.
function Read-Build03BoundedText {
    param([string]$Path,[string]$WorkspaceRoot,[int]$LimitBytes)
    if (-not (Test-PathWithinWorkspace -Path $Path -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe dependency metadata path.' }
    $item=Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or $item.Length -gt $LimitBytes -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Missing or oversized dependency metadata.'
    }
    $reader=[IO.BinaryReader]::new([IO.File]::OpenRead($item.FullName))
    try { $bytes=$reader.ReadBytes($LimitBytes+1) } finally { $reader.Dispose() }
    if ($bytes.Length -gt $LimitBytes) { throw 'Dependency metadata byte cap exceeded.' }
    return [Text.UTF8Encoding]::new($false,$true).GetString($bytes)
}
function Test-Build03ModulePath {
    param([object]$Value)
    if ($Value -isnot [string] -or $Value.Length -gt 512 -or $Value -cnotmatch '\A[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)*\z') { return $false }
    if (-not $Value.Split('/')[0].Contains('.')) { return $false }
    foreach ($segment in $Value.Split('/')) {
        if ($segment -cin @('.','..') -or $segment.EndsWith('.') -or $segment -match '^(CON|PRN|AUX|NUL|CONIN|CONOUT|COM[1-9]|LPT[1-9])(\.|$)') { return $false }
    }
    return $true
}
function Test-Build03ModuleVersion {
    param([object]$Value)
    return ($Value -is [string] -and $Value.Length -le 128 -and $Value -cmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)(?:-[A-Za-z0-9.-]+)?(?:\+[A-Za-z0-9.-]+)?\z')
}
function Get-Build03Requirements {
    param([string]$Text)
    # Accepted SRC09 validates exact main module and required Go directive.
    $moduleInfo=Read-Src09GoMod -Text $Text
    $requirements=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $caseKeys=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $block=''
    foreach ($line in ($Text -split '\r?\n')) {
        $trimmed=$line.Trim()
        if ($trimmed -eq '' -or $trimmed.StartsWith('//')) { continue }
        $trimmed=($trimmed -replace '\s+//.*\z','').Trim()
        if ($trimmed -ceq ')') {
            if ($block -ceq '') { throw 'Unexpected go.mod block end.' }
            $block=''
            continue
        }
        if ($block -ceq 'godebug') {
            if ($trimmed -cnotmatch '\A[A-Za-z0-9_]+=[A-Za-z0-9_.-]+\z') { throw 'Unexpected godebug directive.' }
            continue
        }
        if ($block -ceq '') {
            if ($trimmed -cmatch '\A(?:module|go|toolchain)\s+[^()\s]+\z') { continue }
            if ($trimmed -cmatch '\Agodebug\s*\(\z') { $block='godebug'; continue }
            if ($trimmed -cmatch '\Arequire\s*\(\z') { $block='require'; continue }
            if ($trimmed -cnotmatch '\Arequire\s+(.+)\z') { throw 'Unsupported go.mod directive; review changed module graph.' }
            $trimmed=$Matches[1]
        }
        if ($trimmed -cnotmatch '\A(\S+)\s+(\S+)\z') { throw 'Invalid required module entry.' }
        $dependency=$Matches[1];$versionValue=$Matches[2]
        if (-not (Test-Build03ModulePath -Value $dependency) -or -not (Test-Build03ModuleVersion -Value $versionValue) -or
            -not $caseKeys.Add($dependency) -or $requirements.Count -ge 2048) { throw 'Invalid or duplicate required module.' }
        $requirements.Add($dependency,$versionValue)
    }
    if ($block -cne '' -or $requirements.Count -eq 0) { throw 'Incomplete Go requirement list.' }
    [pscustomobject]@{Module=$moduleInfo.Module; GoVersion=$moduleInfo.RequiredGoVersion; Requirements=$requirements}
}
function Get-Build03VendorCatalog {
    param([string]$Text)
    $modules=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $moduleKeys=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $packageKeys=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $packages=[Collections.Generic.List[string]]::new()
    $current=$null; $lineCount=0
    foreach ($line in ($Text -split '\r?\n')) {
        $lineCount++
        if ($lineCount -gt 30000) { throw 'Vendor manifest line limit exceeded.' }
        $trimmed=$line.Trim()
        if ($trimmed -ceq '') { continue }
        if ($trimmed -cmatch '\A# (\S+) (\S+)\z') {
            $name=$Matches[1];$versionValue=$Matches[2]
            if (-not (Test-Build03ModulePath -Value $name) -or -not (Test-Build03ModuleVersion -Value $versionValue) -or
                -not $moduleKeys.Add($name) -or $modules.Count -ge 2048) { throw 'Invalid or duplicate vendored module.' }
            $current=[pscustomobject]@{Module=$name;Version=$versionValue;Explicit=$false;HasAnnotation=$false}
            $modules.Add($name,$current)
            continue
        }
        if ($trimmed.StartsWith('## ')) {
            if ($null -eq $current -or $current.HasAnnotation -or $trimmed -cnotmatch '\A## (?:explicit(?:; go [0-9]+\.[0-9]+(?:\.[0-9]+)?)?|go [0-9]+\.[0-9]+(?:\.[0-9]+)?)\z') {
                throw 'Unsupported vendor module annotation.'
            }
            $current.HasAnnotation=$true
            $current.Explicit=$trimmed.StartsWith('## explicit',[StringComparison]::Ordinal)
            continue
        }
        if ($null -eq $current -or -not (Test-Build03ModulePath -Value $trimmed) -or
            ($trimmed -cne $current.Module -and -not $trimmed.StartsWith($current.Module+'/',[StringComparison]::Ordinal)) -or
            -not $packageKeys.Add($trimmed) -or $packages.Count -ge 20000) { throw 'Invalid, duplicate or misplaced vendored package.' }
        $packages.Add($trimmed)
    }
    if ($modules.Count -eq 0 -or $packages.Count -eq 0) { throw 'Vendor catalog is empty.' }
    [pscustomobject]@{Modules=$modules;Packages=$packages.ToArray()}
}
function Test-Build03VendorConsistency {
    param([string]$Source,[string]$WorkspaceRoot,[ValidateRange(5,90)][int]$TimeoutSeconds=45)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $module=Get-Build03Requirements -Text (Read-Build03BoundedText -Path (Join-Path $Source 'go.mod') -WorkspaceRoot $WorkspaceRoot -LimitBytes 262144)
    $vendorRoot=Join-Path $Source 'vendor'
    if (-not (Test-PathWithinWorkspace -Path $vendorRoot -WorkspaceRoot $WorkspaceRoot) -or -not [IO.Directory]::Exists($vendorRoot)) { throw 'Vendor directory unavailable.' }
    $catalog=Get-Build03VendorCatalog -Text (Read-Build03BoundedText -Path (Join-Path $vendorRoot 'modules.txt') -WorkspaceRoot $WorkspaceRoot -LimitBytes 4194304)
    foreach ($name in $module.Requirements.Keys) {
        if (-not $catalog.Modules.ContainsKey($name) -or -not $catalog.Modules[$name].Explicit -or
            $catalog.Modules[$name].Version -cne $module.Requirements[$name]) { throw 'Required module missing or wrong vendor version/explicit marker.' }
    }
    foreach ($name in $catalog.Modules.Keys) {
        if ($catalog.Modules[$name].Explicit -and -not $module.Requirements.ContainsKey($name)) { throw 'Unexpected explicitly vendored module.' }
    }
    $entryCount=0
    foreach ($packageName in $catalog.Packages) {
        if ($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Vendor consistency scan timed out.' }
        $dir=Join-Path $vendorRoot $packageName
        if (-not (Test-PathWithinWorkspace -Path $dir -WorkspaceRoot $vendorRoot) -or -not [IO.Directory]::Exists($dir)) { throw 'Listed vendor package directory missing or unsafe.' }
        $found=$false
        foreach ($file in [IO.Directory]::EnumerateFiles($dir,'*.go',[IO.SearchOption]::TopDirectoryOnly)) {
            $entryCount++
            if ($entryCount -gt 100000 -or $clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Vendor package file scan bound exceeded.' }
            $attr=[IO.File]::GetAttributes($file)
            if (($attr -band [IO.FileAttributes]::ReparsePoint) -or [IO.Path]::GetDirectoryName($file) -cne [IO.Path]::GetFullPath($dir)) {
                throw 'Unsafe vendored Go file.'
            }
            if ($file.EndsWith('.go',[StringComparison]::Ordinal) -and -not $file.EndsWith('_test.go',[StringComparison]::Ordinal)) { $found=$true }
        }
        if (-not $found) { throw 'Listed vendor package has no ordinary Go source.' }
    }
    [pscustomobject]@{
        Module=$module.Module; GoVersion=$module.GoVersion; RequiredModules=$module.Requirements.Count
        VendorModules=$catalog.Modules.Count; VendorPackages=$catalog.Packages.Count; ScannedGoFiles=$entryCount
        MetadataConsistent=$true
    }
}
function Get-Build03VerifiedGoModDigest {
    # The second path is freshly extracted from the signed ordinary source,
    # not copied from the caller. Its content alone drives module validation.
    param([string]$CallerGoMod,[string]$AuthenticatedGoMod,[string]$WorkspaceRoot)
    $null=Read-Build03BoundedText -Path $CallerGoMod -WorkspaceRoot $WorkspaceRoot -LimitBytes 262144
    $null=Read-Build03BoundedText -Path $AuthenticatedGoMod -WorkspaceRoot $WorkspaceRoot -LimitBytes 262144
    $authenticatedDigest=Get-Sha256 -Path $AuthenticatedGoMod
    if ((Get-Sha256 -Path $CallerGoMod) -cne $authenticatedDigest) {
        throw 'Caller go.mod differs from freshly authenticated source archive.'
    }
    return $authenticatedDigest
}
function Test-VendorDirectory {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory,Position=0)][string]$Source,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][object]$VerifiedExtraction,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [string]$VendorArchivePath,
        [ValidateRange(5,20)][int]$VerificationTimeoutSeconds=10,
        [ValidateRange(10,100)][int]$ExtractionTimeoutSeconds=45,
        [ValidateRange(5,90)][int]$ScanTimeoutSeconds=45
    )
    $r=[ordered]@{Id='BUILD-03';Status='BLOCKED';Version=$null;SourceDigest=$null;SourceSigner=$null;AuthenticatedGoModDigest=$null;VendorAsset=$null;VendorDigest=$null;VendorSigner=$null
        VendorFiles=$null;VendorDirectories=$null;VendorBytes=$null;RequiredModules=$null;VendorModules=$null;VendorPackages=$null
        GoVersion=$null;MetadataConsistent=$false;BuildExecuted=$false;Stage='source-receipt';Reason=$null}
    $owned=$false;$tempRoot=$null;$token=$null;$work=$null;$sourceLock=$null;$vendorLock=$null
    try {
        if (-not $IsWindows -or $VerifiedExtraction -isnot [pscustomobject]) { throw 'Verified Windows extraction required.' }
        foreach ($key in @('Id','Status','Stage','Diagnostic','Reason','Version','Archive','Destination','AuthenticatedDigest','Files','Directories','Bytes')) {
            if (@($VerifiedExtraction.PSObject.Properties.Name) -cnotcontains $key) { throw 'Incomplete source receipt.' }
        }
        if ($VerifiedExtraction.Id -cne 'SRC-08' -or $VerifiedExtraction.Status -cne 'PASS' -or $VerifiedExtraction.Stage -cne 'complete' -or
            $null -ne $VerifiedExtraction.Diagnostic -or $null -ne $VerifiedExtraction.Reason -or
            $VerifiedExtraction.Version -isnot [string] -or $VerifiedExtraction.Version -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z' -or
            $VerifiedExtraction.Archive -cne ('rclone-'+$VerifiedExtraction.Version+'.tar.gz') -or
            $VerifiedExtraction.AuthenticatedDigest -isnot [string] -or $VerifiedExtraction.AuthenticatedDigest -cnotmatch '\A[0-9a-fA-F]{64}\z') { throw 'Source extraction is not authenticated and complete.' }
        foreach ($key in @('Files','Directories','Bytes')) {
            $value=$VerifiedExtraction.$key
            if (($value -isnot [int] -and $value -isnot [long]) -or $value -lt 1) { throw 'Invalid extraction counts.' }
        }
        if ($VerifiedExtraction.Files -gt 50000 -or $VerifiedExtraction.Bytes -gt 512MB) { throw 'Extraction bounds exceeded.' }
        $r.Version=$VerifiedExtraction.Version
        $r.SourceDigest=$VerifiedExtraction.AuthenticatedDigest.ToLowerInvariant()
        $r.VendorAsset="rclone-$($r.Version)-vendor.tar.gz"
        $r.Stage='isolation'
        $canonical=$null;$isolationStatus=$null
        if (-not (Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) -or $canonical -cne $WorkspaceRoot -or $isolationStatus -cne 'Isolated') { throw 'Workspace isolation unavailable.' }
        $expected=[IO.Path]::Combine($canonical,'upstream',$r.Version)
        if ($VerifiedExtraction.Destination -cne $expected -or $Source -cne $expected -or -not (Test-PathWithinWorkspace -Path $Source -WorkspaceRoot $canonical)) { throw 'Source destination not exact.' }
        $r.Stage='source-archive'
        $sourceArchive=[IO.Path]::Combine($canonical,'upstream','downloads',$VerifiedExtraction.Archive)
        $sourceInfo=Get-Src07CheckedArchive -Path $sourceArchive
        $sourceLock=[IO.File]::Open($sourceInfo.Path,'Open','Read','Read')
        if ($sourceLock.Length -ne $sourceInfo.Length -or (Get-Sha256 -Path $sourceArchive) -cne $r.SourceDigest) { throw 'Signed source archive changed.' }
        # Caller source is mutable: only use its vendor presence for a
        # conservative early BLOCKED result; never trust it as provenance.
        $sourceVendor=Join-Path $Source 'vendor'
        $insideSource=$true
        try {
            $attrs=[IO.File]::GetAttributes($sourceVendor)
            if (-not ($attrs -band [IO.FileAttributes]::Directory) -or ($attrs -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected vendor entry.' }
        } catch [IO.FileNotFoundException] { $insideSource=$false } catch [IO.DirectoryNotFoundException] { $insideSource=$false }
        if (-not $insideSource) {
            if ([string]::IsNullOrWhiteSpace($VendorArchivePath)) {
                $r.Stage='vendor-required';$r.Reason='Official vendor archive is required; no dependency download was attempted.';return [pscustomobject]$r
            }
            $r.Stage='vendor-proof'
            $vendorExpected=[IO.Path]::Combine($canonical,'upstream','downloads',$r.VendorAsset)
            if ($VendorArchivePath -cne $vendorExpected) { throw 'Only the exact official vendor asset path is permitted.' }
            $vendorInfo=Get-Src07CheckedArchive -Path $VendorArchivePath
            $vendorLock=[IO.File]::Open($vendorInfo.Path,'Open','Read','Read')
            if ($vendorLock.Length -ne $vendorInfo.Length) { throw 'Vendor archive changed.' }
            $proof=Verify-SourceArchive -Path $VendorArchivePath -TimeoutSeconds $VerificationTimeoutSeconds
            if ($proof.Id -cne 'SRC-07' -or $proof.Status -cne 'PASS' -or $proof.HashVerified -ne $true -or $proof.Version -cne $r.Version -or
                $proof.Artifact -cne $r.VendorAsset -or $proof.Bytes -ne $vendorLock.Length -or $proof.ExpectedHash -cnotmatch '\A[0-9a-fA-F]{64}\z') { throw 'Fresh signed vendor checksum unavailable.' }
            $r.VendorDigest=$proof.ExpectedHash.ToLowerInvariant()
            $r.VendorSigner=$proof.PrimaryFingerprint
        } elseif (-not [string]::IsNullOrWhiteSpace($VendorArchivePath)) { throw 'Refuse to overlay vendor on an archive that may already contain it.' }

        # A receipt and a matching local archive hash are not enough to trust
        # arbitrary caller go.mod bytes. Verify the official signed ordinary
        # archive again, under the same shared read lock, before extracting.
        $r.Stage='source-proof'
        $sourceProof=Verify-SourceArchive -Path $sourceArchive -Hash $r.SourceDigest -TimeoutSeconds $VerificationTimeoutSeconds
        if ($sourceProof.Id -cne 'SRC-07' -or $sourceProof.Status -cne 'PASS' -or $sourceProof.HashVerified -ne $true -or
            $sourceProof.Version -cne $r.Version -or $sourceProof.Artifact -cne $VerifiedExtraction.Archive -or
            $sourceProof.Bytes -ne $sourceLock.Length -or $sourceProof.ExpectedHash -cne $r.SourceDigest) { throw 'Fresh signed ordinary checksum unavailable.' }
        $r.SourceSigner=$sourceProof.PrimaryFingerprint
        # The accepted SRC08 extractor strips one exact top-level prefix,
        # validates tar paths/links/collisions/bounds, and executes no input.
        # Reuse its owner-checked stage and cleanup functions under the verified
        # work directory, never under immutable upstream.
        $r.Stage='owned-copy'
        $work=Join-Path $canonical 'work'
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($work))
        $token=[Guid]::NewGuid().ToString('N')
        $tempRoot=Join-Path $work ".expand-$token.partial"
        if ([IO.Directory]::Exists($tempRoot) -or [IO.File]::Exists($tempRoot)) { throw 'Validation stage already exists.' }
        [void][IO.Directory]::CreateDirectory($tempRoot)
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($tempRoot))
        $marker=Join-Path $tempRoot '.ggdp-owner'
        $stream=[IO.File]::Open($marker,'CreateNew','Write','None')
        try {
            $bytes=[Text.Encoding]::ASCII.GetBytes('GGDrivePartition isolated extraction '+$token)
            $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)
        } finally { $stream.Dispose() }
        $owned=$true
        Assert-Src08OwnStage -StageRoot $tempRoot -StageToken $token -Upstream $work
        $copy=Join-Path $tempRoot 'source'
        [void][IO.Directory]::CreateDirectory($copy)
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($copy))
        # Materialize the complete authenticated ordinary source into the
        # private validation stage; never take dependency metadata from the
        # mutable extracted caller tree. The accepted extractor reads data only.
        $r.Stage='ordinary-copy'
        $ordinary=Invoke-Src08Extractor -Archive $sourceArchive -Stage $copy -Prefix ('rclone-'+$r.Version) -TimeoutSeconds $ExtractionTimeoutSeconds
        if ($ordinary.Prefix -cne ('rclone-'+$r.Version) -or $ordinary.Files -ne $VerifiedExtraction.Files -or
            $ordinary.Directories -ne $VerifiedExtraction.Directories -or $ordinary.Bytes -ne $VerifiedExtraction.Bytes) { throw 'Source copy receipt mismatch.' }
        $r.Stage='go-mod-proof'
        $r.AuthenticatedGoModDigest=Get-Build03VerifiedGoModDigest -CallerGoMod (Join-Path $Source 'go.mod') -AuthenticatedGoMod (Join-Path $copy 'go.mod') -WorkspaceRoot $canonical
        $vendorStage=Join-Path $copy 'vendor'
        $signedVendorPresent=[IO.Directory]::Exists($vendorStage)
        if ($insideSource) {
            if (-not $signedVendorPresent) { throw 'Caller vendor was not present in the signed ordinary archive.' }
            $r.VendorAsset=$VerifiedExtraction.Archive;$r.VendorDigest=$r.SourceDigest;$r.VendorSigner=$r.SourceSigner
        } else {
            if ($signedVendorPresent -or [IO.File]::Exists($vendorStage)) { throw 'Refuse to overlay authenticated ordinary archive vendor content.' }
            [void][IO.Directory]::CreateDirectory($vendorStage)
            Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($vendorStage))
            $r.Stage='vendor-extraction'
            $extracted=Invoke-Src08Extractor -Archive $VendorArchivePath -Stage $vendorStage -Prefix 'vendor' -TimeoutSeconds $ExtractionTimeoutSeconds
            if ($extracted.Prefix -cne 'vendor' -or $extracted.Files -lt 1 -or $extracted.Directories -lt 1 -or
                $extracted.Bytes -lt 1 -or $extracted.Files -gt 50000 -or $extracted.Bytes -gt 512MB) { throw 'Unexpected vendor extraction report.' }
            $r.VendorFiles=$extracted.Files;$r.VendorDirectories=$extracted.Directories;$r.VendorBytes=$extracted.Bytes
        }
        if ((Get-Sha256 -Path (Join-Path $copy 'go.mod')) -cne $r.AuthenticatedGoModDigest) { throw 'Authenticated module metadata changed.' }
        $r.Stage='vendor-consistency'
        $catalog=Test-Build03VendorConsistency -Source $copy -WorkspaceRoot $canonical -TimeoutSeconds $ScanTimeoutSeconds
        $r.GoVersion=$catalog.GoVersion;$r.RequiredModules=$catalog.RequiredModules;$r.VendorModules=$catalog.VendorModules;$r.VendorPackages=$catalog.VendorPackages
        $r.MetadataConsistent=$catalog.MetadataConsistent
        $r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Status='BLOCKED';$r.Reason='Vendor provenance, safe materialization, or module/package consistency not confirmed; no build permitted.'
        if ($r.Stage -cin @('vendor-extraction','ordinary-copy')) {
            $diagnostic=[regex]::Match($_.Exception.Message,'\ASRC08_EXTRACTOR_CODE:([a-z0-9-]{1,80})\z')
            if ($diagnostic.Success) { $r.Reason='Signed archive extraction blocked: '+$diagnostic.Groups[1].Value }
        }
    } finally {
        if ($null -ne $sourceLock) { $sourceLock.Dispose() }
        if ($null -ne $vendorLock) { $vendorLock.Dispose() }
        if ($owned) {
            try { Remove-Src08OwnStage -StageRoot $tempRoot -StageToken $token -Upstream $work }
            catch { $r.Status='BLOCKED';$r.Stage='owned-copy-cleanup';$r.Reason='Owned validation copy cleanup not confirmed; review lab.' }
        }
    }
    return [pscustomobject]$r
}
