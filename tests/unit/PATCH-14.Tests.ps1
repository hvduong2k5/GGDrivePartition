#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$overallTimer=[Diagnostics.Stopwatch]::StartNew()
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
foreach ($functionName in @('Test-RepeatablePatch','Read-Patch14AcceptedArtifact','Test-CoreSourceUnchanged','Replace-RegistryImportBlock','Get-SourceDiff','Test-AllowedChangedPaths')) {
    if (-not (Get-Command -Name $functionName -CommandType Function -ErrorAction SilentlyContinue)) { throw "Facade missing $functionName." }
}
function Assert-Patch14([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "PATCH-14 assertion failed: $Label" } }
function Expect-Patch14Refusal([scriptblock]$Action) {
    $failed=$false;try {$null=& $Action} catch {$failed=$true}
    Assert-Patch14 $failed 'invalid repeatability fixture refused'
}
function Copy-Patch14Fixture([object]$Record) { ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Record -Depth 30) -Depth 30 }
function New-Patch14FixtureDiff([object]$Manifest) {
    # Pure synthetic canonical text only, not a claim of accepted export or
    # independently authenticated workspace. Actual gates below are separate.
    $plan=@(New-Patch10Plan -Manifest $Manifest)
    $records=@(foreach ($entry in $plan) { New-Patch10UnifiedFile -Plan $entry -BeforeText $entry.Stock.Text -AfterText $entry.Modified.Text })
    $text=($records | ForEach-Object {$_.UnifiedDiff}) -join ''
    $ref=$plan[0].Generated
    [pscustomobject]@{Id='PATCH-10';Status='PASS';Stage='complete';Profile=$ref.Profile;Version=$ref.Version;SourceCommit=$ref.SourceCommit;AuthenticatedDigest=$ref.AuthenticatedDigest
        ChangedPaths=@('backend/all/all.go','cmd/all/all.go');Files=$records;UnifiedDiff=$text;DiffSha256=(Get-Patch10Hash -Text $text)
        ChangedCount=2;RemovedLines=($records | Measure-Object -Property RemovedLines -Sum).Sum;AddedLines=0;MetadataOnlyPaths=@('backend/all','cmd/all')
        OriginalUnchanged=$true;OnlyImportBlocksChanged=$true;SourceScopeRechecked=$true;FormatterRerun=$false;FormatEvidenceMode='PreviouslyVerifiedIdenticalBytes'
        WorkContentHash=('a'*64);WorkMetadataHash=('b'*64);NoPatch=$true;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
}
$core=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$plus=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-plus.json')
$fixtureA=New-Patch14FixtureDiff -Manifest $core
$fixtureB=New-Patch14FixtureDiff -Manifest $core
$allowedA=Test-AllowedChangedPaths -Diff $fixtureA -Manifest $core
$allowedB=Test-AllowedChangedPaths -Diff $fixtureB -Manifest $core
$artifactPin=Get-Patch14ArtifactPin
$fixtureArtifact=[pscustomobject]@{Text=$fixtureA.UnifiedDiff;Bytes=$artifactPin.Bytes;SHA256=$artifactPin.SHA256}
Assert-Patch14 ($allowedA.Status -ceq 'PASS' -and $allowedB.Status -ceq 'PASS' -and $fixtureA.UnifiedDiff -ceq $fixtureB.UnifiedDiff) 'pure independent identical regeneration fixture'
$measuredA=Assert-Patch14RegeneratedBytes -Diff $fixtureA -Allowed $allowedA -Artifact $fixtureArtifact
$measuredB=Assert-Patch14RegeneratedBytes -Diff $fixtureB -Allowed $allowedB -Artifact $fixtureArtifact
Assert-Patch14 ($measuredA.ByteIdentical -and $measuredB.ByteIdentical -and $measuredA.SHA256 -ceq '97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa' -and $measuredA.Bytes -eq 7066 -and $measuredA.GitBlob -ceq 'e593208599694f91fef07a6d3c7ab411a03b190c' -and $measuredA.SHA256 -ceq $measuredB.SHA256) 'exact canonical expected fixture SHA256, Git blob and bytes'
# Exact tracked canonical artifact can appear as full Windows CRLF checkout.
# Explicitly verify the canonical Git/SHA pins after complete conversion;
# mixed endings and actual regenerated CRLF output must still be refused.
$encoding=[Text.UTF8Encoding]::new($false,$true)
$lfBytes=$encoding.GetBytes($fixtureArtifact.Text)
$crlfBytes=$encoding.GetBytes($fixtureArtifact.Text.Replace([string][char]10,[string]([char]13)+[char]10))
$canonLF=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $lfBytes -ExpectedBytes $artifactPin.Bytes -Newlines $artifactPin.Newlines -ExpectedBlob $artifactPin.Blob -ExpectedSHA256 $artifactPin.SHA256 -Kind 'fixture LF'
$canonCRLF=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $crlfBytes -ExpectedBytes $artifactPin.Bytes -Newlines $artifactPin.Newlines -ExpectedBlob $artifactPin.Blob -ExpectedSHA256 $artifactPin.SHA256 -Kind 'fixture full CRLF'
Assert-Patch14 ($crlfBytes.Length -eq 7234 -and $canonLF.Length -eq 7066 -and $canonCRLF.Length -eq 7066 -and [Convert]::ToBase64String($canonLF) -ceq [Convert]::ToBase64String($canonCRLF)) 'explicit full checkout CRLF canonical proof, no silent actual output conversion'
$firstNewline=$fixtureArtifact.Text.IndexOf([char]10)
$mixed=$encoding.GetBytes($fixtureArtifact.Text.Insert($firstNewline,[string][char]13))
Expect-Patch14Refusal { ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $mixed -ExpectedBytes $artifactPin.Bytes -Newlines $artifactPin.Newlines -ExpectedBlob $artifactPin.Blob -ExpectedSHA256 $artifactPin.SHA256 -Kind 'fixture mixed endings' }
$bad=Copy-Patch14Fixture -Record $fixtureA
$bad.UnifiedDiff=$bad.UnifiedDiff.Replace("backend/all/all.go","vfs/vfs.go");$bad.DiffSha256=Get-Patch10Hash -Text $bad.UnifiedDiff
Expect-Patch14Refusal { Assert-Patch14RegeneratedBytes -Diff $bad -Allowed $allowedA -Artifact $fixtureArtifact }
$bad=Copy-Patch14Fixture -Record $fixtureA
$bad.UnifiedDiff+=[char]0;$bad.DiffSha256=Get-Patch10Hash -Text $bad.UnifiedDiff
Expect-Patch14Refusal { Assert-Patch14RegeneratedBytes -Diff $bad -Allowed $allowedA -Artifact $fixtureArtifact }
$bad=Copy-Patch14Fixture -Record $fixtureA
$bad.UnifiedDiff=$bad.UnifiedDiff.Replace([string][char]10,[string]([char]13)+[char]10)
Expect-Patch14Refusal { Assert-Patch14RegeneratedBytes -Diff $bad -Allowed $allowedA -Artifact $fixtureArtifact }
$badArtifact=Copy-Patch14Fixture -Record $fixtureArtifact
$badArtifact.SHA256='0'*64
Expect-Patch14Refusal { Assert-Patch14RegeneratedBytes -Diff $fixtureA -Allowed $allowedA -Artifact $badArtifact }
$badArtifact=Copy-Patch14Fixture -Record $fixtureArtifact
$badArtifact.Bytes--
Expect-Patch14Refusal { Assert-Patch14RegeneratedBytes -Diff $fixtureA -Allowed $allowedA -Artifact $badArtifact }
$plusDiff=New-Patch14FixtureDiff -Manifest $plus
$plusAllowed=Test-AllowedChangedPaths -Diff $plusDiff -Manifest $plus
Expect-Patch14Refusal { Assert-Patch14RegeneratedBytes -Diff $plusDiff -Allowed $plusAllowed -Artifact $fixtureArtifact }
if ($IsWindows) {
    $fixtureBase=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH14-fixture-'+[guid]::NewGuid().ToString('N')))).FullName
    try {
        $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $fixtureBase 'private-lab')).FullName
        $fixtureProtected=[IO.Directory]::CreateDirectory((Join-Path $fixtureBase 'protected-fixture')).FullName
        $sentinel=Join-Path $fixtureProtected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
        $fixtureRootA=New-Workspace -Root (Join-Path $fixtureLab 'workspace-a')
        $fixtureRootB=New-Workspace -Root (Join-Path $fixtureLab 'workspace-b')
        $roots=Assert-Patch14WorkspacePair -WorkspaceRoots @($fixtureRootA,$fixtureRootB) -LabRoot $fixtureLab -ProtectedRoots @($fixtureProtected)
        Assert-Patch14 ($roots.Count -eq 2 -and [string]::Equals($roots[0],$fixtureRootA,[StringComparison]::Ordinal) -and [string]::Equals($roots[1],$fixtureRootB,[StringComparison]::Ordinal)) 'actual distinct isolated ordinary fixture workspace pair'
        Expect-Patch14Refusal { Assert-Patch14WorkspacePair -WorkspaceRoots @($fixtureRootA,$fixtureRootA) -LabRoot $fixtureLab -ProtectedRoots @($fixtureProtected) }
        Expect-Patch14Refusal { Assert-Patch14WorkspacePair -WorkspaceRoots @($fixtureRootA,(Join-Path $fixtureRootA 'nested')) -LabRoot $fixtureLab -ProtectedRoots @($fixtureProtected) }
        Expect-Patch14Refusal { Assert-Patch14WorkspacePair -WorkspaceRoots @($fixtureRootA,($fixtureRootB+[char]0)) -LabRoot $fixtureLab -ProtectedRoots @($fixtureProtected) }
        Expect-Patch14Refusal { Assert-Patch14WorkspacePair -WorkspaceRoots @($fixtureRootA,$fixtureProtected) -LabRoot $fixtureLab -ProtectedRoots @($fixtureProtected) }
        $fake=[pscustomobject]@{Id='forged';Status='BLOCKED'}
        $blocked=Test-RepeatablePatch -Manifest $core -WorkspaceRoots @($fixtureRootA,$fixtureRootA) -VerifiedCopies @($fake,$fake) -VerifiedExtractions @($fake,$fake) -LabRoot $fixtureLab -ProtectedRoots @($fixtureProtected)
        Assert-Patch14 ($blocked.Status -ceq 'BLOCKED' -and $blocked.PatchAttempts -eq 0 -and $blocked.CompletedRuns -eq 0 -and -not $blocked.Repeatable) 'public duplicate workspace refusal before mutations'
        Assert-Patch14 ([IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'fixture sentinel unchanged'
    } finally { [IO.Directory]::Delete($fixtureBase,$true) }
}
Write-Output 'FIXTURE PATCH-14 PASS: independent deterministic pure regenerated bytes/hash, different manifest/content/path/CRLF/NUL and artifact pin refusal, exact distinct marked roots and overlap/alias/protected refusal. No actual export or repeatability claim from fixtures.'

$branch=$env:GITHUB_HEAD_REF
$batchLive=$branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-080(?:-|\z)'
if ($Live -or $batchLive) {
    if (-not $IsWindows) { throw 'ACTUAL PATCH-14 BLOCKED: Windows private local lab required.' }
    # Exact signed tracked #79 export is mandatory, no synthetic fallback.
    $artifact=Read-Patch14AcceptedArtifact
    $base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-PATCH14-live-'+[guid]::NewGuid().ToString('N')))).FullName
    try {
        $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
        $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
        $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
        $workspaceA=New-Workspace -Root (Join-Path $lab 'workspace-a')
        $workspaceB=New-Workspace -Root (Join-Path $lab 'workspace-b')
        $roots=Assert-Patch14WorkspacePair -WorkspaceRoots @($workspaceA,$workspaceB) -LabRoot $lab -ProtectedRoots @($protected)
        $savedA=Save-UpstreamLockFile -WorkspaceRoot $workspaceA;$savedB=Save-UpstreamLockFile -WorkspaceRoot $workspaceB
        Assert-Patch14 ($savedA.Status -ceq 'PASS' -and $savedB.Status -ceq 'PASS' -and $savedA.Lock['sha256'] -ceq $artifact.AuthenticatedDigest -and
            $savedB.Lock['sha256'] -ceq $artifact.AuthenticatedDigest -and $savedA.Lock['commit'] -ceq $artifact.SourceCommit -and $savedB.Lock['commit'] -ceq $artifact.SourceCommit) 'independent exact accepted locks'
        $lock=$savedA.Lock;$tag=$lock['tag'];$assetName=$lock['sourceArchive']
        $snapshot=Join-Path $workspaceA 'reports/selected-release.json'
        $page=Invoke-RcloneReleasePage -Page 1 -TimeoutSec 10
        $null=Select-StableRelease -Version $tag -Releases $page -ReportPath $snapshot
        $url=Get-SourceDownloadUrl -Version $tag -MetadataPath $snapshot
        $download=Download-SourceArchive -Url $url -Path (Join-Path $workspaceA "upstream/downloads/$assetName") -MetadataPath $snapshot -TimeoutSeconds 25 -MaxAttempts 1
        Assert-Patch14 ($download.Status -ceq 'PASS' -and $download.Length -eq $lock['sourceArchiveBytes']) 'actual official locked archive download'
        # A and B use independently authenticated copies of one official archive;
        # no extra external download, no copy of an already modified tree.
        $aUp=Resolve-Patch02ExactChild -Parent $workspaceA -Name 'upstream' -Directory $true
        $aDownloads=Resolve-Patch02ExactChild -Parent $aUp -Name 'downloads' -Directory $true
        $archiveA=Resolve-Patch02ExactChild -Parent $aDownloads -Name $assetName -Directory $false
        $checked=Get-Src07CheckedArchive -Path $archiveA
        Assert-Patch14 ((Test-Patch11ExactString -Actual $archiveA -Expected $download.Path) -and $checked.Length -eq $lock['sourceArchiveBytes'] -and
            (Test-Patch11ExactString -Actual $checked.AssetName -Expected $assetName) -and (Test-Patch11ExactString -Actual $checked.Version -Expected $tag)) 'exact independently bounded source archive path'
        $bUp=Resolve-Patch02ExactChild -Parent $workspaceB -Name 'upstream' -Directory $true
        $bDownloads=[IO.Path]::Combine($bUp,'downloads')
        if (-not (Test-PathWithinWorkspace -Path $bDownloads -WorkspaceRoot $workspaceB)) { throw 'Unsafe second archive downloads path.' }
        $entryCount=0
        foreach ($item in [IO.Directory]::EnumerateFileSystemEntries($bUp)) {
            $entryCount++;if ($entryCount -gt 4096 -or [string]::Equals([IO.Path]::GetFileName($item),'downloads',[StringComparison]::OrdinalIgnoreCase)) { throw 'Second archive downloads already occupied or aliased.' }
        }
        [void][IO.Directory]::CreateDirectory($bDownloads)
        $exactDownloads=Resolve-Patch02ExactChild -Parent $bUp -Name 'downloads' -Directory $true
        Assert-Patch14 ((Test-Patch11ExactString -Actual $exactDownloads -Expected $bDownloads) -and (Test-PathWithinWorkspace -Path $exactDownloads -WorkspaceRoot $workspaceB)) 'exact new second workspace downloads'
        $archiveB=[IO.Path]::Combine($exactDownloads,$assetName)
        if (-not (Test-PathWithinWorkspace -Path $archiveB -WorkspaceRoot $workspaceB)) { throw 'Unsafe second archive target.' }
        $native=Get-Patch09NativeType
        $guard=$native::OpenReadGuard($archiveA,256MB)
        try {
            Assert-Patch14 ($guard.Length -eq $lock['sourceArchiveBytes'] -and
                (Test-Patch11ExactString -Actual (Get-Patch09StreamHash -Stream $guard -ExactBytes $guard.Length -Cap 256MB) -Expected $lock['sha256'])) 'first official archive locked exact digest before copy'
            $guard.Position=0
            $destinationStream=[IO.File]::Open($archiveB,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try {
                $chunk=[byte[]]::new(65536);[long]$total=0
                while (($got=$guard.Read($chunk,0,$chunk.Length)) -gt 0) {
                    $total+=$got
                    if ($total -gt $lock['sourceArchiveBytes'] -or $overallTimer.Elapsed.TotalSeconds -ge 180) { throw 'Second archive copy exceeds byte/deadline bound.' }
                    $destinationStream.Write($chunk,0,$got)
                }
                Assert-Patch14 ($total -eq $lock['sourceArchiveBytes']) 'second archive exact length'
                $destinationStream.Flush($true)
            } finally { $destinationStream.Dispose() }
        } finally { $guard.Dispose() }
        $bArchive=Resolve-Patch02ExactChild -Parent $exactDownloads -Name $assetName -Directory $false
        $checkB=Get-Src07CheckedArchive -Path $bArchive
        Assert-Patch14 ((Test-Patch11ExactString -Actual $bArchive -Expected $archiveB) -and $checkB.Length -eq $lock['sourceArchiveBytes'] -and
            (Test-Patch11ExactString -Actual (Get-Sha256 -Path $bArchive) -Expected $lock['sha256'])) 'second exact archive bytes independent local copy'
        $sourceA=[IO.Path]::Combine($workspaceA,'upstream',$tag);$sourceB=[IO.Path]::Combine($workspaceB,'upstream',$tag)
        $expandedA=Expand-SourceArchive -Path $archiveA -Destination $sourceA -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 45
        $expandedB=Expand-SourceArchive -Path $archiveB -Destination $sourceB -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -ExtractionTimeoutSeconds 45
        Assert-Patch14 ($expandedA.Status -ceq 'PASS' -and $expandedB.Status -ceq 'PASS' -and $expandedA.Destination -ceq $sourceA -and $expandedB.Destination -ceq $sourceB -and
            $expandedA.AuthenticatedDigest -ceq $artifact.AuthenticatedDigest -and $expandedB.AuthenticatedDigest -ceq $artifact.AuthenticatedDigest) 'both independent freshly authenticated official extractions'
        $copyA=Copy-SourceToWorkDirectory -WorkspaceRoot $workspaceA -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60
        $copyB=Copy-SourceToWorkDirectory -WorkspaceRoot $workspaceB -ProfileName core -LabRoot $lab -ProtectedRoots @($protected) -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds 60
        Write-Output ("ACTUAL PATCH-14 COPY CHECKS: A={0}/{1}; B={2}/{3}; elapsedMs={4}" -f $copyA.Status,$copyA.Stage,$copyB.Status,$copyB.Stage,$overallTimer.ElapsedMilliseconds)
        Assert-Patch14 ($copyA.Status -ceq 'PASS' -and $copyB.Status -ceq 'PASS' -and $copyA.ReferenceContentHash -ceq $artifact.OriginalContentHash -and
            $copyB.ReferenceContentHash -ceq $artifact.OriginalContentHash -and $copyA.DestinationContentHash -ceq $copyB.DestinationContentHash -and $copyA.Destination -cne $copyB.Destination) 'both independent actual pristine signed copies'
        # Exact owning -080 CI process only: 360s after separate approved
        # infrastructure change. Production per-operation caps unchanged.
        $remaining=[int][Math]::Floor(340-$overallTimer.Elapsed.TotalSeconds)
        if ($remaining -lt 120) { throw 'ACTUAL PATCH-14 BLOCKED: insufficient budget for both complete signed repeatability proofs.' }
        $result=Test-RepeatablePatch -Manifest $core -WorkspaceRoots $roots -VerifiedCopies @($copyA,$copyB) -VerifiedExtractions @($expandedA,$expandedB) -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds ([Math]::Min(300,$remaining))
        Write-Output ("ACTUAL PATCH-14 CHECKS: status={0}; stage={1}; workspace={2}; completed={3}; patchAttempts={4}; last={5}/{6}; elapsedMs={7}; overallMs={8}" -f $result.Status,$result.Stage,$result.ActiveWorkspaceIndex,$result.CompletedRuns,$result.PatchAttempts,$result.LastOperationStatus,$result.LastOperationStage,$result.ElapsedMs,$overallTimer.ElapsedMilliseconds)
        Assert-Patch14 ($result.Status -ceq 'PASS' -and $result.Valid -and $result.Stage -ceq 'complete' -and $result.WorkspaceCount -eq 2 -and $result.CompletedRuns -eq 2 -and $result.PatchAttempts -eq 2 -and
            $result.Repeatable -and $result.MatchesAcceptedArtifact -and $result.NoDuplicateImports -and $result.OriginalUnchanged -and $result.ProtectedCoreUnchanged -and $result.RerunNoMutation -and
            $result.AcceptedPatchSHA256 -ceq $artifact.SHA256 -and $result.AcceptedPatchBytes -eq 7066 -and $result.AcceptedArtifactBlob -ceq $artifact.GitBlob -and
            $result.AcceptedReportBlob -ceq $artifact.ReportBlob -and $result.ArtifactCheckoutMode -ceq $artifact.ArtifactCheckoutMode -and $result.ArtifactCheckoutSHA256 -ceq $artifact.ArtifactCheckoutSHA256 -and
            (($result.ArtifactCheckoutMode -ceq 'ExactLF' -and $result.ArtifactCheckoutBytes -eq 7066 -and $result.ArtifactCheckoutSHA256 -ceq $artifact.SHA256) -or ($result.ArtifactCheckoutMode -ceq 'FullCRLFCheckoutCanonicalized' -and $result.ArtifactCheckoutBytes -eq 7234)) -and $result.NoApplyOfExportedPatch -and $result.NoBuild -and -not $result.FormatterRerun -and -not $result.RuntimeVerified) 'two full actual fresh signed repeatability proofs'
        foreach ($run in $result.Runs) {
            Assert-Patch14 ($run.PatchSHA256 -ceq $artifact.SHA256 -and $run.PatchBytes -eq $artifact.Bytes -and $run.PatchGitBlob -ceq $artifact.GitBlob -and
                $run.RerunStatus -ceq 'BLOCKED' -and $run.RerunStage -ceq 'structure' -and $run.RerunCommitAttempts -eq 0 -and $run.RerunPublishedCount -eq 0 -and
                $run.RerunNoMutation -and $run.DuplicateFree -and $run.SignedScopeRechecked -and $run.ProtectedCount -eq 11 -and $run.RegistryChecks.Count -eq 2 -and
                $run.WorkMetadataHashBeforeRerun -ceq $run.WorkMetadataHashAfterRerun -and $run.RegistryChecks[0].ImportCount -eq 2 -and $run.RegistryChecks[1].ImportCount -eq 28) 'each actual fresh and rerun-refused exact candidate/no duplicates'
            foreach ($one in $run.ProtectedChecks) { Assert-Patch14 ($one.Unchanged -and $one.OriginalSHA256 -ceq $one.WorkSHA256) 'each protected representative unchanged' }
        }
        Assert-Patch14 ($result.Runs[0].OriginalContentHash -ceq $result.Runs[1].OriginalContentHash -and $result.Runs[0].WorkContentHash -ceq $result.Runs[1].WorkContentHash -and
            [IO.File]::ReadAllText($sentinel) -ceq 'unchanged') 'both independent signed source/work hashes and protected sentinel'
        if ($overallTimer.Elapsed.TotalSeconds -ge 345) { throw 'ACTUAL PATCH-14 BLOCKED: evidence exceeded reserved cleanup deadline.' }
        $safe=[ordered]@{Id=$result.Id;Status=$result.Status;Stage=$result.Stage;Profile=$result.Profile;Version=$result.Version;SourceCommit=$result.SourceCommit;AuthenticatedDigest=$result.AuthenticatedDigest
            WorkspaceCount=2;CompletedRuns=2;AcceptedPatchSHA256=$result.AcceptedPatchSHA256;AcceptedPatchBytes=$result.AcceptedPatchBytes;AcceptedArtifactBlob=$result.AcceptedArtifactBlob;AcceptedReportBlob=$result.AcceptedReportBlob
            AcceptedReportRun=$result.AcceptedReportRun;AcceptedReportJob=$result.AcceptedReportJob;AcceptedReportFinalRun=$result.AcceptedReportFinalRun;AcceptedReportFinalJob=$result.AcceptedReportFinalJob
            ArtifactCheckoutMode=$result.ArtifactCheckoutMode;ArtifactCheckoutBytes=$result.ArtifactCheckoutBytes;ArtifactCheckoutSHA256=$result.ArtifactCheckoutSHA256;Runs=$result.Runs;Repeatable=$true;MatchesAcceptedArtifact=$true;NoDuplicateImports=$true
            OriginalUnchanged=$true;ProtectedCoreUnchanged=$true;RerunNoMutation=$true;NoApplyOfExportedPatch=$true;NoBuild=$true;FormatterRerun=$false;RuntimeVerified=$false;OverallElapsedMs=$overallTimer.ElapsedMilliseconds}
        Write-Output ('ACTUAL PATCH-14 PASS: '+(ConvertTo-Json -InputObject $safe -Depth 15 -Compress))
    } finally { [IO.Directory]::Delete($base,$true) }
} else { Write-Output 'LIVE SKIP: actual two-workspace signed repeatability requires -Live or batch -080.' }
Write-Output 'PASS PATCH-14: exact deterministic repeatability and duplicate refusal; actual proof separate as required.'
