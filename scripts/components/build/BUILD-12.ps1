#requires -Version 7.2
# BUILD-12 hashes only the three real accepted BUILD-08 materialized artifacts.
# COM-09 accepted SHA-256 reference; bounded same-handle incremental digest
# extends the utility for large binaries and strict no-reparse/hardlink guards.
# No Rclone execution, PE execution, build, install or artifact fetch here.
$script:Build12RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Build12Profiles {
    return ,([string[]]@('stock','core','plus'))
}
function Get-Build12ArtifactName {
    param([Alias('Profile')][string]$ProfileName)
    switch -CaseSensitive ($ProfileName) {
        'stock' {return 'rclone-stock.exe'}
        'core' {return 'rclone-lite-core.exe'}
        'plus' {return 'rclone-lite-plus.exe'}
        default {throw 'BUILD-12 unknown artifact profile.'}
    }
}
function Resolve-Build12OrdinaryDistChild {
    param([string]$WorkspaceRoot,[string]$FileName,[switch]$AllowMissing)
    # Caller establishes accepted marked, fixed-local isolated BUILD-08 root.
    # Literal exact casing also excludes lexical/linguistic path aliases.
    if ($FileName -cnotmatch '\A(?:rclone-stock\.exe|rclone-lite-core\.exe|rclone-lite-plus\.exe|SHA256SUMS\.txt|\.SHA256SUMS-[0-9a-f]{32}\.partial)\z') { throw 'BUILD-12 exact allowed dist filename required.' }
    $dist=Join-Path $WorkspaceRoot 'dist'
    if (!(Test-PathWithinWorkspace -Path $dist -WorkspaceRoot $WorkspaceRoot) -or !(Test-GgdpWorkspaceDirectory -Path $dist)) { throw 'BUILD-12 unsafe dist directory.' }
    $expected=[IO.Path]::Combine($dist,$FileName)
    if (!(Test-PathWithinWorkspace -Path $expected -WorkspaceRoot $WorkspaceRoot)) { throw 'BUILD-12 unsafe dist path.' }
    $match=$null;$count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($dist)) {
        $count++;if ($count -gt 256) { throw 'BUILD-12 dist enumeration cap exceeded.' }
        if ([string]::Equals([IO.Path]::GetFileName($entry),$FileName,[StringComparison]::OrdinalIgnoreCase)) {
            if ($null -ne $match -or ![string]::Equals($entry,$expected,[StringComparison]::Ordinal)) { throw 'BUILD-12 case alias or duplicate entry.' }
            $match=$entry
        }
    }
    if ($null -eq $match) {
        if ($AllowMissing) { return $expected }
        throw 'BUILD-12 required dist file missing.'
    }
    $attributes=[IO.File]::GetAttributes($match)
    if ($attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Device)) { throw 'BUILD-12 unsafe dist file entry.' }
    return $match
}
function Open-Build12ReadGuard {
    param([string]$Path,[long]$Cap)
    # Reuse already accepted PATCH-09 native OPEN_REPARSE_POINT guard: regular
    # one-link file only, read share denies writes/delete. This is data-only.
    if ($Cap -lt 1 -or $Cap -gt 512MB -or !(Get-Command Get-Patch09NativeType -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-12 verified native read guard unavailable.' }
    $native=Get-Patch09NativeType
    return $native::OpenReadGuard($Path,$Cap)
}
function Get-Build12LockedHash {
    param([IO.Stream]$Stream,[long]$ExpectedBytes,[ValidateRange(1,45)][int]$TimeoutSeconds=20)
    if ($ExpectedBytes -lt 1 -or $ExpectedBytes -gt 512MB -or !$Stream.CanRead -or !$Stream.CanSeek -or $Stream.Length -ne $ExpectedBytes) { throw 'BUILD-12 guarded file size mismatch.' }
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $hasher=[Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
    $buffer=[byte[]]::new(1048576);[long]$total=0
    try {
        $Stream.Position=0
        while ($total -lt $ExpectedBytes) {
            $remaining=[int]([Math]::Max(0,$TimeoutSeconds*1000-$timer.ElapsedMilliseconds))
            if ($remaining -lt 1) { throw 'BUILD-12 artifact hash deadline.' }
            $limit=[int][Math]::Min($buffer.Length,$ExpectedBytes-$total)
            $pending=$Stream.ReadAsync($buffer,0,$limit)
            if (!$pending.Wait($remaining)) { throw 'BUILD-12 guarded read deadline.' }
            $count=$pending.GetAwaiter().GetResult()
            if ($count -lt 1) { throw 'BUILD-12 guarded file read truncated.' }
            $hasher.AppendData($buffer,0,$count);$total+=$count
        }
        if ($total -ne $ExpectedBytes -or $Stream.Length -ne $ExpectedBytes -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'BUILD-12 guarded file changed or timed out.' }
        return ([Convert]::ToHexString($hasher.GetHashAndReset())).ToLowerInvariant()
    } finally { $hasher.Dispose() }
}
function Assert-Build12Com09 {
    $repoRoot=Resolve-Build01Root -Root $script:Build12RepoRoot
    $path=Join-Path $repoRoot 'reports/com/COM-09.json'
    if (!(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repoRoot)) { throw 'BUILD-12 unsafe COM-09 prerequisite.' }
    $report=Read-Build01ExactJson -Path $path -MaxBytes 1MB
    if ($report.id -cne 'COM-09' -or $report.issue -ne 39 -or $report.status -cne 'PASS' -or
        $report.source_head -cne '71ca86bf46dc8b42bbd4398cd57a9a6d0c11048d' -or
        $report.tested_blob_shas['scripts/components/com/COM-09.ps1'] -cne '325165a0fcfd280736dbc297957cd8c353bb6f5d' -or
        !(Get-Command Get-Sha256 -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-12 accepted exact COM-09 prerequisite missing.' }
}
function Assert-Build12Build08Evidence {
    # Conditional until raw #88 completed. Reviewed PR335 candidate report
    # binds actual historical run; final acceptance run is separately checked
    # by Main before publication. No fixture/status-only substitute.
    $root=Resolve-Build01Root -Root $script:Build12RepoRoot
    $reports=Resolve-Patch02ExactChild -Parent $root -Name 'reports' -Directory $true
    $buildReports=Resolve-Patch02ExactChild -Parent $reports -Name 'build' -Directory $true
    $path=Resolve-Patch02ExactChild -Parent $buildReports -Name 'BUILD-08.json' -Directory $false
    $guard=Open-Build12ReadGuard -Path $path -Cap 9306
    try {
        if ($guard.Length -ne 9125 -and $guard.Length -ne 9306) {throw 'BUILD-12 exact BUILD-08 report length mismatch.'}
        $bytes=[byte[]]::new([int]$guard.Length);$offset=0;$clock=[Diagnostics.Stopwatch]::StartNew()
        while ($offset -lt $bytes.Length) {
            $remaining=[int][Math]::Max(0,5000-$clock.ElapsedMilliseconds)
            if ($remaining -lt 1) {throw 'BUILD-12 bounded BUILD-08 report read deadline.'}
            $pending=$guard.ReadAsync($bytes,$offset,$bytes.Length-$offset)
            if (!$pending.Wait($remaining)) {throw 'BUILD-12 bounded BUILD-08 report read deadline.'}
            $got=$pending.GetAwaiter().GetResult()
            if ($got -lt 1) {throw 'BUILD-12 truncated BUILD-08 report.'};$offset+=$got
        }
        if ($guard.Length -ne $bytes.Length -or $clock.ElapsedMilliseconds -ge 5000) {throw 'BUILD-12 guarded BUILD-08 report changed/timed out.'}
        $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $bytes -ExpectedBytes 9125 -Newlines 181 -ExpectedBlob 'c25cccb49fa0c0a8bfacab911a6742e1ec4e5416' -ExpectedSHA256 '639073ce981d7177bd2776d549aed544a47526410a9f1985a91e29055ba00f25' -Kind 'BUILD-08'
        $json=[Text.UTF8Encoding]::new($false,$true).GetString($canonical)
        $parse=@{InputObject=$json;AsHashtable=$true;Depth=32;ErrorAction='Stop'}
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {$parse.DateKind='String'}
        $report=ConvertFrom-Json @parse
    } finally {$guard.Dispose()}
    if ($report.id -cne 'BUILD-08' -or $report.issue -ne 88 -or $report.status -cne 'PASS' -or
        $report.tested_head -cne 'fb620f6ee5d52675efe94f07b12a894979463def' -or
        $report.tested_blob_shas['scripts/components/build/BUILD-08.ps1'] -cne '35ff88db8ce206e3f49e6b71f6445fe1ee76bbef' -or
        $report.tested_blob_shas['tests/unit/BUILD-08.Tests.ps1'] -cne '5d8a12eafb09bafbc68d1f58300e3cb37546836f' -or
        $report.tested_blob_shas['tests/runtime/BUILD-08.ArtifactLab.ps1'] -cne 'da41465ce4551b84ae71a7df2b735346da2443d5' -or
        $report.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52808373302' -or
        $report.manualLab.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52808477082' -or
        $report.manualLab.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52808477082/job/163463805605' -or
        $report.manualLab.workflowBlob -cne 'b77cb44dccc89d23a53cee1023dbf68d954b76cc' -or
        $report.manualLab.artifact.id -ne 18265220633 -or $report.manualLab.artifact.digest -cne 'sha256:1309ec1a05757d93078fabbeef4aeb3c451f1dcf866d1891bb63f46ac856f56e') {throw 'BUILD-12 accepted BUILD-08 report metadata mismatch.'}
    $proof=$report.actualVerifiedMetadata
    if ($proof.Id -cne 'BUILD-08' -or $proof.Status -cne 'PASS' -or $proof.Task -cne '088' -or
        $proof.Head -cne $report.tested_head -or $proof.RunId -cne '52808477082' -or
        $proof.Artifacts -isnot [array] -or $proof.Artifacts.Count -ne 3 -or $proof.Transfers -isnot [array] -or $proof.Transfers.Count -ne 3) {throw 'BUILD-12 actual historical retained artifact proof missing.'}
    foreach ($key in @('ProtectedSentinelUnchanged','NoExecution','NoBuild','NoInstall')) {
        if ($proof[$key] -isnot [bool] -or !$proof[$key]) {throw 'BUILD-12 historical verification scope mismatch.'}
    }
    $names=Get-Build12Profiles
    for ($i=0;$i -lt 3;$i++) {
        $name=$names[$i];$pin=Get-Build08AcceptedArtifact -Profile $name
        $artifact=$proof.Artifacts[$i];$download=$proof.Transfers[$i].Download;$material=$proof.Transfers[$i].Materialized
        if ($artifact.Id -cne 'BUILD-08' -or $artifact.Status -cne 'PASS' -or $artifact.Profile -cne $name -or
            $artifact.NoExecution -isnot [bool] -or !$artifact.NoExecution -or $download.Profile -cne $name -or
            $material.Profile -cne $name -or $material.NoExecution -isnot [bool] -or !$material.NoExecution -or
            $material.ArchiveId -cne $pin.ArtifactId -or $material.Member -cne (Get-Build12ArtifactName -Profile $name)) {throw 'BUILD-12 historical profile proof mismatch.'}
        foreach ($key in @('Artifact','Bytes','Sha256','RunId','TestedHead','DispatchHead','ArtifactId','ArchiveBytes','ArchiveSha256')) {
            if ($artifact[$key] -cne $pin.$key) {throw 'BUILD-12 historical BUILD-08 artifact differs from exact accepted pin.'}
        }
        foreach ($key in @('RunId','TestedHead','DispatchHead','ArtifactId','ArchiveBytes','ArchiveSha256')) {
            if ($download[$key] -cne $pin.$key) {throw 'BUILD-12 historical transfer differs from exact accepted pin.'}
        }
        foreach ($key in @('Artifact','Bytes','Sha256','ArchiveBytes','ArchiveSha256')) {
            if ($material[$key] -cne $pin.$key) {throw 'BUILD-12 historical materialized artifact differs from exact accepted pin.'}
        }
    }
    return [pscustomobject]@{Id='BUILD-08';ReportGitBlob='c25cccb49fa0c0a8bfacab911a6742e1ec4e5416';ReportSha256='639073ce981d7177bd2776d549aed544a47526410a9f1985a91e29055ba00f25';TestedHead=$report.tested_head;RunId=$proof.RunId;SourceCandidateVerified=$true;AllHistoricalTransfersMatch=$true}
}
function Open-Build12VerifiedArtifact {
    param([object]$Receipt,[string]$WorkspaceRoot,[ValidateRange(1,45)][int]$TimeoutSeconds=20)
    if ($null -eq $Receipt -or $Receipt.Id -cne 'BUILD-08' -or $Receipt.Status -cne 'PASS' -or $Receipt.Stage -cne 'complete' -or
        $Receipt.NoExecution -isnot [bool] -or !$Receipt.NoExecution -or $Receipt.RuntimeVerified -isnot [bool] -or $Receipt.RuntimeVerified -or
        $Receipt.Sha256 -isnot [string] -or $Receipt.Sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or $Receipt.Bytes -lt 1 -or $Receipt.Bytes -gt 512MB) { throw 'BUILD-12 fresh actual BUILD-08 artifact proof required.' }
    $pin=Get-Build08AcceptedArtifact -Profile $Receipt.Profile
    $fileName=Get-Build12ArtifactName -Profile $Receipt.Profile
    $path=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $WorkspaceRoot -FileName $fileName
    if (![string]::Equals($Receipt.Path,$path,[StringComparison]::Ordinal) -or $Receipt.Artifact -cne ('dist/'+$fileName) -or
        $Receipt.Sha256 -cne $pin.Sha256 -or $Receipt.Bytes -ne $pin.Bytes -or $Receipt.RunId -cne $pin.RunId -or
        $Receipt.TestedHead -cne $pin.TestedHead -or $Receipt.DispatchHead -cne $pin.DispatchHead -or $Receipt.ArtifactId -cne $pin.ArtifactId -or
        $Receipt.ArtifactName -cne $pin.ArtifactName -or $Receipt.ArchiveSha256 -cne $pin.ArchiveSha256 -or $Receipt.ArchiveBytes -ne $pin.ArchiveBytes -or
        $Receipt.Tag -cne $pin.Tag -or $Receipt.Commit -cne $pin.Commit) { throw 'BUILD-12 actual receipt differs from accepted build pin.' }
    $guard=Open-Build12ReadGuard -Path $path -Cap 512MB
    $successful=$false
    try {
        $digest=Get-Build12LockedHash -Stream $guard -ExpectedBytes $Receipt.Bytes -TimeoutSeconds $TimeoutSeconds
        if ($digest -cne $Receipt.Sha256) { throw 'BUILD-12 actual guarded digest disagrees with accepted executable.' }
        $record=[pscustomobject]@{Profile=$Receipt.Profile;Artifact=$Receipt.Artifact;FileName=$fileName;Bytes=$guard.Length;Sha256=$digest;RunId=$Receipt.RunId;TestedHead=$Receipt.TestedHead;DispatchHead=$Receipt.DispatchHead;ArtifactId=$Receipt.ArtifactId;ArtifactName=$Receipt.ArtifactName;ArchiveBytes=$Receipt.ArchiveBytes;ArchiveSha256=$Receipt.ArchiveSha256;Tag=$Receipt.Tag;Commit=$Receipt.Commit}
        $successful=$true
        return [pscustomobject]@{Guard=$guard;Record=$record}
    } finally {if (!$successful) {$guard.Dispose()}}
}
function Close-Build12ArtifactGroup {
    param([AllowNull()][object]$Group)
    if ($null -ne $Group) { foreach ($entry in $Group.Items) { if ($null -ne $entry.Guard) {$entry.Guard.Dispose()} } }
}
function Open-Build12ActualGroup {
    param([string]$WorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots,[ValidateRange(1,45)][int]$TimeoutSeconds=20)
    # Fresh independent #88 group proof plus native held guards for checksum
    # creation and revalidation. No caller-supplied artifact receipts/pins.
    $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    Assert-Build12Com09
    $historical=Assert-Build12Build08Evidence
    $prior=Test-Build08Artifacts -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
    if ($prior.Id -cne 'BUILD-08' -or $prior.Status -cne 'PASS' -or $prior.Artifacts.Count -ne 3 -or !$prior.NoExecution -or $prior.RuntimeVerified) { throw 'BUILD-12 actual three-artifact verification missing.' }
    $items=[Collections.Generic.List[object]]::new()
    $ok=$false
    try {
        $profiles=Get-Build12Profiles
        for ($i=0;$i -lt $profiles.Count;$i++) {
            if (![string]::Equals($prior.Artifacts[$i].Profile,$profiles[$i],[StringComparison]::Ordinal)) { throw 'BUILD-12 artifact order/profile mismatch.' }
            $items.Add((Open-Build12VerifiedArtifact -Receipt $prior.Artifacts[$i] -WorkspaceRoot $root -TimeoutSeconds $TimeoutSeconds))
        }
        $ok=$true
        return [pscustomobject]@{Root=$root;Items=$items.ToArray();Records=@($items | ForEach-Object {$_.Record});HistoricalEvidence=$historical}
    } finally {
        if (!$ok) { foreach ($entry in $items) {$entry.Guard.Dispose()} }
    }
}
function New-Build12ManifestBytes {
    param([object[]]$Records)
    $profiles=Get-Build12Profiles
    if ($Records.Count -ne $profiles.Count) { throw 'BUILD-12 checksum list requires exactly three records.' }
    $lines=[Collections.Generic.List[string]]::new()
    for ($i=0;$i -lt $profiles.Count;$i++) {
        $name=Get-Build12ArtifactName -Profile $profiles[$i]
        $record=$Records[$i]
        if ($record.Profile -isnot [string] -or ![string]::Equals($record.Profile,$profiles[$i],[StringComparison]::Ordinal) -or
            $record.FileName -isnot [string] -or ![string]::Equals($record.FileName,$name,[StringComparison]::Ordinal) -or
            $record.Sha256 -isnot [string] -or $record.Sha256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'BUILD-12 checksum record identity/format invalid.' }
        $lines.Add($record.Sha256+'  '+$name)
    }
    # GNU sha256sum text format, fixed order stock/core/plus, relative basename,
    # UTF-8 strict LF no BOM. No private absolute paths or dates.
    return ,([Text.UTF8Encoding]::new($false,$true).GetBytes(($lines -join [char]10)+[char]10))
}
function ConvertFrom-Build12ManifestBytes {
    param([byte[]]$Bytes)
    if ($Bytes.Length -lt 1 -or $Bytes.Length -gt 1024) { throw 'BUILD-12 checksum manifest bound invalid.' }
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($Bytes)
    $lines=$text.Split([char]10)
    if ($lines.Count -ne 4 -or $lines[3] -cne '') { throw 'BUILD-12 checksum manifest must have exactly three LF lines.' }
    $profiles=Get-Build12Profiles
    $records=[Collections.Generic.List[object]]::new()
    for ($i=0;$i -lt 3;$i++) {
        if ($lines[$i] -cnotmatch '\A([0-9a-f]{64})  ([a-z0-9.-]+)\z') { throw 'BUILD-12 malformed checksum line.' }
        $name=Get-Build12ArtifactName -Profile $profiles[$i]
        if (![string]::Equals($Matches[2],$name,[StringComparison]::Ordinal)) { throw 'BUILD-12 duplicate, missing or unexpected checksum filename/order.' }
        $records.Add([pscustomobject]@{Profile=$profiles[$i];FileName=$name;Sha256=$Matches[1]})
    }
    $canonical=New-Build12ManifestBytes -Records $records.ToArray()
    if ([Convert]::ToBase64String($canonical) -cne [Convert]::ToBase64String($Bytes)) { throw 'BUILD-12 noncanonical checksum manifest.' }
    return ,($records.ToArray())
}
function Read-Build12SmallGuardedBytes {
    param([string]$Path)
    $guard=Open-Build12ReadGuard -Path $Path -Cap 1024
    try {
        if ($guard.Length -lt 1 -or $guard.Length -gt 1024) { throw 'BUILD-12 checksum manifest outside bound.' }
        $bytes=[byte[]]::new([int]$guard.Length);$position=0;$clock=[Diagnostics.Stopwatch]::StartNew()
        while ($position -lt $bytes.Length) {
            $remaining=[int]([Math]::Max(0,5000-$clock.ElapsedMilliseconds))
            if ($remaining -lt 1) { throw 'BUILD-12 bounded manifest read timeout.' }
            $pending=$guard.ReadAsync($bytes,$position,$bytes.Length-$position)
            if (!$pending.Wait($remaining)) { throw 'BUILD-12 bounded manifest read timeout.' }
            $got=$pending.GetAwaiter().GetResult()
            if ($got -le 0) { throw 'BUILD-12 checksum manifest truncated.' };$position+=$got
        }
        if ($guard.Length -ne $bytes.Length) { throw 'BUILD-12 checksum manifest changed.' }
        # Reuse actual accepted COM-09 on this tiny read-guarded manifest;
        # large executable hashing above is explicitly incremental/time bound.
        $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
        if ((Get-Sha256 -Path $Path) -cne $digest) { throw 'BUILD-12 COM-09 manifest digest mismatch.' }
        return [pscustomobject]@{Bytes=$bytes;SHA256=$digest}
    } finally {$guard.Dispose()}
}
function Write-Build12AtomicManifest {
    # Internal deterministic bytes helper; public Write-ArtifactChecksums
    # supplies only fresh actual verified group bytes. Never overwrite.
    param([string]$WorkspaceRoot,[byte[]]$Bytes)
    $null=ConvertFrom-Build12ManifestBytes -Bytes $Bytes
    $marked=Resolve-Build04Workspace -Root $WorkspaceRoot
    if (![string]::Equals($marked,$WorkspaceRoot,[StringComparison]::Ordinal)) { throw 'BUILD-12 exact marked fixed-local workspace required.' }
    $target=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $WorkspaceRoot -FileName 'SHA256SUMS.txt' -AllowMissing
    $expected=[Convert]::ToBase64String($Bytes);$disposition='unchanged'
    if (Test-Path -LiteralPath $target) {
        $old=Read-Build12SmallGuardedBytes -Path $target
        $null=ConvertFrom-Build12ManifestBytes -Bytes $old.Bytes
        if ([Convert]::ToBase64String($old.Bytes) -cne $expected) { throw 'BUILD-12 differing checksum manifest preserved; no overwrite.' }
    } else {
        $tempName='.SHA256SUMS-'+[guid]::NewGuid().ToString('N')+'.partial'
        $temp=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $WorkspaceRoot -FileName $tempName -AllowMissing
        $owned=$false
        try {
            $file=[IO.File]::Open($temp,'CreateNew','Write','None')
            $owned=$true
            try {$file.Write($Bytes,0,$Bytes.Length);$file.Flush($true)} finally {$file.Dispose()}
            $staged=Read-Build12SmallGuardedBytes -Path (Resolve-Build12OrdinaryDistChild -WorkspaceRoot $WorkspaceRoot -FileName $tempName)
            if ([Convert]::ToBase64String($staged.Bytes) -cne $expected) { throw 'BUILD-12 staged checksum bytes differ.' }
            $rechecked=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $WorkspaceRoot -FileName 'SHA256SUMS.txt' -AllowMissing
            if ($rechecked -cne $target -or (Test-Path -LiteralPath $target)) { throw 'BUILD-12 checksum target appeared; preserve it.' }
            [IO.File]::Move($temp,$target,$false)
            $owned=$false;$disposition='created'
        } finally {
            if ($owned) {
                # Remove only this unique temporary file in the same private
                # guarded dist; refuse cleanup if path identity is unsafe.
                $ownedPath=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $WorkspaceRoot -FileName $tempName
                if ([string]::Equals($ownedPath,$temp,[StringComparison]::Ordinal)) {
                    # Verify one-link ordinary owned temp before deletion. A
                    # zero-byte/interrupted unsafe temp is left in disposable lab.
                    $cleanupGuard=Open-Build12ReadGuard -Path $temp -Cap 1024
                    $cleanupGuard.Dispose()
                    [IO.File]::Delete($temp)
                }
            }
        }
    }
    $actual=Read-Build12SmallGuardedBytes -Path (Resolve-Build12OrdinaryDistChild -WorkspaceRoot $WorkspaceRoot -FileName 'SHA256SUMS.txt')
    $null=ConvertFrom-Build12ManifestBytes -Bytes $actual.Bytes
    if ([Convert]::ToBase64String($actual.Bytes) -cne $expected) { throw 'BUILD-12 checksum readback mismatch.' }
    return [pscustomobject]@{RelativePath='dist/SHA256SUMS.txt';Bytes=$actual.Bytes.Length;Sha256=$actual.SHA256;Disposition=$disposition}
}
function Get-ArtifactChecksum {
    [CmdletBinding()][OutputType([string])]
    param([Parameter(Mandatory,Position=0)][string]$Path,[Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,[ValidateRange(1,45)][int]$TimeoutSeconds=20)
    $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    Assert-Build12Com09
    $null=Assert-Build12Build08Evidence
    $target=Resolve-Build08Path -Path $Path -WorkspaceRoot $root
    $receipt=Test-ExecutableExists -Path $target.Path -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
    $entry=Open-Build12VerifiedArtifact -Receipt $receipt -WorkspaceRoot $root -TimeoutSeconds $TimeoutSeconds
    try {return $entry.Record.Sha256} finally {$entry.Guard.Dispose()}
}
function Write-ArtifactChecksums {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,[ValidateRange(1,45)][int]$TimeoutSeconds=20)
    $group=$null
    try {
        $group=Open-Build12ActualGroup -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        $bytes=New-Build12ManifestBytes -Records $group.Records
        $manifest=Write-Build12AtomicManifest -WorkspaceRoot $group.Root -Bytes $bytes
        return [pscustomobject]@{Id='BUILD-12';Status='PASS';Stage='complete';Manifest=$manifest;Artifacts=$group.Records;HistoricalEvidence=$group.HistoricalEvidence;NoExecution=$true;RuntimeVerified=$false}
    } finally {Close-Build12ArtifactGroup -Group $group}
}
function Test-ArtifactChecksums {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,[ValidateRange(1,45)][int]$TimeoutSeconds=20)
    # Fresh rehash from real files before any downstream use. No trust solely
    # in the prior SHA256SUMS or prior report. Failure throws, never fake PASS.
    $group=$null
    try {
        $group=Open-Build12ActualGroup -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        $path=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $group.Root -FileName 'SHA256SUMS.txt'
        $actual=Read-Build12SmallGuardedBytes -Path $path
        $records=ConvertFrom-Build12ManifestBytes -Bytes $actual.Bytes
        $expected=New-Build12ManifestBytes -Records $group.Records
        if ([Convert]::ToBase64String($actual.Bytes) -cne [Convert]::ToBase64String($expected)) { throw 'BUILD-12 checksum manifest differs from actual verified artifacts.' }
        return [pscustomobject]@{Id='BUILD-12';Status='PASS';Stage='complete';Manifest=[pscustomobject]@{RelativePath='dist/SHA256SUMS.txt';Bytes=$actual.Bytes.Length;Sha256=$actual.SHA256};Artifacts=$group.Records;HistoricalEvidence=$group.HistoricalEvidence;FreshRehashVerified=$true;NoExecution=$true;RuntimeVerified=$false}
    } finally {Close-Build12ArtifactGroup -Group $group}
}
