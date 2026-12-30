#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $repo 'scripts/build.ps1')
if (!(Get-Command New-BuildFlags -CommandType Function -ErrorAction SilentlyContinue)) { throw 'BUILD-04 facade missing.' }
function Assert-Build04Case([bool]$Condition,[string]$Case) { if (!$Condition) { throw "BUILD-04 failed: $Case" } }
function Assert-Build04Reject([scriptblock]$Action,[string]$Case) {
    $didThrow=$false; try { $null=& $Action } catch { $didThrow=$true }
    Assert-Build04Case $didThrow $Case
}
function Copy-Build04Fixture([object]$Object) {
    ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Object -Depth 30 -Compress)
}
function Copy-Build04ReportFixture([object]$Object) {
    ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Object -Depth 30 -Compress) -AsHashtable
}
if (!$IsWindows) { throw 'BLOCKED: BUILD-04 requires Windows fixed-local profile and path validation.' }
$parentPathBefore=[Environment]::GetEnvironmentVariable('PATH','Process')
$parentGoBefore=[Environment]::GetEnvironmentVariable('GOOS','Process')
$parentArchBefore=[Environment]::GetEnvironmentVariable('GOARCH','Process')
$parentCgoBefore=[Environment]::GetEnvironmentVariable('CGO_ENABLED','Process')
$repoRoot=Resolve-Build01Root -Root $repo
$trustedProfilePath=Resolve-Build01InputPath -Root $repoRoot -Relative 'config/build.json'
$trustedLockPath=Resolve-Build01InputPath -Root $repoRoot -Relative 'config/upstream-lock.json'
$profileHashBefore=(Get-FileHash -LiteralPath $trustedProfilePath -Algorithm SHA256).Hash
$lockHashBefore=(Get-FileHash -LiteralPath $trustedLockPath -Algorithm SHA256).Hash
$verifiedProfile=Read-BuildProfile
# Pure synthetic profile/proof mutations. No writes to reviewed config.
$bad=Copy-Build04Fixture $verifiedProfile; $bad.Output='dist/../outside.exe'
Assert-Build04Reject { Assert-Build04ExactProfile -Profile $bad -Expected $verifiedProfile } 'traversal output'
$bad=Copy-Build04Fixture $verifiedProfile; $bad.VersionSuffix='-lite-plus -X arbitrary.symbol=fixture'
Assert-Build04Reject { Assert-Build04ExactProfile -Profile $bad -Expected $verifiedProfile } 'injected linker value'
$bad=Copy-Build04Fixture $verifiedProfile; $bad.BuildIntent.Tags=@('cmount','unreviewed')
Assert-Build04Reject { Assert-Build04ExactProfile -Profile $bad -Expected $verifiedProfile } 'unreviewed build tag'
$bad=Copy-Build04Fixture $verifiedProfile; $bad.BuildIntent.ModuleMode='mod'
Assert-Build04Reject { Assert-Build04ExactProfile -Profile $bad -Expected $verifiedProfile } 'online module mode'
$bad=Copy-Build04Fixture $verifiedProfile; $bad.Lock.sha256='a'*64
Assert-Build04Reject { Assert-Build04ExactProfile -Profile $bad -Expected $verifiedProfile } 'mismatched source lock'
$bad=Copy-Build04Fixture $verifiedProfile; $bad.Target='windows/arm64'
Assert-Build04Reject { Assert-Build04ExactProfile -Profile $bad -Expected $verifiedProfile } 'wrong architecture'
$bad=Copy-Build04Fixture $verifiedProfile; Add-Member -InputObject $bad -NotePropertyName 'Arguments' -NotePropertyValue @('-ldflags','unreviewed')
Assert-Build04Reject { Assert-Build04ExactProfile -Profile $bad -Expected $verifiedProfile } 'extra raw arguments'
$bad=Copy-Build04Fixture $verifiedProfile; $bad.BuildIntent.GoToolchain='auto'
Assert-Build04Reject { Assert-Build04ExactProfile -Profile $bad -Expected $verifiedProfile } 'automatic toolchain switch'

$archProof=Read-Build04Report -Relative 'reports/build/BUILD-02.json'
$vendorProof=Read-Build04Report -Relative 'reports/build/BUILD-03.json'
$goProof=Read-Build04Report -Relative 'reports/src/SRC-10.json'
$metadataProof=Read-Build04Report -Relative 'reports/src/SRC-09.json'
$badVendor=Copy-Build04ReportFixture $vendorProof; $badVendor.actualVerifiedMetadata.vendorSigner='A'*40
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $archProof -Vendor $badVendor -Toolchain $goProof -Metadata $metadataProof } 'fake vendor signer'
$badVendor=Copy-Build04ReportFixture $vendorProof; $badVendor.actualVerifiedMetadata.authenticatedGoModDigest='c'*64
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $archProof -Vendor $badVendor -Toolchain $goProof -Metadata $metadataProof } 'vendor go.mod digest mismatch'
$badVendor=Copy-Build04ReportFixture $vendorProof; $badVendor.actualVerifiedMetadata.metadataConsistent=$false
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $archProof -Vendor $badVendor -Toolchain $goProof -Metadata $metadataProof } 'vendor metadata inconsistent'
$badVendor=Copy-Build04ReportFixture $vendorProof; $null=$badVendor.actualVerifiedMetadata.Remove('vendorDigest')
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $archProof -Vendor $badVendor -Toolchain $goProof -Metadata $metadataProof } 'missing vendor digest'
$badGo=Copy-Build04ReportFixture $goProof; $badGo.actualGoLab.ActualVersion='1.27.6'
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $archProof -Vendor $vendorProof -Toolchain $badGo -Metadata $metadataProof } 'toolchain not exact pin'
$badGo=Copy-Build04ReportFixture $goProof; $badGo.actualGoLab.VerifiedArchive=$false
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $archProof -Vendor $vendorProof -Toolchain $badGo -Metadata $metadataProof } 'Go archive not verified'
$badArch=Copy-Build04ReportFixture $archProof; $badArch.status='BLOCKED'
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $badArch -Vendor $vendorProof -Toolchain $goProof -Metadata $metadataProof } 'architecture evidence blocked'
$badArch=Copy-Build04ReportFixture $archProof; $badArch.actualVerifiedMetadata.CGO_ENABLED='1'
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $badArch -Vendor $vendorProof -Toolchain $goProof -Metadata $metadataProof } 'actual architecture CGO mismatch'
$badArch=Copy-Build04ReportFixture $archProof; $badArch.actualVerifiedMetadata.UpstreamWorkflowSha256='d'*64
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $badArch -Vendor $vendorProof -Toolchain $goProof -Metadata $metadataProof } 'actual architecture upstream workflow digest mismatch'
$badArch=Copy-Build04ReportFixture $archProof; $badArch.actualVerifiedMetadata.SourceArchiveSha256='e'*64
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $badArch -Vendor $vendorProof -Toolchain $goProof -Metadata $metadataProof } 'actual architecture source digest mismatch'
$badArch=Copy-Build04ReportFixture $archProof; $badArch.actualVerifiedMetadata.ParentEnvironmentUnchanged=$false
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $badArch -Vendor $vendorProof -Toolchain $goProof -Metadata $metadataProof } 'actual architecture parent isolation failed'
$badArch=Copy-Build04ReportFixture $archProof; $badArch.actualVerifiedMetadata.FailureChildExitCode=0
Assert-Build04Reject { Assert-Build04DependencyEvidence -Profile $verifiedProfile -Architecture $badArch -Vendor $vendorProof -Toolchain $goProof -Metadata $metadataProof } 'actual architecture expected controlled failure absent'
'FIXTURE BUILD-04 PASS: rejects altered output, linker/version, tags, online modules, architecture, source lock, untrusted/missing vendor proof and mismatched toolchain.'

$tempRoot=Resolve-Build01Root -Root ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()))
$labParent=Join-Path $tempRoot ('ggdp build04 '+[guid]::NewGuid().ToString('N'))
Assert-Build04Case (!(Test-Path -LiteralPath $labParent)) 'new isolated lab path'
[void][IO.Directory]::CreateDirectory($labParent)
$workspace=New-Workspace -Root (Join-Path $labParent 'workspace space')
$configPath=Join-Path $workspace 'config/build.json'
$copyLockPath=Join-Path $workspace 'config/upstream-lock.json'
[IO.File]::Copy($trustedLockPath,$copyLockPath,$false)
$sentinel=Join-Path $workspace 'upstream/keep.txt'
[IO.File]::WriteAllText($sentinel,'fixture upstream sentinel')
$outputs=[ordered]@{stock='dist/rclone-stock.exe';core='dist/rclone-lite-core.exe';plus='dist/rclone-lite-plus.exe'}
$suffixes=@{stock='';core='-lite-core';plus='-lite-plus'}
$vectors=[ordered]@{}
$verifiedVendor=$vendorProof.actualVerifiedMetadata
Assert-Build04Case ($verifiedVendor.vendorDigest -ceq 'ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e' -and $verifiedVendor.authenticatedGoModDigest -ceq '524c87dc5a14e9933c48e2aeac64397e15fd2023ef315a19e26190928fbc3e64') 'actual accepted vendor identity'
foreach ($profileName in $outputs.Keys) {
    Write-JsonFile -Path $configPath -Data ([ordered]@{schemaVersion=1;profile=$profileName;tag='v1.76.1';target='windows/amd64';output=$outputs[$profileName]})
    $profile=Read-BuildProfile -Path $configPath -WorkspaceRoot $workspace
    $vector=New-BuildFlags -Profile $profile -WorkspaceRoot $workspace
    $exactOutput=[IO.Path]::GetFullPath((Join-Path $workspace $outputs[$profileName]))
    $exactLd='-s -X github.com/rclone/rclone/fs.Version=v1.76.1'+$suffixes[$profileName]
    [string[]]$expected=@('build','-trimpath','-mod=vendor','-buildmode=exe','-tags','cmount','-ldflags',$exactLd,'-o',$exactOutput,'.')
    Assert-Build04Case ($vector -is [string[]] -and $vector.Count -eq $expected.Count) 'typed argument vector'
    for ($i=0;$i -lt $expected.Count;$i++) {
        Assert-Build04Case ($vector[$i] -ceq $expected[$i]) 'exact argument and position'
    }
    Assert-Build04Case ($vector[9].Contains(' ') -and !(Test-Path -LiteralPath $exactOutput)) 'spaces retained in one output token, no executable created'
    $psi=[Diagnostics.ProcessStartInfo]::new()
    $psi.UseShellExecute=$false
    foreach ($token in $vector) { $psi.ArgumentList.Add($token) }
    Assert-Build04Case ($psi.ArgumentList.Count -eq 11 -and $psi.ArgumentList[7] -ceq $exactLd -and $psi.ArgumentList[9] -ceq $exactOutput) 'exact separate ArgumentList tokens; no shell or process start'
    $again=New-BuildFlags -Profile $profile -WorkspaceRoot $workspace
    Assert-Build04Case ((ConvertTo-Json -InputObject $again -Compress) -ceq (ConvertTo-Json -InputObject $vector -Compress)) 'deterministic repeated vector'
    # Redact temporary path in evidence; token comparison above uses exact path.
    $logged=[string[]]$vector.Clone(); $logged[9]=$profile.Output
    $vectors[$profileName]=$logged
}
for ($i=0;$i -lt 11;$i++) {
    if ($i -in @(7,9)) { continue }
    Assert-Build04Case ($vectors.stock[$i] -ceq $vectors.core[$i] -and $vectors.stock[$i] -ceq $vectors.plus[$i]) 'stock and Lite share every non-version/output flag'
}
# Last workspace profile is Plus. Deliberately mutate fixture only; public
# API must refuse rather than produce token strings with ambiguous state.
$plus=Read-BuildProfile -Path $configPath -WorkspaceRoot $workspace
$bad=Copy-Build04Fixture $plus; $bad.Output='dist/rclone-stock.exe'
Assert-Build04Reject { New-BuildFlags -Profile $bad -WorkspaceRoot $workspace } 'public API refuses profile output override'
$existingOutput=Join-Path $workspace $plus.Output
[IO.File]::WriteAllText($existingOutput,'existing fixture not a binary')
Assert-Build04Reject { New-BuildFlags -Profile $plus -WorkspaceRoot $workspace } 'existing output refused without overwrite'
Assert-Build04Case ([IO.File]::ReadAllText($existingOutput) -ceq 'existing fixture not a binary') 'existing output unchanged'
# Private junction target and unmarked path; never touch user files.
$unowned=Join-Path $labParent 'unowned'
[void][IO.Directory]::CreateDirectory($unowned)
Assert-Build04Reject { New-BuildFlags -Profile $plus -WorkspaceRoot $unowned } 'unowned workspace refused'
$aliasPath=Join-Path $labParent 'alias'
$null=New-Item -ItemType Junction -Path $aliasPath -Target $workspace -ErrorAction Stop
Assert-Build04Reject { New-BuildFlags -Profile $plus -WorkspaceRoot $aliasPath } 'junction workspace refused'
$parentUnchanged=([string]::Equals([Environment]::GetEnvironmentVariable('PATH','Process'),$parentPathBefore,[StringComparison]::Ordinal) -and
    [string]::Equals([Environment]::GetEnvironmentVariable('GOOS','Process'),$parentGoBefore,[StringComparison]::Ordinal) -and
    [string]::Equals([Environment]::GetEnvironmentVariable('GOARCH','Process'),$parentArchBefore,[StringComparison]::Ordinal) -and
    [string]::Equals([Environment]::GetEnvironmentVariable('CGO_ENABLED','Process'),$parentCgoBefore,[StringComparison]::Ordinal))
$sourceUntouched=([IO.File]::ReadAllText($sentinel) -ceq 'fixture upstream sentinel' -and (Get-FileHash -LiteralPath $trustedProfilePath -Algorithm SHA256).Hash -ceq $profileHashBefore -and (Get-FileHash -LiteralPath $trustedLockPath -Algorithm SHA256).Hash -ceq $lockHashBefore)
Assert-Build04Case ($parentUnchanged -and $sourceUntouched) 'parent env, trusted config and upstream untouched'
[pscustomobject]@{Id='BUILD-04';Status='PASS';Tag=$plus.Tag;Target=$plus.Target;SourceArchiveSha256=$plus.SourceArchiveSha256;VendorSha256=$verifiedVendor.vendorDigest;AuthenticatedGoModSha256=$verifiedVendor.authenticatedGoModDigest;PinnedGo=$plus.PinnedGoVersion;VendorPackages=$verifiedVendor.vendorPackages;ArchitectureActualProof=$archProof.actualVerifiedMetadata;ArgVectorsRelativeOutputForEvidence=$vectors;TypedArgumentList=$true;OutputAbsoluteGuardedInActualVector=$true;SameFlagsExceptVersionAndOutput=$true;Deterministic=$true;ExistingOutputPreserved=$true;ParentEnvironmentUnchanged=$parentUnchanged;SourceAndConfigUntouched=$sourceUntouched;GoExecuted=$false;BuildExecuted=$false;RuntimeMountVerified=$false} | ConvertTo-Json -Depth 10 -Compress
'ACTUAL BUILD-04 PASS: exact typed stock/core/plus flags, prior signed source/vendor and Go proof, guarded absolute output, no build/Go/network or global environment mutation.'
# Isolated CI VM disposes the owned disposable fixture; no recursive deletion.
