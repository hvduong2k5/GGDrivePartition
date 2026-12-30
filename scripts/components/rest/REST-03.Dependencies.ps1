#requires -Version 7.2
# Exact accepted final prerequisite reports from PR355, merge
# b7b42697daffb4498f0fed72d4fb13df0fdf797a; final ordinary run52847199000
# and separate actual REST01 semantic stable retest52847279927.
function Assert-Rest03Flags {
    param([System.Collections.IDictionary]$Record,[string[]]$TrueFields,[string[]]$FalseFields)
    foreach($field in $TrueFields){if($Record[$field] -isnot [bool] -or -not $Record[$field]){throw 'Accepted prerequisite positive proof missing.'}}
    foreach($field in $FalseFields){if($Record[$field] -isnot [bool] -or $Record[$field]){throw 'Accepted prerequisite safety proof missing.'}}
}
function Assert-Rest03AcceptedDependencies {
    $pins=@(
        @{Id='REST-01';Issue=132;Relative='reports/rest/REST-01.json';Blob='ba3f567647fdf354ab7da1bb150661c601eae741';Sha256='e47135ab45ff666ff97d95f75e9c8d58b63a6239c1781cfe0ab027e107f65a21';Bytes=14118;LF=300},
        @{Id='MNT-08';Issue=112;Relative='reports/mnt/MNT-08.json';Blob='fb91b877d55f4e5d8327204b3a8e50aa7a35328e';Sha256='7ce822f43f471a2441225e7aa702dc6e8944468145675cda121d9a6b597659d0';Bytes=2059;LF=35}
    )
    $repo=Resolve-Build01Root -Root $script:Rest03RepositoryRoot
    foreach($pin in $pins){
        $path=$repo
        $parts=@($pin.Relative -split '/')
        for($index=0;$index -lt $parts.Count;$index++){
            $path=Resolve-Patch02ExactChild -Parent $path -Name $parts[$index] -Directory ($index -lt $parts.Count-1)
        }
        if($path -cne [IO.Path]::GetFullPath((Join-Path $repo $pin.Relative)) -or -not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)){throw 'Unsafe exact prerequisite report path.'}
        $reader=Get-Patch02ReaderType
        $raw=$reader::ReadBounded($path,65536,5000)
        $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.LF -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.Sha256 -Kind $pin.Id
        $report=ConvertFrom-Json -InputObject ([Text.UTF8Encoding]::new($false,$true).GetString($canonical)) -Depth 40 -AsHashtable
        if($report.id -cne $pin.Id -or $report.issue -ne $pin.Issue -or $report.status -cne 'PASS' -or
           $report.tested_head -cne '442dd2280364d9c485f064adfe3f5d184348de9c' -or
           $report.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52846187927'){
            throw 'Accepted exact dependency report refused.'
        }
        $actual=$report.actualVerifiedMetadata
        if($pin.Id -ceq 'MNT-08'){
            if($report.tested_blob_shas['scripts/components/mnt/MNT-08.ps1'] -cne '084eed60f002f5d260fb9c90f0d259eb1a19b75b' -or
               $actual.EncryptionStatus -cne 'UnknownNotInspected'){throw 'Accepted strict ACL metadata source/proof differs.'}
            Assert-Rest03Flags -Record $actual -TrueFields @('OwnerOnlySystemAllowed','ParentAndWorkspaceChecked','BroadExplicitDenied','BroadInheritedDenied',
                'CurrentReadDenyRefused','BroadParentWriteRefused','BroadWorkspaceWriteRefused','HardlinkRefusedBeforeAcl','OutsideMissingCaseCacheOverlapRefused',
                'FixtureAclAndBytesPreservedByChecker','NoExecutableRun','NoRemote') -FalseFields @('RealConfigRead','RealAclModified')
        }else{
            if($report.tested_blob_shas['scripts/components/rest/REST-01.ps1'] -cne '881126c67b18e036b8aa4b4817502099fc778585' -or
               $actual.Id -cne 'REST-01' -or $actual.Status -cne 'PASS' -or $actual.Stage -cne 'complete' -or
               $actual.RunId -cne '52846362257' -or $actual.Head -cne $report.tested_head -or $actual.Results.Count -ne 4 -or
               $report.manualLab.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52846362257' -or
               $report.manualLab.approval -cne 'REST01-SYNTHETIC-CONFIG-PATHS-STOCK-PLUS-ONLY'){throw 'Accepted actual runtime path evidence refused.'}
            Assert-Rest03Flags -Record $actual -TrueFields @('ActualPathAndAliasVerified','StockAndPlusVerified','TrueDefaultAndExplicitVerified','NoUserConfig','NoRealAlias','NoRemoteConnection','NoOAuth','NoMount') -FalseFields @('RunningMountObserved')
            Assert-Rest03Flags -Record $report.manualLab -TrueFields @('exactLabCompleteMarker','protectedSentinelUnchanged','readTokenRemoved','noBinaryConfigUpload') -FalseFields @()
            $profiles=@{
                stock=@{Artifact='dist/rclone-stock.exe';Bytes=84347392;SHA='b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d';Run='52778544880';Archive='18251199063'}
                plus=@{Artifact='dist/rclone-lite-plus.exe';Bytes=26883584;SHA='f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c';Run='52804144988';Archive='18261389592'}
            }
            $uuids=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            foreach($name in @('stock','plus')){
                $expected=$profiles[$name]
                foreach($mode in @('explicit','default')){
                    $selected=@($actual.Results|Where-Object {$_.Profile -ceq $name -and $_.Mode -ceq $mode})
                    if($selected.Count -ne 1){throw 'Four distinct actual profile/mode path proofs required.'}
                    $row=$selected[0]
                    if($row.Id -cne 'REST-01' -or $row.Status -cne 'PASS' -or $row.Stage -cne 'complete' -or
                       $row.Artifact -cne $expected.Artifact -or $row.ArtifactBytes -ne $expected.Bytes -or $row.ArtifactSha256 -cne $expected.SHA -or
                       $row.BuildRunId -cne $expected.Run -or $row.ArtifactId -cne $expected.Archive -or $row.BeforeSHA256 -cne $expected.SHA -or $row.AfterSHA256 -cne $expected.SHA -or
                       $row.PathExitCode -ne 0 -or $row.AliasExitCode -ne 0 -or $row.SelectedRemote -cne ('rest01-'+$mode+':')){
                        throw 'Actual profile-specific version/path proof mismatch.'
                    }
                    Assert-Rest03Flags -Record $row -TrueFields @('ConfiguredAliasVerified','RcloneConfigEnvAbsent','PrivateEnvironmentOnly','PathInvocationAttempted','AliasInvocationAttempted',
                        'RuntimePathObserved','ExecutableVerified','SyntheticConfigsUnchanged','CacheInitiallyEmpty','CacheFinallyEmpty','InputArtifactUnchanged',
                        'NoUserConfig','NoUserData','NoRemoteConnection','NoOAuth','NoMount','NoSecretLog') -FalseFields @('RunningMountObserved')
                    if($mode -ceq 'explicit'){
                        Assert-Rest03Flags -Record $row -TrueFields @('ExplicitConfigFlag') -FalseFields @('TruePrivateDefaultObserved')
                        $match=[regex]::Match($row.RelativeConfigPath,'\Aconfig/rest01-([0-9a-f]{32})-explicit\.conf\z')
                    }else{
                        Assert-Rest03Flags -Record $row -TrueFields @('TruePrivateDefaultObserved') -FalseFields @('ExplicitConfigFlag')
                        $match=[regex]::Match($row.RelativeConfigPath,'\Awork/rest01-([0-9a-f]{32})/appdata/rclone/rclone\.conf\z')
                    }
                    if(-not $match.Success -or -not $uuids.Add($match.Groups[1].Value) -or
                       $row.RelativeCachePath -cne ('work/rest01-'+$match.Groups[1].Value+'/cache') -or
                       $row.RelativeTempPath -cne ('work/rest01-'+$match.Groups[1].Value+'/tmp')){throw 'Independent private actual path UUID proof mismatch.'}
                }
            }
        }
    }
}
