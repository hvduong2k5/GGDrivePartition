#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
function Assert-Mod09Case([bool]$Condition,[string]$Label) { if (!$Condition) { throw "MOD-09 fixture failed: $Label" } }
function Assert-Mod09Reject([scriptblock]$Action,[string]$Label) { $threw=$false;try {$null=& $Action} catch {$threw=$true}; Assert-Mod09Case $threw $Label }
if (!(Get-Command Get-DependencyList -CommandType Function -ErrorAction SilentlyContinue)) { throw 'MOD-09 prepare facade missing.' }
foreach ($label in @('stock','core','plus')) {
    $vector=Get-Mod09Arguments -Profile $label -Target 'windows/amd64'
    Assert-Mod09Case ($vector -is [string[]] -and $vector.Count -eq 8 -and ($vector -join '|') -ceq 'list|-deps|-mod=vendor|-tags|cmount|-f|{{.ImportPath}}|.') 'exact typed metadata-only arguments'
}
foreach ($label in @('CORE','core ',('core'+[char]0),'unknown','stock -e')) { Assert-Mod09Reject { Get-Mod09Arguments -Profile $label -Target 'windows/amd64' } 'bad profile' }
foreach ($target in @('linux/amd64','windows/arm64','WINDOWS/AMD64',('windows/amd64'+[char]0),'windows/amd64 -e')) { Assert-Mod09Reject { Get-Mod09Arguments -Profile 'core' -Target $target } 'bad target' }
$unused=[string][char]10
$parsed=ConvertTo-Mod09PackageList -Text (('unsafe','fmt','github.com/rclone/rclone','internal/abi') -join [char]10)
Assert-Mod09Case ($parsed -is [string[]] -and ($parsed -join '|') -ceq 'fmt|github.com/rclone/rclone|internal/abi|unsafe') 'canonical ordinal package order'
foreach ($badOutput in @('',('fmt'+[char]10+'fmt'),('fmt'+[char]10+'FMT'),('fmt'+[char]10+[char]10+'unsafe'),'C:\file','../pkg','foo/../bar','foo bar',('a'+[char]0),'go: bad package',('a'*513))) {
    Assert-Mod09Reject { ConvertTo-Mod09PackageList -Text $badOutput } 'malformed or duplicate dependency output'
}
$coreManifest=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
$root='github.com/rclone/rclone'
$coreFixture=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($name in @($root,"$root/backend/all","$root/cmd/all","$root/fs/sync")) { [void]$coreFixture.Add($name) }
foreach ($name in $coreManifest.backends) { [void]$coreFixture.Add("$root/backend/$name") }
foreach ($name in $coreManifest.commands) { [void]$coreFixture.Add("$root/cmd/$name") }
$synthetic=[string[]]@($coreFixture)
Assert-Mod09ProfilePackages -Packages $synthetic -Profile 'core' -Manifest $coreManifest
Assert-Mod09Reject { Assert-Mod09ProfilePackages -Packages ($synthetic+@("$root/cmd/sync")) -Profile 'core' -Manifest $coreManifest } 'prohibited command package, unlike shared fs/sync'
Assert-Mod09Reject { Assert-Mod09ProfilePackages -Packages @($synthetic | Where-Object {$_ -cne "$root/backend/drive"}) -Profile 'core' -Manifest $coreManifest } 'required Drive absent'
$comparison=Compare-Mod09PackageLists -Stock @('a','b','c','d') -Core @('a') -Plus @('a','b')
Assert-Mod09Case ($comparison.CoreSubsetPlus -and $comparison.PlusSubsetStock -and $comparison.RemovedFromStockCore -eq 3) 'synthetic subset comparison'
Assert-Mod09Reject { Compare-Mod09PackageLists -Stock @('a','b') -Core @('z') -Plus @('a') } 'inconsistent graph refused'
if (!$IsWindows) { throw 'BLOCKED: actual Windows local fixture required.' }
$repoRoot=Resolve-Build01Root -Root $repo
$reviewedLock=Read-Build01ExactJson -Path (Resolve-Build01InputPath -Root $repoRoot -Relative 'config/upstream-lock.json')
$historical=Read-Mod09CoreProof -Lock $reviewedLock
Assert-Mod09Case ($historical.ReportGitBlob -ceq 'dcc05b6bde15b0ef1812056d6e6701f1aca1dd49' -and $historical.TestedHead -ceq '230aa732b0d22b0313e6557ecde6cae5d4cb7983' -and $historical.FreshTamperScopeCompleted -and $historical.ActualWorkTamperRefused -and $historical.OriginalUnaffectedByWorkTamper) 'actual committed exact historical Core evidence'
$acceptedPath=Join-Path $repoRoot 'reports/patch/PATCH-12.json'
Assert-Mod09Case (Test-PathWithinWorkspace -Path $acceptedPath -WorkspaceRoot $repoRoot) 'accepted report path confinement'
$raw=[IO.File]::ReadAllBytes($acceptedPath)
$canonical=Get-Mod09PinnedCoreBytes -Bytes $raw
$canonicalText=[Text.UTF8Encoding]::new($false,$true).GetString($canonical)
$crlf=[Text.UTF8Encoding]::new($false).GetBytes($canonicalText.Replace([string][char]10,([string][char]13+[char]10)))
$lfResult=Get-Mod09PinnedCoreBytes -Bytes $canonical
$crlfResult=Get-Mod09PinnedCoreBytes -Bytes $crlf
Assert-Mod09Case ($canonical.Length -eq 15146 -and $crlf.Length -eq 15473 -and [Convert]::ToBase64String($lfResult) -ceq [Convert]::ToBase64String($crlfResult)) 'exact LF and complete CRLF checkout canonicalize to same pinned bytes'
$altered=[byte[]]$crlf.Clone();$altered[0]=[byte]120
Assert-Mod09Reject { Get-Mod09PinnedCoreBytes -Bytes $altered } 'invalid CRLF content refused'
$mixed=[byte[]]$crlf[1..($crlf.Length-1)]
Assert-Mod09Reject { Get-Mod09PinnedCoreBytes -Bytes $mixed } 'truncated checkout bytes refused'
$acceptedReport=ConvertFrom-Json -InputObject $canonicalText -AsHashtable -Depth 40 -ErrorAction Stop
Assert-Mod09Reject { Assert-Mod09CoreReport -Report $acceptedReport -Lock $reviewedLock -ReportGitBlob ('a'*40) } 'wrong Git blob rejected'
foreach ($fieldName in @('FreshTamperScopeCompleted','ActualWorkTamperRefused','OriginalUnaffectedByWorkTamper')) {
    $changed=ConvertFrom-Json -AsHashtable -InputObject (ConvertTo-Json -InputObject $acceptedReport -Depth 20 -Compress)
    $changed.actualVerifiedMetadata[$fieldName]=$false
    Assert-Mod09Reject { Assert-Mod09CoreReport -Report $changed -Lock $reviewedLock -ReportGitBlob $historical.ReportGitBlob } 'altered actual Core tamper receipt refused'
}
$changed=ConvertFrom-Json -AsHashtable -InputObject (ConvertTo-Json -InputObject $acceptedReport -Depth 20 -Compress)
$changed.actualVerifiedMetadata.DiffSHA256='a'*64
Assert-Mod09Reject { Assert-Mod09CoreReport -Report $changed -Lock $reviewedLock -ReportGitBlob $historical.ReportGitBlob } 'changed exact historical diff refused'
$fixture=New-Workspace -Root (Join-Path ([IO.Path]::GetTempPath()) ('ggdp-mod09-fixture-'+[guid]::NewGuid().ToString('N')))
if (!(Test-Mod09Approval)) {
    $blocked=Get-DependencyList -Profile 'core' -Target 'windows/amd64' -WorkspaceRoot $fixture -LabRoot $fixture -ProtectedRoots @($fixture) -VerifiedExtraction ([pscustomobject]@{}) -GoArchivePath 'not-approved' -GoRoot 'not-approved'
    Assert-Mod09Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and !$blocked.ListInvoked) 'ordinary PR cannot list upstream dependencies'
}
$report=Write-Mod09PackageList -WorkspaceRoot $fixture -Profile stock -Packages $parsed
$file=Join-Path $fixture 'reports/deps/stock.txt'
Assert-Mod09Case ($report.Count -eq 4 -and $report.RelativePath -ceq 'reports/deps/stock.txt' -and $report.SHA256 -ceq (Get-Build05FileHash -Path $file)) 'actual Windows canonical list file/digest'
$bytes=[IO.File]::ReadAllBytes($file)
$log=Get-Mod09PackageLog -Profile stock -Content $bytes -Report $report
Assert-Mod09Case ($log.Count -eq 3 -and $log[0] -ceq "MOD-09 LIST BEGIN profile=stock bytes=$($report.Bytes) count=4 sha256=$($report.SHA256) chunks=1" -and $log[2] -ceq "MOD-09 LIST END profile=stock bytes=$($report.Bytes) count=4 sha256=$($report.SHA256) chunks=1") 'exact log begin/end evidence'
Assert-Mod09Case ($log[1] -cmatch '\AMOD-09 LIST DATA profile=stock index=1 total=1 base64=([A-Za-z0-9+/=]+)\z') 'exact log data shape'
$reconstructed=[Convert]::FromBase64String($Matches[1])
Assert-Mod09Case ([Convert]::ToBase64String($reconstructed) -ceq [Convert]::ToBase64String($bytes)) 'canonical log reconstructs exact report bytes'
$mutated=[byte[]]$bytes.Clone();$mutated[0]=[byte]120
Assert-Mod09Reject { Get-Mod09PackageLog -Profile stock -Content $mutated -Report $report } 'log hash mismatch refused'
$original=[IO.File]::ReadAllText($file)
Assert-Mod09Reject { Write-Mod09PackageList -WorkspaceRoot $fixture -Profile stock -Packages @('fmt') } 'existing list refused'
Assert-Mod09Case ([IO.File]::ReadAllText($file) -ceq $original) 'existing list bytes preserved'
'FIXTURE MOD-09 PASS: typed exact arguments, canonical bounded output, no malformed/duplicate package paths, prohibited direct cmd versus permitted shared fs/sync, set comparison and safe local file creation. Synthetic package lists only.'
'LIVE SKIP MOD-09: exact hosted manual workflow -078 required; ordinary CI is not actual dependency proof. No Go invocation or Rclone build.'
