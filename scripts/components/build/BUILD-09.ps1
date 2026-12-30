#requires -Version 7.2
# Read-only profile-specific executable size measurement and comparison.
# Never launch an executable or infer its size from compiler/source metadata.
# https://github.com/rclone/rclone/releases
function Test-Build09ExactString {
    param([AllowNull()][object]$Actual,[AllowNull()][object]$Expected)
    return ($Actual -is [string] -and $Expected -is [string] -and [string]::Equals($Actual,$Expected,[StringComparison]::Ordinal))
}
function Get-Build09ProfileIdentity {
    param([object]$Profile)
    if (Test-Build09ExactString -Actual $Profile -Expected 'stock') {
        return [pscustomobject]@{Profile='stock';RelativePath='dist/rclone-stock.exe';VersionSuffix='';BuildId='BUILD-05'}
    }
    if (Test-Build09ExactString -Actual $Profile -Expected 'core') {
        return [pscustomobject]@{Profile='core';RelativePath='dist/rclone-lite-core.exe';VersionSuffix='-lite-core';BuildId='BUILD-06'}
    }
    if (Test-Build09ExactString -Actual $Profile -Expected 'plus') {
        return [pscustomobject]@{Profile='plus';RelativePath='dist/rclone-lite-plus.exe';VersionSuffix='-lite-plus';BuildId='BUILD-07'}
    }
    throw 'Exact Stock/Core/Plus profile identity required.'
}
function ConvertTo-Build09MiB {
    param([object]$Bytes)
    if (($Bytes -isnot [int] -and $Bytes -isnot [long]) -or $Bytes -lt 1 -or $Bytes -gt 512MB) { throw 'Executable byte length outside supported bound.' }
    # 2^20, not 10^6. Decimal division preserves exact binary MiB
    # conversion for every admitted integer byte length.
    return ([decimal]$Bytes/[decimal]1048576)
}
function Assert-Build09ExactFlags {
    param([object]$Vector,[object]$ProfileIdentity,[string]$Version)
    if ($Vector -isnot [array] -or $Vector.Count -ne 11 -or -not (Test-Build09ExactString -Actual $Version -Expected 'v1.76.1')) { throw 'Complete typed pinned build flags required.' }
    [string[]]$expected=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags',
        ('-s -X github.com/rclone/rclone/fs.Version='+$Version+$ProfileIdentity.VersionSuffix),'-o',$ProfileIdentity.RelativePath,'.')
    for ($i=0;$i -lt $expected.Count;$i++) {
        if (-not (Test-Build09ExactString -Actual $Vector[$i] -Expected $expected[$i])) { throw 'Build flags differ beyond the intentional profile version/output.' }
    }
}
function Assert-Build09ExactProvenance {
    param([object]$Measurement)
    # A comparison must be between the pinned same-source builds, not
    # measurements of unrelated downloaded binaries or arbitrary EXEs.
    Assert-Patch11ReceiptFields -Record $Measurement -Required @('Id','Status','Stage','Profile','BuildId','RelativePath','Bytes','MiB','Sha256','Tag','Commit','SourceSha256','VendorSha256','GoVersion',
        'GoZipSha256','GoExeSha256','Target','ArgVector','Version','Format','Machine','SourceBuildVerified','ArtifactRechecked','NoExecutableRun','RuntimeVerified','Reason')
    $identity=Get-Build09ProfileIdentity -Profile $Measurement.Profile
    Assert-Patch10True -Record $Measurement -Names @('SourceBuildVerified','ArtifactRechecked','NoExecutableRun')
    if (-not (Test-Build09ExactString -Actual $Measurement.Id -Expected 'BUILD-09') -or
        -not (Test-Build09ExactString -Actual $Measurement.Status -Expected 'PASS') -or
        -not (Test-Build09ExactString -Actual $Measurement.Stage -Expected 'complete') -or $null -ne $Measurement.Reason -or
        -not (Test-Build09ExactString -Actual $Measurement.BuildId -Expected $identity.BuildId) -or
        -not (Test-Build09ExactString -Actual $Measurement.RelativePath -Expected $identity.RelativePath) -or
        -not (Test-Build09ExactString -Actual $Measurement.Tag -Expected 'v1.76.1') -or
        -not (Test-Build09ExactString -Actual $Measurement.Commit -Expected '90b51bb9bccc1df9ab0edb9524b30345315ab00b') -or
        -not (Test-Build09ExactString -Actual $Measurement.SourceSha256 -Expected '94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2') -or
        -not (Test-Build09ExactString -Actual $Measurement.VendorSha256 -Expected 'ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e') -or
        -not (Test-Build09ExactString -Actual $Measurement.GoVersion -Expected '1.27.5') -or
        -not (Test-Build09ExactString -Actual $Measurement.GoZipSha256 -Expected 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847') -or
        -not (Test-Build09ExactString -Actual $Measurement.GoExeSha256 -Expected 'cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109') -or
        -not (Test-Build09ExactString -Actual $Measurement.Target -Expected 'windows/amd64') -or
        -not (Test-Build09ExactString -Actual $Measurement.Format -Expected 'PE32+') -or
        -not (Test-Build09ExactString -Actual $Measurement.Machine -Expected 'amd64') -or
        -not (Test-Build09ExactString -Actual $Measurement.Version -Expected ('rclone '+$Measurement.Tag+$identity.VersionSuffix)) -or
        $Measurement.Sha256 -isnot [string] -or $Measurement.Sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        $Measurement.RuntimeVerified -isnot [bool] -or $Measurement.RuntimeVerified -or
        $Measurement.MiB -isnot [decimal] -or $Measurement.MiB -ne (ConvertTo-Build09MiB -Bytes $Measurement.Bytes)) { throw 'Measured size/source/build identity is not exact.' }
    Assert-Build09ExactFlags -Vector $Measurement.ArgVector -ProfileIdentity $identity -Version $Measurement.Tag
}
function Compare-Build09MeasuredRows {
    <#
    .SYNOPSIS
    Compare exactly three structurally valid measurement rows. This private
    arithmetic-only helper does not authenticate actual receipt identity. Exact
    common typed flags, source, vendor, target and Go are verified; only
    approved linker suffix and output filename differ between profiles.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][object[]]$Measurements)
    $r=[ordered]@{Id='BUILD-09';Status='BLOCKED';Stage='comparison';Comparable=$false;Rows=@();StockBytes=$null;CommonBuildFlagsVerified=$false
        MeasuredArtifactsVerified=$false;NoExecutableRun=$true;RuntimeVerified=$false;Reason=$null}
    try {
        if ($Measurements.Count -ne 3) { throw 'Exactly three distinct measured artifacts required.' }
        $byProfile=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        $seenHashes=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($row in $Measurements) {
            Assert-Build09ExactProvenance -Measurement $row
            if ($byProfile.ContainsKey($row.Profile) -or -not $seenHashes.Add($row.Sha256)) { throw 'Duplicate measured profile or reused artifact bytes.' }
            $byProfile.Add($row.Profile,$row)
        }
        foreach ($profileName in @('stock','core','plus')) {
            if (-not $byProfile.ContainsKey($profileName)) { throw 'Missing measured comparison profile.' }
        }
        $baseline=[long]$byProfile['stock'].Bytes
        $rows=[Collections.Generic.List[object]]::new()
        foreach ($profileName in @('stock','core','plus')) {
            $measurement=$byProfile[$profileName]
            $delta=$baseline-[long]$measurement.Bytes
            # Exact integer difference; division may repeat in base10, so
            # display percent rounded explicitly, not treated as exact bytes.
            $percent=([decimal]$delta/[decimal]$baseline)*[decimal]100
            $rows.Add([pscustomobject]@{Profile=$profileName;RelativePath=$measurement.RelativePath;Version=$measurement.Version;Sha256=$measurement.Sha256
                Bytes=[long]$measurement.Bytes;MiB=[decimal]$measurement.MiB;MiBDisplay=[Math]::Round([decimal]$measurement.MiB,2,[MidpointRounding]::AwayFromZero)
                DifferenceFromStockBytes=[long]$delta;SizeReductionPercentDisplay=[Math]::Round($percent,2,[MidpointRounding]::AwayFromZero)})
        }
        $r.Rows=$rows.ToArray();$r.StockBytes=$baseline;$r.CommonBuildFlagsVerified=$true
        $r.Comparable=$true;$r.Status='PASS';$r.Stage='complete'
    } catch { $r.Reason='Exact measured Stock/Core/Plus size comparison refused; no estimate substituted.' }
    return [pscustomobject]$r
}

function Compare-ExecutableSizes {
    <#
    .SYNOPSIS
    Compare three complete fresh Get-ExecutableSize receipts; confirm each
    matches its exact reviewed accepted build/ZIP/EXE identity before marking
    measurement receipt identities verified. This does not reopen artifacts;
    the actual file read is in Get-ExecutableSize.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][object[]]$Measurements)
    $comparison=Compare-Build09MeasuredRows -Measurements $Measurements
    if (-not $comparison.Comparable) { return $comparison }
    try {
        foreach ($row in $Measurements) {
            $identity=Get-Build09ProfileIdentity -Profile $row.Profile
            $pin=Get-Build09BuildProvenance -Pin (Get-Build08AcceptedArtifact -Profile $row.Profile) -Identity $identity
            Assert-Patch11ReceiptFields -Record $row -Required @('BuildRunId','ArtifactId','BuildTestedHead','BuildDispatchHead','ArchiveSha256','BuildReportGitBlob')
            foreach ($fieldName in @('BuildRunId','ArtifactId','BuildTestedHead','BuildDispatchHead','ArchiveSha256','BuildReportGitBlob','Sha256')) {
                $pinField=@{BuildRunId='RunId';ArtifactId='ArtifactId';BuildTestedHead='TestedHead';BuildDispatchHead='DispatchHead';ArchiveSha256='ArchiveSha256';BuildReportGitBlob='ReportGitBlob';Sha256='Sha256'}[$fieldName]
                if (-not (Test-Build09ExactString -Actual $row.$fieldName -Expected $pin.$pinField)) { throw 'Actual measurement receipt identity differs from verified build pin.' }
            }
            if ($row.Bytes -ne $pin.Bytes) { throw 'Actual measurement byte count differs from verified build pin.' }
        }
        $comparison.MeasuredArtifactsVerified=$true
    } catch {
        $comparison.Status='BLOCKED';$comparison.Stage='comparison';$comparison.Comparable=$false;$comparison.Rows=@();$comparison.StockBytes=$null
        $comparison.CommonBuildFlagsVerified=$false;$comparison.MeasuredArtifactsVerified=$false
        $comparison.Reason='Exact accepted measurement receipts required; no fixture or estimate substituted.'
    }
    return $comparison
}

function Get-Build09BuildProvenance {
    param([object]$Pin,[object]$Identity)
    # BUILD-08 already reads the exact single-link, pinned canonical build
    # report under lock, verifies source/run/ZIP/EXE identity and the full
    # typed build vector, then returns these reviewed provenance fields.
    # Do not reopen the same report without its authenticated byte check.
    Assert-Patch11ReceiptFields -Record $Pin -Required @('Profile','Id','Artifact','Tag','Commit','Bytes','Sha256','ReportGitBlob',
        'RunId','TestedHead','DispatchHead','ArtifactId','ArtifactName','ArchiveBytes','ArchiveSha256',
        'SourceSha256','VendorSha256','GoVersion','GoZipSha256','GoExeSha256','Target','ArgVector','Version','Format','Machine')
    if (-not (Test-Build09ExactString -Actual $Pin.Profile -Expected $Identity.Profile) -or
        -not (Test-Build09ExactString -Actual $Pin.Id -Expected $Identity.BuildId) -or
        -not (Test-Build09ExactString -Actual $Pin.Artifact -Expected $Identity.RelativePath) -or
        $Pin.ReportGitBlob -isnot [string] -or $Pin.ReportGitBlob -cnotmatch '\A[0-9a-f]{40}\z') { throw 'Accepted artifact identity does not match exact size profile.' }
    Assert-Build09ExactFlags -Vector $Pin.ArgVector -ProfileIdentity $Identity -Version $Pin.Tag
    return $Pin
}
function Resolve-Build09ExactArtifact {
    param([string]$WorkspaceRoot,[string]$Path)
    # Workspace has passed #88 fixed-local scope/marker. Use ordinal exact
    # path checks before touching any file metadata; reject NUL/control,
    # culture aliases, arbitrary filesystem/provider paths or traversal.
    if ($Path -cmatch '[\p{Cc}\p{Cf}]') { throw 'Unsafe artifact path syntax.' }
    foreach ($name in @('stock','core','plus')) {
        $identity=Get-Build09ProfileIdentity -Profile $name
        $expected=[IO.Path]::GetFullPath((Join-Path $WorkspaceRoot $identity.RelativePath))
        if (Test-Build09ExactString -Actual $Path -Expected $expected) {
            $target=Resolve-Build08Path -Path $Path -WorkspaceRoot $WorkspaceRoot
            if (-not (Test-Build09ExactString -Actual $target.Profile -Expected $name) -or
                -not (Test-Build09ExactString -Actual $target.Path -Expected $expected)) { throw 'Exact artifact path disagrees with reviewed profile.' }
            return $identity
        }
    }
    throw 'Only exact approved Stock/Core/Plus artifact files may be measured.'
}
function Get-ExecutableSize {
    <#
    .SYNOPSIS
    Measure the exact accepted Stock/Core/Plus executable in an isolated
    marked artifact workspace after real BUILD-08 artifact materialization.
    Fresh BUILD-08 file check and bounded byte/hash read; no execution,
    source build, module download, install or runtime inference. Bytes are
    measured, not taken from a report; MiB is exact decimal Bytes / 2^20.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [ValidateRange(1,45)][int]$TimeoutSeconds=25
    )
    $r=[ordered]@{Id='BUILD-09';Status='BLOCKED';Stage='scope';Profile=$null;BuildId=$null;RelativePath=$null;Bytes=$null;MiB=$null;Sha256=$null
        Tag=$null;Commit=$null;SourceSha256=$null;VendorSha256=$null;GoVersion=$null;GoZipSha256=$null;GoExeSha256=$null;Target=$null;ArgVector=$null
        Version=$null;Format=$null;Machine=$null;BuildRunId=$null;ArtifactId=$null;BuildTestedHead=$null;BuildDispatchHead=$null;ArchiveSha256=$null;BuildReportGitBlob=$null;SourceBuildVerified=$false;ArtifactRechecked=$false;NoExecutableRun=$true;RuntimeVerified=$false;Reason=$null}
    try {
        $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $identity=Resolve-Build09ExactArtifact -WorkspaceRoot $root -Path $Path
        $r.Profile=$identity.Profile;$r.BuildId=$identity.BuildId;$r.RelativePath=$identity.RelativePath
        $r.Stage='presence'
        $dist=Resolve-Patch02ExactChild -Parent $root -Name 'dist' -Directory $true
        if (-not (Test-Build09ExactString -Actual $dist -Expected ([IO.Path]::Combine($root,'dist')))) { throw 'Artifact dist directory uses an alias.' }
        # No content inspection until the exact scoped file's metadata is
        # checked; reject existing reparse/hardlink or non-regular entries.
        try { $attrs=[IO.File]::GetAttributes($Path) }
        catch [IO.FileNotFoundException] { $r.Status='FAIL';$r.Reason='Required actual executable missing.';return [pscustomobject]$r }
        if (($attrs -band [IO.FileAttributes]::Directory) -or ($attrs -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe executable file entry.' }
        $exactFile=Resolve-Patch02ExactChild -Parent $dist -Name ([IO.Path]::GetFileName($identity.RelativePath)) -Directory $false
        if (-not (Test-Build09ExactString -Actual $exactFile -Expected $Path)) { throw 'Artifact name/casing differs.' }
        $item=Get-Item -LiteralPath $exactFile -Force -ErrorAction Stop
        if ($item -isnot [IO.FileInfo] -or $item.LinkType) { throw 'Unsafe linked or non-regular executable.' }

        $receipt=Test-ExecutableExists -Path $Path -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Build09ExactString -Actual $receipt.Status -Expected 'PASS')) {
            if (Test-Build09ExactString -Actual $receipt.Status -Expected 'FAIL') { $r.Status='FAIL' }
            $r.Reason='Accepted materialized executable missing, unsafe or digest/length mismatch.';return [pscustomobject]$r
        }
        $r.Stage='provenance'
        $pin=Get-Build08AcceptedArtifact -Profile $identity.Profile
        if (-not (Test-Build09ExactString -Actual $receipt.Id -Expected 'BUILD-08') -or
            -not (Test-Build09ExactString -Actual $receipt.Stage -Expected 'complete') -or
            -not (Test-Build09ExactString -Actual $receipt.Profile -Expected $identity.Profile) -or
            -not (Test-Build09ExactString -Actual $receipt.Path -Expected $Path) -or
            -not (Test-Build09ExactString -Actual $receipt.Artifact -Expected $identity.RelativePath) -or
            -not (Test-Build09ExactString -Actual $receipt.Sha256 -Expected $pin.Sha256) -or
            -not (Test-Build09ExactString -Actual $receipt.RunId -Expected $pin.RunId) -or
            -not (Test-Build09ExactString -Actual $receipt.ArtifactId -Expected $pin.ArtifactId) -or
            -not (Test-Build09ExactString -Actual $receipt.TestedHead -Expected $pin.TestedHead) -or
            -not (Test-Build09ExactString -Actual $receipt.DispatchHead -Expected $pin.DispatchHead) -or
            -not (Test-Build09ExactString -Actual $receipt.ArtifactName -Expected $pin.ArtifactName) -or
            -not (Test-Build09ExactString -Actual $receipt.ArchiveSha256 -Expected $pin.ArchiveSha256) -or
            -not (Test-Build09ExactString -Actual $receipt.Tag -Expected $pin.Tag) -or
            -not (Test-Build09ExactString -Actual $receipt.Commit -Expected $pin.Commit) -or
            -not (Test-Build09ExactString -Actual $receipt.Machine -Expected $pin.Machine) -or
            $receipt.ArchiveBytes -ne $pin.ArchiveBytes -or $receipt.Bytes -ne $pin.Bytes -or $receipt.NoExecution -isnot [bool] -or -not $receipt.NoExecution -or
            $receipt.RuntimeVerified -isnot [bool] -or $receipt.RuntimeVerified) { throw 'Actual BUILD-08 artifact receipt differs from accepted exact pin.' }
        $built=Get-Build09BuildProvenance -Pin $pin -Identity $identity
        $r.Stage='size'
        # Re-open using accepted bounded read-lock facts: this separately
        # measures the file length and SHA, not report length metadata.
        $facts=Get-Build08FileFacts -Path $Path -WorkspaceRoot $root -ExpectedBytes $pin.Bytes -ExpectedSha256 $pin.Sha256 -TimeoutSeconds $TimeoutSeconds
        if (-not $facts.Exists -or -not $facts.Match -or $facts.Bytes -ne $pin.Bytes -or
            -not (Test-Build09ExactString -Actual $facts.Sha256 -Expected $pin.Sha256)) { $r.Status='FAIL';throw 'Fresh bounded actual executable byte verification failed.' }
        $r.Bytes=[long]$facts.Bytes;$r.MiB=ConvertTo-Build09MiB -Bytes $r.Bytes;$r.Sha256=$facts.Sha256
        foreach ($keyName in @('Tag','Commit','SourceSha256','VendorSha256','GoVersion','GoZipSha256','GoExeSha256','Target','ArgVector','Version','Format','Machine')) {$r[$keyName]=$built.$keyName}
        $r.BuildRunId=$pin.RunId;$r.ArtifactId=$pin.ArtifactId;$r.BuildTestedHead=$pin.TestedHead;$r.BuildDispatchHead=$pin.DispatchHead;$r.ArchiveSha256=$pin.ArchiveSha256;$r.BuildReportGitBlob=$pin.ReportGitBlob
        $r.SourceBuildVerified=$true;$r.ArtifactRechecked=$true;$r.Status='PASS';$r.Stage='complete'
        Assert-Build09ExactProvenance -Measurement ([pscustomobject]$r)
    } catch {
        if ($r.Status -cne 'FAIL') {$r.Status='BLOCKED'}
        $r.Reason='Exact artifact size measurement refused or incomplete; no size estimate claimed.'
        # Do not expose a partially measured unverified size as a fact.
        $r.Bytes=$null;$r.MiB=$null;$r.Sha256=$null;$r.SourceBuildVerified=$false;$r.ArtifactRechecked=$false
    }
    return [pscustomobject]$r
}
