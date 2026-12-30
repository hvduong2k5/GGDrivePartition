#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/env.ps1')
. (Join-Path $root 'scripts/fetch.ps1')

function Set-Src08FixtureField([byte[]]$HeaderBytes,[int]$Offset,[int]$Width,[string]$Value) {
    $valueBytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($Value)
    if ($valueBytes.Length -gt $Width) { throw 'Fixture tar field too long.' }
    [Array]::Copy($valueBytes,0,$HeaderBytes,$Offset,$valueBytes.Length)
}
function Format-Src08FixtureOctal([long]$Value,[int]$Width) {
    return [Convert]::ToString($Value,8).PadLeft($Width-1,'0')+[char]0
}
function New-Src08FixtureArchive([string]$ArchivePath,[object[]]$Entries,[switch]$OmitTrailer) {
    $file=[IO.File]::Open($ArchivePath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $gzip=[IO.Compression.GZipStream]::new($file,[IO.Compression.CompressionMode]::Compress,$true)
        try {
            foreach ($entry in $Entries) {
                $headerBytes=[byte[]]::new(512)
                $dataBytes=[Text.Encoding]::UTF8.GetBytes([string]$entry.Data)
                Set-Src08FixtureField $headerBytes 0 100 $entry.Name
                Set-Src08FixtureField $headerBytes 100 8 (Format-Src08FixtureOctal 420 8)
                Set-Src08FixtureField $headerBytes 108 8 (Format-Src08FixtureOctal 0 8)
                Set-Src08FixtureField $headerBytes 116 8 (Format-Src08FixtureOctal 0 8)
                Set-Src08FixtureField $headerBytes 124 12 (Format-Src08FixtureOctal $dataBytes.Length 12)
                Set-Src08FixtureField $headerBytes 136 12 (Format-Src08FixtureOctal 0 12)
                Set-Src08FixtureField $headerBytes 148 8 '        '
                $headerBytes[156]=[byte][char]$entry.Type
                Set-Src08FixtureField $headerBytes 157 100 $entry.Link
                Set-Src08FixtureField $headerBytes 257 6 ('ustar'+[char]0)
                Set-Src08FixtureField $headerBytes 263 2 '00'
                $sum=0
                foreach ($headerByte in $headerBytes) { $sum+=[int]$headerByte }
                $checksum=[Convert]::ToString($sum,8).PadLeft(6,'0')+[char]0+' '
                Set-Src08FixtureField $headerBytes 148 8 $checksum
                $gzip.Write($headerBytes,0,512)
                if ($dataBytes.Length -gt 0) {
                    $gzip.Write($dataBytes,0,$dataBytes.Length)
                    $padding=(512-($dataBytes.Length % 512))%512
                    if ($padding -gt 0) { $gzip.Write([byte[]]::new($padding),0,$padding) }
                }
            }
            if (-not $OmitTrailer) { $gzip.Write([byte[]]::new(1024),0,1024) }
        } finally { $gzip.Dispose() }
    } finally { $file.Dispose() }
}
function New-Src08Entry([string]$Name,[string]$Type='0',[string]$Data='fixture',[string]$Link='') {
    if ($Type -ne '0') { $Data='' }
    [pscustomobject]@{Name=$Name;Type=$Type;Data=$Data;Link=$Link}
}
$base=Join-Path ([IO.Path]::GetTempPath()) ('GGDP-SRC08-'+[guid]::NewGuid().ToString('N'))
$created=$false
try {
    [void][IO.Directory]::CreateDirectory($base)
    $created=$true
    $labRoot=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protectedRoot=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protectedRoot 'sentinel.txt'
    [IO.File]::WriteAllText($sentinel,'must remain unchanged')
    $workspace=New-Workspace -Root (Join-Path $labRoot 'workspace')
    $fixtureTag='v9.9.9'
    $prefix="rclone-$fixtureTag"
    $fixtureDir=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/src08')).FullName
    $downloads=[IO.Directory]::CreateDirectory((Join-Path $workspace 'upstream/downloads')).FullName
    $accented='cafe'+[char]0x0301
    $ordinary=@(
        (New-Src08Entry "$prefix/" '5'),
        (New-Src08Entry "$prefix/sub/" '5'),
        (New-Src08Entry "$prefix/sub/a.txt" '0' 'hello'),
        (New-Src08Entry "$prefix/測試/Русский.txt" '0' 'abc'),
        (New-Src08Entry "$prefix/sub/ěáñ.txt" '0' 'def'),
        (New-Src08Entry "$prefix/sub/$accented.txt" '0' 'ghi')
    )
    $fixtureArchive=Join-Path $downloads "$prefix.tar.gz"
    New-Src08FixtureArchive -ArchivePath $fixtureArchive -Entries $ordinary
    $validStage=[IO.Directory]::CreateDirectory((Join-Path $fixtureDir 'valid')).FullName
    $valid=Invoke-Src08Extractor -Archive $fixtureArchive -Stage $validStage -Prefix $prefix -TimeoutSeconds 45
    if ($valid.Files -ne 4 -or $valid.Bytes -ne 14 -or [IO.File]::ReadAllText((Join-Path $validStage 'sub/a.txt')) -cne 'hello' -or
        [IO.File]::ReadAllText((Join-Path $validStage '測試/Русский.txt')) -cne 'abc' -or
        [IO.File]::ReadAllText((Join-Path $validStage 'sub/ěáñ.txt')) -cne 'def' -or
        [IO.File]::ReadAllText((Join-Path $validStage "sub/$accented.txt")) -cne 'ghi') {
        throw 'Safe fixture parser did not expand expected source bytes.'
    }
    # All invalid archives are lab-only. No mock result is presented as
    # authenticated upstream evidence.
    $cases=@(
        @{Name='traversal';Entries=@((New-Src08Entry "$prefix/../escape.txt"))},
        @{Name='absolute';Entries=@((New-Src08Entry '/absolute.txt'))},
        @{Name='drive';Entries=@((New-Src08Entry 'C:/file.txt'))},
        @{Name='backslash';Entries=@((New-Src08Entry "$prefix/sub\evil.txt"))},
        @{Name='ads';Entries=@((New-Src08Entry "$prefix/file.txt:stream"))},
        @{Name='device';Entries=@((New-Src08Entry "$prefix/CON.txt"))},
        @{Name='alias';Entries=@((New-Src08Entry "$prefix/SHORTN~1"))},
        @{Name='trailing-dot';Entries=@((New-Src08Entry "$prefix/file."))},
        @{Name='symlink';Entries=@((New-Src08Entry "$prefix/link" '2' '' '../escape.txt'))},
        @{Name='hardlink';Entries=@((New-Src08Entry "$prefix/link" '1' '' "$prefix/file"))},
        @{Name='special';Entries=@((New-Src08Entry "$prefix/device" '3'))},
        @{Name='duplicate';Entries=@((New-Src08Entry "$prefix/file"),(New-Src08Entry "$prefix/file"))},
        @{Name='case-collision';Entries=@((New-Src08Entry "$prefix/A/file"),(New-Src08Entry "$prefix/a/other"))},
        @{Name='unicode-case';Entries=@((New-Src08Entry "$prefix/Русский/file"),(New-Src08Entry "$prefix/русский/other"))},
        @{Name='unicode-nfc';Entries=@((New-Src08Entry "$prefix/café/file"),(New-Src08Entry "$prefix/$accented/other"))},
        @{Name='unicode-bidi';Entries=@((New-Src08Entry ("$prefix/file"+[char]0x202e+'.txt')))},
        @{Name='unicode-private';Entries=@((New-Src08Entry ("$prefix/file"+[char]0xe000+'.txt')))},
        @{Name='unicode-noncharacter';Entries=@((New-Src08Entry ("$prefix/file"+[char]0xfdd0+'.txt')))},
        @{Name='superscript-device';Entries=@((New-Src08Entry "$prefix/COM¹.txt"))},
        @{Name='parent-file';Entries=@((New-Src08Entry "$prefix/file"),(New-Src08Entry "$prefix/file/child"))},
        @{Name='missing-trailer';Entries=$ordinary;OmitTrailer=$true}
    )
    foreach ($case in $cases) {
        $tarPath=Join-Path $fixtureDir ($case.Name+'.tar.gz')
        $stage=[IO.Directory]::CreateDirectory((Join-Path $fixtureDir ($case.Name+'-out'))).FullName
        $omit=($case.ContainsKey('OmitTrailer') -and $case.OmitTrailer)
        New-Src08FixtureArchive -ArchivePath $tarPath -Entries $case.Entries -OmitTrailer:$omit
        $failed=$false
        try { $null=Invoke-Src08Extractor -Archive $tarPath -Stage $stage -Prefix $prefix -TimeoutSeconds 30 } catch {$failed=$true}
        if (-not $failed) { throw "Unsafe fixture accepted: $($case.Name)." }
    }
    if ([IO.File]::ReadAllText($sentinel) -cne 'must remain unchanged' -or
        (Test-Path -LiteralPath (Join-Path $fixtureDir 'escape.txt'))) { throw 'Fixture escaped its staging destination.' }
    # Public wrapper must call fresh verifier and refuse a BLOCKED result
    # without creating final destination or stage. Mock is fixture-only.
    $saved=(Get-Command Verify-SourceArchive -CommandType Function).ScriptBlock
    $script:src08VerifierCalls=0
    Set-Item -Path function:Verify-SourceArchive -Value {
        param([string]$Path,[int]$TimeoutSeconds)
        $script:src08VerifierCalls++
        return [pscustomobject]@{Id='SRC-07';Status='BLOCKED';HashVerified=$false}
    }
    try {
        $destination=Join-Path $workspace "upstream/$fixtureTag"
        $blocked=Expand-SourceArchive -Path $fixtureArchive -Destination $destination -LabRoot $labRoot -ProtectedRoots @($protectedRoot)
        if ($blocked.Status -cne 'BLOCKED' -or $script:src08VerifierCalls -ne 1 -or (Test-Path -LiteralPath $destination) -or
            @(Get-ChildItem -LiteralPath (Join-Path $workspace 'upstream') -Force -Filter '.expand-*.partial').Count -ne 0) {
            throw 'Unsigned fixture passed or mutated source destination.'
        }
        [void][IO.Directory]::CreateDirectory($destination)
        $existing=Join-Path $destination 'preserve.txt'
        [IO.File]::WriteAllText($existing,'preserve')
        $blocked=Expand-SourceArchive -Path $fixtureArchive -Destination $destination -LabRoot $labRoot -ProtectedRoots @($protectedRoot)
        if ($blocked.Status -cne 'BLOCKED' -or $script:src08VerifierCalls -ne 1 -or [IO.File]::ReadAllText($existing) -cne 'preserve') {
            throw 'Existing source was not safely preserved.'
        }
    } finally { Set-Item -Path function:Verify-SourceArchive -Value $saved }
    Write-Output 'FIXTURE SRC-08 PASS: parser bytes, legitimate Unicode spelling, unsafe Unicode/NFC alias and malicious archive controls, unsigned/existing destination rejection.'

    $isBatch=($env:GITHUB_HEAD_REF -cmatch '^batch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -match '-052(?:-|$)')
    if ($Live -or $isBatch) {
        $tag='v1.76.1';$assetName="rclone-$tag.tar.gz"
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $asset=@($selected.assets | Where-Object name -ceq $assetName)
        if ($asset.Count -ne 1 -or $asset[0].size -ne 17326632) { throw 'Pinned official source metadata changed.' }
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $downloads $assetName) -MetadataPath $snapshot -TimeoutSeconds 30 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.HashVerified -or $download.Length -ne $asset[0].size) { throw 'Official archive not completely downloaded.' }
        $destination=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $destination -LabRoot $labRoot -ProtectedRoots @($protectedRoot) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 45
        $hasGoMod=Test-Path -LiteralPath (Join-Path $destination 'go.mod') -PathType Leaf
        $hasBackend=Test-Path -LiteralPath (Join-Path $destination 'backend/all/all.go') -PathType Leaf
        $hasCmd=Test-Path -LiteralPath (Join-Path $destination 'cmd/all/all.go') -PathType Leaf
        $moduleMatches=$hasGoMod -and [IO.File]::ReadAllText((Join-Path $destination 'go.mod')) -match '(?m)^module github\.com/rclone/rclone'
        $partialCount=@(Get-ChildItem -LiteralPath (Join-Path $workspace 'upstream') -Force -Filter '.expand-*.partial').Count
        $sentinelSafe=([IO.File]::ReadAllText($sentinel) -ceq 'must remain unchanged')
        $summary=[ordered]@{
            status=$expanded.Status;stage=$expanded.Stage;diagnostic=$expanded.Diagnostic
            destinationMatches=($expanded.Destination -ceq $destination)
            digestVerified=($expanded.AuthenticatedDigest -cmatch '\A[0-9a-f]{64}\z')
            files=$expanded.Files;directories=$expanded.Directories;bytes=$expanded.Bytes
            hasGoMod=$hasGoMod;hasBackend=$hasBackend;hasCmd=$hasCmd;moduleMatches=$moduleMatches
            partialCount=$partialCount;sentinelSafe=$sentinelSafe
        }
        Write-Output ('ACTUAL SRC-08 CHECKS: '+(ConvertTo-Json -InputObject $summary -Compress))
        if ($expanded.Status -cne 'PASS' -or -not $summary.destinationMatches -or -not $summary.digestVerified -or
            $expanded.Files -le 1000 -or $expanded.Bytes -le 0 -or
            -not $hasGoMod -or -not $hasBackend -or -not $hasCmd -or -not $moduleMatches -or $partialCount -ne 0 -or -not $sentinelSafe) {
            throw 'ACTUAL SRC-08 BLOCKED: authenticated extraction or source verification did not PASS.'
        }
        # Only public archive identity and bounded summary; no lab paths.
        Write-Output "ACTUAL SRC-08 PASS: $($expanded.Archive); signed SHA256 $($expanded.AuthenticatedDigest); $($expanded.Files) files, $($expanded.Directories) directories, $($expanded.Bytes) bytes; go.mod/registries present; no partials."
    } else { Write-Output 'LIVE SKIP: actual authenticated source extraction requires -Live or batch -052.' }
} finally {
    if ($created -and (Test-Path -LiteralPath $base -PathType Container)) { [IO.Directory]::Delete($base,$true) }
}
Write-Output 'PASS SRC-08: safe bounded tar extraction, malicious fixture and ownership/overwrite controls'
