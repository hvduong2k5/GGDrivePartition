#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
function Assert-Build06Case([bool]$Condition,[string]$Label) { if (!$Condition) { throw "BUILD-06 fixture failed: $Label" } }
function Assert-Build06Reject([scriptblock]$Action,[string]$Label) { $threw=$false;try {$null=& $Action} catch {$threw=$true};Assert-Build06Case $threw $Label }
if (!(Get-Command Build-LiteCore -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-06 build facade missing.' }
$core=Get-Build06Identity -ProfileName core;$plus=Get-Build06Identity -ProfileName plus
Assert-Build06Case ($core.Id -ceq 'BUILD-06' -and $core.Token -ceq '086' -and $core.Output -ceq 'dist/rclone-lite-core.exe' -and $core.BackendCount -eq 2 -and $core.CommandCount -eq 27 -and $plus.Id -ceq 'BUILD-07' -and $plus.Token -ceq '087' -and $plus.Output -ceq 'dist/rclone-lite-plus.exe') 'fixed separate profile identities'
foreach ($bad in @('CORE','core ',('core'+[char]0),'stock','plus;unreviewed')) { Assert-Build06Reject { Get-Build06Identity -ProfileName $bad } 'invalid profile identity' }
if (!$IsWindows) { throw 'BLOCKED: Windows local profile fixture required.' }
$fixture=New-Workspace -Root (Join-Path ([IO.Path]::GetTempPath()) ('ggdp-build06-fixture-'+[guid]::NewGuid().ToString('N')))
if (!(Test-Build06ApprovedLab -ProfileName core)) {
    $blocked=Build-LiteCore -Source 'not-approved' -WorkspaceRoot $fixture -LabRoot $fixture -ProtectedRoots @($fixture) -GoArchivePath 'not-approved' -GoRoot 'not-approved' -VerifiedExtraction ([pscustomobject]@{})
    Assert-Build06Case ($blocked.Id -ceq 'BUILD-06' -and $blocked.Profile -ceq 'core' -and $blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and !$blocked.BuildAttempted -and !$blocked.BuildExecuted) 'ordinary PR cannot compile Lite Core'
}
$reviewedRepo=Resolve-Build01Root -Root $repo
$lockPath=Resolve-Build01InputPath -Root $reviewedRepo -Relative 'config/upstream-lock.json'
$lock=Read-Build01ExactJson -Path $lockPath
$stock=Read-Build06PriorStock -Lock $lock
Assert-Build06Case ($stock.ArtifactBytes -eq 84347392 -and $stock.ArtifactSHA256 -ceq 'b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d' -and $stock.ManualRunId -ceq '52778544880') 'exact actual stock baseline, no new build'
$repeat=Read-Build06RepeatabilityGate -Lock $lock
Assert-Build06Case ($repeat.HistoricalProfile -ceq 'core' -and $repeat.ArtifactBytes -eq 7066 -and $repeat.ArtifactSHA256 -ceq '97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa') 'accepted repeatable actual Core patch artifact'
Assert-Build06Case ($repeat.ReportGitBlob -ceq 'edf9cd2c9499a86144de0352552cf2d81345f318' -and $repeat.ReportSHA256 -ceq '148c02e558afa022c97e55b0fa430f3ab269e092439f0109ce869db93fa849a0' -and $repeat.WorkspaceCount -eq 2 -and $repeat.CompletedRuns -eq 2 -and $repeat.Repeatable -and $repeat.NoDuplicateImports -and $repeat.RerunNoMutation -and $repeat.FinalStableProofVerified -and $repeat.FinalJobExitCode -eq 0 -and $repeat.AcceptedMerge -ceq '65edb621e0f84280b58ad772eaabbc3c024cd154' -and $repeat.FinalEvidenceHead -ceq '4a93997c8c5da23ca89c13cd43ed9952dfffdb69' -and $repeat.FinalRunUrl -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52800189834' -and $repeat.FinalJobUrl -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52800189834/job/163435399352' -and $repeat.FinalArtifactId -eq 18261853005 -and $repeat.FinalArtifactDigest -ceq 'sha256:a3ed34aa12b0b251881742200fd4b7be3ed2cbd8b00509bb811acb61e8e9f6e5') 'actual exact historical and final accepted repeatability proof'
$repeatFile=Read-Build06PinnedText -Kind RepeatabilityReport
$coreArtifact=Read-Build06PinnedText -Kind CorePatch
$repeatReport=ConvertFrom-Json -InputObject $repeatFile.Text -AsHashtable -Depth 40 -ErrorAction Stop
$canonical=[Text.UTF8Encoding]::new($false).GetBytes($repeatFile.Text)
$crlf=[Text.UTF8Encoding]::new($false).GetBytes($repeatFile.Text.Replace([string][char]10,([string][char]13+[char]10)))
$lfCheck=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $canonical -ExpectedBytes 19344 -Newlines 359 -ExpectedBlob $repeatFile.GitBlob -ExpectedSHA256 $repeatFile.SHA256 -Kind 'BUILD06-repeat-fixture'
$crlfCheck=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $crlf -ExpectedBytes 19344 -Newlines 359 -ExpectedBlob $repeatFile.GitBlob -ExpectedSHA256 $repeatFile.SHA256 -Kind 'BUILD06-repeat-fixture'
Assert-Build06Case ($canonical.Length -eq 19344 -and $crlf.Length -eq 19703 -and [Convert]::ToBase64String($lfCheck) -ceq [Convert]::ToBase64String($crlfCheck)) 'exact LF/full CRLF checkout accepted only with both pins'
$badBytes=[byte[]]$crlf.Clone();$badBytes[0]=[byte]120
Assert-Build06Reject { ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $badBytes -ExpectedBytes 19344 -Newlines 359 -ExpectedBlob $repeatFile.GitBlob -ExpectedSHA256 $repeatFile.SHA256 -Kind 'BUILD06-repeat-fixture' } 'changed report bytes refused'
$bad=ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $repeatReport -Depth 40 -Compress) -AsHashtable -Depth 40
$bad.actualVerifiedMetadata.Runs[1].RerunCommitAttempts=1
Assert-Build06Reject { Assert-Build06RepeatabilityReport -Report $bad -Lock $lock -ReportFile $repeatFile -Artifact $coreArtifact } 'actual rerun must refuse before any commit'
$bad=ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $repeatReport -Depth 40 -Compress) -AsHashtable -Depth 40
$bad.actualVerifiedMetadata.CompletedRuns=1
Assert-Build06Reject { Assert-Build06RepeatabilityReport -Report $bad -Lock $lock -ReportFile $repeatFile -Artifact $coreArtifact } 'one workspace cannot satisfy repeatability'
$bad=ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $repeatReport -Depth 40 -Compress) -AsHashtable -Depth 40
$bad.actualVerifiedMetadata.Runs[0].RegistryChecks[1].DuplicateFree=$false
Assert-Build06Reject { Assert-Build06RepeatabilityReport -Report $bad -Lock $lock -ReportFile $repeatFile -Artifact $coreArtifact } 'duplicate command imports refused'
[IO.File]::Copy($lockPath,(Join-Path $fixture 'config/upstream-lock.json'),$false)
$configPath=Join-Path $fixture 'config/build.json'
Write-JsonFile -Path $configPath -Data ([ordered]@{schemaVersion=1;profile='core';tag='v1.76.1';target='windows/amd64';output='dist/rclone-lite-core.exe'})
$manifest=Get-Build06ReviewedManifest -Identity $core
$buildProfile=Read-BuildProfile -Path $configPath -WorkspaceRoot $fixture
$vector=New-BuildFlags -Profile $buildProfile -WorkspaceRoot $fixture
Assert-Build06Profile -Identity $core -Profile $buildProfile -Manifest $manifest -Vector $vector -WorkspaceRoot $fixture -Stock $stock
Assert-Build06Case ($vector -is [string[]] -and $vector.Count -eq 11 -and $vector[7] -ceq '-s -X github.com/rclone/rclone/fs.Version=v1.76.1-lite-core' -and $vector[9] -ceq (Join-Path $fixture 'dist/rclone-lite-core.exe')) 'real reviewed Core typed vector, no execution'
Assert-Build06Case (($manifest.Manifest.backends -join '|') -ceq 'drive|local' -and $manifest.Manifest.commands.Count -eq 27) 'Core reviewed manifest'
$bad=ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $buildProfile -Depth 30 -Compress)
$bad.VersionSuffix='-lite-plus'
Assert-Build06Reject { Assert-Build06Profile -Identity $core -Profile $bad -Manifest $manifest -Vector $vector -WorkspaceRoot $fixture -Stock $stock } 'Core wrong suffix refused'
$wrong=[string[]]$vector.Clone();$wrong[9]=Join-Path $fixture 'dist/rclone-lite-plus.exe'
Assert-Build06Reject { Assert-Build06Profile -Identity $core -Profile $buildProfile -Manifest $manifest -Vector $wrong -WorkspaceRoot $fixture -Stock $stock } 'Core wrong output refused'
$wrong=[string[]]$vector.Clone();$wrong[6]='-exec'
Assert-Build06Reject { Assert-Build06Profile -Identity $core -Profile $buildProfile -Manifest $manifest -Vector $wrong -WorkspaceRoot $fixture -Stock $stock } 'injected flag rejected'
$plusManifest=Get-Build06ReviewedManifest -Identity $plus
Assert-Build06Reject { Assert-Build06Profile -Identity $core -Profile $buildProfile -Manifest $plusManifest -Vector $vector -WorkspaceRoot $fixture -Stock $stock } 'Plus manifest not accepted as Core'
Assert-Build06Case (!(Test-Path -LiteralPath (Join-Path $fixture 'dist/rclone-lite-core.exe'))) 'fixtures create no binary'
'FIXTURE BUILD-06 PASS: exact identity/stock baseline/prior repeatable Core patch, reviewed manifest and typed Core vector, rejected alternate profile/output/suffix/flags and ordinary PR approval guard; no Go/build.'
'LIVE SKIP BUILD-06: actual selected profile compile requires separately approved manual workflow -086 exact reviewed head.'
