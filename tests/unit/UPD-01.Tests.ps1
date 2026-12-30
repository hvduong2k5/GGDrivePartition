#requires -Version 7.2
[CmdletBinding()]
param(
    [switch]$Live,
    [string]$ArtifactWorkspaceRoot,
    [string]$ArtifactLabRoot,
    [object[]]$ArtifactProtectedRoots
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'UPD-01 Windows fixtures required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/update.ps1')
if(-not (Get-Command Get-CurrentInstalledVersion -CommandType Function -ErrorAction SilentlyContinue)){throw 'Update facade missing UPD-01.'}
function Assert-Upd01Test([bool]$Condition,[string]$Label){if(-not $Condition){throw ('UPD-01 assertion failed: '+$Label)}}
function Expect-Upd01ParserRefused([object]$Value){
    $denied=$false
    try{$null=ConvertFrom-Upd01VersionLine -VersionLine $Value}catch{$denied=$true}
    Assert-Upd01Test $denied 'invalid version line refused'
}
function Assert-Upd01NoCurrent([object]$Receipt,[string]$ExpectedStatus,[string]$ExpectedStage){
    Assert-Upd01Test ($Receipt.Id -ceq 'UPD-01' -and $Receipt.Status -ceq $ExpectedStatus -and $Receipt.Stage -ceq $ExpectedStage) ('expected '+$ExpectedStatus+'/'+$ExpectedStage+', got '+$Receipt.Status+'/'+$Receipt.Stage)
    Assert-Upd01Test (-not $Receipt.InstalledVersionVerified -and -not $Receipt.Installed -and $null -eq $Receipt.VersionLine -and $null -eq $Receipt.FullVersion -and
        $null -eq $Receipt.UpstreamVersion -and $null -eq $Receipt.CustomSuffix -and $null -eq $Receipt.ArtifactSHA256 -and $null -eq $Receipt.ArtifactBytes) 'no current installed version claimed'
    Assert-Upd01Test ($Receipt.NoUserConfig -and $Receipt.NoRemoteCommand -and $Receipt.NoInstall -and $Receipt.NoBuild -and $Receipt.NoWrites -and
        -not $Receipt.UserMachineInspected -and -not $Receipt.ExecutableExecuted -and -not $Receipt.RuntimeVerified) 'read-only and no user-machine flags'
}
$expected=[ordered]@{stock='';core='-lite-core';plus='-lite-plus'}
foreach($profileName in $expected.Keys){
    $line='rclone v1.76.1'+$expected[$profileName]
    $parsed=ConvertFrom-Upd01VersionLine -VersionLine $line
    Assert-Upd01Test ((Test-Patch11ExactString $parsed.VersionLine $line) -and (Test-Patch11ExactString $parsed.Profile $profileName) -and
        (Test-Patch11ExactString $parsed.UpstreamVersion 'v1.76.1') -and (Test-Patch11ExactString $parsed.CustomSuffix $expected[$profileName]) -and
        (Test-Patch11ExactString $parsed.FullVersion ('v1.76.1'+$expected[$profileName]))) 'exact stable tag/suffix split'
}
$generic=ConvertFrom-Upd01VersionLine -VersionLine 'rclone v2.3.4-lite-core'
Assert-Upd01Test ($generic.UpstreamVersion -ceq 'v2.3.4' -and $generic.CustomSuffix -ceq '-lite-core') 'generic stable version parser, not evidence of installation'
foreach($invalid in @($null,42,'','rclone V1.76.1','rclone v01.76.1','rclone v1.076.1','rclone v1.76.01','rclone v1.76','rclone v1.76.1-beta',
    'rclone v1.76.1-lite','rclone v1.76.1-lite-plus-lite-core','rclone v1.76.1-LITE-CORE','rclone v1.76.1-lite-core+build',
    'rclone v1.76.1 ',('rclone v1.76.1'+[char]0),('rclone v1.76.1'+[char]10),('rclone v1.76.1'+[char]27),
    ('rclone v1.76.1-lite-'+[char]0+'core'),'rclone v1.76.1;command',('rclone v1.'+('1'*90)+'.1'))){Expect-Upd01ParserRefused $invalid}
Write-Host 'UPD-01 fixture PASS: exact parser and malformed/NUL/alias/unknown variants refused; not actual installed evidence.'
$artifactArgs=$PSBoundParameters.ContainsKey('ArtifactWorkspaceRoot') -or $PSBoundParameters.ContainsKey('ArtifactLabRoot') -or $PSBoundParameters.ContainsKey('ArtifactProtectedRoots')
if($Live){
    # Exact separately approved hosted artifact-lab cohort. This test does
    # not provision artifacts or run an EXE. The shared runner validates and
    # retrieves the accepted physical artifacts before invoking this test.
    $approvedContext=[ordered]@{
        GITHUB_ACTIONS='true'
        GITHUB_EVENT_NAME='workflow_dispatch'
        GGDP_RUNNER_ENVIRONMENT='github-hosted'
        GITHUB_REF='refs/heads/main'
        GITHUB_REPOSITORY='hvduong2k5/GGDrivePartition'
        GITHUB_WORKFLOW_REF='hvduong2k5/GGDrivePartition/.github/workflows/build08-artifact-lab.yml@refs/heads/main'
        GGDP_ARTIFACT_APPROVED='true'
        GGDP_ARTIFACT_TASK='099-174-210'
    }
    foreach($key in $approvedContext.Keys){
        if(-not (Test-Patch11ExactString -Actual ([Environment]::GetEnvironmentVariable($key)) -Expected $approvedContext[$key])){throw 'Unapproved shared artifact lab context.'}
    }
    if($env:GGDP_ARTIFACT_BRANCH -cnotmatch '\Abatch/[0-9]{8}-099-174-210\z' -or
        $env:GGDP_ARTIFACT_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or $env:GITHUB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]{0,19}\z' -or -not $artifactArgs -or
        [string]::IsNullOrEmpty($ArtifactWorkspaceRoot) -or [string]::IsNullOrEmpty($ArtifactLabRoot) -or $null -eq $ArtifactProtectedRoots -or
        $ArtifactProtectedRoots.Count -eq 0){throw 'Incomplete approved shared artifact lab identity or scope.'}
    if(-not [string]::IsNullOrEmpty([Environment]::GetEnvironmentVariable('GGDP_ARTIFACT_READ_TOKEN'))){throw 'Retrieval token must be removed before version test.'}
    $gitApp=Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $reviewedHead=@(& $gitApp.Source -C $repo rev-parse HEAD)
    if($LASTEXITCODE -ne 0 -or $reviewedHead.Count -ne 1 -or
        -not (Test-Patch11ExactString -Actual $reviewedHead[0] -Expected $env:GGDP_ARTIFACT_SHA)){throw 'Reviewed artifact task HEAD differs.'}
    $reviewedSymbolic=@(& $gitApp.Source -C $repo symbolic-ref --quiet --short HEAD)
    if($LASTEXITCODE -ne 0 -or $reviewedSymbolic.Count -ne 1 -or
        -not (Test-Patch11ExactString -Actual $reviewedSymbolic[0] -Expected $env:GGDP_ARTIFACT_BRANCH)){throw 'Reviewed artifact task branch differs.'}
}elseif($artifactArgs){
    throw 'Actual artifact inputs require explicit approved -Live group.'
}
$owned=$Live -or ($env:GITHUB_REF_NAME -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_REF_NAME -cmatch '-210(?:-|$)')
if(-not $owned){Write-Host 'UPD-01 owning actual evidence not requested; parser fixtures complete.';exit 0}
# Real accepted tracked source/test/report bytes and their actual historical
# version observations. This is not a fresh execution or a user PC scan.
$catalog=Get-Upd01AcceptedVersionCatalog
Assert-Upd01Test ($catalog.Count -eq 3) 'three exact actual historical profiles'
foreach($profileName in $expected.Keys){
    $rows=@($catalog|Where-Object {Test-Patch11ExactString $_.Profile $profileName})
    Assert-Upd01Test ($rows.Count -eq 1 -and $rows[0].HistoricalVersionOnly -and (Test-Patch11ExactString $rows[0].UpstreamVersion 'v1.76.1') -and
        (Test-Patch11ExactString $rows[0].CustomSuffix $expected[$profileName]) -and $rows[0].ArtifactSHA256 -cmatch '\A[0-9a-f]{64}\z' -and
        $rows[0].ArtifactBytes -gt 0 -and $rows[0].VersionRun -ceq 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52813905748') 'actual historical version receipt tied to exact accepted EXE hash'
}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-UPD01-'+[guid]::NewGuid().ToString('N')))).FullName
$guard=$null
try{
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=Join-Path $protected 'untouched.txt'
    [IO.File]::WriteAllText($sentinel,'private test sentinel',[Text.UTF8Encoding]::new($false))
    $protectedBytes=[IO.File]::ReadAllBytes($sentinel)
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    $inputs=@{Profile='plus';WorkspaceRoot=$workspace;LabRoot=$fixtureLab;ProtectedRoots=@($protected)}
    $absent=Get-CurrentInstalledVersion @inputs
    Assert-Upd01NoCurrent $absent 'SKIP' 'absent'
    Assert-Upd01Test (-not $absent.ExecutablePresent -and -not $absent.ManifestPresent -and -not $absent.ManifestVerified -and
        $absent.HistoricalVersionLine -ceq 'rclone v1.76.1-lite-plus') 'absent executable and manifest; prior version not current'
    $manifestPath=Join-Path $workspace 'dist/BUILD-MANIFEST.json'
    $manifestEvidence=Read-Upd01PinnedFile -RelativePath 'dist/BUILD-MANIFEST.json'
    $guard=[IO.File]::Open($manifestPath,'CreateNew','Write','None')
    try{
        $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($manifestEvidence.Text)
        $guard.Write($bytes,0,$bytes.Length)
    }finally{$guard.Dispose();$guard=$null}
    $manifestOnly=Get-CurrentInstalledVersion @inputs
    Assert-Upd01NoCurrent $manifestOnly 'SKIP' 'absent'
    Assert-Upd01Test ($manifestOnly.ManifestPresent -and $manifestOnly.ManifestVerified -and -not $manifestOnly.ExecutablePresent -and
        $manifestOnly.ManifestVersionLine -ceq 'rclone v1.76.1-lite-plus') 'actual canonical manifest only not a current EXE'
    $plus=@($catalog|Where-Object {Test-Patch11ExactString $_.Profile 'plus'})[0]
    $exe=Join-Path $workspace 'dist/rclone-lite-plus.exe'
    $fixtureBytes=[Text.UTF8Encoding]::new($false).GetBytes('synthetic test bytes; never execute')
    [IO.File]::WriteAllBytes($exe,$fixtureBytes)
    $wrongSize=Get-CurrentInstalledVersion @inputs
    Assert-Upd01NoCurrent $wrongSize 'BLOCKED' 'executable-hash'
    Assert-Upd01Test ($wrongSize.ExecutablePresent -and $wrongSize.ManifestVerified) 'present wrong size refuses despite actual manifest'
    # Same length as actual accepted Plus EXE, deliberately unrelated bytes.
    $guard=[IO.File]::Open($exe,'Open','Write','None')
    try{$guard.SetLength($plus.ArtifactBytes)}finally{$guard.Dispose();$guard=$null}
    $before=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    Assert-Upd01Test (-not (Test-Patch11ExactString $before $plus.ArtifactSHA256)) 'synthetic equal-length fixture distinct from actual EXE'
    $wrongHash=Get-CurrentInstalledVersion @inputs
    Assert-Upd01NoCurrent $wrongHash 'BLOCKED' 'executable-hash'
    Assert-Upd01Test ($wrongHash.ExecutablePresent -and $wrongHash.ManifestVerified -and
        (Test-Patch11ExactString $before (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant())) 'wrong hash refuses without byte changes or execution'
    $outside=Get-CurrentInstalledVersion @inputs -Path $sentinel
    Assert-Upd01NoCurrent $outside 'BLOCKED' 'input'
    $nulAlias=Get-CurrentInstalledVersion @inputs -Path ($exe+[char]0)
    Assert-Upd01NoCurrent $nulAlias 'BLOCKED' 'input'
    $caseAlias=Get-CurrentInstalledVersion @inputs -Path $exe.Replace('rclone-lite-plus.exe','RCLONE-LITE-PLUS.EXE')
    Assert-Upd01NoCurrent $caseAlias 'BLOCKED' 'input'
    [IO.File]::WriteAllText($manifestPath,'{"schemaVersion":1,"version":"rclone v999.0.0"}',[Text.UTF8Encoding]::new($false))
    $forgedManifest=Get-CurrentInstalledVersion @inputs
    Assert-Upd01NoCurrent $forgedManifest 'BLOCKED' 'manifest'
    Assert-Upd01Test ($forgedManifest.ManifestPresent -and -not $forgedManifest.ManifestVerified) 'untrusted manifest cannot assert version'
    Assert-Upd01Test ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($sentinel))) -ceq
        [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($protectedBytes))) 'private protected sentinel untouched'
    # An independently supplied approved artifact workspace may exercise
    # actual same-handle detection of the accepted binaries. No provisioning,
    # downloading, installation or execution occurs in this script.
    $verifiedActual=[Collections.Generic.List[object]]::new()
    if($Live){
        if([string]::IsNullOrEmpty($ArtifactWorkspaceRoot) -or [string]::IsNullOrEmpty($ArtifactLabRoot) -or $null -eq $ArtifactProtectedRoots -or $ArtifactProtectedRoots.Count -eq 0){throw 'Incomplete explicit private artifact lab scope.'}
        foreach($profileName in $expected.Keys){
            $receipt=Get-CurrentInstalledVersion -Profile $profileName -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $ArtifactLabRoot -ProtectedRoots $ArtifactProtectedRoots
            $catalogRow=@($catalog|Where-Object {Test-Patch11ExactString $_.Profile $profileName})[0]
            Assert-Upd01Test ($receipt.Status -ceq 'PASS' -and $receipt.InstalledVersionVerified -and $receipt.ExecutablePresent -and -not $receipt.ExecutableExecuted -and
                (Test-Patch11ExactString $receipt.ArtifactSHA256 $catalogRow.ArtifactSHA256) -and $receipt.ArtifactBytes -eq $catalogRow.ArtifactBytes -and
                (Test-Patch11ExactString $receipt.UpstreamVersion $catalogRow.UpstreamVersion) -and (Test-Patch11ExactString $receipt.CustomSuffix $catalogRow.CustomSuffix)) 'explicit private actual EXE hash identification'
            $verifiedActual.Add($receipt)
        }
    }
    $evidence=[ordered]@{Id='UPD-01';Status='PASS';EvidenceMode=if($Live){'ApprovedRetainedArtifactLab'}else{'HistoricalAndNegativeFixturesOnly'};
        ArtifactTask=if($Live){$env:GGDP_ARTIFACT_TASK}else{$null};ReviewedHead=if($Live){$env:GGDP_ARTIFACT_SHA}else{$null};
        ReviewedBranch=if($Live){$env:GGDP_ARTIFACT_BRANCH}else{$null};ManualRunId=if($Live){$env:GITHUB_RUN_ID}else{$null};
        DispatchHead=if($Live){$env:GITHUB_SHA}else{$null};HistoricalProfiles=@($catalog);AbsentExecutable=$absent;
        ManifestOnly=$manifestOnly;WrongSizeRefused=$true;EqualLengthWrongHashRefused=$true;OutOfScopeAndAliasRefused=$true;ForgedManifestRefused=$true;ProtectedSentinelUnchanged=$true;
        ActualAcceptedEXEHashIdentified=($verifiedActual.Count -eq 3);ActualAcceptedEXEReceipts=$verifiedActual.ToArray();NoArtifactProvisioning=$true;
        NoExecutableRun=$true;NoUserMachineInspection=$true;NoRealInstall=$true;NoBuild=$true;NoRemoteCommand=$true;RuntimeVerified=$false}
    Write-Host ('UPD-01 ACTUAL RESULT '+(ConvertTo-Json -InputObject $evidence -Depth 14 -Compress))
}finally{
    if($null -ne $guard){$guard.Dispose()}
    if([IO.Directory]::Exists($base) -and [IO.Path]::GetFileName($base) -cmatch '\AGGDP-UPD01-[0-9a-f]{32}\z'){[IO.Directory]::Delete($base,$true)}
}
