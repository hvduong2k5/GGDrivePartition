#requires -Version 7.2
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
foreach ($commandName in @('Build-LitePlus','Build-LiteCore','Test-Build06ApprovedLab','Invoke-Build06Lite','Assert-Build07PlusManifest','Read-Build07PlusPreflight','Assert-Build07PlusReceipt')) {
    if (-not (Get-Command -Name $commandName -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted Lite build facade missing $commandName." }
}
function Assert-Build07Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "BUILD-07 fixture failed: $Label" } }
function Expect-Build07Refusal([scriptblock]$Action,[string]$Label) {
    $failed=$false
    try { $null=& $Action } catch {$failed=$true}
    Assert-Build07Case $failed $Label
}
function Copy-FixtureObject([object]$Object) { ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $Object -Depth 40) -Depth 40 }
if (-not $IsWindows) { throw 'BLOCKED: Windows fixed-local fixture environment required.' }

# Never spoof the manual workflow approval or compile in this unit test.
$plusApproved=Test-Build06ApprovedLab -ProfileName plus
$coreApproved=Test-Build06ApprovedLab -ProfileName core
Assert-Build07Case (-not ($plusApproved -and $coreApproved)) 'Core and Plus approvals cannot both be active'
if (-not $plusApproved) {
    $blocked=Build-LitePlus -Source 'not-approved' -WorkspaceRoot 'not-approved' -LabRoot 'not-approved' -ProtectedRoots @('not-approved') -GoArchivePath 'not-approved' -GoRoot 'not-approved' -VerifiedExtraction ([pscustomobject]@{Status='BLOCKED'})
    Assert-Build07Case ($blocked.Id -ceq 'BUILD-07' -and $blocked.Profile -ceq 'plus' -and $blocked.Status -ceq 'BLOCKED' -and
        $blocked.Stage -ceq 'approval' -and -not $blocked.BuildAttempted -and -not $blocked.BuildExecuted -and -not $blocked.PlusWrapperValidated) 'ordinary/mismatched manual workflow cannot execute Plus build'
}
$parentPath=[Environment]::GetEnvironmentVariable('PATH','Process')
$parentGo=[Environment]::GetEnvironmentVariable('GOOS','Process')
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-build07-fixture-'+[guid]::NewGuid().ToString('N')))).FullName
try {
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt';[IO.File]::WriteAllText($sentinel,'unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $saved=Save-UpstreamLockFile -WorkspaceRoot $workspace
    Assert-Build07Case ($saved.Status -ceq 'PASS') 'accepted immutable lock fixture'
    $tag=$saved.Lock['tag']
    $configPath=Join-Path $workspace 'config/build.json'
    Write-JsonFile -Path $configPath -Data ([ordered]@{schemaVersion=1;profile='plus';tag=$tag;target='windows/amd64';output='dist/rclone-lite-plus.exe'})
    $preflight=Read-Build07PlusPreflight -WorkspaceRoot $workspace
    $plusManifest=$preflight.Manifest
    $expected=$preflight.PatchPlan
    Assert-Build07Case ($preflight.Profile.Profile -ceq 'plus' -and $preflight.Profile.VersionSuffix -ceq '-lite-plus' -and
        $preflight.Vector -is [string[]] -and $preflight.Vector[9] -ceq ([IO.Path]::Combine($workspace,'dist','rclone-lite-plus.exe')) -and
        $expected.SelectedBackends -eq 4 -and $expected.SelectedCommands -eq 29 -and $expected.RegistryChecks[0].ImportCount -eq 4 -and $expected.RegistryChecks[1].ImportCount -eq 30 -and
        $expected.RemovedLines -eq 114 -and $expected.AddedLines -eq 0 -and $expected.DiffSHA256 -cmatch '\A[0-9a-f]{64}\z') 'reviewed exact Plus manifest, import counts, independent patch/vector'
    $core=Read-ModuleManifest -Path (Join-Path $repo 'config/modules-core.json')
    Expect-Build07Refusal {Assert-Build07PlusManifest -Manifest $core} 'Core manifest refused'
    foreach ($variant in @('missing crypt','missing union','missing cryptcheck','missing dedupe','missing cmount','extra sync','duplicate','case alias','NUL identifier','NUL profile')) {
        $bad=Copy-FixtureObject -Object $plusManifest
        switch ($variant) {
            'missing crypt' {$bad.backends=@($bad.backends | Where-Object {$_ -cne 'crypt'})}
            'missing union' {$bad.backends=@($bad.backends | Where-Object {$_ -cne 'union'})}
            'missing cryptcheck' {$bad.commands=@($bad.commands | Where-Object {$_ -cne 'cryptcheck'})}
            'missing dedupe' {$bad.commands=@($bad.commands | Where-Object {$_ -cne 'dedupe'})}
            'missing cmount' {$bad.commands=@($bad.commands | Where-Object {$_ -cne 'cmount'})}
            'extra sync' {$bad.commands+=@('sync')}
            'duplicate' {$bad.backends[0]=$bad.backends[1]}
            'case alias' {$bad.backends[0]='Crypt'}
            'NUL identifier' {$bad.commands[0]=[string]::Concat($bad.commands[0],[string][char]0)}
            'NUL profile' {$bad.profile=[string]::Concat('plus',[string][char]0)}
        }
        Expect-Build07Refusal {Assert-Build07PlusManifest -Manifest $bad} "invalid Plus selector $variant"
    }
    foreach ($variant in @('Core profile','Core suffix','Core manifest','Core output','Core version','caller flag','wrong tags','module download','shell string','NUL output')) {
        $badNormalized=Copy-FixtureObject -Object $preflight.Profile
        [string[]]$badVector=$preflight.Vector.Clone()
        switch ($variant) {
            'Core profile' {$badNormalized.Profile='core'}
            'Core suffix' {$badNormalized.VersionSuffix='-lite-core'}
            'Core manifest' {$badNormalized.ModuleManifest='config/modules-core.json'}
            'Core output' {$badVector[9]=[IO.Path]::Combine($workspace,'dist','rclone-lite-core.exe')}
            'Core version' {$badVector[7]='-s -X github.com/rclone/rclone/fs.Version=v1.76.1-lite-core'}
            'caller flag' {$badVector[1]='-toolexec=bad'}
            'wrong tags' {$badVector[5]='unknown'}
            'module download' {$badVector[2]='-mod=mod'}
            'NUL output' {$badVector[9]=[string]::Concat($badVector[9],[string][char]0)}
        }
        if ($variant -ceq 'shell string') {
            Expect-Build07Refusal {Assert-Build07PlusVector -Normalized $badNormalized -Vector ($badVector -join ' ') -ExpectedOutput $preflight.ExpectedOutput} 'shell-joined vector refused'
        } else {
            Expect-Build07Refusal {Assert-Build07PlusVector -Normalized $badNormalized -Vector $badVector -ExpectedOutput $preflight.ExpectedOutput} "invalid Plus vector $variant"
        }
    }
    # Valid-looking synthetic metadata is used only for denial tests. No
    # output executable is created, run, or represented as an actual build.
    $registryRows=@(foreach ($entry in $expected.RegistryChecks) {
        [pscustomobject]@{RelativePath=$entry.RelativePath;BeforeSHA256=$entry.BeforeSHA256;AfterSHA256=$entry.AfterSHA256;ImportCount=$entry.ImportCount
            SelectedCount=$entry.SelectedCount;ByteIdentical=$true;AstUnchanged=$true}
    })
    $receiptVector=[string[]]$preflight.Vector.Clone();$receiptVector[9]='dist/rclone-lite-plus.exe'
    $tree=[pscustomobject]@{Sha256=('d'*64);Files=2;Directories=2;Bytes=100}
    $synthetic=[pscustomobject]@{Id='BUILD-07';Status='PASS';Stage='complete';Profile='plus';Reason=$null;BuildAttempted=$true;BuildExecuted=$true;BuildExitCode=0;VersionExitCode=0
        Version='rclone v1.76.1-lite-plus';Target='windows/amd64';SourceSha256='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2'
        VendorSha256='ced1d4ebbdd66e402fb1fa14c1b7f27f04b0c24d0dcdc494fb64812c8274fe9e';GoVersion='1.27.5';GoExeSha256='cd2b16395b939317e74e2237612ebd7a95cca6d423427f71905fb26341cdb109';GoZipSha256='d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847'
        SelectedBackends=[string[]]$plusManifest.backends;SelectedCommands=[string[]]$plusManifest.commands;RegistryChecks=$registryRows;ProfileSourceScopeVerified=$true;ProtectedCount=11;OriginalUnchanged=$true
        PatchProof=[pscustomobject]@{Mode='FreshPlusIndependentSignedScope';ManifestSHA256=$preflight.ManifestSha256;DiffSHA256=$expected.DiffSHA256;ChangedPaths=$expected.ChangedPaths
            WorkContentHash=('a'*64);WorkMetadataHash=('b'*64);OriginalUnchanged=$true;OnlyRegistryChanges=$true;FreshFormatterCount=2}
        ArgVector=$receiptVector;ChildSettings=[ordered]@{GOOS='windows';GOARCH='amd64';CGO_ENABLED='0';GOTOOLCHAIN='local';GOPROXY='off';GOSUMDB='off';GOVCS='*:off'}
        Artifact=$preflight.ExpectedOutput;ArtifactSha256=('c'*64);ArtifactBytes=2048;Format='PE32+';Machine='amd64';SourceTreeBefore=$tree;SourceTreeAfter=$tree
        ArchivesUnchanged=$true;NoUserConfig=$true;ModuleDownloadDisabled=$true;RuntimeVerified=$false;RequiredModules=270;VendorModules=270;VendorPackages=1187
        VendorExtraction=[pscustomobject]@{Files=8611;Directories=1633;Bytes=85824103};PriorRepeatability=[pscustomobject]@{TestedHead=('a'*40);RunUrl='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/1';ArtifactRelativePath='patches/v1.76.1-core.patch'
            ArtifactSHA256='97e1d36b71503e9de604d072ef73c6cb27ff9cb3b93c83b218180e747cca01aa';ArtifactBytes=7066;ArtifactGitBlob=('b'*40);HistoricalProfile='core'}}
    # Deterministic regression: faithfully include the successful shared
    # Lite metadata shape, including additive fields and its ordered
    # seven-entry child environment map. The metadata-only helper must pass;
    # the full artifact validator must still fail because no EXE exists.
    $synthetic | Add-Member -NotePropertyName Tag -NotePropertyValue 'v1.76.1'
    $synthetic | Add-Member -NotePropertyName Commit -NotePropertyValue '90b51bb9bccc1df9ab0edb9524b30345315ab00b'
    $synthetic | Add-Member -NotePropertyName SourceSigner -NotePropertyValue 'FBF737ECE9F8AB18604BD2AC93935E02FF3B54FA'
    $synthetic | Add-Member -NotePropertyName VendorSigner -NotePropertyValue 'FBF737ECE9F8AB18604BD2AC93935E02FF3B54FA'
    $synthetic | Add-Member -NotePropertyName GoModSha256 -NotePropertyValue ('a'*64)
    $synthetic | Add-Member -NotePropertyName PriorStock -NotePropertyValue ([pscustomobject]@{ArtifactBytes=84347392})
    $protectedFixture=@(foreach ($pin in @(Get-Patch12ProtectedPins)) {[pscustomobject]@{RelativePath=$pin.RelativePath;OfficialGitBlobSHA1=$pin.GitBlobSHA1;OriginalSHA256=('a'*64);WorkSHA256=('a'*64);Bytes=1;Unchanged=$true}})
    $synthetic | Add-Member -NotePropertyName ProtectedChecks -NotePropertyValue $protectedFixture
    foreach ($fieldName in @('ArgVectorChecked','ArgVectorExecuted','ChildSettingsObserved','PrivateRegistryPatchOnly')) {
        $synthetic | Add-Member -NotePropertyName $fieldName -NotePropertyValue $true
    }
    $synthetic | Add-Member -NotePropertyName SizeDeltaVsStockBytes -NotePropertyValue 84345344
    $synthetic | Add-Member -NotePropertyName OriginalBefore -NotePropertyValue $tree
    $synthetic | Add-Member -NotePropertyName OriginalAfter -NotePropertyValue $tree
    $synthetic | Add-Member -NotePropertyName StdoutBytes -NotePropertyValue 0
    $synthetic | Add-Member -NotePropertyName StderrBytes -NotePropertyValue 0
    $synthetic | Add-Member -NotePropertyName BuildElapsedMilliseconds -NotePropertyValue 1
    $synthetic | Add-Member -NotePropertyName LogPath -NotePropertyValue ([IO.Path]::Combine($workspace,'reports','build','BUILD-07.native.json'))
    $null=Assert-Build07PlusReceiptMetadata -Actual $synthetic -Preflight $preflight
    Assert-Build07Case (-not [IO.File]::Exists($preflight.ExpectedOutput)) 'complete shared metadata fixture is not actual compile or artifact proof'
    Expect-Build07Refusal {Assert-Build07PlusReceipt -Actual $synthetic -Preflight $preflight -WorkspaceRoot $workspace} 'positive metadata alone cannot prove artifact'
    Write-Output 'BUILD-07 SHARED RECEIPT METADATA FIXTURE PASS: exact seven child keys including CGO_ENABLED; no executable present, no actual build proof.'
    # Exact child-key set (including underscore), and type/value validation.
    $null=Assert-Build07ExactChildSettings -Settings $synthetic.ChildSettings
    foreach ($variant in @('extra','missing','alias','duplicate alias','NUL alias','numeric conversion','wrong value')) {
        $environment=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        foreach ($fieldName in $synthetic.ChildSettings.Keys) {$environment.Add($fieldName,$synthetic.ChildSettings[$fieldName])}
        switch ($variant) {
            'extra' {$environment.Add('UNREVIEWED_KEY','off')}
            'missing' {$null=$environment.Remove('CGO_ENABLED')}
            'alias' {$null=$environment.Remove('CGO_ENABLED');$environment.Add('cgo_enabled','0')}
            'duplicate alias' {$environment.Add('cgo_enabled','0')}
            'NUL alias' {$null=$environment.Remove('CGO_ENABLED');$environment.Add([string]::Concat('CGO_ENABLED',[string][char]0),'0')}
            'numeric conversion' {$environment['CGO_ENABLED']=0}
            'wrong value' {$environment['CGO_ENABLED']='1'}
        }
        $denial=$null
        try {$null=Assert-Build07ExactChildSettings -Settings $environment} catch {$denial=$_.Exception.Message}
        Assert-Build07Case ($denial -cmatch '\ABUILD07_RECEIPT:child-environment:(?:KeyCount|CGO_ENABLED)\z') "exact environment $variant refused with safe field diagnostic"
    }
    Write-Output 'BUILD-07 CHILD ENVIRONMENT FIXTURES PASS: exact legitimate CGO_ENABLED accepted; malformed extra/missing/case/duplicate/NUL/conversion/value refused.'
    foreach ($variant in @('Core receipt','Core patch','missing Plus backend','Core registry count','wrong patch digest','missing formatter','unverified scope','wrong vendor','wrong Go','wrong Go ZIP','wrong repeatability','module fetch','wrong artifact','build fail','version fail','runtime false claim','no artifact')) {
        $bad=Copy-FixtureObject -Object $synthetic
        # JSON clones arrays into object[]; explicitly restore reviewed
        # typed vector to avoid accidentally testing only vector type.
        $bad.ArgVector=[string[]]$bad.ArgVector
        switch ($variant) {
            'Core receipt' {$bad.Profile='core';$bad.Id='BUILD-06'}
            'Core patch' {$bad.PatchProof.Mode='FreshCorePATCH12'}
            'missing Plus backend' {$bad.SelectedBackends=@('drive','local')}
            'Core registry count' {$bad.RegistryChecks[0].ImportCount=2;$bad.RegistryChecks[0].SelectedCount=2}
            'wrong patch digest' {$bad.PatchProof.DiffSHA256='f'*64}
            'missing formatter' {$bad.PatchProof.FreshFormatterCount=1}
            'unverified scope' {$bad.ProfileSourceScopeVerified=$false}
            'wrong vendor' {$bad.VendorSha256='f'*64}
            'wrong Go' {$bad.GoVersion='1.26.0'}
            'wrong Go ZIP' {$bad.GoZipSha256='f'*64}
            'wrong repeatability' {$bad.PriorRepeatability.HistoricalProfile='plus'}
            'module fetch' {$bad.ChildSettings.GOPROXY='direct';$bad.ModuleDownloadDisabled=$false}
            'wrong artifact' {$bad.Artifact=[IO.Path]::Combine($workspace,'dist','rclone-lite-core.exe')}
            'build fail' {$bad.BuildExitCode=1}
            'version fail' {$bad.VersionExitCode=1}
            'runtime false claim' {$bad.RuntimeVerified=$true}
        }
        Expect-Build07Refusal {Assert-Build07PlusReceipt -Actual $bad -Preflight $preflight -WorkspaceRoot $workspace} "invalid Plus actual receipt $variant"
    }
    Assert-Build07Case (-not [IO.File]::Exists($preflight.ExpectedOutput) -and [IO.File]::ReadAllText($sentinel) -ceq 'unchanged' -and
        [string]::Equals([Environment]::GetEnvironmentVariable('PATH','Process'),$parentPath,[StringComparison]::Ordinal) -and
        [string]::Equals([Environment]::GetEnvironmentVariable('GOOS','Process'),$parentGo,[StringComparison]::Ordinal)) 'no compile/output, protected fixture/environment unchanged'
    Write-Output 'FIXTURE BUILD-07 PASS: Plus-only wrapper gate, exact four backends/29 command modules (30 imports), independent canonical patch/vector, Core/invalid selectors/flags/receipt/source/toolchain/output refused; no compile or runtime.'
} finally { [IO.Directory]::Delete($base,$true) }
Write-Output 'LIVE SKIP BUILD-07: actual Plus compile requires exact approved manual BUILD06 shared Lite lab workflow; ordinary fixture PASS does not satisfy acceptance.'
