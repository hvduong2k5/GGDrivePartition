#requires -Version 7.2
# BUILD-13 deterministic manifest from accepted, actual build artifacts.
# Exact reviewed source-run report pins and direct current artifact verification.
# Publication and acceptance require all dependency issues completed.
$script:Build13RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Assert-Build13Keys {
    param([object]$Value,[string[]]$Expected)
    if ($Value -isnot [Collections.IDictionary] -or $Value.Count -ne $Expected.Count) {throw 'BUILD-13 invalid object field count.'}
    foreach ($key in $Expected) {if (@($Value.Keys | Where-Object { [string]::Equals($_,$key,[StringComparison]::Ordinal) }).Count -ne 1) {throw 'BUILD-13 missing or aliased field.'}}
}
function Assert-Build13Digest {
    param([object]$Value,[int]$Length=64)
    if ($Value -isnot [string] -or $Value.Length -ne $Length -or $Value -cnotmatch '\A[0-9a-f]+\z') {throw 'BUILD-13 invalid lowercase digest.'}
}
function Assert-Build13Integer {
    param([object]$Value,[long]$Maximum)
    if (($Value -isnot [int] -and $Value -isnot [long]) -or $Value -lt 1 -or $Value -gt $Maximum) {throw 'BUILD-13 invalid positive integer.'}
}
function Get-Build13SHA {
    param([byte[]]$Bytes)
    return ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes))).ToLowerInvariant()
}
function Get-Build13LockedBytes {
    param([string]$Path,[int]$Cap=65536)
    if ($Cap -lt 1 -or $Cap -gt 1MB) {throw 'BUILD-13 invalid read bound.'}
    $stream=Open-Build12ReadGuard -Path $Path -Cap $Cap
    $clock=[Diagnostics.Stopwatch]::StartNew()
    try {
        if ($stream.Length -lt 1 -or $stream.Length -gt $Cap) {throw 'BUILD-13 guarded text bound.'}
        $bytes=[byte[]]::new([int]$stream.Length);$position=0
        while ($position -lt $bytes.Length) {
            $remaining=[int][Math]::Max(0,10000-$clock.ElapsedMilliseconds)
            if ($remaining -lt 1) {throw 'BUILD-13 guarded text deadline.'}
            $pending=$stream.ReadAsync($bytes,$position,$bytes.Length-$position)
            if (!$pending.Wait($remaining)) {throw 'BUILD-13 guarded text deadline.'}
            $got=$pending.GetAwaiter().GetResult()
            if ($got -lt 1) {throw 'BUILD-13 guarded text truncated.'};$position+=$got
        }
        if ($stream.Length -ne $bytes.Length -or $clock.ElapsedMilliseconds -ge 10000) {throw 'BUILD-13 guarded text changed/timed out.'}
        return ,$bytes
    } finally {$stream.Dispose()}
}
function ConvertFrom-Build13PinnedBytes {
    # Strong SHA-256 and Git blob, only exact LF or complete CRLF checkout.
    param([byte[]]$Bytes,[int]$CanonicalBytes,[int]$Newlines,[string]$GitBlob,[string]$SHA256)
    Assert-Build13Digest -Value $GitBlob -Length 40;Assert-Build13Digest -Value $SHA256
    if ($CanonicalBytes -lt 1 -or $CanonicalBytes -gt 1MB -or $Newlines -lt 1 -or $Newlines -gt $CanonicalBytes -or ($Bytes.Length -ne $CanonicalBytes -and $Bytes.Length -ne ($CanonicalBytes+$Newlines))) {throw 'BUILD-13 reviewed text length mismatch.'}
    $crlf=($Bytes.Length -eq ($CanonicalBytes+$Newlines))
    $canonical=[byte[]]::new($CanonicalBytes);$position=0;$lf=0;$cr=0
    for ($i=0;$i -lt $Bytes.Length;$i++) {
        $oneByte=$Bytes[$i]
        if ($oneByte -eq 13) {
            if (!$crlf -or $i+1 -ge $Bytes.Length -or $Bytes[$i+1] -ne 10) {throw 'BUILD-13 malformed checkout newline.'}
            $cr++;continue
        }
        if ($oneByte -eq 10) {
            if ($crlf -and ($i -eq 0 -or $Bytes[$i-1] -ne 13)) {throw 'BUILD-13 mixed checkout newline.'};$lf++
        }
        if ($position -ge $canonical.Length) {throw 'BUILD-13 canonical bound.'}
        $canonical[$position]=$oneByte;$position++
    }
    if ($position -ne $CanonicalBytes -or $lf -ne $Newlines -or ($crlf -and $cr -ne $Newlines) -or (Get-Build13SHA -Bytes $canonical) -cne $SHA256 -or (Get-Patch10GitBlobIdentity -Bytes $canonical) -cne $GitBlob) {throw 'BUILD-13 exact reviewed text pin mismatch.'}
    return ,$canonical
}
function Read-Build13PinnedRepositoryBytes {
    param([string[]]$Segments,[int]$CanonicalBytes,[int]$Newlines,[string]$GitBlob,[string]$SHA256)
    if ($Segments.Count -lt 2 -or $Segments.Count -gt 4 -or @($Segments | Where-Object {$_ -cnotmatch '\A[A-Za-z0-9-]+(?:\.(?:json|txt))?\z'}).Count) {throw 'BUILD-13 invalid internal repository path.'}
    $parent=Resolve-Build01Root -Root $script:Build13RepoRoot
    for ($i=0;$i -lt $Segments.Count;$i++) {$parent=Resolve-Patch02ExactChild -Parent $parent -Name $Segments[$i] -Directory ($i -lt $Segments.Count-1)}
    $raw=Get-Build13LockedBytes -Path $parent -Cap 1MB
    return ,(ConvertFrom-Build13PinnedBytes -Bytes $raw -CanonicalBytes $CanonicalBytes -Newlines $Newlines -GitBlob $GitBlob -SHA256 $SHA256)
}
function Read-Build13SourceLock {
    $bytes=Read-Build13PinnedRepositoryBytes -Segments @('config','upstream-lock.json') -CanonicalBytes 2176 -Newlines 51 -GitBlob 'f373cb4d9748b208638604a60d3bfb81012c08b7' -SHA256 '041e80a5714ef18d2d808f2ce529d2a35ad679db469f26ea0addc84dda442678'
    $lock=[Text.UTF8Encoding]::new($false,$true).GetString($bytes) | ConvertFrom-Json -AsHashtable -Depth 32
    if ($lock.schemaVersion -ne 1 -or $lock.repository -cne 'https://github.com/rclone/rclone' -or
        $lock.tag -cne 'v1.76.1' -or $lock.commit -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -or
        $lock.sha256 -cne '94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2' -or
        $lock.target -cne 'windows/amd64' -or $lock.toolchain.goVersion -cne '1.27.5' -or
        $lock.toolchain.goToolchain -cne 'local' -or $lock.toolchain.sha256 -cne 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847') {throw 'BUILD-13 accepted source lock mismatch.'}
    return $lock
}
function Get-Build13ReviewedDependencyPins {
    # Exact source-run evidence. #89/90/91/92 raw closed completed; final
    # acceptance separately observed, with exact stable report and source
    # bytes at accepted merges. Pin canonical report + actual source/test
    # evidence, preserving ordinary vs manual source-run distinction.
    @(
        [pscustomobject]@{Id='BUILD-09';Issue=89;Bytes=8818;Newlines=188;GitBlob='dcc245dc73249daf0223140e7de58e586cf77b8c';Sha256='3581fd9027c104e4ad284a3aa85e634f32c60183f39cab10ff1ae66ba3b5cedd';TestedHead='f25f3a5582e33acfcb264e007eee717a31c80347';RunId='52810347818';ManualRunId='52810461199';SourceBlob='886b084537c79b2a8a4856c186b8190734431860';TestBlob='4155aa4cca58e9db477a9f7a472c0edab24f6911'}
        [pscustomobject]@{Id='BUILD-10';Issue=90;Bytes=7545;Newlines=147;GitBlob='c74306ea70cf1c9045dc0678160883e4ff85edfd';Sha256='2e86912d73c3fa3b24ce8db4fd189bd977daf554846e02e667a4bea3ccaab255';TestedHead='f25f3a5582e33acfcb264e007eee717a31c80347';RunId='52810347818';ManualRunId='52810461199';SourceBlob='9aa636986c243900ba845499b2a8a275551d5a20';TestBlob='710a12871cb983e1e6f3e1b9bb9c30d8ac05568b'}
        [pscustomobject]@{Id='BUILD-11';Issue=91;Bytes=33497;Newlines=808;GitBlob='3e86ebfa909520eb28c68fb2ecba6a10e65a7cd7';Sha256='bb25f26d57c06082d6ffe92dce300c1ee0d53df673d900a84262f755ee0f5021';TestedHead='fb620f6ee5d52675efe94f07b12a894979463def';RunId='52808373302';ManualRunId=$null;SourceBlob='96837addc14781d6474db377363f15a5cf581c11';TestBlob='d7affe1f6b92c9d3cc6f9a92640bbc85e24286d6'}
        [pscustomobject]@{Id='BUILD-12';Issue=92;Bytes=8252;Newlines=138;GitBlob='1c29d823fe9ef09df7027a7be7034c851e6178e7';Sha256='d06026caffa9c8663bd3efd424147fc74dbc57fcd3bddba2726eb18929e92666';TestedHead='f25f3a5582e33acfcb264e007eee717a31c80347';RunId='52810347818';ManualRunId='52810461199';SourceBlob='672104cb612c51fd5d5a650bf3743fd7e9e9cee2';TestBlob='375d14551667934f7ad8ddc438f8bc605ac89169'}
    )
}
function Get-Build13FinalAcceptance {
    # These are independently inspected final actual run references, NOT
    # inferred from the immutable earlier source-run report. Final #89/90/92
    # source results are byte-equivalent, except tracked checksum replay now
    # explicitly true. Final #91 actual dependency proof identical.
    param([ValidateSet('BUILD-09','BUILD-10','BUILD-11','BUILD-12',IgnoreCase=$false)][string]$Id)
    if ($Id -ceq 'BUILD-11') {
        return [ordered]@{testedHead='1e1eec796e40569678692a906f21ca3348b0a885';mergeHead='3166c66918a2752d2df948cbcf3bfbe1cf451ae4';rawClosedCompleted=$true
            ordinary=[ordered]@{runId='52809214209';jobId='163466303738';artifactId='18263639260';artifactSha256='37d4ad2adbfcbe1afbcad264bcf33db3f232169d4ba5159f23448d3a86f27cb3'}
            manual=$null;trackedChecksumReplayVerified=$null;sourceResultStable=$true}
    }
    return [ordered]@{testedHead='d07a079181ed8ec3dd36af47834ba5603d550331';mergeHead='4435bae27851c778a2fb3a41abd596eb6648551e';rawClosedCompleted=$true
        ordinary=[ordered]@{runId='52811343781';jobId='163473618182';artifactId='18264324765';artifactSha256='475e9a394a366fb4a89e5c82708b21f1a4ed77c2fd668f98f4d1f4976505b253'}
        manual=[ordered]@{runId='52811428080';jobId='163473908579';artifactId='18264319434';artifactSha256='c62f28d9299dcb4fc5488543cb56db52fe616f16e159c97a59c22c975649b8f9'}
        trackedChecksumReplayVerified=$(if ($Id -ceq 'BUILD-12') {$true} else {$null});sourceResultStable=$true}
}
function Get-Build13AcceptedDependencyProof {
    $pins=@(Get-Build13ReviewedDependencyPins)
    if ($pins.Count -ne 4) {throw 'BUILD-13 four exact accepted reports required.'}
    $reports=[Collections.Generic.List[object]]::new();$metadata=[ordered]@{}
    for ($i=0;$i -lt 4;$i++) {
        $pin=$pins[$i];$expectedId='BUILD-{0:D2}' -f (9+$i);$issue=89+$i
        if ($pin.Id -cne $expectedId -or $pin.Issue -ne $issue -or $pin.RunId -isnot [string] -or $pin.RunId -cnotmatch '\A[1-9][0-9]{0,19}\z') {throw 'BUILD-13 accepted report pin identity invalid.'}
        $raw=Read-Build13PinnedRepositoryBytes -Segments @('reports','build',($expectedId+'.json')) -CanonicalBytes $pin.Bytes -Newlines $pin.Newlines -GitBlob $pin.GitBlob -SHA256 $pin.Sha256
        $report=[Text.UTF8Encoding]::new($false,$true).GetString($raw) | ConvertFrom-Json -AsHashtable -Depth 48
        if ($report.id -cne $expectedId -or $report.issue -ne $issue -or $report.status -cne 'PASS' -or $report.tested_head -cne $pin.TestedHead -or
            $report.tested_blob_shas[('scripts/components/build/'+$expectedId+'.ps1')] -cne $pin.SourceBlob -or $report.tested_blob_shas[('tests/unit/'+$expectedId+'.Tests.ps1')] -cne $pin.TestBlob -or
            $report.run_url -cne ('https://github.com/hvduong2k5/GGDrivePartition/actions/runs/'+$pin.RunId) -or
            $report.actualVerifiedMetadata.Id -cne $expectedId -or $report.actualVerifiedMetadata.Status -cne 'PASS') {throw 'BUILD-13 accepted report metadata mismatch.'}
        if ($null -ne $pin.ManualRunId) {
            if ($report.manualLab.run_url -cne ('https://github.com/hvduong2k5/GGDrivePartition/actions/runs/'+$pin.ManualRunId) -or
                $report.manualLab.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52810461199/job/163470596662' -or
                $report.manualLab.workflowBlob -cne 'b77cb44dccc89d23a53cee1023dbf68d954b76cc' -or
                $report.manualLab.artifact.id -ne 18265386799 -or $report.manualLab.artifact.digest -cne 'sha256:12ba8958bb974161b4d1817531deed731b5c5621f17dba9a17c68e0a02e2cdb2') {throw 'BUILD-13 actual historical manual run mismatch.'}
        }
        $metadata[$expectedId]=$report.actualVerifiedMetadata
        $reports.Add([ordered]@{id=$expectedId;gitBlob=$pin.GitBlob;sha256=$pin.Sha256;testedHead=$pin.TestedHead;runId=$pin.RunId;manualRunId=$pin.ManualRunId;sourceBlob=$pin.SourceBlob;testBlob=$pin.TestBlob;finalAcceptance=(Get-Build13FinalAcceptance -Id $expectedId)})
    }
    $priorSize=$metadata['BUILD-09'];$priorArch=$metadata['BUILD-10'];$priorDeps=$metadata['BUILD-11'];$priorSum=$metadata['BUILD-12']
    if ($priorSize.Comparable -isnot [bool] -or !$priorSize.Comparable -or !$priorSize.CommonBuildFlagsVerified -or !$priorSize.MeasuredArtifactsVerified -or !$priorSize.NoExecutableRun -or $priorSize.RuntimeVerified -or
        $priorSize.ActualReceipts.Count -ne 3 -or $priorSize.Rows.Count -ne 3 -or $priorArch.Results.Count -ne 3 -or !$priorArch.NoExecution -or $priorArch.RuntimeVerified -or
        $priorDeps.ProfileCount -ne 3 -or $priorDeps.Profiles.Count -ne 3 -or !$priorDeps.ActualAcceptedDependencyLists -or !$priorDeps.SourceTreesMatched -or $priorDeps.RuntimeVerified -or
        $priorSum.Artifacts.Count -ne 3 -or !$priorSum.FreshRehashVerified -or !$priorSum.SingularAllVerified -or !$priorSum.Idempotent -or !$priorSum.NoExecution -or $priorSum.RuntimeVerified -or
        !$priorSum.HistoricalEvidence.AllHistoricalTransfersMatch -or $priorSum.Manifest.RelativePath -cne 'dist/SHA256SUMS.txt' -or $priorSum.Manifest.Bytes -ne 257 -or
        $priorSum.Manifest.Sha256 -cne '346c0cd0ab653a5169ab930f0e13f8c2958551a85e164824c3b2fbb62ee04aea' -or
        $priorSum.ManifestGitBlob -cne '1f53051bdd0d21f8788c9dc63c25b5b0604b5221') {throw 'BUILD-13 actual historical dependencies incomplete.'}
    # The accepted tracked checksum is the actual source-run output, not a
    # fixture. Verify exact retained file independently of runtime regeneration.
    $stored=Read-Build13PinnedRepositoryBytes -Segments @('dist','SHA256SUMS.txt') -CanonicalBytes 257 -Newlines 3 -GitBlob $priorSum.ManifestGitBlob -SHA256 $priorSum.Manifest.Sha256
    if ([Convert]::ToBase64String($stored) -cne $priorSum.ManifestBase64) {throw 'BUILD-13 retained actual checksum source mismatch.'}
    $deps=Get-BuildDependencyReport
    if ($deps.Id -cne 'BUILD-11' -or $deps.Status -cne 'PASS' -or $deps.Stage -cne 'complete' -or $deps.ProfileCount -ne 3 -or $deps.Profiles.Count -ne 3 -or
        $null -ne $deps.Reason -or $deps.SourceTreesMatched -isnot [bool] -or !$deps.SourceTreesMatched -or $deps.ActualAcceptedDependencyLists -isnot [bool] -or !$deps.ActualAcceptedDependencyLists -or
        $deps.PublicFunctionEquivalenceVerified -isnot [bool] -or $deps.PublicFunctionEquivalenceVerified -or $deps.PublicBackendRegistrationVerified -isnot [bool] -or $deps.PublicBackendRegistrationVerified -or
        $deps.RuntimeVerified -isnot [bool] -or $deps.RuntimeVerified -or $deps.NewGoExecution -isnot [bool] -or $deps.NewGoExecution -or $deps.NewBuild -isnot [bool] -or $deps.NewBuild -or $deps.NoWrites -isnot [bool] -or !$deps.NoWrites) {throw 'BUILD-13 actual accepted BUILD-11 list proof required.'}
    $names=Get-Build12Profiles;$lists=[Collections.Generic.List[object]]::new()
    for ($i=0;$i -lt 3;$i++) {
        $name=$names[$i];$list=$deps.Profiles[$i];$buildPin=Get-Build08AcceptedArtifact -Profile $name
        $histSize=$priorSize.ActualReceipts[$i];$histArch=$priorArch.Results[$i];$histSum=$priorSum.Artifacts[$i];$histList=$priorDeps.Profiles[$i]
        if ($histSize.Profile -cne $name -or $histSize.RelativePath -cne $buildPin.Artifact -or $histSize.BuildRunId -cne $buildPin.RunId -or $histSize.ArtifactId -cne $buildPin.ArtifactId -or
            $histSize.BuildTestedHead -cne $buildPin.TestedHead -or $histSize.BuildDispatchHead -cne $buildPin.DispatchHead -or $histSize.BuildReportGitBlob -cne $buildPin.ReportGitBlob -or
            $histArch.Profile -cne $name -or $histArch.Format -cne 'PE32+' -or $histArch.Machine -cne 'amd64' -or $histArch.MachineCode -cne '0x8664' -or $histArch.OptionalMagic -cne '0x020b' -or !$histArch.BytesUnchanged -or
            !$histArch.NoExecution -or $histArch.BuildExecuted -or $histArch.RuntimeVerified -or $histSum.Profile -cne $name -or $histList.Profile -cne $name -or [double]$histSize.MiB -ne ([double]$buildPin.Bytes/1048576.0)) {throw 'BUILD-13 historical size/architecture profile mismatch.'}
        foreach ($historical in @($histSize,$histArch,$histSum)) {
            if ($historical.Bytes -ne $buildPin.Bytes -or $historical.Sha256 -cne $buildPin.Sha256 -or $historical.ArchiveSha256 -cne $buildPin.ArchiveSha256) {throw 'BUILD-13 historical actual artifact digest mismatch.'}
        }
        foreach ($historical in @($histArch,$histSum)) {
            foreach ($key in @('Artifact','RunId','TestedHead','DispatchHead','ArtifactId','ArchiveBytes','Tag','Commit')) {if ($historical[$key] -cne $buildPin.$key) {throw 'BUILD-13 historical build identity mismatch.'}}
        }
        if ($histSize.ArgVector.Count -ne $buildPin.ArgVector.Count) {throw 'BUILD-13 historical typed arg vector mismatch.'}
        for ($j=0;$j -lt $buildPin.ArgVector.Count;$j++) {if ($histSize.ArgVector[$j] -cne $buildPin.ArgVector[$j]) {throw 'BUILD-13 historical typed arg vector mismatch.'}}
        if ($list.Profile -cne $name -or $list.DependencyFile -cne ('reports/deps/'+$name+'.txt') -or
            $list.ActualBuildRun -cne ('https://github.com/hvduong2k5/GGDrivePartition/actions/runs/'+$buildPin.RunId) -or
            $list.BuildArtifactSHA256 -cne $buildPin.Sha256 -or $list.BuildArtifactBytes -ne $buildPin.Bytes -or
            $list.ActualBuildAndListTreesMatch -isnot [bool] -or !$list.ActualBuildAndListTreesMatch -or $list.PublicRegistrationVerified -isnot [bool] -or $list.PublicRegistrationVerified -or $list.RuntimeVerified -isnot [bool] -or $list.RuntimeVerified) {throw 'BUILD-13 actual dependency/build proof mismatch.'}
        foreach ($key in @('DependencyFile','DependencyGitBlob','DependencySHA256','DependencyBytes','PackageCount','ActualListRun','ActualBuildRun','BuildArtifactSHA256','BuildArtifactBytes','SourceTreeSHA256','SourceTreeFiles','SourceTreeDirectories','SourceTreeBytes')) {
            if ($histList[$key] -cne $list.$key) {throw 'BUILD-13 fresh actual list proof differs from accepted history.'}
        }
        Assert-Build13Digest -Value $list.DependencySHA256;Assert-Build13Digest -Value $list.DependencyGitBlob -Length 40
        Assert-Build13Integer -Value $list.DependencyBytes -Maximum 1MB;Assert-Build13Integer -Value $list.PackageCount -Maximum 20000
        $listBytes=Read-Build13PinnedRepositoryBytes -Segments @('reports','deps',($name+'.txt')) -CanonicalBytes $list.DependencyBytes -Newlines $list.PackageCount -GitBlob $list.DependencyGitBlob -SHA256 $list.DependencySHA256
        if ($listBytes[$listBytes.Length-1] -ne 10 -or (Get-Build13SHA -Bytes $listBytes) -cne $list.DependencySHA256) {throw 'BUILD-13 dependency list readback mismatch.'}
        $lists.Add([ordered]@{profile=$name;relativePath=$list.DependencyFile;bytes=[long]$list.DependencyBytes;sha256=$list.DependencySHA256;packageCount=[long]$list.PackageCount})
    }
    return [pscustomobject]@{Reports=$reports.ToArray();Lists=$lists.ToArray();Checksum=[pscustomobject]@{Bytes=[long]$stored.Length;SHA256=$priorSum.Manifest.Sha256;GitBlob=$priorSum.ManifestGitBlob}}
}
function Resolve-Build13DistManifest {
    param([string]$WorkspaceRoot,[string]$Name,[switch]$AllowMissing)
    if ($Name -cnotmatch '\A(?:BUILD-MANIFEST\.json|\.BUILD-MANIFEST-[0-9a-f]{32}\.partial)\z') {throw 'BUILD-13 invalid output name.'}
    $marked=Resolve-Build04Workspace -Root $WorkspaceRoot
    if (![string]::Equals($marked,$WorkspaceRoot,[StringComparison]::Ordinal)) {throw 'BUILD-13 exact marked workspace required.'}
    $dist=Resolve-Patch02ExactChild -Parent $marked -Name 'dist' -Directory $true
    $path=[IO.Path]::Combine($dist,$Name)
    if (!(Test-PathWithinWorkspace -Path $path -WorkspaceRoot $marked)) {throw 'BUILD-13 output escaped workspace.'}
    $found=$null;$count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($dist)) {
        if (++$count -gt 256) {throw 'BUILD-13 dist entry bound.'}
        if ([string]::Equals([IO.Path]::GetFileName($entry),$Name,[StringComparison]::OrdinalIgnoreCase)) {
            if ($null -ne $found -or ![string]::Equals($entry,$path,[StringComparison]::Ordinal)) {throw 'BUILD-13 aliased output name.'}
            $found=$entry
        }
    }
    if ($null -eq $found) {if ($AllowMissing) {return $path};throw 'BUILD-13 manifest missing.'}
    if ([IO.File]::GetAttributes($found) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Device)) {throw 'BUILD-13 unsafe output.'}
    return $found
}
function Assert-Build13ManifestSchema {
    param([object]$Document)
    Assert-Build13Keys -Value $Document -Expected @('schemaVersion','source','toolchain','target','profiles','checksumManifest','dependencyEvidence','runtimeMountVerified','binaryExecutedByManifest')
    if (($Document.schemaVersion -isnot [int] -and $Document.schemaVersion -isnot [long]) -or $Document.schemaVersion -ne 1 -or $Document.target -cne 'windows/amd64' -or
        $Document.runtimeMountVerified -isnot [bool] -or $Document.runtimeMountVerified -or $Document.binaryExecutedByManifest -isnot [bool] -or $Document.binaryExecutedByManifest) {throw 'BUILD-13 schema/target/runtime mismatch.'}
    $source=$Document.source;$go=$Document.toolchain
    Assert-Build13Keys -Value $source -Expected @('repository','tag','commit','archiveSha256','vendorSha256','lockGitBlob','lockSha256')
    if ($source.repository -cne 'https://github.com/rclone/rclone' -or $source.tag -isnot [string] -or $source.tag -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z') {throw 'BUILD-13 source tag invalid.'}
    Assert-Build13Digest -Value $source.commit -Length 40;Assert-Build13Digest -Value $source.lockGitBlob -Length 40
    foreach ($key in @('archiveSha256','vendorSha256','lockSha256')) {Assert-Build13Digest -Value $source[$key]}
    Assert-Build13Keys -Value $go -Expected @('goVersion','requiredGoVersion','archiveSha256','exeSha256','goToolchain')
    if ($go.goToolchain -cne 'local' -or $go.goVersion -isnot [string] -or $go.goVersion -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+\z' -or $go.requiredGoVersion -isnot [string] -or $go.requiredGoVersion -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+\z' -or [version]$go.goVersion -lt [version]$go.requiredGoVersion) {throw 'BUILD-13 toolchain invalid.'}
    Assert-Build13Digest -Value $go.archiveSha256;Assert-Build13Digest -Value $go.exeSha256
    $names=Get-Build12Profiles
    if ($Document.profiles -isnot [array] -or $Document.profiles.Count -ne 3) {throw 'BUILD-13 three profiles required.'}
    for ($i=0;$i -lt 3;$i++) {
        $name=$names[$i];$record=$Document.profiles[$i];$file=Get-Build12ArtifactName -Profile $name
        $suffix=switch -CaseSensitive ($name) {'stock' {''} 'core' {'-lite-core'} 'plus' {'-lite-plus'}}
        Assert-Build13Keys -Value $record -Expected @('profile','artifact','version','bytes','miB','sha256','format','architecture','flags','goDependencies','buildEvidence')
        if ($record.profile -cne $name -or $record.artifact -cne ('dist/'+$file) -or $record.version -cne ('rclone '+$source.tag+$suffix) -or $record.format -cne 'PE32+' -or $record.architecture -cne 'amd64') {throw 'BUILD-13 profile identity/architecture invalid.'}
        Assert-Build13Integer -Value $record.bytes -Maximum 512MB
        if (($record.miB -isnot [double] -and $record.miB -isnot [decimal] -and $record.miB -isnot [int] -and $record.miB -isnot [long]) -or [double]$record.miB -ne ([double]$record.bytes/1048576.0)) {throw 'BUILD-13 exact MiB invalid.'}
        Assert-Build13Digest -Value $record.sha256
        $expected=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags',('-s -X github.com/rclone/rclone/fs.Version='+$source.tag+$suffix),'-o',('dist/'+$file),'.')
        if ($record.flags -isnot [array] -or $record.flags.Count -ne $expected.Count) {throw 'BUILD-13 argv shape invalid.'}
        for ($j=0;$j -lt $expected.Count;$j++) {if ($record.flags[$j] -isnot [string] -or $record.flags[$j] -cne $expected[$j]) {throw 'BUILD-13 argv invalid.'}}
        $deps=$record.goDependencies
        Assert-Build13Keys -Value $deps -Expected @('relativePath','bytes','sha256','packageCount')
        if ($deps.relativePath -cne ('reports/deps/'+$name+'.txt')) {throw 'BUILD-13 deps path invalid.'}
        Assert-Build13Integer -Value $deps.bytes -Maximum 1MB;Assert-Build13Integer -Value $deps.packageCount -Maximum 20000;Assert-Build13Digest -Value $deps.sha256
        $evidence=$record.buildEvidence
        Assert-Build13Keys -Value $evidence -Expected @('runId','testedHead','dispatchHead','reportGitBlob','artifactId','archiveBytes','archiveSha256')
        foreach ($key in @('testedHead','dispatchHead','reportGitBlob')) {Assert-Build13Digest -Value $evidence[$key] -Length 40}
        foreach ($key in @('runId','artifactId')) {if ($evidence[$key] -isnot [string] -or $evidence[$key] -cnotmatch '\A[1-9][0-9]{0,19}\z') {throw 'BUILD-13 provenance ID invalid.'}}
        Assert-Build13Integer -Value $evidence.archiveBytes -Maximum 512MB;Assert-Build13Digest -Value $evidence.archiveSha256
    }
    $checksum=$Document.checksumManifest
    Assert-Build13Keys -Value $checksum -Expected @('relativePath','bytes','sha256')
    if ($checksum.relativePath -cne 'dist/SHA256SUMS.txt') {throw 'BUILD-13 checksum path invalid.'}
    Assert-Build13Integer -Value $checksum.bytes -Maximum 1024;Assert-Build13Digest -Value $checksum.sha256
    if ($Document.dependencyEvidence -isnot [array] -or $Document.dependencyEvidence.Count -ne 4) {throw 'BUILD-13 four acceptance proofs required.'}
    for ($i=0;$i -lt 4;$i++) {
        $evidence=$Document.dependencyEvidence[$i]
        Assert-Build13Keys -Value $evidence -Expected @('id','gitBlob','sha256','testedHead','runId','manualRunId','sourceBlob','testBlob','finalAcceptance')
        if ($evidence.id -cne ('BUILD-{0:D2}' -f (9+$i)) -or $evidence.runId -isnot [string] -or $evidence.runId -cnotmatch '\A[1-9][0-9]{0,19}\z') {throw 'BUILD-13 dependency proof order invalid.'}
        Assert-Build13Digest -Value $evidence.gitBlob -Length 40;Assert-Build13Digest -Value $evidence.testedHead -Length 40;Assert-Build13Digest -Value $evidence.sha256
        Assert-Build13Digest -Value $evidence.sourceBlob -Length 40;Assert-Build13Digest -Value $evidence.testBlob -Length 40
        if ($i -eq 2) {if ($null -ne $evidence.manualRunId) {throw 'BUILD-13 dependency source manual scope mismatch.'}}
        elseif ($evidence.manualRunId -isnot [string] -or $evidence.manualRunId -cnotmatch '\A[1-9][0-9]{0,19}\z') {throw 'BUILD-13 actual manual run ID invalid.'}
        $final=$evidence.finalAcceptance
        Assert-Build13Keys -Value $final -Expected @('testedHead','mergeHead','rawClosedCompleted','ordinary','manual','trackedChecksumReplayVerified','sourceResultStable')
        Assert-Build13Digest -Value $final.testedHead -Length 40;Assert-Build13Digest -Value $final.mergeHead -Length 40
        if ($final.rawClosedCompleted -isnot [bool] -or !$final.rawClosedCompleted -or $final.sourceResultStable -isnot [bool] -or !$final.sourceResultStable -or $final.testedHead -ceq $evidence.testedHead) {throw 'BUILD-13 final acceptance provenance invalid.'}
        if ($i -eq 3) {if ($final.trackedChecksumReplayVerified -isnot [bool] -or !$final.trackedChecksumReplayVerified) {throw 'BUILD-13 actual final checksum replay proof required.'}}
        elseif ($null -ne $final.trackedChecksumReplayVerified) {throw 'BUILD-13 unexpected final replay scope.'}
        if ($i -eq 2) {if ($null -ne $final.manual) {throw 'BUILD-13 no new BUILD-11 manual execution expected.'}}
        else {if ($null -eq $final.manual -or $final.manual.runId -ceq $evidence.manualRunId) {throw 'BUILD-13 separate actual final manual provenance required.'}}
        if ($null -eq $final.ordinary -or $final.ordinary.runId -ceq $evidence.runId) {throw 'BUILD-13 separate final ordinary evidence required.'}
        foreach ($finalRun in @($final.ordinary,$final.manual)) {
            if ($null -eq $finalRun) {continue}
            Assert-Build13Keys -Value $finalRun -Expected @('runId','jobId','artifactId','artifactSha256')
            foreach ($key in @('runId','jobId','artifactId')) {if ($finalRun[$key] -isnot [string] -or $finalRun[$key] -cnotmatch '\A[1-9][0-9]{0,19}\z') {throw 'BUILD-13 final run/job/artifact identity invalid.'}}
            Assert-Build13Digest -Value $finalRun.artifactSha256
        }
    }
}
function ConvertTo-Build13ManifestBytes {
    param([Collections.IDictionary]$Document)
    Assert-Build13ManifestSchema -Document $Document
    $json=($Document | ConvertTo-Json -Depth 16).Replace(([string][char]13+[char]10),[string][char]10)
    if ($json.Contains([char]13)) {throw 'BUILD-13 noncanonical newline.'}
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($json+[char]10)
    if ($bytes.Length -lt 1 -or $bytes.Length -gt 65536) {throw 'BUILD-13 JSON byte bound.'}
    return ,$bytes
}
function Assert-Build13UniqueJsonProperties {
    param([System.Text.Json.JsonElement]$Element)
    if ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Object) {
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $Element.EnumerateObject()) {
            if (!$seen.Add($property.Name)) {throw 'BUILD-13 duplicate or case-aliased JSON property.'}
            Assert-Build13UniqueJsonProperties -Element $property.Value
        }
    } elseif ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Array) {
        foreach ($elementItem in $Element.EnumerateArray()) {Assert-Build13UniqueJsonProperties -Element $elementItem}
    }
}
function Assert-Build13ManifestBytes {
    param([byte[]]$Actual,[byte[]]$Expected)
    if ($Actual.Length -lt 1 -or $Actual.Length -gt 65536 -or $Expected.Length -lt 1 -or $Expected.Length -gt 65536 -or
        [Convert]::ToBase64String($Actual) -cne [Convert]::ToBase64String($Expected)) {throw 'BUILD-13 manifest differs from canonical proof; preserve file.'}
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($Actual)
    $options=[System.Text.Json.JsonDocumentOptions]::new();$options.MaxDepth=16
    $parsed=[System.Text.Json.JsonDocument]::Parse($text,$options)
    try {Assert-Build13UniqueJsonProperties -Element $parsed.RootElement} finally {$parsed.Dispose()}
    $doc=$text | ConvertFrom-Json -AsHashtable -Depth 16
    Assert-Build13ManifestSchema -Document $doc
}
function New-Build13ActualDocument {
    param([object]$Group,[string]$LabRoot,[object[]]$ProtectedRoots,[object]$DependencyProof,[object]$Lock,[ValidateRange(1,30)][int]$TimeoutSeconds=20)
    # Group has three fresh real BUILD-08 pins and all EXE read guards held
    # from BUILD-12. Independently verify size, PE and checksum before write.
    if ($Group.Records.Count -ne 3 -or $DependencyProof.Reports.Count -ne 4 -or $DependencyProof.Lists.Count -ne 3) {throw 'BUILD-13 actual complete group required.'}
    $root=$Group.Root
    $checksum=Test-ArtifactChecksums -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
    if ($checksum.Id -cne 'BUILD-12' -or $checksum.Status -cne 'PASS' -or $checksum.Stage -cne 'complete' -or $checksum.FreshRehashVerified -isnot [bool] -or !$checksum.FreshRehashVerified -or $checksum.NoExecution -isnot [bool] -or !$checksum.NoExecution -or $checksum.RuntimeVerified -isnot [bool] -or $checksum.RuntimeVerified -or $checksum.Artifacts.Count -ne 3) {throw 'BUILD-13 fresh actual checksum proof required.'}
    $checksumBytes=New-Build12ManifestBytes -Records $Group.Records
    if ($checksum.Manifest.RelativePath -cne 'dist/SHA256SUMS.txt' -or $checksum.Manifest.Bytes -ne $checksumBytes.Length -or $checksum.Manifest.Sha256 -cne (Get-Build13SHA -Bytes $checksumBytes) -or $checksum.Manifest.Bytes -ne $DependencyProof.Checksum.Bytes -or $checksum.Manifest.Sha256 -cne $DependencyProof.Checksum.SHA256 -or (Get-Patch10GitBlobIdentity -Bytes $checksumBytes) -cne $DependencyProof.Checksum.GitBlob) {throw 'BUILD-13 checksum manifest mismatch.'}
    $names=Get-Build12Profiles;$rows=[Collections.Generic.List[object]]::new()
    $vendorSha=$null;$goExeSha=$null
    for ($i=0;$i -lt 3;$i++) {
        $name=$names[$i];$record=$Group.Records[$i];$dep=$DependencyProof.Lists[$i];$sumRecord=$checksum.Artifacts[$i]
        $pin=Get-Build08AcceptedArtifact -Profile $name
        $path=Resolve-Build12OrdinaryDistChild -WorkspaceRoot $root -FileName (Get-Build12ArtifactName -Profile $name)
        if ($record.Profile -cne $name -or $dep.profile -cne $name -or $record.Sha256 -cne $pin.Sha256 -or $record.Bytes -ne $pin.Bytes -or $sumRecord.Profile -cne $name -or $sumRecord.Sha256 -cne $record.Sha256 -or $sumRecord.Bytes -ne $record.Bytes -or
            $pin.Tag -cne $Lock.tag -or $pin.Commit -cne $Lock.commit -or $pin.SourceSha256 -cne $Lock.sha256 -or $pin.GoZipSha256 -cne $Lock.toolchain.sha256 -or $pin.GoVersion -cne $Lock.toolchain.goVersion -or $pin.Target -cne $Lock.target) {throw 'BUILD-13 lock/actual artifact pin mismatch.'}
        if ($i -eq 0) {$vendorSha=$pin.VendorSha256;$goExeSha=$pin.GoExeSha256}
        if ($pin.VendorSha256 -cne $vendorSha -or $pin.GoExeSha256 -cne $goExeSha) {throw 'BUILD-13 inconsistent profile toolchains.'}
        $size=Get-ExecutableSize -Path $path -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        $arch=Get-BinaryArchitecture -Path $path -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        if ($size.Id -cne 'BUILD-09' -or $size.Status -cne 'PASS' -or $size.Stage -cne 'complete' -or $size.Profile -cne $name -or
            $size.RelativePath -cne $record.Artifact -or $size.Bytes -ne $record.Bytes -or $size.Sha256 -cne $record.Sha256 -or
            $size.Tag -cne $pin.Tag -or $size.Commit -cne $pin.Commit -or $size.GoVersion -cne $pin.GoVersion -or
            $size.SourceSha256 -cne $pin.SourceSha256 -or $size.VendorSha256 -cne $pin.VendorSha256 -or $size.GoZipSha256 -cne $pin.GoZipSha256 -or $size.GoExeSha256 -cne $pin.GoExeSha256 -or
            $size.Target -cne $pin.Target -or $size.Version -cne $pin.Version -or $size.Format -cne $pin.Format -or $size.Machine -cne $pin.Machine -or
            $size.BuildTestedHead -cne $pin.TestedHead -or $size.BuildDispatchHead -cne $pin.DispatchHead -or $size.BuildReportGitBlob -cne $pin.ReportGitBlob -or $size.ArchiveSha256 -cne $pin.ArchiveSha256 -or
            $size.BuildRunId -cne $pin.RunId -or $size.ArtifactId -cne $pin.ArtifactId -or $size.SourceBuildVerified -isnot [bool] -or !$size.SourceBuildVerified -or
            $size.ArtifactRechecked -isnot [bool] -or !$size.ArtifactRechecked -or $size.NoExecutableRun -isnot [bool] -or !$size.NoExecutableRun -or
            $size.RuntimeVerified -isnot [bool] -or $size.RuntimeVerified -or [double]$size.MiB -ne ([double]$record.Bytes/1048576.0)) {throw 'BUILD-13 fresh actual executable size mismatch.'}
        if ($size.ArgVector -isnot [array] -or $size.ArgVector.Count -ne $pin.ArgVector.Count) {throw 'BUILD-13 size proof argv mismatch.'}
        for ($j=0;$j -lt $pin.ArgVector.Count;$j++) {if ($size.ArgVector[$j] -cne $pin.ArgVector[$j]) {throw 'BUILD-13 size proof argv mismatch.'}}
        if ($arch.Id -cne 'BUILD-10' -or $arch.Status -cne 'PASS' -or $arch.Profile -cne $name -or $arch.Artifact -cne $record.Artifact -or
            ![string]::Equals($arch.Path,$path,[StringComparison]::Ordinal) -or $arch.Bytes -ne $record.Bytes -or $arch.Sha256 -cne $record.Sha256 -or
            $arch.Format -cne 'PE32+' -or $arch.Machine -cne 'amd64' -or $arch.MachineCode -cne '0x8664' -or $arch.OptionalMagic -cne '0x020b' -or
            $arch.Tag -cne $pin.Tag -or $arch.Commit -cne $pin.Commit -or $arch.RunId -cne $pin.RunId -or $arch.TestedHead -cne $pin.TestedHead -or $arch.DispatchHead -cne $pin.DispatchHead -or
            $arch.ArtifactId -cne $pin.ArtifactId -or $arch.ArtifactName -cne $pin.ArtifactName -or $arch.ArchiveSha256 -cne $pin.ArchiveSha256 -or $arch.ArchiveBytes -ne $pin.ArchiveBytes -or
            $arch.NoExecution -isnot [bool] -or !$arch.NoExecution -or $arch.RuntimeVerified -isnot [bool] -or $arch.RuntimeVerified -or $arch.BuildExecuted -isnot [bool] -or $arch.BuildExecuted) {throw 'BUILD-13 fresh actual PE mismatch.'}
        $rows.Add([ordered]@{profile=$name;artifact=$record.Artifact;version=$pin.Version;bytes=[long]$record.Bytes;miB=[double]$record.Bytes/1048576.0;sha256=$record.Sha256;format=$arch.Format;architecture=$arch.Machine
            flags=[string[]]$pin.ArgVector;goDependencies=[ordered]@{relativePath=$dep.relativePath;bytes=[long]$dep.bytes;sha256=$dep.sha256;packageCount=[long]$dep.packageCount}
            buildEvidence=[ordered]@{runId=[string]$pin.RunId;testedHead=$pin.TestedHead;dispatchHead=$pin.DispatchHead;reportGitBlob=$pin.ReportGitBlob;artifactId=[string]$pin.ArtifactId;archiveBytes=[long]$pin.ArchiveBytes;archiveSha256=$pin.ArchiveSha256}})
    }
    $doc=[ordered]@{schemaVersion=1;source=[ordered]@{repository=$Lock.repository;tag=$Lock.tag;commit=$Lock.commit;archiveSha256=$Lock.sha256;vendorSha256=$vendorSha;lockGitBlob='f373cb4d9748b208638604a60d3bfb81012c08b7';lockSha256='041e80a5714ef18d2d808f2ce529d2a35ad679db469f26ea0addc84dda442678'}
        toolchain=[ordered]@{goVersion=$Lock.toolchain.goVersion;requiredGoVersion=$Lock.toolchain.requiredGoVersion;archiveSha256=$Lock.toolchain.sha256;exeSha256=$goExeSha;goToolchain=$Lock.toolchain.goToolchain}
        target=$Lock.target;profiles=$rows.ToArray();checksumManifest=[ordered]@{relativePath='dist/SHA256SUMS.txt';bytes=[long]$checksum.Manifest.Bytes;sha256=$checksum.Manifest.Sha256}
        dependencyEvidence=@($DependencyProof.Reports);runtimeMountVerified=$false;binaryExecutedByManifest=$false}
    Assert-Build13ManifestSchema -Document $doc
    return $doc
}
function Write-Build13AtomicManifest {
    param([string]$WorkspaceRoot,[byte[]]$Bytes)
    Assert-Build13ManifestBytes -Actual $Bytes -Expected $Bytes
    $target=Resolve-Build13DistManifest -WorkspaceRoot $WorkspaceRoot -Name 'BUILD-MANIFEST.json' -AllowMissing
    $disposition='unchanged'
    if (Test-Path -LiteralPath $target) {
        Assert-Build13ManifestBytes -Actual (Get-Build13LockedBytes -Path $target) -Expected $Bytes
    } else {
        $tempName='.BUILD-MANIFEST-'+[Guid]::NewGuid().ToString('N')+'.partial'
        $temp=Resolve-Build13DistManifest -WorkspaceRoot $WorkspaceRoot -Name $tempName -AllowMissing
        $owned=$false
        try {
            $file=[IO.File]::Open($temp,'CreateNew','Write','None');$owned=$true
            try {$file.Write($Bytes,0,$Bytes.Length);$file.Flush($true)} finally {$file.Dispose()}
            Assert-Build13ManifestBytes -Actual (Get-Build13LockedBytes -Path (Resolve-Build13DistManifest -WorkspaceRoot $WorkspaceRoot -Name $tempName)) -Expected $Bytes
            $beforeMove=Resolve-Build13DistManifest -WorkspaceRoot $WorkspaceRoot -Name 'BUILD-MANIFEST.json' -AllowMissing
            if ($beforeMove -cne $target -or (Test-Path -LiteralPath $target)) {throw 'BUILD-13 target appeared; never overwrite.'}
            [IO.File]::Move($temp,$target,$false);$owned=$false;$disposition='created'
        } finally {
            # No unguarded deletion or recursive cleanup. On error leave the
            # unique private temporary file, not any user or prior output.
            if ($owned) {Write-Verbose 'BUILD-13 partial retained in isolated disposable lab.'}
        }
    }
    $actual=Get-Build13LockedBytes -Path (Resolve-Build13DistManifest -WorkspaceRoot $WorkspaceRoot -Name 'BUILD-MANIFEST.json')
    Assert-Build13ManifestBytes -Actual $actual -Expected $Bytes
    return [pscustomobject]@{RelativePath='dist/BUILD-MANIFEST.json';Bytes=$actual.Length;Sha256=(Get-Build13SHA -Bytes $actual);Disposition=$disposition}
}
function Invoke-Build13Manifest {
    param([string]$WorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots,[ValidateRange(1,30)][int]$TimeoutSeconds=20,[switch]$VerifyOnly)
    $root=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $proof=Get-Build13AcceptedDependencyProof
    $lock=Read-Build13SourceLock
    $group=$null
    try {
        $group=Open-Build12ActualGroup -WorkspaceRoot $root -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        $doc=New-Build13ActualDocument -Group $group -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -DependencyProof $proof -Lock $lock -TimeoutSeconds $TimeoutSeconds
        $bytes=ConvertTo-Build13ManifestBytes -Document $doc
        if ($VerifyOnly) {
            $actual=Get-Build13LockedBytes -Path (Resolve-Build13DistManifest -WorkspaceRoot $root -Name 'BUILD-MANIFEST.json')
            Assert-Build13ManifestBytes -Actual $actual -Expected $bytes
            $manifest=[pscustomobject]@{RelativePath='dist/BUILD-MANIFEST.json';Bytes=$actual.Length;Sha256=(Get-Build13SHA -Bytes $actual);Disposition='verified'}
        } else {$manifest=Write-Build13AtomicManifest -WorkspaceRoot $root -Bytes $bytes}
        return [pscustomobject]@{Id='BUILD-13';Status='PASS';Stage='complete';Manifest=$manifest;Document=$doc;NoExecutableRun=$true;RuntimeVerified=$false;NoBuild=$true;NoNetwork=$true;FreshArtifactsVerified=$true}
    } finally {Close-Build12ArtifactGroup -Group $group}
}
function Write-BuildManifest {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,[ValidateRange(1,30)][int]$TimeoutSeconds=20)
    return (Invoke-Build13Manifest -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds)
}
function Test-BuildManifest {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$LabRoot,[Parameter(Mandatory)][object[]]$ProtectedRoots,[ValidateRange(1,30)][int]$TimeoutSeconds=20)
    return (Invoke-Build13Manifest -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds -VerifyOnly)
}
