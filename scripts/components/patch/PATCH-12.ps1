#requires -Version 7.2
# Read-only Core source integrity gate, after accepted PATCH-11.
# Independent actual SRC-13 signed full-tree comparison proves every source
# file/path/type/mtime baseline and that only the two registry contents plus
# their immediate directory metadata may differ in work. Additionally hash
# explicit representative protected files on BOTH actual trees, using the
# exact official v1.76.1 Git blob IDs as a second identity check. No build.
# Official commit: 90b51bb9bccc1df9ab0edb9524b30345315ab00b
# https://github.com/rclone/rclone/tree/90b51bb9bccc1df9ab0edb9524b30345315ab00b
function Get-Patch12ProtectedPins {
    # Paths are from the reviewed exact upstream commit, not guessed "lib/mount"
    # names. Actual mount implementation/glue here is cmd/mountlib, cmd/mount
    # and cmd/cmount. External WinFsp driver/vendor/runtime is not exercised.
    @(
        [pscustomobject]@{Area='VFS';RelativePath='vfs/vfs.go';GitBlobSHA1='2020bd1881c29dbec4f72976f331798efb998d21'}
        [pscustomobject]@{Area='Drive';RelativePath='backend/drive/drive.go';GitBlobSHA1='34305b0365fdd4257e00e7fbb65333952c9e9af1'}
        [pscustomobject]@{Area='VFS cache';RelativePath='vfs/vfscache/cache.go';GitBlobSHA1='ca79f228b86d32d24f973e25f662e9b8d0cc2b8b'}
        [pscustomobject]@{Area='Backend cache';RelativePath='backend/cache/cache.go';GitBlobSHA1='59aeb995afc96eecc32160c41ef05196cd688a84'}
        [pscustomobject]@{Area='FS cache';RelativePath='fs/cache/cache.go';GitBlobSHA1='45ba69b99cceed6d178a5257ebc69a85007cf06b'}
        [pscustomobject]@{Area='Mount library';RelativePath='cmd/mountlib/mount.go';GitBlobSHA1='b46b23565bca21b7a3f0e726fc7f5a33cca5e89b'}
        [pscustomobject]@{Area='Mount command';RelativePath='cmd/mount/mount.go';GitBlobSHA1='b700f064522bc3642b18cd8980d643d5352688c0'}
        [pscustomobject]@{Area='WinFsp/cmount entry';RelativePath='cmd/cmount/mount.go';GitBlobSHA1='d044a4e790fd69b6e2e6a82585600bb15d122977'}
        [pscustomobject]@{Area='WinFsp/cmount filesystem glue';RelativePath='cmd/cmount/fs.go';GitBlobSHA1='739ccbed08f47b1cf953c87878b5580de6d5eb29'}
        [pscustomobject]@{Area='OAuth';RelativePath='lib/oauthutil/oauthutil.go';GitBlobSHA1='0f5907e084009cccac871f8c78090aa527c3d0cb'}
        [pscustomobject]@{Area='Configuration source';RelativePath='fs/config/config.go';GitBlobSHA1='3b24f22952e682d2857311a3773e9c0e0fcdbdf2'}
    )
}
function Test-Patch12ExactArray {
    param([AllowNull()][object]$Actual,[AllowNull()][object]$Expected)
    if ($Actual -isnot [array] -or $Expected -isnot [array] -or $Actual.Count -ne $Expected.Count) { return $false }
    for ($i=0;$i -lt $Actual.Count;$i++) {
        if ($Actual[$i] -isnot [string] -or $Actual[$i] -cnotmatch '\A[a-z0-9/]+(?:\.go)?\z' -or
            -not (Test-Patch11ExactString -Actual $Actual[$i] -Expected $Expected[$i])) { return $false }
    }
    return $true
}
function ConvertTo-Patch12ExactLocalRoot {
    param([AllowNull()][object]$Root)
    if ($Root -isnot [string] -or $Root -cmatch '[\p{Cc}\p{Cf}]') { throw 'Malformed local root path.' }
    $canonical=ConvertTo-Src05LocalPath -RawPath $Root
    if (-not (Test-Patch11ExactString -Actual $Root -Expected $canonical)) { throw 'Noncanonical local root path.' }
    return $canonical
}
function Assert-Patch12CopyIdentity {
    param([object]$Copy,[object]$Reference,[string]$Original,[string]$Work)
    Assert-Patch11ReceiptFields -Record $Copy -Required @('Id','Status','Stage','Profile','Version','Archive','Commit','AuthenticatedDigest','Source','Destination','Reason','Files','Directories','Bytes',
        'ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','DestinationContentHash','SourceBeforeMetadataHash','SourceAfterMetadataHash','DestinationMetadataHash')
    $expected=[ordered]@{Id='SRC-12';Status='PASS';Stage='complete';Profile=$Reference.Profile;Version=$Reference.Version;Archive=('rclone-'+$Reference.Version+'.tar.gz')
        Commit=$Reference.SourceCommit;AuthenticatedDigest=$Reference.AuthenticatedDigest;Source=$Original;Destination=$Work}
    foreach ($fieldName in $expected.Keys) {
        if (-not (Test-Patch11ExactString -Actual $Copy.$fieldName -Expected $expected[$fieldName])) { throw 'Exact copy source identity, status or path mismatch.' }
    }
    if ($null -ne $Copy.Reason -or $Copy.Commit -cnotmatch '\A[0-9a-f]{40}\z' -or $Copy.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Malformed copy manifest provenance.' }
    foreach ($fieldName in @('ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','DestinationContentHash','SourceBeforeMetadataHash','SourceAfterMetadataHash','DestinationMetadataHash')) {
        if ($Copy.$fieldName -isnot [string] -or $Copy.$fieldName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Malformed copy manifest digest.' }
    }
}
function Get-Patch12ProtectedFileHash {
    # Internal read-only helper. Caller establishes dedicated fixed-local
    # source/work root, exact canonical chain and exclusive private lab.
    # Only the reviewed representative paths are permitted. Reuse the
    # accepted PATCH-09 native file handle guard (no formatter invocation).
    param([string]$Root,[string]$RelativePath,[Diagnostics.Stopwatch]$Timer,[ValidateRange(1,120)][int]$TimeoutSeconds)
    $pins=@(Get-Patch12ProtectedPins)
    if (@($pins | Where-Object {Test-Patch11ExactString -Actual $_.RelativePath -Expected $RelativePath}).Count -ne 1 -or $RelativePath -cnotmatch '\A[a-z0-9/]+\.go\z') { throw 'Unreviewed protected source path.' }
    $source=ConvertTo-Patch12ExactLocalRoot -Root $Root
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $source.Substring(0,2).ToUpperInvariant())) { throw 'Unsafe local protected source root.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($source))
    $parts=$RelativePath.Split('/')
    $cursor=$source
    for ($i=0;$i -lt $parts.Count;$i++) {
        if ($Timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Core source hash deadline exceeded.' }
        $cursor=Resolve-Patch02ExactChild -Parent $cursor -Name $parts[$i] -Directory ($i -lt $parts.Count-1)
    }
    if (-not (Test-Patch11ExactString -Actual $cursor -Expected ([IO.Path]::Combine($source,$RelativePath.Replace('/','\')))) -or -not (Test-PathWithinWorkspace -Path $cursor -WorkspaceRoot $source)) { throw 'Unsafe relative protected source file.' }
    $native=Get-Patch09NativeType
    $guard=$native::OpenReadGuard($cursor,16MB)
    $sha256=[Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
    $git=[Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA1)
    try {
        [long]$length=$guard.Length
        if ($length -lt 1 -or $length -gt 16MB) { throw 'Protected file size exceeds bounds.' }
        # Git blob ID is SHA1("blob <decimal size>\0" || exact bytes).
        # SHA256 of the actual sampled bytes remains the direct comparison;
        # fresh signed full-tree proof is the cryptographic trust anchor.
        $header=[Text.Encoding]::ASCII.GetBytes(('blob '+$length.ToString([Globalization.CultureInfo]::InvariantCulture)+[char]0))
        $git.AppendData($header)
        $chunk=[byte[]]::new(65536);[long]$total=0
        while (($got=$guard.Read($chunk,0,$chunk.Length)) -gt 0) {
            $total+=$got
            if ($total -gt $length -or $Timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Protected file changed or read deadline exceeded.' }
            $sha256.AppendData($chunk,0,$got);$git.AppendData($chunk,0,$got)
        }
        if ($total -ne $length) { throw 'Protected file length changed.' }
        return [pscustomobject]@{RelativePath=$RelativePath;Bytes=$total;SHA256=[Convert]::ToHexString($sha256.GetHashAndReset()).ToLowerInvariant()
            GitBlobSHA1=[Convert]::ToHexString($git.GetHashAndReset()).ToLowerInvariant()}
    } finally { $git.Dispose();$sha256.Dispose();$guard.Dispose() }
}
function Assert-Patch12AllowedReceipt {
    param([object]$Allowed,[object]$Fresh)
    Assert-Patch11ReceiptFields -Record $Allowed -Required @('Id','Status','Stage','Valid','Profile','Version','SourceCommit','AuthenticatedDigest','DiffSha256','ChangedPaths','ChangedCount','Files','RemovedLines','AddedLines','MetadataOnlyPaths',
        'OriginalUnchanged','OnlyImportBlocksChanged','SourceScopeReceiptValidated','ActualTreeRechecked','WorkContentHash','WorkMetadataHash','NoPatch','NoBuild','RuntimeVerified','DoNotBuild','Reason')
    Assert-Patch10True -Record $Allowed -Names @('Valid','OriginalUnchanged','OnlyImportBlocksChanged','SourceScopeReceiptValidated','NoPatch','NoBuild','DoNotBuild')
    if ($Allowed.ActualTreeRechecked -isnot [bool] -or $Allowed.ActualTreeRechecked -or $Allowed.RuntimeVerified -isnot [bool] -or $Allowed.RuntimeVerified) { throw 'Allowed receipt scope flags changed.' }
    if (-not (Test-Patch11ExactString -Actual $Fresh.Status -Expected 'PASS') -or -not $Fresh.Valid -or
        -not (Test-Patch11ExactString -Actual $Allowed.Id -Expected 'PATCH-11') -or -not (Test-Patch11ExactString -Actual $Allowed.Status -Expected 'PASS') -or -not (Test-Patch11ExactString -Actual $Allowed.Stage -Expected 'complete') -or
        $Allowed.Valid -isnot [bool] -or -not $Allowed.Valid -or $null -ne $Allowed.Reason -or $Allowed.OriginalUnchanged -ne $true -or
        $Allowed.OnlyImportBlocksChanged -ne $true -or $Allowed.SourceScopeReceiptValidated -ne $true -or $Allowed.ActualTreeRechecked -ne $false -or
        $Allowed.NoPatch -ne $true -or $Allowed.NoBuild -ne $true -or $Allowed.RuntimeVerified -ne $false -or $Allowed.DoNotBuild -ne $true) { throw 'Successful matching PATCH-11 allowed path receipt required.' }
    foreach ($fieldName in @('Profile','Version','SourceCommit','AuthenticatedDigest','DiffSha256','WorkContentHash','WorkMetadataHash')) {
        if (-not (Test-Patch11ExactString -Actual $Allowed.$fieldName -Expected $Fresh.$fieldName)) { throw 'Allowed receipt identity/digest mismatch.' }
        if ($fieldName -eq 'SourceCommit' -and $Allowed.$fieldName -cnotmatch '\A[0-9a-f]{40}\z') { throw 'Malformed commit receipt.' }
        if ($fieldName -in @('AuthenticatedDigest','DiffSha256','WorkContentHash','WorkMetadataHash') -and $Allowed.$fieldName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Malformed allowed receipt digest.' }
    }
    foreach ($fieldName in @('ChangedCount','RemovedLines','AddedLines')) {
        if (-not (Test-Patch11Integer -Value $Allowed.$fieldName -Expected $Fresh.$fieldName)) { throw 'Allowed receipt count mismatch.' }
    }
    foreach ($fieldName in @('ChangedPaths','MetadataOnlyPaths')) {
        if (-not (Test-Patch12ExactArray -Actual $Allowed.$fieldName -Expected $Fresh.$fieldName)) { throw 'Allowed receipt path list mismatch.' }
    }
    if ($Allowed.Files -isnot [array] -or $Allowed.Files.Count -ne 2 -or $Fresh.Files.Count -ne 2) { throw 'Allowed receipt exact pair required.' }
    for ($i=0;$i -lt 2;$i++) {
        $expected=$Fresh.Files[$i];$observed=$Allowed.Files[$i]
        Assert-Patch11ReceiptFields -Record $observed -Required @('RelativePath','BeforeSHA256','AfterSHA256','DiffSHA256','RemovedLines','AddedLines','RoundTripVerified')
        foreach ($fieldName in @('RelativePath','BeforeSHA256','AfterSHA256','DiffSHA256')) {
            if (-not (Test-Patch11ExactString -Actual $observed.$fieldName -Expected $expected.$fieldName)) { throw 'Allowed receipt file identity/digest mismatch.' }
            if ($fieldName -ne 'RelativePath' -and $observed.$fieldName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Malformed allowed file digest.' }
        }
        if ($observed.RoundTripVerified -isnot [bool] -or -not $observed.RoundTripVerified -or
            -not (Test-Patch11Integer -Value $observed.RemovedLines -Expected $expected.RemovedLines) -or
            -not (Test-Patch11Integer -Value $observed.AddedLines -Expected 0)) { throw 'Allowed receipt file round trip/count mismatch.' }
    }
}
function Assert-Patch12Scope {
    param([object]$Scope,[object]$Copy,[object]$Allowed)
    # Defense in depth: no culture-ignorable NUL/format/path alias accepted
    # by this caller even if an older scope helper used linguistic equality.
    Assert-Patch11ReceiptFields -Record $Scope -Required @('Id','Status','Stage','Profile','Version','Commit','AuthenticatedDigest','Files','Directories','Bytes','OriginalUnchanged',
        'ChangesTruncated','Changes','WorkAdded','WorkRemoved','WorkTypeChanged','WorkContentChanged','WorkMetadataOnly','ReferenceContentHash','SourceBeforeContentHash',
        'SourceAfterContentHash','SourceBeforeMetadataHash','SourceAfterMetadataHash','WorkContentHash','WorkMetadataHash')
    $expectedContent=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    [void]$expectedContent.Add('backend/all/all.go');[void]$expectedContent.Add('cmd/all/all.go')
    $expectedMetadata=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    [void]$expectedMetadata.Add('backend/all');[void]$expectedMetadata.Add('cmd/all')
    if ($Scope.Changes -isnot [array] -or $Scope.Changes.Count -lt 2 -or $Scope.Changes.Count -gt 4 -or
        $Scope.ChangesTruncated -isnot [bool] -or $Scope.ChangesTruncated) { throw 'Exact bounded fresh scope change list required.' }
    $metadataList=[Collections.Generic.List[string]]::new()
    foreach ($change in $Scope.Changes) {
        Assert-Patch11ReceiptFields -Record $change -Required @('Path','Kind')
        if ($change.Path -isnot [string] -or $change.Path -cnotmatch '\A[a-z0-9/]+(?:\.go)?\z') { throw 'Malformed actual scope path.' }
        if ((Test-Patch11ExactString -Actual $change.Kind -Expected 'content') -and $expectedContent.Remove($change.Path)) { continue }
        if ((Test-Patch11ExactString -Actual $change.Kind -Expected 'metadata') -and $expectedMetadata.Remove($change.Path)) { $metadataList.Add($change.Path);continue }
        throw 'Unauthorized scope change path or kind.'
    }
    if ($expectedContent.Count -ne 0 -or -not (Test-Patch12ExactArray -Actual $metadataList.ToArray() -Expected $Allowed.MetadataOnlyPaths)) { throw 'Fresh scope path list differs from allowed diff.' }
    Assert-Patch08Scope -Comparison $Scope -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go')
    foreach ($fieldName in @('ReferenceContentHash','SourceBeforeContentHash','SourceAfterContentHash','SourceBeforeMetadataHash','SourceAfterMetadataHash','WorkContentHash','WorkMetadataHash')) {
        if ($Scope.$fieldName -isnot [string] -or $Scope.$fieldName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Malformed actual scope digest.' }
    }
    if (-not (Test-Patch11ExactString -Actual $Scope.Id -Expected 'SRC-13') -or
        -not (Test-Patch11ExactString -Actual $Scope.Status -Expected 'PASS') -or -not (Test-Patch11ExactString -Actual $Scope.Stage -Expected 'complete') -or
        -not (Test-Patch11ExactString -Actual $Scope.Profile -Expected $Allowed.Profile) -or -not (Test-Patch11ExactString -Actual $Scope.Version -Expected $Allowed.Version) -or
        -not (Test-Patch11ExactString -Actual $Scope.Commit -Expected $Allowed.SourceCommit) -or -not (Test-Patch11ExactString -Actual $Scope.AuthenticatedDigest -Expected $Allowed.AuthenticatedDigest) -or
        $Scope.OriginalUnchanged -isnot [bool] -or -not $Scope.OriginalUnchanged -or
        $Scope.Files -ne $Copy.Files -or $Scope.Directories -ne $Copy.Directories -or $Scope.Bytes -ne $Copy.Bytes -or
        -not (Test-Patch11ExactString -Actual $Scope.ReferenceContentHash -Expected '4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f') -or
        -not (Test-Patch11ExactString -Actual $Scope.ReferenceContentHash -Expected $Copy.ReferenceContentHash) -or
        -not (Test-Patch11ExactString -Actual $Scope.SourceBeforeContentHash -Expected $Copy.SourceBeforeContentHash) -or
        -not (Test-Patch11ExactString -Actual $Scope.SourceAfterContentHash -Expected $Scope.SourceBeforeContentHash) -or
        -not (Test-Patch11ExactString -Actual $Scope.SourceBeforeMetadataHash -Expected $Copy.SourceBeforeMetadataHash) -or
        -not (Test-Patch11ExactString -Actual $Scope.SourceAfterMetadataHash -Expected $Scope.SourceBeforeMetadataHash) -or
        -not (Test-Patch11ExactString -Actual $Scope.WorkContentHash -Expected $Allowed.WorkContentHash) -or
        -not (Test-Patch11ExactString -Actual $Scope.WorkMetadataHash -Expected $Allowed.WorkMetadataHash)) { throw 'Fresh signed scope differs from authenticated copy or allowed diff.' }
}
function Get-Patch12ScopeDiagnostic {
    # Safe bounded diagnostics only. Never include arbitrary path, source
    # text, digest bytes, exception text or remote response bodies.
    param([object]$Scope,[object]$Copy,[object]$Allowed,[int]$HelperBudget,[long]$ElapsedMs)
    $scopeStatus='UNKNOWN';$scopeStage='unknown';$reasonCode='UNKNOWN'
    foreach ($candidate in @('PASS','BLOCKED','FAIL')) { if (Test-Patch11ExactString -Actual $Scope.Status -Expected $candidate) {$scopeStatus=$candidate} }
    foreach ($candidate in @('isolation','lock','paths','baseline','proof','reference','compare','complete')) { if (Test-Patch11ExactString -Actual $Scope.Stage -Expected $candidate) {$scopeStage=$candidate} }
    if ($null -eq $Scope.Reason) {$reasonCode='NONE'}
    elseif (Test-Patch11ExactString -Actual $Scope.Reason -Expected 'Original source content or baseline metadata changed; do not build.') {$reasonCode='ORIGINAL_CHANGED'}
    elseif (Test-Patch11ExactString -Actual $Scope.Reason -Expected 'Source comparison refused; see Stage. Do not build without successful verification.') {$reasonCode='COMPARISON_REFUSED'}
    elseif (Test-Patch11ExactString -Actual $Scope.Reason -Expected 'Owned verification stage cleanup could not be safely confirmed.') {$reasonCode='CLEANUP_REFUSED'}
    $counts=[ordered]@{}
    foreach ($fieldName in @('Files','Directories','Bytes','WorkAdded','WorkRemoved','WorkContentChanged','WorkTypeChanged','WorkMetadataOnly')) {
        $value=$Scope.$fieldName
        $counts[$fieldName]=if (($value -is [int] -or $value -is [long]) -and $value -ge 0 -and $value -le 512MB) {[long]$value} else {$null}
    }
    $contentPaths=[Collections.Generic.List[string]]::new();$metadataPaths=[Collections.Generic.List[string]]::new()
    $shapeValid=$Scope.Changes -is [array] -and $Scope.Changes.Count -le 512
    $fieldNamesValid=$shapeValid
    if ($shapeValid) {
        foreach ($change in $Scope.Changes) {
            try { Assert-Patch11ReceiptFields -Record $change -Required @('Path','Kind') }
            catch {$fieldNamesValid=$false;continue}
            if ($change.Path -isnot [string]) {$fieldNamesValid=$false;continue}
            if (Test-Patch11ExactString -Actual $change.Kind -Expected 'content') {$contentPaths.Add($change.Path)}
            elseif (Test-Patch11ExactString -Actual $change.Kind -Expected 'metadata') {$metadataPaths.Add($change.Path)}
        }
    }
    return [pscustomobject][ordered]@{
        Status=$scopeStatus;Stage=$scopeStage;ReasonCode=$reasonCode;HelperBudgetSeconds=$HelperBudget;ElapsedMs=$ElapsedMs
        OriginalUnchanged=($Scope.OriginalUnchanged -is [bool] -and $Scope.OriginalUnchanged)
        ChangesTruncated=($Scope.ChangesTruncated -is [bool] -and $Scope.ChangesTruncated)
        ChangesArray=$shapeValid;ChangeFieldsValid=$fieldNamesValid;ChangesCount=if ($shapeValid) {$Scope.Changes.Count} else {$null}
        Counts=$counts;IdMatch=(Test-Patch11ExactString -Actual $Scope.Id -Expected 'SRC-13')
        ProfileMatch=(Test-Patch11ExactString -Actual $Scope.Profile -Expected $Allowed.Profile)
        VersionMatch=(Test-Patch11ExactString -Actual $Scope.Version -Expected $Allowed.Version)
        CommitMatch=(Test-Patch11ExactString -Actual $Scope.Commit -Expected $Allowed.SourceCommit)
        AuthenticatedDigestMatch=(Test-Patch11ExactString -Actual $Scope.AuthenticatedDigest -Expected $Allowed.AuthenticatedDigest)
        SourceCountsMatch=($Scope.Files -eq $Copy.Files -and $Scope.Directories -eq $Copy.Directories -and $Scope.Bytes -eq $Copy.Bytes)
        ReviewedReferenceMatch=(Test-Patch11ExactString -Actual $Scope.ReferenceContentHash -Expected '4c2a9d9707691d6466e056f580c24e5eb200105c3e568743ff20973ebffd713f')
        ReferenceCopyMatch=(Test-Patch11ExactString -Actual $Scope.ReferenceContentHash -Expected $Copy.ReferenceContentHash)
        OriginalBeforeContentMatch=(Test-Patch11ExactString -Actual $Scope.SourceBeforeContentHash -Expected $Copy.SourceBeforeContentHash)
        OriginalAfterContentMatch=(Test-Patch11ExactString -Actual $Scope.SourceAfterContentHash -Expected $Scope.SourceBeforeContentHash)
        OriginalBeforeMetadataMatch=(Test-Patch11ExactString -Actual $Scope.SourceBeforeMetadataHash -Expected $Copy.SourceBeforeMetadataHash)
        OriginalAfterMetadataMatch=(Test-Patch11ExactString -Actual $Scope.SourceAfterMetadataHash -Expected $Scope.SourceBeforeMetadataHash)
        WorkContentMatch=(Test-Patch11ExactString -Actual $Scope.WorkContentHash -Expected $Allowed.WorkContentHash)
        WorkMetadataMatch=(Test-Patch11ExactString -Actual $Scope.WorkMetadataHash -Expected $Allowed.WorkMetadataHash)
        ContentPathListMatch=(Test-Patch12ExactArray -Actual $contentPaths.ToArray() -Expected @('backend/all/all.go','cmd/all/all.go'))
        MetadataPathListMatch=(Test-Patch12ExactArray -Actual $metadataPaths.ToArray() -Expected $Allowed.MetadataOnlyPaths)
        GateFailure='NONE'
    }
}
function Test-CoreSourceUnchanged {
    <#
    .SYNOPSIS
    Independently verify the complete signed original source and exactly
    allowed Core work patch, after PATCH-11. Receipts are not proof by
    themselves; rerun full SRC-13 signed reference/manifest verification,
    compare actual registry byte pins and explicit protected-area file hashes.
    No patch, formatter rerun, Go module resolver or upstream build; the
    accepted SRC-13 trusted helper creates only its own private reference.
    Non-runtime static evidence only; no driver/Drive data/credentials.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object]$Manifest,
        [Parameter(Mandatory)][ValidateNotNull()][object]$VerifiedCopy,
        [Parameter(Mandatory)][ValidateNotNull()][object]$Diff,
        [Parameter(Mandatory)][ValidateNotNull()][object]$AllowedEvidence,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(30,120)][int]$TimeoutSeconds=90,
        [ValidateRange(5,20)][int]$VerificationTimeoutSeconds=10,
        [ValidateRange(10,100)][int]$HelperTimeoutSeconds=45
    )
    $r=[ordered]@{Id='PATCH-12';Status='BLOCKED';Stage='input';Valid=$false;Profile=$null;Version=$null;SourceCommit=$null;AuthenticatedDigest=$null
        DiffSha256=$null;ChangedPaths=@();ChangedCount=0;MetadataOnlyPaths=@();OriginalUnchanged=$false;CoreSourceUnchanged=$false;OnlyImportBlocksChanged=$false
        SourceScopeRechecked=$false;FreshScopeCompleted=$false;UnauthorizedProtectedChanges=@();ScopeDiagnostic=$null;ScopeHelperBudgetSeconds=$null;ScopeBudgetInfo=$null;ReferenceContentHash=$null;OriginalContentHash=$null;OriginalMetadataHash=$null;WorkContentHash=$null;WorkMetadataHash=$null
        SourceFiles=$null;SourceDirectories=$null;SourceBytes=$null;ProtectedChecks=@();ProtectedCount=0;RegistryChecks=@()
        NoPatch=$true;NoBuild=$true;FormatterRerun=$false;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    try {
        if (-not $IsWindows) { throw 'Private Windows lab required.' }
        # PATCH-11 v2 checks manifest field names and ASCII module selectors
        # before invoking its pure plan. Do the same gate before our plan.
        $allowed=Test-AllowedChangedPaths -Diff $Diff -Manifest $Manifest
        Assert-Patch12AllowedReceipt -Allowed $AllowedEvidence -Fresh $allowed
        $plan=@(New-Patch10Plan -Manifest $Manifest)
        $ref=$plan[0].Generated
        if (-not (Test-Patch11ExactString -Actual $ref.Profile -Expected 'core')) { throw 'Exact Core profile scope required.' }
        $r.Profile=$ref.Profile;$r.Version=$ref.Version;$r.SourceCommit=$ref.SourceCommit;$r.AuthenticatedDigest=$ref.AuthenticatedDigest
        $workspace=ConvertTo-Patch12ExactLocalRoot -Root $WorkspaceRoot
        $labCanonical=ConvertTo-Patch12ExactLocalRoot -Root $LabRoot
        foreach ($protectedRoot in $ProtectedRoots) { $null=ConvertTo-Patch12ExactLocalRoot -Root $protectedRoot }
        $original=[IO.Path]::Combine($workspace,'upstream',$r.Version)
        $work=[IO.Path]::Combine($workspace,'work',$r.Profile,$r.Version)
        Assert-Patch12CopyIdentity -Copy $VerifiedCopy -Reference $ref -Original $original -Work $work
        $r.Stage='isolation'
        $canonical=$null;$isolationStatus=$null
        if (-not (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) -or
            -not (Test-Patch11ExactString -Actual $canonical -Expected $workspace) -or -not (Test-Patch11ExactString -Actual $isolationStatus -Expected 'Isolated')) { throw 'Dedicated private lab isolation did not pass.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($workspace))
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $workspace
        if (-not (Test-Patch11ExactString -Actual $lock['tag'] -Expected $r.Version) -or -not (Test-Patch11ExactString -Actual $lock['commit'] -Expected $r.SourceCommit) -or -not (Test-Patch11ExactString -Actual $lock['sha256'] -Expected $r.AuthenticatedDigest)) { throw 'Reviewed source lock mismatch.' }
        Assert-Src13CopyEvidence -Evidence $VerifiedCopy -Lock $lock -Source $original -Work $work -ProfileName $r.Profile
        $upstream=Resolve-Patch02ExactChild -Parent $workspace -Name 'upstream' -Directory $true
        $selectedOriginal=Resolve-Patch02ExactChild -Parent $upstream -Name $r.Version -Directory $true
        $workRoot=Resolve-Patch02ExactChild -Parent $workspace -Name 'work' -Directory $true
        $profileRoot=Resolve-Patch02ExactChild -Parent $workRoot -Name $r.Profile -Directory $true
        $selectedWork=Resolve-Patch02ExactChild -Parent $profileRoot -Name $r.Version -Directory $true
        if (-not (Test-Patch11ExactString -Actual $selectedOriginal -Expected $original) -or -not (Test-Patch11ExactString -Actual $selectedWork -Expected $work) -or -not (Test-PathWithinWorkspace -Path $original -WorkspaceRoot $workspace) -or
            -not (Test-PathWithinWorkspace -Path $work -WorkspaceRoot $workspace)) { throw 'Unsafe approved original or work root.' }
        $r.Stage='signed-scope'
        $r.ScopeBudgetInfo=[pscustomobject]@{Computed=$false;TotalSeconds=$TimeoutSeconds;ElapsedBeforeMs=$timer.ElapsedMilliseconds;VerificationSeconds=$VerificationTimeoutSeconds
            HelperMinSeconds=10;HelperMaxSeconds=$HelperTimeoutSeconds;ReserveSeconds=($VerificationTimeoutSeconds+10);Divisor=2}
        $budget=Get-Patch08Budget -Timer $timer -Total $TimeoutSeconds -Max $HelperTimeoutSeconds -Min 10 -Reserve ($VerificationTimeoutSeconds+10) -Divisor 2
        $r.ScopeBudgetInfo.Computed=$true;$r.ScopeHelperBudgetSeconds=$budget
        $scopeTimer=[Diagnostics.Stopwatch]::StartNew()
        $scope=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName $r.Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $VerifiedCopy -IncludeRelativeChanges -VerificationTimeoutSeconds $VerificationTimeoutSeconds -HelperTimeoutSeconds $budget
        $r.ScopeDiagnostic=Get-Patch12ScopeDiagnostic -Scope $scope -Copy $VerifiedCopy -Allowed $allowed -HelperBudget $budget -ElapsedMs $scopeTimer.ElapsedMilliseconds
        # Distinguish actual authenticated tamper observation from a generic
        # deadline/provider/unsafe-input refusal. Only safe reviewed relative
        # names may be reported on failure; never echo arbitrary diff paths.
        if ((Test-Patch11ExactString -Actual $scope.Id -Expected 'SRC-13') -and (Test-Patch11ExactString -Actual $scope.Status -Expected 'PASS') -and
            (Test-Patch11ExactString -Actual $scope.Stage -Expected 'complete') -and $scope.OriginalUnchanged -is [bool] -and $scope.OriginalUnchanged -and
            $scope.ChangesTruncated -is [bool] -and -not $scope.ChangesTruncated -and
            (Test-Patch11ExactString -Actual $scope.AuthenticatedDigest -Expected $r.AuthenticatedDigest) -and (Test-Patch11ExactString -Actual $scope.Commit -Expected $r.SourceCommit) -and
            (Test-Patch11ExactString -Actual $scope.ReferenceContentHash -Expected $VerifiedCopy.ReferenceContentHash) -and
            (Test-Patch11ExactString -Actual $scope.SourceAfterContentHash -Expected $VerifiedCopy.SourceBeforeContentHash)) {
            $r.FreshScopeCompleted=$true
            $protectedPins=@(Get-Patch12ProtectedPins)
            $pinNames=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach ($pinEntry in $protectedPins) { [void]$pinNames.Add($pinEntry.RelativePath) }
            $r.UnauthorizedProtectedChanges=[string[]]@($scope.Changes | Where-Object {
                (Test-Patch11ExactString -Actual $_.Kind -Expected 'content') -and $_.Path -is [string] -and $pinNames.Contains($_.Path)
            } | ForEach-Object {$_.Path})
        }
        try { Assert-Patch12Scope -Scope $scope -Copy $VerifiedCopy -Allowed $allowed }
        catch {
            # Map only reviewed literal messages to controlled diagnostic
            # categories; never expose an arbitrary exception/path.
            $code='OTHER'
            foreach ($pair in @(
                @{Message='Missing or ambiguous diff receipt.';Code='RECEIPT_FIELDS'},
                @{Message='Malformed receipt field name.';Code='RECEIPT_FIELDS'},
                @{Message='Missing, duplicate or case-ambiguous diff receipt field.';Code='RECEIPT_FIELDS'},
                @{Message='Exact bounded fresh scope change list required.';Code='CHANGE_LIST'},
                @{Message='Malformed actual scope path.';Code='CHANGE_PATH'},
                @{Message='Unauthorized scope change path or kind.';Code='CHANGE_PATH'},
                @{Message='Fresh scope path list differs from allowed diff.';Code='PATH_LIST'},
                @{Message='Work tree or immutable source diff exceeds patch scope.';Code='PATCH08_SCOPE'},
                @{Message='Unexpected work tree diff or metadata change.';Code='PATCH08_SCOPE'},
                @{Message='Incomplete or inconsistent work tree diff.';Code='PATCH08_SCOPE'},
                @{Message='Malformed actual scope digest.';Code='DIGEST'},
                @{Message='Fresh signed scope differs from authenticated copy or allowed diff.';Code='SCOPE_BINDING'}
            )) { if (Test-Patch11ExactString -Actual $_.Exception.Message -Expected $pair.Message) {$code=$pair.Code;break} }
            $r.ScopeDiagnostic.GateFailure=$code
            throw
        }

        $r.Stage='registries'
        $registryResults=[Collections.Generic.List[object]]::new()
        foreach ($entry in $plan) {
            if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Core source deadline exceeded.' }
            $category=Resolve-Patch02ExactChild -Parent $original -Name $entry.Kind -Directory $true
            $all=Resolve-Patch02ExactChild -Parent $category -Name 'all' -Directory $true
            $origPath=Resolve-Patch02ExactChild -Parent $all -Name 'all.go' -Directory $false
            $count=0
            foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($all)) {
                $count++;if ($count -gt 1 -or -not (Test-Patch11ExactString -Actual $child -Expected $origPath)) { throw 'Original registry directory changed.' }
            }
            if ($count -ne 1) { throw 'Original registry directory changed.' }
            $modPath=Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $entry.Kind
            $origBytes=Read-Patch02ExactFile -Path $origPath -ExpectedSHA256 $entry.Stock.SHA256 -ExpectedBytes $entry.Stock.Bytes -TimeoutSeconds 5
            $modBytes=Read-Patch02ExactFile -Path $modPath -ExpectedSHA256 $entry.Modified.SHA256 -ExpectedBytes $entry.Modified.Bytes -TimeoutSeconds 5
            $matched=@($allowed.Files | Where-Object { Test-Patch11ExactString -Actual $_.RelativePath -Expected $entry.RelativePath })
            if ($matched.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $matched[0].BeforeSHA256 -Expected $origBytes.SHA256) -or -not (Test-Patch11ExactString -Actual $matched[0].AfterSHA256 -Expected $modBytes.SHA256)) { throw 'Actual registry bytes differ from allowed diff.' }
            $registryResults.Add([pscustomobject]@{RelativePath=$entry.RelativePath;OriginalSHA256=$origBytes.SHA256;WorkSHA256=$modBytes.SHA256;OriginalBytes=$origBytes.Bytes;WorkBytes=$modBytes.Bytes;AllowedDiffSHA256=$matched[0].DiffSHA256;Verified=$true})
        }
        $r.Stage='protected-hashes'
        $checks=[Collections.Generic.List[object]]::new()
        foreach ($pin in @(Get-Patch12ProtectedPins)) {
            $originalFile=Get-Patch12ProtectedFileHash -Root $original -RelativePath $pin.RelativePath -Timer $timer -TimeoutSeconds $TimeoutSeconds
            $workFile=Get-Patch12ProtectedFileHash -Root $work -RelativePath $pin.RelativePath -Timer $timer -TimeoutSeconds $TimeoutSeconds
            if (-not (Test-Patch11ExactString -Actual $originalFile.GitBlobSHA1 -Expected $pin.GitBlobSHA1) -or
                -not (Test-Patch11ExactString -Actual $workFile.GitBlobSHA1 -Expected $pin.GitBlobSHA1) -or
                -not (Test-Patch11ExactString -Actual $originalFile.SHA256 -Expected $workFile.SHA256) -or $originalFile.Bytes -ne $workFile.Bytes) { throw 'Protected representative source file differs from official source or work copy.' }
            $checks.Add([pscustomobject]@{Area=$pin.Area;RelativePath=$pin.RelativePath;OfficialGitBlobSHA1=$pin.GitBlobSHA1;OriginalSHA256=$originalFile.SHA256;WorkSHA256=$workFile.SHA256;Bytes=$originalFile.Bytes;Unchanged=$true})
        }
        if ($checks.Count -ne 11 -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Protected source hash evidence incomplete.' }
        # No output on failure includes raw content/user paths. The complete
        # successful evidence reports only reviewed relative paths and hashes.
        $r.DiffSha256=$allowed.DiffSha256;$r.ChangedPaths=[string[]]$allowed.ChangedPaths;$r.ChangedCount=$allowed.ChangedCount;$r.MetadataOnlyPaths=[string[]]$allowed.MetadataOnlyPaths
        $r.ReferenceContentHash=$scope.ReferenceContentHash;$r.OriginalContentHash=$scope.SourceAfterContentHash;$r.OriginalMetadataHash=$scope.SourceAfterMetadataHash
        $r.WorkContentHash=$scope.WorkContentHash;$r.WorkMetadataHash=$scope.WorkMetadataHash;$r.SourceFiles=$scope.Files;$r.SourceDirectories=$scope.Directories;$r.SourceBytes=$scope.Bytes
        $r.RegistryChecks=$registryResults.ToArray();$r.ProtectedChecks=$checks.ToArray();$r.ProtectedCount=$checks.Count
        $r.OriginalUnchanged=$true;$r.CoreSourceUnchanged=$true;$r.OnlyImportBlocksChanged=$true;$r.SourceScopeRechecked=$true;$r.Valid=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Core source integrity check refused or incomplete; see Stage. Do not build.'
    }
    return [pscustomobject]$r
}
