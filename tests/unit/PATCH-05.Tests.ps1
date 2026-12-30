#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/env.ps1')
. (Join-Path $root 'scripts/fetch.ps1')
. (Join-Path $root 'scripts/prepare.ps1')

function Expect-Patch05Refusal([scriptblock]$Action) {
    $failed=$false
    try { $null=& $Action } catch {$failed=$true}
    if (-not $failed) { throw 'Unexpected registry shape accepted.' }
}
$base=Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH05-'+[guid]::NewGuid().ToString('N'))
$created=$false
try {
    [void][IO.Directory]::CreateDirectory($base);$created=$true
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'must remain unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $fixture=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/patch05')).FullName
    # Actual pinned upstream layout constants must reconstruct both reviewed
    # SHA256 byte pins. Fixture parser tests below do not claim provenance.
    $backendLayout=Get-Patch05PinnedLayout -Kind backend
    $cmdLayout=Get-Patch05PinnedLayout -Kind cmd
    if ($backendLayout.Imports.Count -ne 70 -or $cmdLayout.Imports.Count -ne 78 -or
        $cmdLayout.Imports -cnotcontains 'github.com/rclone/rclone/cmd' -or
        $cmdLayout.Imports -cnotcontains 'github.com/rclone/rclone/cmd/cmount' -or
        $cmdLayout.Imports -cnotcontains 'github.com/rclone/rclone/cmd/mount') { throw 'Reviewed registry inventories changed.' }

    $fixtureLayout=New-Patch05Layout -PackageComment '// Fixture package all' -ImportComment '// Fixture imports' -Imports @('github.com/rclone/rclone/backend/drive','github.com/rclone/rclone/backend/local')
    $path=Join-Path $fixture 'all.go';$enc=[Text.UTF8Encoding]::new($false,$true)
    $lf=[string][char]10;$tab=[string][char]9
    [IO.File]::WriteAllText($path,$fixtureLayout.Text,$enc)
    $good=Assert-Patch05RegistryShape -Path $path -Layout $fixtureLayout -FileDigest $fixtureLayout.SHA256 -FileBytes $fixtureLayout.Bytes -TimeoutSeconds 35
    if ($good.ImportCount -ne 2 -or $good.OtherDeclCount -ne 0 -or -not $good.BlankImportsOnly -or $good.BuildConstraints -or
        $good.RegistrySha256 -cne $fixtureLayout.SHA256 -or (Get-Sha256 -Path $path) -cne $fixtureLayout.SHA256) { throw 'Valid fixture shape failed.' }
    $lineDrive=$tab+'_ "github.com/rclone/rclone/backend/drive"'+$lf
    $lineLocal=$tab+'_ "github.com/rclone/rclone/backend/local"'+$lf
    $text=$fixtureLayout.Text
    $cases=[ordered]@{
        missing=$text.Replace($lineLocal,'')
        duplicate=$text.Replace($lineLocal,$lineDrive)
        extra=$text.Replace($lineLocal,$lineLocal+$tab+'_ "github.com/rclone/rclone/backend/s3"'+$lf)
        namedAlias=$text.Replace('_ "github.com/rclone/rclone/backend/drive"','alias "github.com/rclone/rclone/backend/drive"')
        dotAlias=$text.Replace('_ "github.com/rclone/rclone/backend/drive"','. "github.com/rclone/rclone/backend/drive"')
        implicitAlias=$text.Replace('_ "github.com/rclone/rclone/backend/drive"','"github.com/rclone/rclone/backend/drive"')
        buildTag=('//go:build windows'+$lf+$lf+$text)
        legacyBuild=('// +build windows'+$lf+$lf+$text)
        packageName=$text.Replace('package all','package other')
        otherDecl=($text+$lf+'func init() {}'+$lf)
        changedOutside=$text.Replace('// Fixture package all','// Changed fixture package all')
        trailingComment=($text+'// unexpected trailing comment'+$lf)
        rawLiteral=$text.Replace('"github.com/rclone/rclone/backend/local"',([string][char]96+'github.com/rclone/rclone/backend/local'+[char]96))
        order=$text.Replace($lineDrive+$lineLocal,$lineLocal+$lineDrive)
        separateDecls=($fixtureLayout.Prefix+'import _ "github.com/rclone/rclone/backend/drive"'+$lf+'import _ "github.com/rclone/rclone/backend/local"'+$lf)
        parserFailure=($fixtureLayout.Prefix+'import ('+$lf+' _ "unterminated'+$lf)
    }
    foreach ($caseName in $cases.Keys) {
        $changed=[string]$cases[$caseName]
        if ($changed -ceq $fixtureLayout.Text) { throw 'Invalid fixture did not change.' }
        [IO.File]::WriteAllText($path,$changed,$enc)
        # Authenticate each synthetic fixture's own bytes so the AST/envelope
        # checks, not a stale original digest mismatch, must refuse it.
        $actualDigest=Get-Sha256 -Path $path
        $actualBytes=(Get-Item -LiteralPath $path).Length
        Expect-Patch05Refusal { Assert-Patch05RegistryShape -Path $path -Layout $fixtureLayout -FileDigest $actualDigest -FileBytes $actualBytes -TimeoutSeconds 25 }
        if ((Get-Sha256 -Path $path) -cne $actualDigest) { throw 'Fixture was modified by validation.' }
    }
    [IO.File]::Delete($path)
    $linkTarget=Join-Path $fixture 'link-target.go';[IO.File]::WriteAllText($linkTarget,$fixtureLayout.Text,$enc)
    $null=New-Item -ItemType HardLink -Path $path -Target $linkTarget -ErrorAction Stop
    try {
        Expect-Patch05Refusal { Assert-Patch05RegistryShape -Path $path -Layout $fixtureLayout -FileDigest $fixtureLayout.SHA256 -FileBytes $fixtureLayout.Bytes -TimeoutSeconds 25 }
    } finally { [IO.File]::Delete($path) }
    Expect-Patch05Refusal { Test-RegistryStructure -Path $linkTarget -WorkspaceRoot $workspace -VerifiedCopy ([pscustomobject]@{Id='untrusted';Status='BLOCKED'}) -LabRoot $lab -ProtectedRoots @($protected) }
    if ([IO.File]::ReadAllText($sentinel) -cne 'must remain unchanged') { throw 'Protected fixture modified.' }
    Write-Output 'FIXTURE PATCH-05 PASS: exact pinned layout reconstruction, missing/duplicate/extra/aliases, build tags, package/other declaration, envelope/literal/order/parser and hardlink/copy receipt controls.'

    $isBatch=($env:GITHUB_HEAD_REF -cmatch '^batch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -match '-070(?:-|$)')
    if ($Live -or $isBatch) {
        $liveTimer=[Diagnostics.Stopwatch]::StartNew()
        $phaseTimer=[Diagnostics.Stopwatch]::StartNew()
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        if ($saved.Status -cne 'PASS') { throw 'Accepted SRC-11 lock creation failed.' }
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $selected=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.Length -ne $locked['sourceArchiveBytes']) { throw 'Locked source download failed.' }
        Write-Output ("ACTUAL PATCH-05 DOWNLOAD CHECKS: status=PASS; bytes={0}; elapsedMs={1}" -f $download.Length,$phaseTimer.ElapsedMilliseconds)
        $phaseTimer.Restart()
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $locked['sha256']) { throw 'Official locked source extraction failed.' }
        Write-Output ("ACTUAL PATCH-05 EXTRACTION CHECKS: status=PASS; files={0}; dirs={1}; bytes={2}; elapsedMs={3}" -f $expanded.Files,$expanded.Directories,$expanded.Bytes,$phaseTimer.ElapsedMilliseconds)
        $phaseTimer.Restart()
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -Profile core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 40
        # Output only strict allowlisted statuses/stages/known SRC-12 safe
        # reasons; report count/elapsed and digest presence, never raw paths,
        # exception data, credentials, or remote response bodies.
        $copyStatus=if ($copied.Status -cin @('PASS','BLOCKED')) {$copied.Status} else {'UNKNOWN'}
        $copyStage=if ($copied.Stage -cin @('isolation','lock','paths','proof','stage','reference','copy','publish','complete')) {$copied.Stage} else {'unknown'}
        $copyReason=switch -CaseSensitive ($copied.Reason) {
            'Source copy refused; see Stage. Existing source/work trees are not overwritten; do not build.' {'SRC12_REFUSED'}
            'Owned source copy stage cleanup could not be safely confirmed.' {'SRC12_CLEANUP_REFUSED'}
            default {if ($null -eq $copied.Reason -and $copyStatus -ceq 'PASS') {'NONE'} else {'UNKNOWN'}}
        }
        $copyCounts=[ordered]@{}
        foreach ($countField in @('Files','Directories','Bytes')) {
            $countValue=$copied.$countField
            $copyCounts[$countField]=if ($countValue -is [ValueType] -and $countValue -isnot [bool] -and $countValue -ge 0 -and $countValue -le 1TB) {[long]$countValue} else {$null}
        }
        $copyDiagnostic=[ordered]@{Status=$copyStatus;Stage=$copyStage;Reason=$copyReason;Counts=$copyCounts;CopyElapsedMs=$phaseTimer.ElapsedMilliseconds;LiveElapsedMs=$liveTimer.ElapsedMilliseconds
            HelperTimeoutSeconds=40;VerificationTimeoutSeconds=10;ArchiveProofPresent=($copied.AuthenticatedDigest -cmatch '\A[0-9a-f]{64}\z')
            ReferenceContentHashPresent=($copied.ReferenceContentHash -cmatch '\A[0-9a-f]{64}\z')
            SourceMetadataHashPresent=($copied.SourceBeforeMetadataHash -cmatch '\A[0-9a-f]{64}\z')
            DestinationMetadataHashPresent=($copied.DestinationMetadataHash -cmatch '\A[0-9a-f]{64}\z')}
        Write-Output ('ACTUAL PATCH-05 COPY CHECKS: '+(ConvertTo-Json -InputObject $copyDiagnostic -Depth 5 -Compress))
        if ($copied.Status -cne 'PASS') { throw 'Accepted source copy did not pass; see bounded copy checks.' }
        $backendPath=Join-Path $copied.Destination 'backend/all/all.go';$cmdPath=Join-Path $copied.Destination 'cmd/all/all.go'
        $originalBackend=Join-Path $sourceRoot 'backend/all/all.go';$originalCmd=Join-Path $sourceRoot 'cmd/all/all.go'
        $before=@(foreach ($registryPath in @($backendPath,$cmdPath,$originalBackend,$originalCmd)) { Get-Sha256 -Path $registryPath })
        Expect-Patch05Refusal { Test-RegistryStructure -Path $originalBackend -WorkspaceRoot $workspace -VerifiedCopy $copied -LabRoot $lab -ProtectedRoots @($protected) }
        $proof=Test-RegistryStructure -Path $backendPath -WorkspaceRoot $workspace -VerifiedCopy $copied -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 35
        $after=@(foreach ($registryPath in @($backendPath,$cmdPath,$originalBackend,$originalCmd)) { Get-Sha256 -Path $registryPath })
        if ($proof.Status -cne 'PASS' -or $proof.Stage -cne 'complete' -or -not $proof.BothReviewed -or -not $proof.NoPatch -or -not $proof.NoBuild -or
            $proof.AuthenticatedDigest -cne $locked['sha256'] -or $proof.SourceCommit -cne $locked['commit'] -or
            $proof.Backend.ImportCount -ne 70 -or $proof.Command.ImportCount -ne 78 -or
            -not $proof.Backend.ExactReviewedLayout -or -not $proof.Command.ExactReviewedLayout -or
            $proof.Backend.RegistrySha256 -cne $backendLayout.SHA256 -or $proof.Command.RegistrySha256 -cne $cmdLayout.SHA256 -or
            ($before -join '|') -cne ($after -join '|') -or [IO.File]::ReadAllText($sentinel) -cne 'must remain unchanged') {
            throw 'ACTUAL PATCH-05 BLOCKED: registry structure or readonly proof failed.'
        }
        $public=[ordered]@{Id=$proof.Id;Status=$proof.Status;Stage=$proof.Stage;Version=$proof.Version;SourceCommit=$proof.SourceCommit;AuthenticatedDigest=$proof.AuthenticatedDigest
            Backend=$proof.Backend;Command=$proof.Command;BothReviewed=$true;OriginalAndWorkUnchanged=$true;NoPatch=$true;NoBuild=$true}
        Write-Output ('ACTUAL PATCH-05 PASS: '+(ConvertTo-Json -InputObject $public -Depth 8 -Compress))
    } else { Write-Output 'LIVE SKIP: actual pinned registry structure needs -Live or batch -070.' }
} finally {
    if ($created -and (Test-Path -LiteralPath $base -PathType Container)) { [IO.Directory]::Delete($base,$true) }
}
Write-Output 'PASS PATCH-05: exact reviewed registry structure and safe refusal before patch'
