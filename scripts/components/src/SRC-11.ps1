#requires -Version 7.2
# The committed dependency reports are accepted, reviewed source provenance,
# not a claim that a new build occurred. SRC-03 and SRC-07 establish separate
# Git tag/commit and signed release archive identities. No network or build.
$script:Src11RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))

function Assert-Src11Fields {
    param([object]$Record,[string[]]$Names)
    if ($Record -isnot [System.Collections.IDictionary]) { throw 'SRC-11 expected a JSON object.' }
    foreach ($keyName in $Names) {
        if (@($Record.Keys | Where-Object { $_ -is [string] -and $_ -ieq $keyName }).Count -ne 1 -or @($Record.Keys | Where-Object { $_ -is [string] -and $_ -ceq $keyName }).Count -ne 1) { throw 'SRC-11 required evidence field missing.' }
    }
}
function Assert-Src11Strings {
    param([System.Collections.IDictionary]$Record,[string[]]$Names)
    foreach ($keyName in $Names) { if ($Record[$keyName] -isnot [string] -or [string]::IsNullOrWhiteSpace($Record[$keyName])) { throw 'SRC-11 invalid required string field.' } }
}
function Test-Src11Integer {
    param([object]$Value)
    return ($Value -is [int] -or $Value -is [long])
}
function Assert-Src11Hex {
    param([object]$Value,[int]$Length,[switch]$Upper)
    $characterClass=if ($Upper) {'[0-9A-F]'} else {'[0-9a-f]'}
    if ($Value -isnot [string] -or $Value -cnotmatch ('\A'+$characterClass+'{'+$Length+'}\z')) { throw 'SRC-11 invalid immutable hex identity.' }
}
function Assert-Src11Report {
    param([object]$Record,[string]$Id,[int]$Issue,[switch]$Common)
    if ($Common) {
        Assert-Src11Fields -Record $Record -Names @('id','issue','status','source_head','job')
        Assert-Src11Hex -Value $Record['source_head'] -Length 40
        if ($Record['job'] -isnot [string] -or $Record['job'] -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*/job/[1-9][0-9]*\z') { throw 'SRC-11 invalid COM-08 job provenance.' }
    } else {
        Assert-Src11Fields -Record $Record -Names @('id','issue','status','tested_head','run_url')
        Assert-Src11Hex -Value $Record['tested_head'] -Length 40
        if ($Record['run_url'] -isnot [string] -or $Record['run_url'] -cnotmatch '\Ahttps://github\.com/hvduong2k5/GGDrivePartition/actions/runs/[1-9][0-9]*\z') { throw 'SRC-11 invalid accepted run provenance.' }
    }
    Assert-Src11Strings -Record $Record -Names @('id','status')
    if ($Record['id'] -cne $Id -or !(Test-Src11Integer -Value $Record['issue']) -or $Record['issue'] -ne $Issue -or $Record['status'] -cne 'PASS') { throw 'SRC-11 dependency evidence not accepted PASS.' }
}
function Get-Src11EvidenceRef {
    param([System.Collections.IDictionary]$Record,[string]$Relative,[switch]$Common)
    if ($Common) { return [ordered]@{report=$Relative; testedHead=$Record['source_head']; jobUrl=$Record['job']} }
    return [ordered]@{report=$Relative; testedHead=$Record['tested_head']; runUrl=$Record['run_url']}
}
function ConvertTo-Src11Lock {
    # Internal pure constructor from accepted report objects; not a public
    # verification bypass. Save-UpstreamLockFile reads only reviewed repo files.
    param([object]$TagReport,[object]$ArchiveReport,[object]$MetadataReport,[object]$GoReport,[object]$JsonReport)
    Assert-Src11Report -Record $TagReport -Id 'SRC-03' -Issue 47
    Assert-Src11Report -Record $ArchiveReport -Id 'SRC-07' -Issue 51
    Assert-Src11Report -Record $MetadataReport -Id 'SRC-09' -Issue 53
    Assert-Src11Report -Record $GoReport -Id 'SRC-10' -Issue 54
    Assert-Src11Report -Record $JsonReport -Id 'COM-08' -Issue 38 -Common

    Assert-Src11Fields -Record $TagReport -Names @('observed')
    # SRC-03's accepted report records the actual official tag resolution
    # in one precise log line, not in separate structured fields.
    if ($TagReport['observed'] -isnot [System.Collections.IList] -or $TagReport['observed'].Count -gt 1000) { throw 'SRC-11 invalid SRC-03 observations.' }
    $lines=@($TagReport['observed'] | Where-Object { $_ -is [string] -and $_ -cmatch ' SRC-03 LIVE PASS:' })
    if ($lines.Count -ne 1 -or $lines[0].Length -gt 1024 -or $lines[0] -cnotmatch '\A\S+ SRC-03 LIVE PASS: tag=(v(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)); commit=([0-9a-f]{40}); refObject=([0-9a-f]{40}); annotatedDepth=([0-5]); officialRef=https://api\.github\.com/repos/rclone/rclone/git/ref/tags/\1\z') {
        throw 'SRC-11 missing or ambiguous accepted official tag resolution.'
    }
    $tag=$Matches[1]; $commit=$Matches[2]; $refObject=$Matches[3]; $depth=[int]$Matches[4]
    if (($depth -eq 0 -and $commit -cne $refObject) -or ($depth -gt 0 -and $commit -ceq $refObject)) { throw 'SRC-11 inconsistent Git tag identity.' }
    if ((Get-Src06ReleaseTag -Version $tag) -cne $tag) { throw 'SRC-11 exact stable release required.' }

    Assert-Src11Fields -Record $ArchiveReport -Names @('actualArchiveVerification')
    $archive=$ArchiveReport['actualArchiveVerification']
    Assert-Src11Fields -Record $archive -Names @('Id','Status','Version','Artifact','Bytes','HashVerified','ExpectedHash','SignatureHashAlgorithm','SourceUrl','SignerFingerprint','PrimaryFingerprint','Reason')
    Assert-Src11Strings -Record $archive -Names @('Id','Status','Version','Artifact','ExpectedHash','SignatureHashAlgorithm','SourceUrl','SignerFingerprint','PrimaryFingerprint')
    $assetName="rclone-$tag.tar.gz"
    if ($archive['Id'] -cne 'SRC-07' -or $archive['Status'] -cne 'PASS' -or $archive['Reason'] -ne $null -or $archive['Version'] -cne $tag -or
        $archive['Artifact'] -cne $assetName -or $archive['HashVerified'] -isnot [bool] -or !$archive['HashVerified'] -or
        !(Test-Src11Integer -Value $archive['Bytes']) -or $archive['Bytes'] -lt 1 -or $archive['Bytes'] -gt 256MB -or
        $archive['SourceUrl'] -cne "https://downloads.rclone.org/$tag/SHA256SUMS" -or
        $archive['SignatureHashAlgorithm'] -isnot [string] -or $archive['SignatureHashAlgorithm'] -cnotin @('8','9','10','11')) {
        throw 'SRC-11 accepted publisher archive verification inconsistent.'
    }
    Assert-Src11Hex -Value $archive['ExpectedHash'] -Length 64
    Assert-Src11Hex -Value $archive['SignerFingerprint'] -Length 40 -Upper
    Assert-Src11Hex -Value $archive['PrimaryFingerprint'] -Length 40 -Upper
    if ($archive['PrimaryFingerprint'] -cnotin @(Get-Src06TrustedFingerprints)) { throw 'SRC-11 untrusted publisher primary fingerprint.' }

    Assert-Src11Fields -Record $MetadataReport -Names @('actualUpstreamGoMetadata')
    $metadata=$MetadataReport['actualUpstreamGoMetadata']
    Assert-Src11Fields -Record $metadata -Names @('Id','Status','Stage','Version','Archive','AuthenticatedDigest','RequiredGoVersion','PinnedGoVersion','Reason')
    Assert-Src11Strings -Record $metadata -Names @('Id','Status','Stage','Version','Archive','AuthenticatedDigest','RequiredGoVersion','PinnedGoVersion')
    if ($metadata['Id'] -cne 'SRC-09' -or $metadata['Status'] -cne 'PASS' -or $metadata['Stage'] -cne 'complete' -or $metadata['Reason'] -ne $null -or
        $metadata['Version'] -cne $tag -or $metadata['Archive'] -cne $assetName -or $metadata['AuthenticatedDigest'] -cne $archive['ExpectedHash']) {
        throw 'SRC-11 verified source Go metadata disagrees with publisher archive.'
    }

    Assert-Src11Fields -Record $GoReport -Names @('actualGoLab')
    $go=$GoReport['actualGoLab']
    Assert-Src11Fields -Record $go -Names @('Id','Status','Stage','Asset','OfficialUrl','PublishedDigestSource','ExpectedSha256','ActualSha256','Bytes','RequiredVersion','PinnedVersion','SourceDigest','ActualVersion','Platform','VerifiedArchive','SelectedVerifiedExecutable','ParentPathRestored','ProbeToolchain','CanBuild','UnitLiveExit','Head','RunId','NoBuild','NoMachineInstall','NoMachinePathChange','Reason')
    Assert-Src11Strings -Record $go -Names @('Id','Status','Stage','Asset','OfficialUrl','PublishedDigestSource','ExpectedSha256','ActualSha256','RequiredVersion','PinnedVersion','SourceDigest','ActualVersion','Platform','ProbeToolchain','Head','RunId')
    if ($go['Id'] -cne 'SRC-10' -or $go['Status'] -cne 'PASS' -or $go['Stage'] -cne 'complete' -or $go['Reason'] -ne $null -or
        $go['SourceDigest'] -cne $archive['ExpectedHash'] -or $go['RequiredVersion'] -cne $metadata['RequiredGoVersion'] -or
        $go['PinnedVersion'] -cne $metadata['PinnedGoVersion'] -or $go['ActualVersion'] -cne $go['PinnedVersion'] -or
        $go['Platform'] -cne 'windows/amd64' -or $go['ProbeToolchain'] -cne 'local' -or
        $go['Head'] -cne $GoReport['tested_head'] -or $go['RunId'] -isnot [string] -or $go['RunId'] -cnotmatch '\A[1-9][0-9]*\z' -or
        $GoReport['run_url'] -cne "https://github.com/hvduong2k5/GGDrivePartition/actions/runs/$($go['RunId'])" -or
        !(Test-Src11Integer -Value $go['UnitLiveExit']) -or $go['UnitLiveExit'] -ne 0 -or
        !(Test-Src11Integer -Value $go['Bytes']) -or $go['Bytes'] -lt 1 -or $go['Bytes'] -gt 256MB) {
        throw 'SRC-11 accepted actual pinned toolchain evidence inconsistent.'
    }
    foreach ($fieldName in @('VerifiedArchive','SelectedVerifiedExecutable','ParentPathRestored','CanBuild','NoBuild','NoMachineInstall','NoMachinePathChange')) {
        if ($go[$fieldName] -isnot [bool] -or !$go[$fieldName]) { throw 'SRC-11 actual Go proof required.' }
    }
    $versionCheck=Compare-Src10PinnedVersion -RequiredVersion $go['RequiredVersion'] -PinnedVersion $go['PinnedVersion'] -VersionOutput ("go version go"+$go['ActualVersion']+" windows/amd64")
    if (!$versionCheck.MatchesPin) { throw 'SRC-11 Go pin incompatible with source minimum.' }
    $goAsset="go$($go['PinnedVersion']).windows-amd64.zip"
    if ($go['Asset'] -cne $goAsset -or $go['OfficialUrl'] -cne "https://go.dev/dl/$goAsset" -or $go['PublishedDigestSource'] -cne 'https://go.dev/dl/' -or
        $go['ExpectedSha256'] -cne $go['ActualSha256']) { throw 'SRC-11 Go archive provenance mismatch.' }
    Assert-Src11Hex -Value $go['ActualSha256'] -Length 64

    # Immutable and deterministic; no dates, temp paths, tokens, current
    # environment, or inherently variable runtime flags appear in the lock.
    return [ordered]@{
        schemaVersion=1; repository='https://github.com/rclone/rclone'; tag=$tag; commit=$commit; refObjectSha=$refObject
        sourceArchive=$assetName; sourceArchiveUrl="https://github.com/rclone/rclone/releases/download/$tag/$assetName"
        sourceArchiveBytes=$archive['Bytes']; sha256=$archive['ExpectedHash']; checksumSource=$archive['SourceUrl']
        signerFingerprint=$archive['SignerFingerprint']; primaryFingerprint=$archive['PrimaryFingerprint']; signatureHashAlgorithm=$archive['SignatureHashAlgorithm']
        toolchain=[ordered]@{requiredGoVersion=$go['RequiredVersion']; goVersion=$go['ActualVersion']; archive=$goAsset; url=$go['OfficialUrl']; sha256=$go['ActualSha256']; goToolchain='local'}
        target='windows/amd64'
        evidence=[ordered]@{
            src03=(Get-Src11EvidenceRef -Record $TagReport -Relative 'reports/src/SRC-03.json')
            src07=(Get-Src11EvidenceRef -Record $ArchiveReport -Relative 'reports/src/SRC-07.json')
            src09=(Get-Src11EvidenceRef -Record $MetadataReport -Relative 'reports/src/SRC-09.json')
            src10=(Get-Src11EvidenceRef -Record $GoReport -Relative 'reports/src/SRC-10.json')
            com08=(Get-Src11EvidenceRef -Record $JsonReport -Relative 'reports/com/COM-08.json' -Common)
        }
    }
}
function Read-Src11AcceptedReport {
    param([ValidateSet('reports/src/SRC-03.json','reports/src/SRC-07.json','reports/src/SRC-09.json','reports/src/SRC-10.json','reports/com/COM-08.json')][string]$Relative)
    # Fixed tracked evidence path, no user-supplied report paths.
    $repoRoot=ConvertTo-Src05LocalPath -RawPath $script:Src11RepositoryRoot
    if (!(Test-GgdpWorkspaceLocalVolume -Letter $repoRoot.Substring(0,2).ToUpperInvariant())) { throw 'SRC-11 evidence must be on a verified local fixed partition.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($repoRoot))
    $reportPath=Join-Path $repoRoot $Relative
    if (!(Test-PathWithinWorkspace -Path $reportPath -WorkspaceRoot $repoRoot)) { throw 'SRC-11 unsafe evidence path.' }
    $reportItem=Get-Item -LiteralPath $reportPath -Force -ErrorAction Stop
    if ($reportItem -isnot [IO.FileInfo] -or ($reportItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $reportItem.Length -lt 1 -or $reportItem.Length -gt 1MB) { throw 'SRC-11 evidence unavailable or unbounded.' }
    Read-JsonFile -Path $reportPath
}
function Get-Src11Destination {
    param([string]$WorkspaceRoot)
    if (!$IsWindows) { throw 'SRC-11 Windows local lab required.' }
    $rootPath=ConvertTo-Src05LocalPath -RawPath $WorkspaceRoot
    if (!(Test-GgdpWorkspaceLocalVolume -Letter $rootPath.Substring(0,2).ToUpperInvariant())) { throw 'SRC-11 dedicated fixed local workspace required.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($rootPath))
    $markerPath=Join-Path $rootPath '.ggdrivepartition-workspace'
    $markerSignature='GGDrivePartition dedicated workspace v1'
    if (!(Test-PathWithinWorkspace -Path $markerPath -WorkspaceRoot $rootPath)) { throw 'SRC-11 unsafe marker path.' }
    $marker=Get-Item -LiteralPath $markerPath -Force -ErrorAction Stop
    if ($marker -isnot [IO.FileInfo] -or ($marker.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $marker.Length -ne $markerSignature.Length -or
        [IO.File]::ReadAllText($markerPath) -cne $markerSignature) { throw 'SRC-11 dedicated workspace marker missing or invalid.' }
    $configDir=Join-Path $rootPath 'config'
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($configDir))
    $destination=Join-Path $configDir 'upstream-lock.json'
    if (!(Test-PathWithinWorkspace -Path $destination -WorkspaceRoot $rootPath)) { throw 'SRC-11 unsafe destination.' }
    return $destination
}
function Save-UpstreamLockFile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot)
    # Validate approved workspace before any evidence reads or writes.
    $destination=Get-Src11Destination -WorkspaceRoot $WorkspaceRoot
    $record=ConvertTo-Src11Lock -TagReport (Read-Src11AcceptedReport -Relative 'reports/src/SRC-03.json') -ArchiveReport (Read-Src11AcceptedReport -Relative 'reports/src/SRC-07.json') -MetadataReport (Read-Src11AcceptedReport -Relative 'reports/src/SRC-09.json') -GoReport (Read-Src11AcceptedReport -Relative 'reports/src/SRC-10.json') -JsonReport (Read-Src11AcceptedReport -Relative 'reports/com/COM-08.json')
    $expected=ConvertTo-Json -InputObject $record -Depth 20 -Compress
    # Revalidate isolated private workspace immediately before local I/O.
    if ((Get-Src11Destination -WorkspaceRoot $WorkspaceRoot) -cne $destination) { throw 'SRC-11 destination changed.' }
    $existing=$null
    try { $existing=[IO.File]::GetAttributes($destination) } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] { throw 'SRC-11 config directory disappeared.' }
    $disposition='unchanged'
    if ($null -ne $existing) {
        if ($existing -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)) { throw 'SRC-11 unsafe existing lock.' }
        $fileItem=Get-Item -LiteralPath $destination -Force -ErrorAction Stop
        if ($fileItem.Length -lt 1 -or $fileItem.Length -gt 64KB) { throw 'SRC-11 existing lock outside expected bound.' }
        $previous=Read-JsonFile -Path $destination
        if ((ConvertTo-Json -InputObject $previous -Depth 20 -Compress) -cne $expected) { throw 'SRC-11 differing existing lock preserved; explicit reviewed update required.' }
    } else {
        # COM-08's atomic local creation; the marked lab must be private and
        # controlled exclusively by the caller (not an adversarial race lock).
        Write-JsonFile -Path $destination -Data $record
        $disposition='created'
    }
    if ((Get-Src11Destination -WorkspaceRoot $WorkspaceRoot) -cne $destination) { throw 'SRC-11 destination changed during write.' }
    $roundTrip=Read-JsonFile -Path $destination
    if ((ConvertTo-Json -InputObject $roundTrip -Depth 20 -Compress) -cne $expected) { throw 'SRC-11 lock readback mismatch.' }
    return [pscustomobject]@{Id='SRC-11';Status='PASS';Disposition=$disposition;Path=$destination;Lock=$roundTrip}
}
