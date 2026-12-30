#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($command in @('Test-AllowedChangedPaths','Read-Patch11UnifiedDiff','Get-SourceDiff','New-Patch10Plan','Read-ModuleManifest','Replace-RegistryImportBlock')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Rejected([scriptblock]$Action,[string]$Label) {
    $failed=$false
    try { $null=& $Action } catch {$failed=$true}
    Assert-Case $failed $Label
}
function Copy-FixtureObject([object]$Object) { ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Object -Depth 30) -Depth 30 }
function New-Patch11FixtureReceipt([object]$Manifest) {
    # Synthetic receipts exercise pure parser and binding only. Their
    # content is deterministic known source text, not signed-source evidence.
    $plan=@(New-Patch10Plan -Manifest $Manifest)
    $records=@(foreach ($entry in $plan) {
        New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Modified.Text
    })
    $text=($records | ForEach-Object {$_.UnifiedDiff}) -join ''
    $ref=$plan[0].Generated
    return [pscustomobject]@{
        Id='PATCH-10';Status='PASS';Stage='complete';Profile=$ref.Profile;Version=$ref.Version;SourceCommit=$ref.SourceCommit;AuthenticatedDigest=$ref.AuthenticatedDigest
        ChangedPaths=@('backend/all/all.go','cmd/all/all.go');Files=$records;UnifiedDiff=$text;DiffSha256=(Get-Patch10Hash -Text $text)
        ChangedCount=2;RemovedLines=($records | Measure-Object -Property RemovedLines -Sum).Sum;AddedLines=0
        MetadataOnlyPaths=@('backend/all','cmd/all');OriginalUnchanged=$true;OnlyImportBlocksChanged=$true;SourceScopeRechecked=$true
        FormatterRerun=$false;FormatEvidenceMode='PreviouslyVerifiedIdenticalBytes';WorkContentHash=('a'*64);WorkMetadataHash=('b'*64)
        NoPatch=$true;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null
    }
}
function Assert-Blocked($Receipt,$Manifest,[string]$Label) {
    $result=Test-AllowedChangedPaths -Diff $Receipt -Manifest $Manifest
    Assert-Case ($result.Id -ceq 'PATCH-11' -and $result.Status -ceq 'BLOCKED' -and -not $result.Valid -and
        $result.ChangedCount -eq 0 -and $result.ChangedPaths.Count -eq 0 -and $result.Files.Count -eq 0 -and
        $null -eq $result.DiffSha256 -and $result.NoPatch -and $result.NoBuild -and $result.DoNotBuild) $Label
}
$coreManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plusManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$coreReceipt=New-Patch11FixtureReceipt -Manifest $coreManifest
$plusReceipt=New-Patch11FixtureReceipt -Manifest $plusManifest
foreach ($fixture in @([pscustomobject]@{Receipt=$coreReceipt;Manifest=$coreManifest;Removed=118},[pscustomobject]@{Receipt=$plusReceipt;Manifest=$plusManifest;Removed=114})) {
    $receipt=$fixture.Receipt;$manifestEntry=$fixture.Manifest;$expectedRemoved=$fixture.Removed
    $accepted=Test-AllowedChangedPaths -Diff $receipt -Manifest $manifestEntry
    Assert-Case ($accepted.Status -ceq 'PASS' -and $accepted.Valid -and $accepted.Profile -ceq $manifestEntry.profile -and
        $accepted.ChangedCount -eq 2 -and ($accepted.ChangedPaths -join '|') -ceq 'backend/all/all.go|cmd/all/all.go' -and
        $accepted.RemovedLines -eq $expectedRemoved -and $accepted.AddedLines -eq 0 -and $accepted.DiffSha256 -ceq $receipt.DiffSha256 -and
        $accepted.OriginalUnchanged -and $accepted.OnlyImportBlocksChanged -and $accepted.SourceScopeReceiptValidated -and
        -not $accepted.ActualTreeRechecked -and $accepted.NoPatch -and $accepted.NoBuild -and $accepted.DoNotBuild -and
        @($accepted.Files | Where-Object {-not $_.RoundTripVerified}).Count -eq 0) 'complete exact pair pure fixture round-trip'
}
Assert-Blocked -Receipt $coreReceipt -Manifest $plusManifest -Label 'wrong selected profile'
$badManifest=Copy-FixtureObject -Object $coreManifest
$badManifest.profile=[string]::Concat($badManifest.profile,[string][char]0)
Assert-Blocked -Receipt $coreReceipt -Manifest $badManifest -Label 'NUL-camouflaged profile rejected'
$badManifest=Copy-FixtureObject -Object $coreManifest
$badManifest.commands[0]=[string]::Concat($badManifest.commands[0],[string][char]0)
Assert-Blocked -Receipt $coreReceipt -Manifest $badManifest -Label 'NUL-camouflaged command rejected'
Assert-Blocked -Receipt $coreReceipt.UnifiedDiff -Manifest $coreManifest -Label 'unbound raw text is not authenticated receipt'
Assert-Blocked -Receipt $null -Manifest $coreManifest -Label 'no receipt'
$plan=@(New-Patch10Plan -Manifest $coreManifest)
$text=$coreReceipt.UnifiedDiff;$lf=[string][char]10
$firstHeader='diff --git a/backend/all/all.go b/backend/all/all.go'
$firstContext=' package all'
# Recompute overall SHA for each adversarial text to prove actual parser
# rejects content independently of its combined digest. No diff is applied.
$malformed=@(
    @{Label='VFS path';Text=$text.Replace('backend/all/all.go','vfs/vfs.go')},
    @{Label='OAuth path';Text=$text.Replace('cmd/all/all.go','lib/oauthutil/oauthutil.go')},
    @{Label='alias case';Text=$text.Replace('cmd/all/all.go','cmd/all/ALL.go')},
    @{Label='traversal';Text=$text.Replace('backend/all/all.go','backend/../backend/all/all.go')},
    @{Label='absolute';Text=$text.Replace('a/backend/all/all.go','C:/backend/all/all.go')},
    @{Label='backslash';Text=$text.Replace('a/backend/all/all.go','a\backend\all\all.go')},
    @{Label='quoted';Text=$text.Replace('a/backend/all/all.go','"a/backend/all/all.go"')},
    @{Label='metadata timestamp';Text=$text.Replace('--- a/backend/all/all.go',('--- a/backend/all/all.go'+[char]9+'2026-12-30'))},
    @{Label='rename';Text=$text.Replace($firstHeader,($firstHeader+$lf+'rename from backend/all/all.go'))},
    @{Label='mode';Text=$text.Replace($firstHeader,($firstHeader+$lf+'new file mode 100755'))},
    @{Label='binary';Text=$text.Replace($firstHeader,($firstHeader+$lf+'GIT binary patch'))},
    @{Label='hunk count';Text=$text.Replace('@@ -1,','@@ -0,')},
    @{Label='hunk trailing context';Text=$text.Replace(' @@', ' @@ injection')},
    @{Label='context edit';Text=$text.Replace($firstContext,' package other')},
    @{Label='added wrong import';Text=$text.Replace(' '+[char]9+'// Active commands',(' '+[char]9+'// Active commands'+$lf+'+'+[char]9+'_ "github.com/rclone/rclone/cmd/sync"'))},
    @{Label='outside import removal';Text=$text.Replace($firstContext,'-package all')},
    @{Label='duplicate header';Text=$text.Replace($firstHeader,($firstHeader+$lf+$firstHeader))},
    @{Label='duplicate file';Text=($text+$coreReceipt.Files[1].UnifiedDiff)},
    @{Label='extra VFS section';Text=($text+'diff --git a/vfs/vfs.go b/vfs/vfs.go'+$lf+'--- a/vfs/vfs.go'+$lf+'+++ b/vfs/vfs.go'+$lf+'@@ -1,1 +1,1 @@'+$lf+'-package vfs'+$lf+'+package other'+$lf)},
    @{Label='omitted required section';Text=$coreReceipt.Files[0].UnifiedDiff},
    @{Label='order reversal';Text=($coreReceipt.Files[1].UnifiedDiff+$coreReceipt.Files[0].UnifiedDiff)},
    @{Label='truncated';Text=$text.Substring(0,$text.Length-4)},
    @{Label='extra blank';Text=($text+$lf)},
    @{Label='CRLF';Text=$text.Replace($lf,([string][char]13+$lf))},
    @{Label='NUL';Text=[string]::Concat($text,[string][char]0)},
    @{Label='size bound';Text=('x'*131073)}
)
foreach ($variant in $malformed) {
    Assert-Case (-not [string]::Equals([string]$variant.Text,$text,[StringComparison]::Ordinal)) ('nontrivial malformed test '+$variant.Label)
    if ($variant.Label -ceq 'NUL') {
        Assert-Case ($variant.Text.Length -eq ($text.Length+1) -and $variant.Text[$variant.Text.Length-1] -eq [char]0) 'NUL fixture explicitly contains final zero character'
    }
    Assert-Rejected { Read-Patch11UnifiedDiff -Text $variant.Text -Plan $plan } ('independent strict parser rejects '+$variant.Label)
    $bad=Copy-FixtureObject -Object $coreReceipt
    $bad.UnifiedDiff=$variant.Text;$bad.DiffSha256=Get-Patch10Hash -Text $variant.Text
    Assert-Blocked -Receipt $bad -Manifest $coreManifest -Label ('rehashed malformed diff rejected '+$variant.Label)
}
foreach ($variant in @('combined hash','file hash','file content','file counts','top count','top path','duplicate path','metadata path','metadata alias','metadata duplicate','scope','format','work hash','partial','NUL top path','NUL metadata','NUL file path','NUL file text','NUL file hash','NUL format mode','NUL identity','NUL field name')) {
    $bad=Copy-FixtureObject -Object $coreReceipt
    switch ($variant) {
        'combined hash' {$bad.DiffSha256='f'*64}
        'file hash' {$bad.Files[0].AfterSHA256='f'*64}
        'file content' {$bad.Files[0].UnifiedDiff=$bad.Files[1].UnifiedDiff}
        'file counts' {$bad.Files[0].RemovedLines++}
        'top count' {$bad.RemovedLines++}
        'top path' {$bad.ChangedPaths[0]='vfs/vfs.go'}
        'duplicate path' {$bad.ChangedPaths[1]=$bad.ChangedPaths[0]}
        'metadata path' {$bad.MetadataOnlyPaths[0]='lib/oauthutil'}
        'metadata alias' {$bad.MetadataOnlyPaths[0]='Backend/all'}
        'metadata duplicate' {$bad.MetadataOnlyPaths[1]=$bad.MetadataOnlyPaths[0]}
        'scope' {$bad.SourceScopeRechecked=$false}
        'format' {$bad.FormatterRerun=$true}
        'work hash' {$bad.WorkContentHash='not-a-hash'}
        'partial' {$bad.Status='BLOCKED'}
        'NUL top path' {$bad.ChangedPaths[0]=[string]::Concat($bad.ChangedPaths[0],[string][char]0)}
        'NUL metadata' {$bad.MetadataOnlyPaths[0]=[string]::Concat($bad.MetadataOnlyPaths[0],[string][char]0)}
        'NUL file path' {$bad.Files[0].RelativePath=[string]::Concat($bad.Files[0].RelativePath,[string][char]0)}
        'NUL file text' {$bad.Files[0].UnifiedDiff=[string]::Concat($bad.Files[0].UnifiedDiff,[string][char]0)}
        'NUL file hash' {$bad.Files[0].BeforeSHA256=[string]::Concat($bad.Files[0].BeforeSHA256,[string][char]0)}
        'NUL format mode' {$bad.FormatEvidenceMode=[string]::Concat($bad.FormatEvidenceMode,[string][char]0)}
        'NUL identity' {$bad.Profile=[string]::Concat($bad.Profile,[string][char]0)}
        'NUL field name' {
            # Use an ordinal dictionary to ensure the malformed name really
            # exists even when PS member-name comparison is culture-based.
            $names=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
            foreach ($property in $bad.PSObject.Properties) {$names.Add($property.Name,$property.Value)}
            $savedValue=$names['ChangedPaths'];$null=$names.Remove('ChangedPaths')
            $names.Add([string]::Concat('ChangedPaths',[string][char]0),$savedValue)
            $bad=$names
        }
    }
    Assert-Blocked -Receipt $bad -Manifest $coreManifest -Label ('receipt digest/scope binding rejects '+$variant)
}
Write-Output 'PATCH-11 FIXTURES PASS: exact Core/Plus pair and complete round-trip; reject extra/alias/traversal/metadata/rename/mode/binary paths, malformed/duplicate/truncated/reordered hunks, non-import and injected content, altered hashes/counts/scope/profile and NUL receipt/manifest identities.'

$branch=$env:GITHUB_HEAD_REF
$batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-076(?:-|\z)'
if ($Live -or $batchLive) {
    if (-not $IsWindows) { throw 'ACTUAL PATCH-11 BLOCKED: Windows private lab required.' }
    # The accepted actual PATCH-09 report proves gofmt emitted identical
    # bytes from exact Core registry SHA256s. Reuse that byte-linked
    # result only; this new test does not provision/emulate/rerun gofmt.
    $formatReport=Read-Patch10AcceptedFormatReport
    $formatProof=$formatReport.actualVerifiedMetadata
    $actualManualRun=$formatReport.manualLab.run_url
    $actualManualJob=$formatReport.manualLab.job_url
    $base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH11-'+[guid]::NewGuid().ToString('N')))).FullName
    try {
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
        $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
        $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
        $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
        $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
        if ($saved.Status -cne 'PASS') { throw 'ACTUAL PATCH-11 BLOCKED: accepted lock failed.' }
        $locked=$saved.Lock;$tag=$locked['tag'];$assetName=$locked['sourceArchive']
        $snapshot=Join-Path $workspace 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspace "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        if ($download.Status -cne 'PASS' -or $download.Length -ne $locked['sourceArchiveBytes']) { throw 'ACTUAL PATCH-11 BLOCKED: locked download failed.' }
        $sourceRoot=Join-Path $workspace "upstream/$tag"
        $expanded=Expand-SourceArchive -Path $download.Path -Destination $sourceRoot -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 40
        if ($expanded.Status -cne 'PASS' -or $expanded.AuthenticatedDigest -cne $locked['sha256']) { throw 'ACTUAL PATCH-11 BLOCKED: signed extraction failed.' }
        $copied=Copy-SourceToWorkDirectory -WorkspaceRoot $workspace -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60
        if ($copied.Status -cne 'PASS') { throw 'ACTUAL PATCH-11 BLOCKED: verified private copy failed.' }
        $workBackend=[IO.Path]::Combine($copied.Destination,'backend','all','all.go')
        $workCommand=[IO.Path]::Combine($copied.Destination,'cmd','all','all.go')
        $originalBackend=[IO.Path]::Combine($sourceRoot,'backend','all','all.go')
        $originalCommand=[IO.Path]::Combine($sourceRoot,'cmd','all','all.go')
        $backend=Generate-BackendImportBlock -Manifest $coreManifest
        $command=Generate-CommandImportBlock -Manifest $coreManifest
        # Existing accepted PATCH-08 is used only as setup of a fresh
        # private fixture. Get-SourceDiff itself makes no patch.
        $patched=Replace-RegistryImportBlock -Path @($workBackend,$workCommand) -Block @($backend,$command) -Manifest $coreManifest -WorkspaceRoot $workspace -VerifiedCopy $copied -VerifiedExtraction $expanded -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60 -ParserTimeoutSeconds 25 -TotalTimeoutSeconds 100
        if ($patched.Status -cne 'PASS') { throw 'ACTUAL PATCH-11 BLOCKED: accepted paired patch fixture setup failed.' }
        $fourPaths=@($workBackend,$workCommand,$originalBackend,$originalCommand)
        $before=@(foreach ($registryPath in $fourPaths) {Get-Sha256 -Path $registryPath})
        $common=@{Original=$sourceRoot;Modified=$copied.Destination;Manifest=$coreManifest;WorkspaceRoot=$workspace;VerifiedCopy=$copied;PatchEvidence=$patched;FormatEvidence=$formatProof;LabRoot=$lab;ProtectedRoots=@($protected)}
        $diffResult=Get-SourceDiff @common -TimeoutSeconds 90 -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 45
        Assert-Case ($diffResult.Status -ceq 'PASS' -and $diffResult.SourceScopeRechecked -and $diffResult.OriginalUnchanged -and
            $diffResult.OnlyImportBlocksChanged -and -not $diffResult.FormatterRerun -and $diffResult.FormatEvidenceMode -ceq 'PreviouslyVerifiedIdenticalBytes') 'actual fresh PATCH-10 prerequisite diff and accepted pinned formatter projection'
        # The validator itself does no I/O, patching or execution. Its
        # round-trip compares exact canonical source and selected patch bytes
        # with the actual fresh authenticated Get-SourceDiff result.
        $verified=Test-AllowedChangedPaths -Diff $diffResult -Manifest $coreManifest
        Assert-Case ($verified.Status -ceq 'PASS' -and $verified.Valid -and $verified.Stage -ceq 'complete' -and
            $verified.Profile -ceq 'core' -and $verified.Version -ceq $tag -and $verified.SourceCommit -ceq $locked['commit'] -and
            $verified.AuthenticatedDigest -ceq $locked['sha256'] -and $verified.ChangedCount -eq 2 -and
            ($verified.ChangedPaths -join '|') -ceq 'backend/all/all.go|cmd/all/all.go' -and $verified.RemovedLines -eq 118 -and
            $verified.AddedLines -eq 0 -and $verified.DiffSha256 -ceq $diffResult.DiffSha256 -and
            $verified.OriginalUnchanged -and $verified.OnlyImportBlocksChanged -and $verified.SourceScopeReceiptValidated -and
            -not $verified.ActualTreeRechecked -and $verified.NoPatch -and $verified.NoBuild -and $verified.DoNotBuild -and
            $verified.WorkContentHash -ceq $diffResult.WorkContentHash -and $verified.WorkMetadataHash -ceq $diffResult.WorkMetadataHash -and
            @($verified.Files | Where-Object {-not $_.RoundTripVerified}).Count -eq 0) 'actual authenticated exact pair and independently reconstructed hashes'
        # Rehashed malicious mutation in memory only, not on the private
        # source/work tree. Prove actual receipts cannot admit an OAuth path.
        $tampered=Copy-FixtureObject -Object $diffResult
        $tampered.UnifiedDiff=$tampered.UnifiedDiff.Replace('cmd/all/all.go','lib/oauthutil/oauthutil.go')
        $tampered.DiffSha256=Get-Patch10Hash -Text $tampered.UnifiedDiff
        Assert-Blocked -Receipt $tampered -Manifest $coreManifest -Label 'actual receipt rehashed injected OAuth path refused'
        $after=@(foreach ($registryPath in $fourPaths) {Get-Sha256 -Path $registryPath})
        Assert-Case (($before -join '|') -ceq ($after -join '|') -and [IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'actual original/work/protected fixture unchanged by diff and pure validation'
        $safe=[ordered]@{Id=$verified.Id;Status=$verified.Status;Valid=$verified.Valid;Stage=$verified.Stage;Profile=$verified.Profile;Version=$verified.Version;SourceCommit=$verified.SourceCommit;AuthenticatedDigest=$verified.AuthenticatedDigest
            ChangedPaths=$verified.ChangedPaths;ChangedCount=$verified.ChangedCount;RemovedLines=$verified.RemovedLines;AddedLines=$verified.AddedLines;DiffSHA256=$verified.DiffSha256
            Files=$verified.Files;MetadataOnlyPaths=$verified.MetadataOnlyPaths;WorkContentHash=$verified.WorkContentHash;WorkMetadataHash=$verified.WorkMetadataHash
            OriginalUnchanged=$true;OnlyImportBlocksChanged=$true;SourceScopeReceiptValidated=$true;ActualTreeRechecked=$false;FormatterRerun=$false;NoPatch=$true;NoBuild=$true;RuntimeVerified=$false
            FormatEvidenceRun=$actualManualRun;FormatEvidenceJob=$actualManualJob;UnauthorizedRehashedOAuthRefused=$true;ElapsedMs=$timer.ElapsedMilliseconds}
        Write-Output ('ACTUAL PATCH-11 PASS: '+(ConvertTo-Json -InputObject $safe -Depth 10 -Compress))
    } finally { [IO.Directory]::Delete($base,$true) }
} else { Write-Output 'LIVE SKIP: actual signed diff validation requires -Live or batch -076.' }
Write-Output 'PASS PATCH-11: exact allowed path and byte-roundtrip diff validation; actual proof separate as required.'
