#requires -Version 7.2
# MOD-10: consume actual BUILD-16 root --help inventory only, read-only.
# No command invocation, mount, provider/account, rebuild or remote mutation.
# Source: https://github.com/rclone/rclone/blob/v1.76.1/backend/all/all.go
# A Go import path (even a transitive sync/purge package) is not proof of
# public CLI registration. Root help scope is not hidden alias introspection.
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')
$script:Mod10RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Mod10ForbiddenNames { return ,([string[]]@('sync','bisync','purge','selfupdate','serve')) }
function Get-Mod10SourceObservedRoster {
    param([ValidateSet('stock','core','plus',IgnoreCase=$false)][string]$Profile)
    # Independent source run 52818023110 actual BUILD-16 JSON. These values
    # are cross-check pins only, never substitute for an accepted report.
    switch -CaseSensitive ($Profile) {
        'stock' { return ,([string[]]@('about','archive','authorize','backend','bisync','cat','check','checksum','cleanup','completion','config','convmv','copy','copyto','copyurl','cryptcheck','cryptdecode','dedupe','delete','deletefile','gendocs','gitannex','gui','hashsum','help','index','link','listremotes','ls','lsd','lsf','lsjson','lsl','md5sum','mkdir','mount','move','moveto','ncdu','obscure','purge','rc','rcat','rcd','rmdir','rmdirs','selfupdate','serve','settier','sha1sum','size','sync','test','touch','tree','version')) }
        'core' { return ,([string[]]@('about','authorize','backend','cat','check','checksum','completion','config','copy','copyto','delete','deletefile','help','listremotes','ls','lsd','lsf','lsjson','mkdir','mount','move','moveto','obscure','rc','rmdir','rmdirs','size','version')) }
        'plus' { return ,([string[]]@('about','authorize','backend','cat','check','checksum','completion','config','copy','copyto','cryptcheck','dedupe','delete','deletefile','help','listremotes','ls','lsd','lsf','lsjson','mkdir','mount','move','moveto','obscure','rc','rmdir','rmdirs','size','version')) }
    }
}
function Get-Mod10ReviewedArtifactIdentity {
    param([ValidateSet('stock','core','plus',IgnoreCase=$false)][string]$Profile)
    switch -CaseSensitive ($Profile) {
        'stock' { return [pscustomobject]@{Profile='stock';Artifact='dist/rclone-stock.exe';Bytes=[long]84347392;Sha256='b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d';BuildRunId='52778544880';ArtifactId='18251199063'} }
        'core' { return [pscustomobject]@{Profile='core';Artifact='dist/rclone-lite-core.exe';Bytes=[long]26610688;Sha256='a76f24c8a8e344fca8a3bb16469c2aa579fbebf9b9cea4245e5616f7a5689a06';BuildRunId='52804085882';ArtifactId='18263312802'} }
        'plus' { return [pscustomobject]@{Profile='plus';Artifact='dist/rclone-lite-plus.exe';Bytes=[long]26883584;Sha256='f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c';BuildRunId='52804144988';ArtifactId='18261389592'} }
    }
}
function Test-Mod10RosterPolicy {
    param([AllowNull()][object]$Results)
    # Pure policy helper: accepts synthetic fixtures, never actual acceptance.
    $deny=Get-Mod10ForbiddenNames
    $out=[ordered]@{PolicyStatus='BLOCKED';Forbidden=$deny;Profiles=@();Reason=$null;ActualEvidenceVerified=$false}
    try {
        if ($Results -isnot [array] -or $Results.Count -ne 3) { throw 'Three distinct complete profile rosters required.' }
        $rows=[Collections.Generic.List[object]]::new()
        $names=@('stock','core','plus')
        $ok=$true
        for ($index=0;$index -lt 3;$index++) {
            $row=$Results[$index]
            if (($row -isnot [Collections.IDictionary] -and $row -isnot [pscustomobject]) -or $row.Profile -cne $names[$index] -or
                $row.PublicCommands -isnot [array] -or $row.PublicCommands.Count -lt 4 -or $row.PublicCommands.Count -gt 200) { throw 'Invalid profile or incomplete public roster.' }
            $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($command in $row.PublicCommands) {
                if ($command -isnot [string] -or $command -cnotmatch '\A[a-z][a-z0-9-]{0,63}\z' -or -not $seen.Add($command)) { throw 'Malformed, duplicate or case-aliased public command.' }
            }
            foreach ($required in @('mount','config','version','help')) { if (-not $seen.Contains($required)) { throw 'Required root help commands missing; incomplete roster.' } }
            $present=@(foreach ($name in $deny) { if ($seen.Contains($name)) { $name } })
            $absent=@(foreach ($name in $deny) { if (-not $seen.Contains($name)) { $name } })
            $policyMatches=if ($row.Profile -ceq 'stock') { $present.Count -eq $deny.Count } else { $present.Count -eq 0 }
            if (-not $policyMatches) { $ok=$false }
            $rows.Add([pscustomobject]@{Profile=$row.Profile;PublicCount=$row.PublicCommands.Count;BannedPresent=[string[]]$present;BannedAbsent=[string[]]$absent;PolicyMatches=$policyMatches})
        }
        $out.Profiles=$rows.ToArray()
        if ($ok) { $out.PolicyStatus='PASS' } else { $out.PolicyStatus='FAIL';$out.Reason='Stock positive control incomplete, or banned Lite public command present.' }
    } catch { $out.Reason='Incomplete or unsafe public command roster.' }
    return [pscustomobject]$out
}
function Assert-Mod10ObservedProof {
    param([object]$Proof,[object]$Pin)
    # Only call from accepted exact report reader; shape alone is not proof.
    if ($Proof -isnot [Collections.IDictionary] -and $Proof -isnot [pscustomobject]) { throw 'Missing actual observation.' }
    if ($Proof.Id -cne 'BUILD-16' -or $Proof.Status -cne 'PASS' -or $Proof.Task -cne '096' -or
        $Proof.Head -cne $Pin.Head -or $Proof.Branch -cne $Pin.Branch -or $Proof.DispatchHead -cne $Pin.DispatchHead -or $Proof.RunId -cne $Pin.RunId -or
        $Proof.Results -isnot [array] -or $Proof.Results.Count -ne 3) { throw 'Actual BUILD-16 run identity mismatch.' }
    foreach ($flag in @('LocalReadOnlyMountOnly','NoCloudRemote','NoUserData','NoSyncExecution')) {
        if ($Proof.$flag -isnot [bool] -or -not $Proof.$flag) { throw 'Actual BUILD-16 safe-local scope unavailable.' }
    }
    $names=@('stock','core','plus')
    for ($index=0;$index -lt 3;$index++) {
        $row=$Proof.Results[$index];$profileName=$names[$index]
        $identity=Get-Mod10ReviewedArtifactIdentity -Profile $profileName
        if ($row.Id -cne 'BUILD-16' -or $row.Status -cne 'PASS' -or $row.Stage -cne 'complete' -or $row.Profile -cne $profileName -or
            $row.Artifact -cne $identity.Artifact -or $row.Bytes -ne $identity.Bytes -or $row.Sha256 -cne $identity.Sha256 -or
            $row.BuildRunId -cne $identity.BuildRunId -or $row.ArtifactId -cne $identity.ArtifactId -or $null -ne $row.Reason -or
            $row.HelpExitCode -ne 0 -or $row.MountExitCode -notin @(0,1) -or $row.FileSystem -cne 'FUSE-rclone' -or $row.ReadBytes -lt 1 -or
            $row.ReadSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or $row.SyncPublic -isnot [bool] -or $row.BisyncPublic -isnot [bool] -or
            $row.SyncPublic -ne ($profileName -ceq 'stock') -or $row.BisyncPublic -ne ($profileName -ceq 'stock')) { throw 'Actual profile evidence does not bind accepted retained artifact.' }
        foreach ($flag in @('MountVisible','ReadVerified','WriteRefused','UnmountVerified','GracefulSignal','SourceUnchanged','ArtifactUnchanged','RuntimeVerified','NoCloudRemote','NoUserData','NoSyncExecution')) {
            if ($row.$flag -isnot [bool] -or -not $row.$flag) { throw 'Actual profile evidence incomplete.' }
        }
        $expected=Get-Mod10SourceObservedRoster -Profile $profileName
        if ($row.PublicCommands -isnot [array] -or $row.PublicCommands.Count -ne $expected.Count) { throw 'Actual roster differs from reviewed source observation.' }
        for ($i=0;$i -lt $expected.Count;$i++) {
            if ($row.PublicCommands[$i] -cne $expected[$i]) { throw 'Actual roster differs from reviewed source observation.' }
        }
    }
    return (Test-Mod10RosterPolicy -Results $Proof.Results)
}
function Get-Mod10AcceptedReportPin {
    # Actual source report and final manual exact replay independently
    # reviewed, final ordinary/manual jobs and artifacts success, #96 raw
    # closed completed. Exact report blob unchanged on accepted merge/main.
    [pscustomobject]@{
        ReportBytes=10767;ReportLF=286;ReportGitBlob='963717ae724193ed4ccbd86fac6f3a60324b1038'
        ReportSha256='7b9b32924161ef1fb8d86049cee5a583d467ef7857530823d1b1c3b051e54d08'
        Head='ceb14dabff9e375882f5e6a61bc09b8f9d9dccd8';Branch='batch/20261230-095-096';DispatchHead='7343d0beb2865cb8c510b57593cf19f4a53d7370'
        RunId='52818023110';JobId='163496349416';ArtifactId='18269311236';ArtifactDigest='sha256:401833aee5731c1f7f83596a52f056d47c62449bad0f37cb29dc15a8a805bca1';ArtifactBytes=2323
        OrdinaryRunId='52817915980';OrdinaryJobId='163495970877';OrdinaryArtifactId='18268072813';OrdinaryArtifactDigest='sha256:f5e2ce6990c26c47a7340e580f23b128212c48d1eb42db691de1705ea6963762'
        FinalHead='90228198f8cbe2a845bc2ce4abae62ed4c461432';FinalRunId='52818761498';FinalJobId='163498866339';FinalArtifactId='18268682010'
        FinalArtifactDigest='sha256:11d2cc95bd50de57201e8017a8e1b8d0d740dff249f142b9ea68ec1cd259e590';FinalDispatchHead='7343d0beb2865cb8c510b57593cf19f4a53d7370'
        FinalOrdinaryRunId='52818561791';FinalOrdinaryJobId='163498193352';FinalOrdinaryArtifactId='18269261185';FinalOrdinaryArtifactDigest='sha256:a9ffb1b64c2f01d7b8def9d4a021e689b6e7576d1cc0fed07937b59be612f3c0'
        AcceptedMerge='4e7f7eaeb97e72a14c19a4299bc4040999c4b449';FinalAcceptanceVerified=$true
    }
}
function Read-Mod10AcceptedReport {
    param([object]$Pin)
    # Read exact trusted tracked report only. No caller paths or file mutation.
    $root=$script:Mod10RepositoryRoot
    if (-not $IsWindows -or $root -cnotmatch '\A[A-Za-z]:\\' -or $root.Substring(2) -match '[:<>"|?*\p{Cc}/]|(^|\\)\.\.?(\\|$)|~[0-9]+' -or
        $root -cne [IO.Path]::GetFullPath($root) -or $root -ceq [IO.Path]::GetPathRoot($root)) { throw 'Trusted physical local Windows checkout required.' }
    foreach ($segment in ($root.Substring(3) -split '\\')) {
        if ([string]::IsNullOrEmpty($segment) -or $segment -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') { throw 'Unsafe trusted checkout path component.' }
    }
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $root.Substring(0,2).ToUpperInvariant() -TimeoutSeconds 5)) { throw 'Trusted physical local Windows checkout required.' }
    $volume=[IO.Path]::GetPathRoot($root);$current=$volume
    if (-not (Test-GgdpWorkspaceDirectory -Path $current)) { throw 'Trusted checkout volume unavailable.' }
    foreach ($segment in $root.Substring($volume.Length).Split('\')) {
        $current=[IO.Path]::Combine($current,$segment)
        if (-not (Test-GgdpWorkspaceDirectory -Path $current)) { throw 'Unsafe trusted checkout ancestor.' }
    }
    $provider=$null;$drive=$null
    $resolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($root,[ref]$provider,[ref]$drive)
    if ($null -eq $provider -or $provider.Name -cne 'FileSystem' -or $resolved -cne $root) { throw 'Trusted checkout provider alias refused.' }
    $reports=Resolve-Patch02ExactChild -Parent $root -Name 'reports' -Directory $true
    $build=Resolve-Patch02ExactChild -Parent $reports -Name 'build' -Directory $true
    $path=Resolve-Patch02ExactChild -Parent $build -Name 'BUILD-16.json' -Directory $false
    if (-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $root)) { throw 'Unsafe accepted report path.' }
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($path,65536,5000)
    $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $Pin.ReportBytes -Newlines $Pin.ReportLF -ExpectedBlob $Pin.ReportGitBlob -ExpectedSHA256 $Pin.ReportSha256 -Kind 'BUILD-16-report'
    return (ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($canonical)) -AsHashtable -Depth 40 -ErrorAction Stop)
}
function Assert-Mod10AcceptedReport {
    param([object]$Report,[object]$Pin)
    if ($Report -isnot [Collections.IDictionary] -or $Report.id -cne 'BUILD-16' -or
        $Report.issue -ne 96 -or $Report.pull_request -ne 340 -or $Report.status -cne 'PASS' -or
        $Report.tested_head -cne $Pin.Head -or $Report.manualLab -isnot [Collections.IDictionary] -or
        $Report.actualVerifiedMetadata -isnot [Collections.IDictionary]) { throw 'Accepted BUILD-16 report identity mismatch.' }
    $ordinaryUrl="https://github.com/hvduong2k5/GGDrivePartition/actions/runs/$($Pin.OrdinaryRunId)"
    if ($Report.run_url -cne $ordinaryUrl -or $Report.job_url -cne "$ordinaryUrl/job/$($Pin.OrdinaryJobId)" -or
        [string]$Report.artifact_id -cne $Pin.OrdinaryArtifactId -or $Report.artifact_digest -cne $Pin.OrdinaryArtifactDigest -or
        $Report.artifact_url -cne "$ordinaryUrl/artifacts/$($Pin.OrdinaryArtifactId)" -or
        [string]$Report.artifact.id -cne $Pin.OrdinaryArtifactId -or $Report.artifact.digest -cne $Pin.OrdinaryArtifactDigest -or
        $Report.artifact.url -cne "$ordinaryUrl/artifacts/$($Pin.OrdinaryArtifactId)") { throw 'Accepted ordinary evidence identity mismatch.' }
    $lab=$Report.manualLab;$runUrl="https://github.com/hvduong2k5/GGDrivePartition/actions/runs/$($Pin.RunId)"
    if ($lab.run_url -cne $runUrl -or $lab.job_url -cne "$runUrl/job/$($Pin.JobId)" -or
        $lab.dispatchMain -cne $Pin.DispatchHead -or $lab.workflowPath -cne '.github/workflows/build16-command-mount-lab.yml' -or
        $lab.workflowBlob -cne '2aa0d0799eca28bb8a4a5f66d6b6468b71f0a722' -or
        [string]$lab.artifact.id -cne $Pin.ArtifactId -or $lab.artifact.digest -cne $Pin.ArtifactDigest -or
        $lab.artifact.size -ne $Pin.ArtifactBytes -or $lab.artifact.url -cne "$runUrl/artifacts/$($Pin.ArtifactId)" -or
        $lab.artifact.name -cne "build16-local-mount-evidence-$($Pin.Head)-$($Pin.RunId)") { throw 'Accepted actual manual evidence identity mismatch.' }
    if ($Report.tested_blob_shas['scripts/components/build/BUILD-16.ps1'] -cne '0f1e5acda1752b97e34d6dfa1629aac8157dd7fa' -or
        $Report.tested_blob_shas['tests/unit/BUILD-16.Tests.ps1'] -cne '77b4b7bb1560c7296f019c00338ad503e04610ff' -or
        $Report.tested_blob_shas['tests/runtime/BUILD-16.MountChild.ps1'] -cne '54e41a032cc9aca7974183bfa087bf0bc8035f11') { throw 'Reviewed actual BUILD-16 source proof mismatch.' }
    return (Assert-Mod10ObservedProof -Proof $Report.actualVerifiedMetadata -Pin $Pin)
}
function Test-ForbiddenPublicCommands {
    [CmdletBinding()]
    param()
    $r=[ordered]@{Id='MOD-10';Status='BLOCKED';Stage='dependency';Forbidden=(Get-Mod10ForbiddenNames);Profiles=@();Build16RunId=$null;Build16Head=$null;ReportGitBlob=$null;ReportSha256=$null
        FinalAcceptanceRunId=$null;FinalAcceptanceHead=$null;FinalAcceptanceArtifactId=$null;FinalAcceptanceArtifactDigest=$null;FinalOrdinaryRunId=$null;FinalOrdinaryArtifactId=$null;FinalOrdinaryArtifactDigest=$null;AcceptedMerge=$null
        ActualEvidenceVerified=$false;NoExecutableRun=$true;NoMountByThisTask=$true;NoCloudRemote=$true;NoUserData=$true;NoCommandInvocation=$true;Reason=$null}
    try {
        $pin=Get-Mod10AcceptedReportPin
        if ($pin.FinalAcceptanceVerified -isnot [bool] -or -not $pin.FinalAcceptanceVerified -or
            $pin.AcceptedMerge -cnotmatch '\A[0-9a-f]{40}\z' -or $pin.FinalOrdinaryArtifactId -cnotmatch '\A[1-9][0-9]*\z' -or
            $pin.FinalOrdinaryArtifactDigest -cnotmatch '\Asha256:[0-9a-f]{64}\z') { throw 'Final BUILD-16 acceptance not reviewed.' }
        $r.Stage='report'
        $report=Read-Mod10AcceptedReport -Pin $pin
        $r.Stage='policy'
        $policy=Assert-Mod10AcceptedReport -Report $report -Pin $pin
        if ($policy.PolicyStatus -cne 'PASS') { $r.Status=$policy.PolicyStatus;$r.Reason='Actual public command denylist policy not satisfied.';return [pscustomobject]$r }
        $profiles=@(for ($i=0;$i -lt 3;$i++) {
            $row=$report.actualVerifiedMetadata.Results[$i];$check=$policy.Profiles[$i]
            [pscustomobject]@{Profile=$row.Profile;Artifact=$row.Artifact;Bytes=$row.Bytes;Sha256=$row.Sha256;BuildRunId=$row.BuildRunId;ArtifactId=$row.ArtifactId
                PublicCommands=[string[]]$row.PublicCommands;PublicCount=$check.PublicCount;BannedPresent=$check.BannedPresent;BannedAbsent=$check.BannedAbsent;PolicyMatches=$check.PolicyMatches}
        })
        $r.Profiles=$profiles;$r.ReportGitBlob=$pin.ReportGitBlob;$r.ReportSha256=$pin.ReportSha256;$r.Build16RunId=$pin.RunId;$r.Build16Head=$pin.Head
        $r.FinalAcceptanceRunId=$pin.FinalRunId;$r.FinalAcceptanceHead=$pin.FinalHead;$r.FinalAcceptanceArtifactId=$pin.FinalArtifactId;$r.FinalAcceptanceArtifactDigest=$pin.FinalArtifactDigest
        $r.FinalOrdinaryRunId=$pin.FinalOrdinaryRunId;$r.FinalOrdinaryArtifactId=$pin.FinalOrdinaryArtifactId;$r.FinalOrdinaryArtifactDigest=$pin.FinalOrdinaryArtifactDigest
        $r.AcceptedMerge=$pin.AcceptedMerge;$r.ActualEvidenceVerified=$true;$r.Status='PASS';$r.Stage='complete'
    } catch { $r.Reason='Accepted final actual BUILD-16 roster is not verified.' }
    return [pscustomobject]$r
}
