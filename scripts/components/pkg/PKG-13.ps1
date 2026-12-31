#requires -Version 7.2
# PKG-13: deterministic DRAFT notes from pinned public repository records.
# Never infer a live user's environment, launch an EXE, or publish a release.
$script:Pkg13RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Pkg13DraftPins {
    return [ordered]@{
        manifest=@{Parts=@('dist','BUILD-MANIFEST.json');Bytes=9468;LF=256;Blob='f882e121b24aac55d383a33e5586a6ad63389316';SHA='327b40c7587b5171aad8994b7c8014f5533f6eda4f82ac78607ad0173781d123'}
        build=@{Parts=@('reports','build','BUILD-13.json');Bytes=16146;LF=337;Blob='b10743282e4ed33e6872f1fcb3ffc213efd7556e';SHA='57b26df50779298f0a3a088c28b9d25d7de07c9ca63e7d2ffa3ad3c695bab911'}
        size=@{Parts=@('reports','perf','PERF-01.json');Bytes=8888;LF=194;Blob='e5b7da277151715b3e4edff494029c8d79a3679c';SHA='b3655d1da5d7bb5ed4a8377b0a8bc3c0640561d929cf7a4ef8e77b788a62b579'}
        mount=@{Parts=@('reports','build','BUILD-16.json');Bytes=10767;LF=286;Blob='963717ae724193ed4ccbd86fac6f3a60324b1038';SHA='7b9b32924161ef1fb8d86049cee5a583d467ef7857530823d1b1c3b051e54d08'}
    }
}
function Read-Pkg13PinnedDraftRecord {
    param([ValidateSet('manifest','build','size','mount',IgnoreCase=$false)][string]$Kind,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    $pin=(Get-Pkg13DraftPins)[$Kind]
    $repo=ConvertTo-Pkg01CanonicalRoot -Root $script:Pkg13RepoRoot
    Assert-Pkg01ExistingRoot -Root $repo -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $path=$repo
    for($i=0;$i -lt $pin.Parts.Count;$i++){
        Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
        $path=Resolve-Patch02ExactChild -Parent $path -Name $pin.Parts[$i] -Directory ($i -lt ($pin.Parts.Count-1))
    }
    if(-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)){throw 'Pinned repository record escaped checkout.'}
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($path,65536,5000)
    $bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.LF -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.SHA -Kind "PKG-13-$Kind"
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    # Return only canonical pinned text; semantic parse is local and fresh.
    return ([Text.UTF8Encoding]::new($false,$true).GetString($bytes))
}
function Assert-Pkg13ExactText {
    param([object]$Actual,[string]$Expected)
    if($Actual -isnot [string] -or -not [string]::Equals($Actual,$Expected,[StringComparison]::Ordinal)){throw 'Pinned evidence identity mismatch.'}
}
function Assert-Pkg13True { param([object]$Value) if($Value -isnot [bool] -or -not $Value){throw 'Pinned evidence true flag missing.'} }
function Assert-Pkg13False { param([object]$Value) if($Value -isnot [bool] -or $Value){throw 'Pinned evidence false flag missing.'} }
function Assert-Pkg13Number { param([object]$Value,[long]$Expected) if(($Value -isnot [int] -and $Value -isnot [long]) -or [long]$Value -ne $Expected){throw 'Pinned evidence integer mismatch.'} }

# Internal data-only parser. It receives bounded JSON text from the exact
# pinned local reader (or unit mutation fixtures), not public caller maps.
# Fresh JSON parse creates our own plain maps, without invoking caller
# ETS properties, arbitrary dictionary getters, indexers or methods.
function ConvertFrom-Pkg13InternalJson {
    param([object]$Json)
    if($Json -isnot [string]){throw 'Internal draft JSON text required.'}
    $textValue=$Json.PSObject.BaseObject
    $length=[string].GetProperty('Length').GetValue($textValue)
    if($length -lt 2 -or $length -gt 65536){throw 'Internal draft JSON bound.'}
    $record=ConvertFrom-Json -InputObject $textValue -AsHashtable -NoEnumerate -Depth 48 -ErrorAction Stop
    if($record -isnot [System.Collections.IDictionary]){throw 'Internal draft JSON record required.'}
    return $record
}
function ConvertTo-Pkg13HistoricalDraft {
    param([object]$Manifest,[object]$Build,[object]$Size,[object]$Mount)
    $Manifest=ConvertFrom-Pkg13InternalJson -Json $Manifest
    $Build=ConvertFrom-Pkg13InternalJson -Json $Build
    $Size=ConvertFrom-Pkg13InternalJson -Json $Size
    $Mount=ConvertFrom-Pkg13InternalJson -Json $Mount
    Assert-Pkg13Number $Manifest.schemaVersion 1
    Assert-Pkg13ExactText $Manifest.source.tag 'v1.76.1'
    Assert-Pkg13ExactText $Manifest.source.commit '90b51bb9bccc1df9ab0edb9524b30345315ab00b'
    Assert-Pkg13ExactText $Manifest.target 'windows/amd64'
    Assert-Pkg13ExactText $Manifest.toolchain.goVersion '1.27.5'
    Assert-Pkg13False $Manifest.runtimeMountVerified
    Assert-Pkg13False $Manifest.binaryExecutedByManifest
    Assert-Pkg13ExactText $Build.id 'BUILD-13'
    Assert-Pkg13Number $Build.issue 93
    Assert-Pkg13ExactText $Build.status 'PASS'
    Assert-Pkg13ExactText $Build.actualVerifiedMetadata.ManifestGitBlob (Get-Pkg13DraftPins).manifest.Blob
    Assert-Pkg13ExactText $Build.actualVerifiedMetadata.Manifest.Sha256 (Get-Pkg13DraftPins).manifest.SHA
    Assert-Pkg13Number $Build.actualVerifiedMetadata.Manifest.Bytes 9468
    Assert-Pkg13True $Build.actualVerifiedMetadata.SchemaVerified
    Assert-Pkg13True $Build.actualVerifiedMetadata.FreshArtifactsVerified
    Assert-Pkg13True $Build.actualVerifiedMetadata.NoExecutableRun
    Assert-Pkg13False $Build.actualVerifiedMetadata.RuntimeVerified
    Assert-Pkg13ExactText $Size.id 'PERF-01'
    Assert-Pkg13Number $Size.issue 174
    Assert-Pkg13ExactText $Size.status 'PASS'
    $bench=$Size.actualVerifiedMetadata.Benchmark
    Assert-Pkg13ExactText $bench.Status 'PASS'
    Assert-Pkg13ExactText $bench.Target 'windows/amd64'
    Assert-Pkg13ExactText $bench.GoVersion '1.27.5'
    Assert-Pkg13ExactText $bench.SourceTag 'v1.76.1'
    Assert-Pkg13True $bench.VerifiedActualArtifacts
    Assert-Pkg13True $bench.SameBuildFlagsVerified
    Assert-Pkg13True $bench.NoExecutableRun
    Assert-Pkg13False $bench.RuntimeVerified
    Assert-Pkg13False $bench.RamMeasured
    Assert-Pkg13False $bench.CacheMeasured
    Assert-Pkg13False $bench.InstallFootprintMeasured
    Assert-Pkg13ExactText $Mount.id 'BUILD-16'
    Assert-Pkg13Number $Mount.issue 96
    Assert-Pkg13ExactText $Mount.status 'PASS'
    $local=$Mount.actualVerifiedMetadata
    Assert-Pkg13True $local.LocalReadOnlyMountOnly
    Assert-Pkg13True $local.NoCloudRemote
    Assert-Pkg13True $local.NoUserData
    if($Manifest.profiles.Count -ne 3 -or $bench.Rows.Count -ne 3 -or $local.Results.Count -ne 3){throw 'Three historical artifact rows required.'}
    $names=@('stock','core','plus');$expectedSizes=@(84347392,26610688,26883584);$expectedPackages=@(1657,685,691)
    $rows=@(for($i=0;$i -lt 3;$i++){
        $m=$Manifest.profiles[$i];$b=$bench.Rows[$i];$l=$local.Results[$i]
        Assert-Pkg13ExactText $m.profile $names[$i]
        Assert-Pkg13ExactText $b.Profile $names[$i]
        Assert-Pkg13ExactText $l.Profile $names[$i]
        Assert-Pkg13ExactText $m.format 'PE32+'
        Assert-Pkg13ExactText $m.architecture 'amd64'
        Assert-Pkg13Number $m.bytes $expectedSizes[$i]
        Assert-Pkg13Number $m.goDependencies.packageCount $expectedPackages[$i]
        Assert-Pkg13Number $b.Bytes $expectedSizes[$i]
        Assert-Pkg13Number $l.Bytes $expectedSizes[$i]
        if($m.sha256 -isnot [string] -or $m.sha256 -cnotmatch '\A[0-9a-f]{64}\z'){throw 'Artifact hash malformed.'}
        Assert-Pkg13ExactText $b.Sha256 $m.sha256
        Assert-Pkg13ExactText $l.Sha256 $m.sha256
        Assert-Pkg13ExactText $b.Artifact $m.artifact
        Assert-Pkg13ExactText $l.Artifact $m.artifact
        Assert-Pkg13ExactText $b.BuildRunId $m.buildEvidence.runId
        Assert-Pkg13ExactText $l.BuildRunId $m.buildEvidence.runId
        Assert-Pkg13ExactText $l.ArtifactId $m.buildEvidence.artifactId
        Assert-Pkg13ExactText $b.Version $m.version
        Assert-Pkg13True $b.ArtifactUnchanged
        Assert-Pkg13True $b.NoExecutableRun
        Assert-Pkg13True $l.MountVisible
        Assert-Pkg13True $l.ReadVerified
        Assert-Pkg13Number $l.ReadBytes 77
        Assert-Pkg13True $l.WriteRefused
        Assert-Pkg13True $l.UnmountVerified
        Assert-Pkg13True $l.GracefulSignal
        Assert-Pkg13True $l.ArtifactUnchanged
        Assert-Pkg13True $l.SourceUnchanged
        Assert-Pkg13True $l.NoCloudRemote
        Assert-Pkg13True $l.NoUserData
        $mib=[decimal]$m.bytes/1048576
        if([decimal]$m.miB -ne $mib -or [decimal]$b.MiB -ne $mib){throw 'Historical MiB mismatch.'}
        [ordered]@{Profile=$names[$i];Bytes=[long]$m.bytes;MiB=$mib;SHA256=$m.sha256;DependencyPackages=[long]$m.goDependencies.packageCount}
    })
    return $rows
}
function Write-ReleaseNotes {
    [CmdletBinding()]
    param([ValidateRange(10,90)][int]$TimeoutSeconds=45)
    # No caller path or evidence input: only the pinned local reader supplies JSON.
    # No output-path parameter: future accepted packaging owns actual staging.
    # Source-preparation is safe even while release acceptance is blocked.
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $manifest=Read-Pkg13PinnedDraftRecord -Kind manifest -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $build=Read-Pkg13PinnedDraftRecord -Kind build -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $size=Read-Pkg13PinnedDraftRecord -Kind size -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $mount=Read-Pkg13PinnedDraftRecord -Kind mount -Clock $clock -TimeoutSeconds $TimeoutSeconds
    $rows=@(ConvertTo-Pkg13HistoricalDraft -Manifest $manifest -Build $build -Size $size -Mount $mount)
    $culture=[Globalization.CultureInfo]::InvariantCulture
    $lines=@(
        '# DRAFT — GGDrivePartition v1.76.1 (BLOCKED; NOT FOR RELEASE)'
        ''
        'Historical accepted build: Windows amd64, Go 1.27.5, pinned Rclone v1.76.1 source commit 90b51bb9bccc1df9ab0edb9524b30345315ab00b.'
        'Core and Plus use the accepted reduced registry/dependency footprint; this does not imply every transitive provider is absent.'
        'Actual historical raw EXE lengths (not ZIP, allocated disk, install, cache, RAM or current executable safety):'
        ''
        '| Profile | Bytes | MiB | Go dependency packages |'
        '| --- | ---: | ---: | ---: |'
    )
    foreach($row in $rows){
        $lines+=('| {0} | {1} | {2} | {3} |' -f $row.Profile,$row.Bytes.ToString($culture),$row.MiB.ToString('F2',$culture),$row.DependencyPackages.ToString($culture))
    }
    $lines+=@(
        ''
        'Historical local Windows/WinFsp synthetic read-only laboratory: PASS (three exact artifacts, one 77-byte local file read/hash each, write refused, graceful unmount). This is not cloud Drive or production Windows validation.'
        'Google Drive OAuth and cloud read/write, reconnection, tuned mount profile, restoration across Windows reinstall, RAM/cache/throughput under real workloads, and production Windows/WinFsp readiness: BLOCKED / not verified in this draft.'
        'Current executable security acceptance: BLOCKED; historical hashes do not establish safety or authorize execution.'
        'RAM: UNKNOWN; not measured by PERF-01. Do not substitute file size, buffer settings or cache limits for process RAM.'
        'Open acceptance gates for this draft: #207 TUNE-08, #185 REST-10, #197 PERF-15. Not an exhaustive live issue list.'
        'Release, installer, package contents and signature acceptance: BLOCKED. WinFsp is separate, from https://winfsp.dev/; no credential/cache bundling or unsigned assertion.'
        ''
        'Pinned historical sources: dist/BUILD-MANIFEST.json (BUILD-13 #93); reports/perf/PERF-01.json (#174); reports/build/BUILD-16.json (#96). No live upstream/account/user-state inference.'
    )
    Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds $TimeoutSeconds
    return [pscustomobject]@{
        Id='PKG-13';Status='BLOCKED';PackageAcceptance='BLOCKED';IntendedFileName='RELEASE-NOTES.md'
        Reason='Required tuning, restore, performance and release security acceptance incomplete'
        DraftText=[string]::Join([char]10,$lines)+[char]10;Rows=$rows
        PinnedHistoricalEvidenceRead=$true;HistoricalLocalReadOnlyMount='PASS';CloudDrive='BLOCKED';ProductionWindows='BLOCKED';RAM='UNKNOWN'
        OpenRequiredGates=@(207,185,197);NoFreshRuntime=$true;NoExecutableRun=$true;NoBuild=$true;NoWrite=$true;NoRelease=$true;RealPackageVerified=$false
    }
}
