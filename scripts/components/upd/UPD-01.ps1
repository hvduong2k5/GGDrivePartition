#requires -Version 7.2
# Read-only current version identification for an explicitly authorized,
# marked private workspace. Never scan PATH, installed programs, user config,
# registry, account, cache or real machine installations. No EXE execution.
# Actual accepted version-only evidence is bound to exact executable bytes.
# https://github.com/rclone/rclone/releases
. (Join-Path $PSScriptRoot '../build/BUILD-01.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-02.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-10.ps1')
. (Join-Path $PSScriptRoot '../patch/PATCH-11.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-08.ps1')
. (Join-Path $PSScriptRoot '../build/BUILD-14.ps1')
$script:Upd01RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Upd01Pins {
    return [ordered]@{
        'reports/build/BUILD-14.json' = @{Blob='5182025a926665bb4f2e19120a73edf14f7b7aa6';SHA256='36cbc67f3af16e04a2bcd697d0453bc3d91207b28d9c052a0ecd937b572b3496';Bytes=10490;Newlines=206}
        'scripts/components/build/BUILD-14.ps1' = @{Blob='34388d2b0295b24c55fd37fae0b1d7a25f012c8c';SHA256='295ea80e7103b69010c5e71b13d664bfdf914e2017e5be674828b37fb16c1147';Bytes=19377;Newlines=265}
        'tests/unit/BUILD-14.Tests.ps1' = @{Blob='0de2b70a4098a1b41ac60e6c7254703165286ff6';SHA256='575ceae851f92b4ace896584ad3050f8849145521ef5cea7bbe6e4ecf183a3b5';Bytes=10644;Newlines=153}
        'dist/BUILD-MANIFEST.json' = @{Blob='f882e121b24aac55d383a33e5586a6ad63389316';SHA256='327b40c7587b5171aad8994b7c8014f5533f6eda4f82ac78607ad0173781d123';Bytes=9468;Newlines=256}
        'reports/build/BUILD-13.json' = @{Blob='b10743282e4ed33e6872f1fcb3ffc213efd7556e';SHA256='57b26df50779298f0a3a088c28b9d25d7de07c9ca63e7d2ffa3ad3c695bab911';Bytes=16146;Newlines=337}
        'scripts/components/build/BUILD-13.ps1' = @{Blob='7291cd733f6f85df0a0e26e96888f7fa82b6f5db';SHA256='c8f20f47a7198ae7c894dd088219823603f5f0a6958a89aefabb65d36280a846';Bytes=41888;Newlines=404}
        'tests/unit/BUILD-13.Tests.ps1' = @{Blob='1a2b58f91d470e6469492ab17671458097a8d1ba';SHA256='29f0fc65b9c312e618528294d1e3ec2001bdd6b37155170ef4438abdb451b392';Bytes=14184;Newlines=143}
    }
}
function Read-Upd01PinnedFile {
    param([string]$RelativePath)
    $pins=Get-Upd01Pins
    $known=@($pins.Keys | Where-Object {[string]::Equals($_,$RelativePath,[StringComparison]::Ordinal)})
    if ($known.Count -ne 1) { throw 'Unreviewed version evidence path.' }
    $pin=$pins[$known[0]]
    $root=Resolve-Build01Root -Root $script:Upd01RepoRoot
    $parts=$RelativePath.Split('/');$path=$root
    for ($i=0;$i -lt $parts.Count;$i++) {
        $path=Resolve-Patch02ExactChild -Parent $path -Name $parts[$i] -Directory ($i -lt $parts.Count-1)
    }
    if (-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $root)) { throw 'Unsafe tracked version evidence path.' }
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($path,65536,5000)
    $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.Newlines -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.SHA256 -Kind $RelativePath
    return [pscustomobject]@{RelativePath=$RelativePath;GitBlob=$pin.Blob;SHA256=$pin.SHA256;Bytes=$pin.Bytes
        CheckoutMode=if ($raw.Length -eq $pin.Bytes) {'ExactLF'} else {'FullCRLFCheckoutCanonicalized'}
        Text=[Text.UTF8Encoding]::new($false,$true).GetString($canonical)}
}
function ConvertFrom-Upd01VersionLine {
    # Only reviewed stock/Core/Plus suffixes. Parse upstream stable version
    # separately; refuse leading-zero aliases, prerelease/devel, extra
    # output, control characters, NUL, appended shell syntax or whitespace.
    param([AllowNull()][object]$VersionLine)
    if ($VersionLine -isnot [string] -or $VersionLine.Length -gt 80) { throw 'Malformed version line.' }
    $pattern='\Arclone (v(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8}))(-lite-core|-lite-plus)?\z'
    $match=[Text.RegularExpressions.Regex]::Match($VersionLine,$pattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant)
    if (-not $match.Success) { throw 'Only exact stable stock/Core/Plus version lines are supported.' }
    $tag=$match.Groups[1].Value;$suffix=$match.Groups[2].Value
    $profileValue=if ([string]::Equals($suffix,'-lite-core',[StringComparison]::Ordinal)) {'core'}
        elseif ([string]::Equals($suffix,'-lite-plus',[StringComparison]::Ordinal)) {'plus'} else {'stock'}
    return [pscustomobject]@{VersionLine=$VersionLine;UpstreamVersion=$tag;CustomSuffix=$suffix;Profile=$profileValue;FullVersion=($tag+$suffix)}
}
function Get-Upd01ProfileName {
    param([Alias('Profile')][AllowNull()][object]$ProfileName)
    foreach ($name in @('stock','core','plus')) { if (Test-Patch11ExactString -Actual $ProfileName -Expected $name) { return $name } }
    throw 'Explicit exact stock/core/plus profile required.'
}
function Assert-Upd01ExactFields {
    param([object]$Record,[Collections.IDictionary]$Expected)
    foreach ($fieldName in $Expected.Keys) {
        $wanted=$Expected[$fieldName];$observed=$Record.$fieldName
        if ($wanted -is [string]) {
            if (-not (Test-Patch11ExactString -Actual $observed -Expected $wanted)) { throw 'Version evidence identity mismatch.' }
        } elseif ($wanted -is [bool]) {
            if ($observed -isnot [bool] -or $observed -ne $wanted) { throw 'Version evidence flag mismatch.' }
        } elseif (($observed -isnot [int] -and $observed -isnot [long]) -or $observed -ne $wanted) { throw 'Version evidence count mismatch.' }
    }
}
function Assert-Upd01ReportBlobs {
    param([object]$Report,[string[]]$Paths)
    $pins=Get-Upd01Pins
    foreach ($path in $Paths) {
        $found=@($Report.tested_blob_shas.PSObject.Properties | Where-Object {[string]::Equals($_.Name,$path,[StringComparison]::Ordinal)})
        if ($found.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $found[0].Value -Expected $pins[$path].Blob)) { throw 'Accepted version/manifest source-test blob mismatch.' }
    }
}
function Get-Upd01AcceptedVersionCatalog {
    # Historical actual version-only observations, not a current installation
    # discovery. Exact actual #94 and #93 manifest provenance required.
    $pins=Get-Upd01Pins;$files=[ordered]@{}
    foreach ($path in $pins.Keys) { $files[$path]=Read-Upd01PinnedFile -RelativePath $path }
    $versionReport=ConvertFrom-Json -InputObject $files['reports/build/BUILD-14.json'].Text -Depth 40 -ErrorAction Stop
    $manifestReport=ConvertFrom-Json -InputObject $files['reports/build/BUILD-13.json'].Text -Depth 40 -ErrorAction Stop
    $manifest=ConvertFrom-Json -InputObject $files['dist/BUILD-MANIFEST.json'].Text -Depth 40 -ErrorAction Stop
    Assert-Upd01ExactFields -Record $versionReport -Expected ([ordered]@{id='BUILD-14';issue=94;status='PASS';tested_head='66748faf8423729339d546980d3e4687703f84fe'})
    Assert-Upd01ExactFields -Record $versionReport.manualLab -Expected ([ordered]@{run_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52813905748';job_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52813905748/job/163482349649'})
    Assert-Upd01ReportBlobs -Report $versionReport -Paths @('scripts/components/build/BUILD-14.ps1','tests/unit/BUILD-14.Tests.ps1')
    Assert-Upd01ExactFields -Record $versionReport.actualVerifiedMetadata -Expected ([ordered]@{Id='BUILD-14';Status='PASS';Task='094';Head=$versionReport.tested_head;RunId='52813905748';
        VersionOnly=$true;MountRuntimeVerified=$false;NoRemoteCommand=$true;NoInstall=$true;NoBuild=$true})
    Assert-Upd01ExactFields -Record $manifestReport -Expected ([ordered]@{id='BUILD-13';issue=93;status='PASS';tested_head='66748faf8423729339d546980d3e4687703f84fe'})
    Assert-Upd01ExactFields -Record $manifestReport.manualLab -Expected ([ordered]@{run_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52813816191';job_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52813816191/job/163482049159'})
    Assert-Upd01ReportBlobs -Report $manifestReport -Paths @('scripts/components/build/BUILD-13.ps1','tests/unit/BUILD-13.Tests.ps1')
    $manifestProof=$manifestReport.actualVerifiedMetadata
    Assert-Upd01ExactFields -Record $manifestProof -Expected ([ordered]@{Id='BUILD-13';Status='PASS';Stage='complete';ManifestGitBlob=$pins['dist/BUILD-MANIFEST.json'].Blob;
        FreshArtifactsVerified=$true;SchemaVerified=$true;NoExecutableRun=$true;NoBuild=$true;NoNetwork=$true;RuntimeVerified=$false})
    Assert-Upd01ExactFields -Record $manifestProof.Manifest -Expected ([ordered]@{RelativePath='dist/BUILD-MANIFEST.json';Bytes=$pins['dist/BUILD-MANIFEST.json'].Bytes;Sha256=$pins['dist/BUILD-MANIFEST.json'].SHA256})
    Assert-Upd01ExactFields -Record $manifest -Expected ([ordered]@{schemaVersion=1;target='windows/amd64';runtimeMountVerified=$false;binaryExecutedByManifest=$false})
    Assert-Upd01ExactFields -Record $manifest.source -Expected ([ordered]@{tag='v1.76.1';commit='90b51bb9bccc1df9ab0edb9524b30345315ab00b';archiveSha256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2'})
    if ($manifest.profiles.Count -ne 3 -or $versionReport.actualVerifiedMetadata.Results.Count -ne 3) { throw 'Exact three accepted profile observations required.' }
    $rows=[Collections.Generic.List[object]]::new()
    foreach ($name in @('stock','core','plus')) {
        $pin=Get-Build08ReviewedPin -Profile $name
        $observed=@($versionReport.actualVerifiedMetadata.Results | Where-Object {Test-Patch11ExactString -Actual $_.Profile -Expected $name})
        $man=@($manifest.profiles | Where-Object {Test-Patch11ExactString -Actual $_.profile -Expected $name})
        $manProof=@($manifestProof.Document.profiles | Where-Object {Test-Patch11ExactString -Actual $_.profile -Expected $name})
        if ($observed.Count -ne 1 -or $man.Count -ne 1 -or $manProof.Count -ne 1) { throw 'Missing or ambiguous accepted profile row.' }
        $v=$observed[0];$m=$man[0];$mp=$manProof[0]
        Assert-Upd01ExactFields -Record $v -Expected ([ordered]@{Id='BUILD-14';Status='PASS';Stage='complete';Profile=$name;Artifact=$pin.Artifact;ArtifactSha256=$pin.Sha256;ArtifactBytes=$pin.Bytes;
            BuildRunId=$pin.RunId;BuildTestedHead=$pin.TestedHead;BuildDispatchHead=$pin.DispatchHead;ArtifactId=$pin.ArtifactId;ArchiveSha256=$pin.ArchiveSha256
            InvocationAttempted=$true;ExecutionVerified=$true;VersionExitCode=0;BeforeSHA256=$pin.Sha256;AfterSHA256=$pin.Sha256;StdErrBytes=0;
            PrivateConfigUnchanged=$true;VerifiedInputUnchanged=$true;NoUserConfig=$true;NoRemoteCommand=$true;NoInstall=$true;NoBuild=$true;MountRuntimeVerified=$false;RuntimeVerified=$true})
        if ($null -ne $v.Reason) { throw 'Accepted version result includes failure.' }
        foreach ($row in @($m,$mp)) {
            Assert-Upd01ExactFields -Record $row -Expected ([ordered]@{profile=$name;artifact=$pin.Artifact;version=$pin.Version;bytes=$pin.Bytes;sha256=$pin.Sha256;format='PE32+';architecture='amd64'})
            Assert-Upd01ExactFields -Record $row.buildEvidence -Expected ([ordered]@{runId=$pin.RunId;testedHead=$pin.TestedHead;dispatchHead=$pin.DispatchHead;artifactId=$pin.ArtifactId})
        }
        $parsed=ConvertFrom-Upd01VersionLine -VersionLine $v.ObservedVersion.VersionLine
        $manifestVersion=ConvertFrom-Upd01VersionLine -VersionLine $m.version
        Assert-Upd01ExactFields -Record $parsed -Expected ([ordered]@{Profile=$name;UpstreamVersion=$manifest.source.tag;VersionLine=$pin.Version})
        Assert-Upd01ExactFields -Record $manifestVersion -Expected ([ordered]@{Profile=$name;UpstreamVersion=$parsed.UpstreamVersion;CustomSuffix=$parsed.CustomSuffix;VersionLine=$parsed.VersionLine})
        Assert-Upd01ExactFields -Record $v.ObservedVersion -Expected ([ordered]@{Tag=$parsed.UpstreamVersion;Suffix=$parsed.CustomSuffix;OS='windows';Architecture='amd64';GoVersion='go1.27.5';Linking='static'})
        if ($v.ObservedVersion.BuildTags.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $v.ObservedVersion.BuildTags[0] -Expected 'cmount')) { throw 'Actual version build tag differs.' }
        $rows.Add([pscustomobject]@{Profile=$name;Artifact=$pin.Artifact;ArtifactSHA256=$pin.Sha256;ArtifactBytes=$pin.Bytes;VersionLine=$parsed.VersionLine;
            UpstreamVersion=$parsed.UpstreamVersion;CustomSuffix=$parsed.CustomSuffix;FullVersion=$parsed.FullVersion;OS='windows';Architecture='amd64';GoVersion='go1.27.5'
            VersionReportBlob=$pins['reports/build/BUILD-14.json'].Blob;VersionRun=$versionReport.manualLab.run_url;VersionJob=$versionReport.manualLab.job_url;
            ManifestBlob=$pins['dist/BUILD-MANIFEST.json'].Blob;ManifestSHA256=$pins['dist/BUILD-MANIFEST.json'].SHA256;ManifestRun=$manifestReport.manualLab.run_url;HistoricalVersionOnly=$true})
    }
    return ,($rows.ToArray())
}
function Resolve-Upd01PrivateWorkspace {
    param([string]$WorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots)
    # Verify fixed local volumes and ordinary ancestor chains BEFORE any
    # descendant probes. A user-supplied non-private root cannot be scanned.
    $allRoots=@($WorkspaceRoot,$LabRoot)+@($ProtectedRoots)
    foreach ($root in $allRoots) {
        if ($root -isnot [string] -or $root -cmatch '[\p{Cc}\p{Cf}]') { throw 'Unsafe local lab boundary.' }
        $verified=Resolve-Build01Root -Root $root
        if (-not (Test-Patch11ExactString -Actual $verified -Expected $root)) { throw 'Canonical local boundary required.' }
    }
    $canonical=$null;$isolation=$null
    if (-not (Test-WorkspaceIsolation -Workspace $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolation)) -or
        -not (Test-Patch11ExactString -Actual $canonical -Expected $WorkspaceRoot) -or -not (Test-Patch11ExactString -Actual $isolation -Expected 'Isolated')) { throw 'Explicit isolated private workspace required.' }
    return $canonical
}
function Find-Upd01ExactOptionalDistFile {
    param([string]$Workspace,[string]$Leaf)
    if ($Leaf -cnotmatch '\A(?:rclone-stock\.exe|rclone-lite-core\.exe|rclone-lite-plus\.exe|BUILD-MANIFEST\.json)\z') { throw 'Unreviewed version file name.' }
    $dist=Resolve-Patch02ExactChild -Parent $Workspace -Name 'dist' -Directory $true
    $expected=[IO.Path]::Combine($dist,$Leaf)
    $exactCandidates=[Collections.Generic.List[string]]::new()
    $count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($dist)) {
        $count++;if ($count -gt 4096) { throw 'Version directory enumeration exceeded bound.' }
        if ([string]::Equals([IO.Path]::GetFileName($entry),$Leaf,[StringComparison]::OrdinalIgnoreCase)) { $exactCandidates.Add($entry) }
    }
    if ($exactCandidates.Count -eq 0) { return $null }
    if ($exactCandidates.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $exactCandidates[0] -Expected $expected)) { throw 'Version path alias or ambiguity.' }
    $resolved=Resolve-Patch02ExactChild -Parent $dist -Name $Leaf -Directory $false
    if (-not (Test-Patch11ExactString -Actual $resolved -Expected $expected) -or -not (Test-PathWithinWorkspace -Path $resolved -WorkspaceRoot $Workspace)) { throw 'Unsafe version file path.' }
    return $resolved
}
function Get-CurrentInstalledVersion {
    <#
    .SYNOPSIS
    Identify the exact accepted executable present in one explicitly supplied
    private marked workspace. No installation detection on the user's PC,
    arbitrary path/PATH search, executable invocation or real config access.
    Local BUILD-MANIFEST.json, when present, must match the accepted actual
    manifest. Matching executable bytes plus prior accepted version-only
    runtime evidence identifies the version, not a fresh execution result.
    Missing executable is SKIP and version fields stay null even if a
    manifest contains a historical candidate version.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][Alias('Profile')][string]$ProfileName,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [string]$Path,
        [ValidateRange(1,30)][int]$TimeoutSeconds=15
    )
    $r=[ordered]@{Id='UPD-01';Status='BLOCKED';Stage='input';Profile=$null;Artifact=$null;ExecutablePresent=$false;Installed=$false;InstalledVersionVerified=$false;
        VersionLine=$null;FullVersion=$null;UpstreamVersion=$null;CustomSuffix=$null;ArtifactSHA256=$null;ArtifactBytes=$null
        ManifestPresent=$false;ManifestVerified=$false;ManifestVersionLine=$null;HistoricalVersionLine=$null;HistoricalVersionRun=$null;HistoricalVersionReportBlob=$null
        Scope='ExplicitPrivateLabOnly';UserMachineInspected=$false;ExecutableExecuted=$false;NoUserConfig=$true;NoRemoteCommand=$true;NoInstall=$true;NoBuild=$true;NoWrites=$true;RuntimeVerified=$false;Reason=$null}
    $guard=$null
    try {
        if (-not $IsWindows) { throw 'Windows private lab required.' }
        $name=Get-Upd01ProfileName -Profile $ProfileName
        $pin=Get-Build08ReviewedPin -Profile $name
        $r.Profile=$name;$r.Artifact=$pin.Artifact
        $workspace=Resolve-Upd01PrivateWorkspace -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $expected=[IO.Path]::Combine($workspace,$pin.Artifact.Replace('/','\'))
        if ($PSBoundParameters.ContainsKey('Path') -and -not (Test-Patch11ExactString -Actual $Path -Expected $expected)) { throw 'Only the exact requested profile work artifact path is permitted.' }
        $r.Stage='accepted-evidence'
        $catalog=Get-Upd01AcceptedVersionCatalog
        $candidate=@($catalog | Where-Object {Test-Patch11ExactString -Actual $_.Profile -Expected $name})
        if ($candidate.Count -ne 1) { throw 'Accepted version identity unavailable.' }
        $record=$candidate[0]
        $r.HistoricalVersionLine=$record.VersionLine;$r.HistoricalVersionRun=$record.VersionRun;$r.HistoricalVersionReportBlob=$record.VersionReportBlob
        $r.Stage='manifest'
        $manifestPath=Find-Upd01ExactOptionalDistFile -Workspace $workspace -Leaf 'BUILD-MANIFEST.json'
        if ($null -ne $manifestPath) {
            $r.ManifestPresent=$true
            $manifestPin=(Get-Upd01Pins)['dist/BUILD-MANIFEST.json']
            $manifestGuard=Open-Build14ArtifactGuard -Path $manifestPath
            try {
                if ($manifestGuard.Length -lt 1 -or $manifestGuard.Length -gt 65536) { throw 'Manifest exceeds exact read bound.' }
                $raw=[byte[]]::new([int]$manifestGuard.Length);$readTotal=0
                $readClock=[Diagnostics.Stopwatch]::StartNew()
                while ($readTotal -lt $raw.Length) {
                    $waitMs=[int][Math]::Max(0,5000-$readClock.ElapsedMilliseconds)
                    if ($waitMs -le 0) { throw 'Manifest read timed out.' }
                    $pendingRead=$manifestGuard.ReadAsync($raw,$readTotal,$raw.Length-$readTotal)
                    if (-not $pendingRead.Wait($waitMs)) { throw 'Manifest read timed out.' }
                    $readCount=$pendingRead.GetAwaiter().GetResult()
                    if ($readCount -le 0) { throw 'Manifest read reached early EOF.' }
                    $readTotal+=$readCount
                }
                Assert-Build08SingleLinkHandle -Stream $manifestGuard
                if ($manifestGuard.Length -ne $raw.Length) { throw 'Manifest changed during guarded read.' }
            } finally { $manifestGuard.Dispose() }
            # Accepted manifest canonical bytes only. Complete Windows checkout
            # CRLF is explicitly validated by the existing exact pin routine.
            $null=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $manifestPin.Bytes -Newlines $manifestPin.Newlines -ExpectedBlob $manifestPin.Blob -ExpectedSHA256 $manifestPin.SHA256 -Kind 'local installed build manifest'
            $r.ManifestVerified=$true;$r.ManifestVersionLine=$record.VersionLine
        }
        $r.Stage='executable-presence'
        $leaf=[IO.Path]::GetFileName($expected)
        $actual=Find-Upd01ExactOptionalDistFile -Workspace $workspace -Leaf $leaf
        if ($null -eq $actual) {
            $r.Status='SKIP';$r.Stage='absent';$r.Reason='Exact requested executable is absent in the explicit private workspace; no installed version identified.'
            return [pscustomobject]$r
        }
        $r.ExecutablePresent=$true
        if (-not (Test-Patch11ExactString -Actual $actual -Expected $expected)) { throw 'Exact executable path changed.' }
        $r.Stage='executable-hash'
        # Native ordinary single-link guard, async bounded same-handle SHA.
        # Never launch the file; a wrong-size/unknown or modified EXE blocks.
        $guard=Open-Build14ArtifactGuard -Path $actual
        $sha=Get-Build14GuardHash -Stream $guard -ExpectedBytes $record.ArtifactBytes -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Patch11ExactString -Actual $sha -Expected $record.ArtifactSHA256) -or $guard.Length -ne $record.ArtifactBytes) { throw 'Local executable digest differs from accepted version observation.' }
        $again=Find-Upd01ExactOptionalDistFile -Workspace $workspace -Leaf $leaf
        if (-not (Test-Patch11ExactString -Actual $again -Expected $actual)) { throw 'Exact guarded executable path changed.' }
        $r.ArtifactSHA256=$sha;$r.ArtifactBytes=$guard.Length;$r.VersionLine=$record.VersionLine;$r.FullVersion=$record.FullVersion
        $r.UpstreamVersion=$record.UpstreamVersion;$r.CustomSuffix=$record.CustomSuffix
        $r.Installed=$true;$r.InstalledVersionVerified=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Current private-workspace version evidence refused; see Stage. No current installed version claimed.'
    } finally { if ($null -ne $guard) { $guard.Dispose() } }
    return [pscustomobject]$r
}
