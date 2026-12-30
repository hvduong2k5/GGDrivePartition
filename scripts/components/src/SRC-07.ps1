#requires -Version 7.2
# Verify only dedicated lab source archives. Get-ReleaseChecksums (SRC-06)
# cryptographically authenticates the official SHA256SUMS; COM-10 compares bytes.
. (Join-Path $PSScriptRoot 'SRC-05.ps1')
. (Join-Path $PSScriptRoot 'SRC-06.ps1')
. (Join-Path $PSScriptRoot '../com/COM-09.ps1')
. (Join-Path $PSScriptRoot '../com/COM-10.ps1')

function Get-Src07AuthenticatedDigest {
    param([pscustomobject]$Signed,[string]$Tag,[string]$AssetName)
    # This internal gate consumes the result of SRC-06's fresh signature
    # verification. Public callers cannot pass in a manufactured PASS object.
    if ($null -eq $Signed -or $Signed.Id -cne 'SRC-06' -or $Signed.Status -cne 'PASS' -or
        $Signed.Version -cne $Tag -or $Signed.SourceUrl -cne "https://downloads.rclone.org/$Tag/SHA256SUMS" -or
        $Signed.KeySource -cne 'https://rclone.org/KEYS' -or
        $Signed.SignerFingerprint -cnotmatch '\A[0-9A-F]{40}\z' -or
        $Signed.PrimaryFingerprint -cnotmatch '\A[0-9A-F]{40}\z' -or
        $Signed.PrimaryFingerprint -cnotin @(Get-Src06TrustedFingerprints) -or
        [string]$Signed.SignatureHashAlgorithm -cnotin @('8','9','10','11') -or
        $Signed.Checksums -isnot [System.Collections.IDictionary]) {
        throw 'Official signed checksum provenance is missing or invalid.'
    }
    $keys=@($Signed.Checksums.Keys | Where-Object { $_ -is [string] -and $_ -ieq $AssetName })
    if ($keys.Count -ne 1 -or $keys[0] -cne $AssetName) { throw 'Exact artifact filename is missing or ambiguous in authenticated SHA256SUMS.' }
    $digest=$Signed.Checksums[$AssetName]
    if ($digest -isnot [string] -or $digest -cnotmatch '\A[0-9A-Fa-f]{64}\z') { throw 'Authenticated artifact digest is invalid.' }
    return $digest.ToLowerInvariant()
}

function Get-Src07CheckedArchive {
    param([string]$Path)
    # The canonical path guard and volume/ancestor checks are shared with SRC-05.
    $target=ConvertTo-Src05LocalPath -RawPath $Path
    $assetName=[IO.Path]::GetFileName($target)
    if ($assetName -cnotmatch '\Arclone-(v[0-9]{1,10}\.[0-9]{1,10}\.[0-9]{1,10})(?:-vendor)?\.tar\.gz\z') {
        throw 'Expected exact stable official source archive filename.'
    }
    $versionTag=$Matches[1]
    # Also apply SRC-06 exact version syntax (no leading zeros / alias).
    if ((Get-Src06ReleaseTag -Version $versionTag) -cne $versionTag) { throw 'Unexpected release version.' }
    $dir=[IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($target))
    if ($dir.Name -cne 'downloads' -or $null -eq $dir.Parent -or $dir.Parent.Name -cne 'upstream' -or
        $null -eq $dir.Parent.Parent) { throw 'Expected dedicated workspace upstream/downloads.' }
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $target.Substring(0,2).ToUpperInvariant())) { throw 'A fixed local lab volume is required.' }
    Assert-Src05DirectoryChain -Directory $dir
    $workspace=$dir.Parent.Parent
    $marker=Join-Path $workspace.FullName '.ggdrivepartition-workspace'
    $signature='GGDrivePartition dedicated workspace v1'
    $markerItem=Get-Item -LiteralPath $marker -Force -ErrorAction Stop
    if ($markerItem -isnot [IO.FileInfo] -or ($markerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $markerItem.Length -ne $signature.Length -or [IO.File]::ReadAllText($marker) -cne $signature) { throw 'Dedicated workspace marker missing or unsafe.' }
    $fileItem=Get-Item -LiteralPath $target -Force -ErrorAction Stop
    if ($fileItem -isnot [IO.FileInfo] -or ($fileItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $fileItem.Length -le 0 -or $fileItem.Length -gt 256MB) { throw 'Archive missing, unsafe or outside SRC-05 size bound.' }
    [pscustomobject]@{Path=$target;Version=$versionTag;AssetName=$assetName;Length=[long]$fileItem.Length}
}

function Verify-SourceArchive {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Position=1)][AllowNull()][AllowEmptyString()][string]$Hash,
        [ValidateRange(5,20)][int]$TimeoutSeconds=12
    )
    $r=[ordered]@{
        Id='SRC-07';Status='BLOCKED';Version=$null;Artifact=$null;Bytes=$null
        HashVerified=$false;ExpectedHash=$null;SignatureHashAlgorithm=$null
        SourceUrl=$null;SignerFingerprint=$null;PrimaryFingerprint=$null;Reason=$null
    }
    $guardStream=$null
    try {
        if ($PSBoundParameters.ContainsKey('Hash') -and ([string]::IsNullOrWhiteSpace($Hash) -or $Hash -cnotmatch '\A[0-9A-Fa-f]{64}\z')) {
            throw 'Optional expected-hash assertion must be an exact SHA-256 hex digest.'
        }
        $archive=Get-Src07CheckedArchive -Path $Path
        $r.Version=$archive.Version; $r.Artifact=$archive.AssetName; $r.Bytes=$archive.Length
        # Always freshly authenticate checksums for this release. The optional
        # Hash is only an additional assertion, never the trust root.
        $signed=Get-ReleaseChecksums -Version $archive.Version -TimeoutSeconds $TimeoutSeconds
        $expected=Get-Src07AuthenticatedDigest -Signed $signed -Tag $archive.Version -AssetName $archive.AssetName
        $r.ExpectedHash=$expected; $r.SourceUrl=$signed.SourceUrl
        $r.SignerFingerprint=$signed.SignerFingerprint; $r.PrimaryFingerprint=$signed.PrimaryFingerprint
        $r.SignatureHashAlgorithm=$signed.SignatureHashAlgorithm
        if ($PSBoundParameters.ContainsKey('Hash') -and -not [string]::Equals($Hash,$expected,[StringComparison]::OrdinalIgnoreCase)) {
            $r.Status='FAIL'; $r.Reason='Supplied expected digest disagrees with authenticated artifact digest.'
            return [pscustomobject]$r
        }
        # Recheck path and file after network retrieval. Deny writes/deletes
        # during the separate COM-10 read on Windows. Dedicated private lab
        # workspace is required; pathname checks are not a hostile race lock.
        $again=Get-Src07CheckedArchive -Path $Path
        if ($again.Path -cne $archive.Path -or $again.Length -ne $archive.Length) { throw 'Archive changed during provenance retrieval.' }
        $guardStream=[IO.File]::Open($again.Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        if ($guardStream.Length -ne $archive.Length) { throw 'Archive length changed.' }
        if (-not (Test-FileChecksum -Path $again.Path -Expected $expected)) {
            $r.Status='FAIL'; $r.Reason='Archive SHA-256 does not match authenticated artifact digest.'
            return [pscustomobject]$r
        }
        $r.HashVerified=$true; $r.Status='PASS'
    } catch {
        # Do not echo arbitrary paths, raw signed metadata or caller values.
        $r.Status='BLOCKED'; $r.HashVerified=$false; $r.Reason='Archive path, authenticated checksum, or local hash validation unavailable; do not extract or execute.'
    } finally { if ($null -ne $guardStream) { [void]$guardStream.Dispose() } }
    return [pscustomobject]$r
}
