#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/fetch.ps1')
if (!(Get-Command Save-UpstreamLockFile -CommandType Function -ErrorAction SilentlyContinue)) { throw 'SRC-11 facade missing.' }
function Assert-Src11Case([bool]$Condition,[string]$Case) { if (!$Condition) { throw "SRC-11 failed: $Case" } }
function Assert-Src11Reject([scriptblock]$Action,[string]$Case) {
    $didThrow=$false; try { $null=& $Action } catch { $didThrow=$true }
    Assert-Src11Case $didThrow $Case
}
function Copy-Src11Fixture([object]$Record) {
    # Synthetic mutations below use detached in-memory copies exclusively.
    ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Record -Depth 30 -Compress) -AsHashtable
}
$tagReport=Read-Src11AcceptedReport -Relative 'reports/src/SRC-03.json'
$archiveReport=Read-Src11AcceptedReport -Relative 'reports/src/SRC-07.json'
$metadataReport=Read-Src11AcceptedReport -Relative 'reports/src/SRC-09.json'
$goReport=Read-Src11AcceptedReport -Relative 'reports/src/SRC-10.json'
$jsonReport=Read-Src11AcceptedReport -Relative 'reports/com/COM-08.json'
function Invoke-Src11Fixture {
    param([object]$Tag=$tagReport,[object]$Archive=$archiveReport,[object]$Metadata=$metadataReport,[object]$Go=$goReport,[object]$Json=$jsonReport)
    ConvertTo-Src11Lock -TagReport $Tag -ArchiveReport $Archive -MetadataReport $Metadata -GoReport $Go -JsonReport $Json
}
$badTag=Copy-Src11Fixture $tagReport
$badTag['observed']=@('no actual tag-resolution observation')
Assert-Src11Reject { Invoke-Src11Fixture -Tag $badTag } 'missing exact official tag'
$badTag=Copy-Src11Fixture $tagReport
$badTag['observed']=@($badTag['observed'][0],$badTag['observed'][0])
Assert-Src11Reject { Invoke-Src11Fixture -Tag $badTag } 'duplicate official tag observation'
$badArchive=Copy-Src11Fixture $archiveReport
$badArchive['actualArchiveVerification'].Remove('ExpectedHash')
Assert-Src11Reject { Invoke-Src11Fixture -Archive $badArchive } 'missing required source hash'
$badArchive=Copy-Src11Fixture $archiveReport
$badArchive['actualArchiveVerification']['ExpectedHash']='a'*64
Assert-Src11Reject { Invoke-Src11Fixture -Archive $badArchive } 'source digest disagrees with accepted metadata'
$badArchive=Copy-Src11Fixture $archiveReport
$badArchive['actualArchiveVerification']['HashVerified']='true'
Assert-Src11Reject { Invoke-Src11Fixture -Archive $badArchive } 'string true cannot substitute actual verification'
$badArchive=Copy-Src11Fixture $archiveReport
$badArchive['actualArchiveVerification']['PrimaryFingerprint']='A'*40
Assert-Src11Reject { Invoke-Src11Fixture -Archive $badArchive } 'untrusted publisher'
$badArchive=Copy-Src11Fixture $archiveReport
$badArchive['actualArchiveVerification']['Artifact']='v1.76.1.zip'
Assert-Src11Reject { Invoke-Src11Fixture -Archive $badArchive } 'wrong artifact identity'
$badMd=Copy-Src11Fixture $metadataReport
$badMd['actualUpstreamGoMetadata']['PinnedGoVersion']='1.27.6'
Assert-Src11Reject { Invoke-Src11Fixture -Metadata $badMd } 'source pin inconsistent with actual Go'
$badGo=Copy-Src11Fixture $goReport
$badGo['actualGoLab']['ActualVersion']='1.27.4'
Assert-Src11Reject { Invoke-Src11Fixture -Go $badGo } 'actual installed Go mismatch'
$badGo=Copy-Src11Fixture $goReport
$badGo['actualGoLab']['ActualSha256']='b'*64
Assert-Src11Reject { Invoke-Src11Fixture -Go $badGo } 'Go ZIP digest mismatch'
$badGo=Copy-Src11Fixture $goReport
$badGo['actualGoLab']['ProbeToolchain']='auto'
Assert-Src11Reject { Invoke-Src11Fixture -Go $badGo } 'automatic toolchain-switching blocked'
$badGo=Copy-Src11Fixture $goReport
$badGo['actualGoLab']['Head']='a'*40
Assert-Src11Reject { Invoke-Src11Fixture -Go $badGo } 'Go actual source head mismatch'
$badGo=Copy-Src11Fixture $goReport
$badGo['actualGoLab']['RunId']='123'
Assert-Src11Reject { Invoke-Src11Fixture -Go $badGo } 'Go actual run mismatch'
$badJson=Copy-Src11Fixture $jsonReport
$badJson['status']='BLOCKED'
Assert-Src11Reject { Invoke-Src11Fixture -Json $badJson } 'COM-08 not accepted'
'FIXTURE SRC-11 PASS: synthetic missing, ambiguous, inconsistent provenance and toolchain rejection cases (no claim of new upstream verification).'

if (!$IsWindows) { throw 'BLOCKED: actual lock creation requires Windows local workspace.' }
$tempParent=ConvertTo-Src05LocalPath -RawPath ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()))
Assert-Src11Case (Test-GgdpWorkspaceLocalVolume -Letter $tempParent.Substring(0,2).ToUpperInvariant()) 'Windows local fixed temp volume'
Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($tempParent))
$labParent=Join-Path $tempParent ('ggdp-src11-'+[guid]::NewGuid().ToString('N'))
Assert-Src11Case (!(Test-Path -LiteralPath $labParent)) 'fresh isolated fixture parent'
[void][IO.Directory]::CreateDirectory($labParent)
$unowned=Join-Path $labParent 'unowned'
[void][IO.Directory]::CreateDirectory($unowned)
[void][IO.Directory]::CreateDirectory((Join-Path $unowned 'config'))
$untouched=Join-Path $unowned 'config/upstream-lock.json'
[IO.File]::WriteAllText($untouched,'unowned-sentinel')
Assert-Src11Reject { Save-UpstreamLockFile -WorkspaceRoot $unowned } 'unmarked workspace refused'
Assert-Src11Case ([IO.File]::ReadAllText($untouched) -ceq 'unowned-sentinel') 'unowned config untouched'
Assert-Src11Reject { Save-UpstreamLockFile -WorkspaceRoot ($unowned+'\..') } 'traversal refused before writes'

$workspace=New-Workspace -Root (Join-Path $labParent 'workspace')
$upstreamSentinel=Join-Path $workspace 'upstream/keep.txt'
$secretSentinel=Join-Path $workspace 'config/keep.conf'
[IO.File]::WriteAllText($upstreamSentinel,'upstream untouched')
[IO.File]::WriteAllText($secretSentinel,'fixture only')
$trackedPath=Join-Path $repo 'config/upstream-lock.json'
Assert-Src11Case (Test-PathWithinWorkspace -Path $trackedPath -WorkspaceRoot $repo) 'tracked lock path local'
$trackedFile=Get-Item -LiteralPath $trackedPath -Force -ErrorAction Stop
Assert-Src11Case ($trackedFile -is [IO.FileInfo] -and $trackedFile.Length -gt 0 -and $trackedFile.Length -lt 64KB -and !($trackedFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) 'tracked lock bounded regular file'
$trackedBefore=(Get-FileHash -LiteralPath $trackedPath -Algorithm SHA256).Hash
$expected=ConvertTo-Json -InputObject (Read-JsonFile -Path $trackedPath) -Depth 20 -Compress

# Real Windows local I/O from accepted committed provenance; no downloads,
# compiler run, user configs, source extraction or network required.
$actual=Save-UpstreamLockFile -WorkspaceRoot $workspace
Assert-Src11Case ($actual.Id -ceq 'SRC-11' -and $actual.Status -ceq 'PASS' -and $actual.Disposition -ceq 'created') 'actual create'
Assert-Src11Case ((ConvertTo-Json -InputObject $actual.Lock -Depth 20 -Compress) -ceq $expected) 'actual lock equals committed reviewed pin'
Assert-Src11Case ($actual.Lock.tag -ceq 'v1.76.1' -and $actual.Lock.commit -ceq '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -and $actual.Lock.sha256 -ceq '94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2' -and
    $actual.Lock.toolchain.goVersion -ceq '1.27.5' -and $actual.Lock.toolchain.sha256 -ceq 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847' -and
    $actual.Lock.target -ceq 'windows/amd64') 'exact accepted pinned identities'
$createdHash=(Get-FileHash -LiteralPath $actual.Path -Algorithm SHA256).Hash
$second=Save-UpstreamLockFile -WorkspaceRoot $workspace
Assert-Src11Case ($second.Disposition -ceq 'unchanged' -and (Get-FileHash -LiteralPath $second.Path -Algorithm SHA256).Hash -ceq $createdHash) 'idempotence, same bytes'
# Separate actual test of refusal: this damages only the intentionally
# created test-owned lock, never the tracked lock or real config.
[IO.File]::WriteAllText($actual.Path,'{"schemaVersion":1}')
$badBytes=(Get-FileHash -LiteralPath $actual.Path -Algorithm SHA256).Hash
Assert-Src11Reject { Save-UpstreamLockFile -WorkspaceRoot $workspace } 'missing fields in existing lock do not get silently overwritten'
Assert-Src11Case ((Get-FileHash -LiteralPath $actual.Path -Algorithm SHA256).Hash -ceq $badBytes) 'different existing bytes preserved'
Assert-Src11Case ((Get-FileHash -LiteralPath $trackedPath -Algorithm SHA256).Hash -ceq $trackedBefore -and [IO.File]::ReadAllText($upstreamSentinel) -ceq 'upstream untouched' -and [IO.File]::ReadAllText($secretSentinel) -ceq 'fixture only') 'tracked lock, upstream and neighboring config unchanged'

# Junction points only at the test-created sentinel directory. No driver,
# mounted cloud data or arbitrary target. Caller must not resolve this alias.
$aliasPath=Join-Path $labParent 'alias'
$null=New-Item -ItemType Junction -Path $aliasPath -Target $unowned -ErrorAction Stop
Assert-Src11Reject { Save-UpstreamLockFile -WorkspaceRoot $aliasPath } 'local reparse alias rejected'
Assert-Src11Case ([IO.File]::ReadAllText($untouched) -ceq 'unowned-sentinel') 'alias target unchanged'
[pscustomobject]@{Id='SRC-11';Status='PASS';Tag=$actual.Lock.tag;Commit=$actual.Lock.commit;RefObjectSha=$actual.Lock.refObjectSha;SourceArchive=$actual.Lock.sourceArchive;SourceSha256=$actual.Lock.sha256;GoVersion=$actual.Lock.toolchain.goVersion;GoSha256=$actual.Lock.toolchain.sha256;Target=$actual.Lock.target;CreatedLockSha256=$createdHash.ToLowerInvariant();TrackedLockSha256=$trackedBefore.ToLowerInvariant();SemanticMatch=$true;Idempotent=$true;DifferingLockPreserved=$true;UnownedAndReparseRejected=$true;TrackedAndNeighborSentinelsUnchanged=$true;Provenance=$actual.Lock.evidence;NoBuild=$true;NoNetwork=$true} | ConvertTo-Json -Depth 8 -Compress
'ACTUAL SRC-11 PASS: accepted provenance reconstructed into atomic Windows local lock; checked-in lock matches, missing-field/differing file preserved, no upstream or config mutation beyond test fixture.'
# No recursive deletion; CI discards the private ephemeral workspace.
