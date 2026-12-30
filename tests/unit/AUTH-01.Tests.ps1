#requires -Version 7.2
[CmdletBinding()]
param(
    [switch]$Live,
    [string]$ArtifactWorkspaceRoot,
    [string]$LabRoot,
    [object[]]$ProtectedRoots
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
foreach ($name in @('Get-ConfigLocation','Resolve-Auth01ExplicitPlan','Test-ExecutableExists','Open-Build14ArtifactGuard')) {
    if (-not (Get-Command -Name $name -CommandType Function -ErrorAction SilentlyContinue)) { throw "Mount/accepted build facade missing $name." }
}
function Assert-ConfigCase([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "AUTH-01 fixture failed: $Label" } }
function Expect-ConfigRefused([scriptblock]$Action,[string]$Label) {
    $failed=$false;try { $null=& $Action } catch { $failed=$true }
    Assert-ConfigCase $failed $Label
}
if (-not $IsWindows) { throw 'BLOCKED: Windows fixed local private config fixture required.' }
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-auth01-'+[guid]::NewGuid().ToString('N')))).FullName
$oldEnv=[Environment]::GetEnvironmentVariable('RCLONE_CONFIG','Process')
$junction=$null;$hardLink=$null
try {
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected-fixture')).FullName
    $outside=[IO.Path]::Combine($protected,'synthetic-protected.conf')
    [IO.File]::WriteAllText($outside,'protected synthetic sentinel')
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    $privateDir=[IO.Path]::Combine($workspace,'config')
    $default=[IO.Path]::Combine($privateDir,'rclone.conf')
    $explicit=[IO.Path]::Combine($privateDir,'explicit config.conf')
    $privateEnv=[IO.Path]::Combine($privateDir,'environment.conf')
    $planArgs=@{WorkspaceRoot=$workspace;LabRoot=$fixtureLab;ProtectedRoots=@($protected)}
    # Ambient config is untrusted and deliberately never used. Only fixture
    # environment path is set. Restore prior value without logging it.
    [Environment]::SetEnvironmentVariable('RCLONE_CONFIG',$outside,'Process')
    $plan=Resolve-Auth01ExplicitPlan @planArgs
    Assert-ConfigCase ($plan.Selection -ceq 'lab-default' -and $plan.ConfigPath -ceq $default -and -not $plan.Exists -and
        $plan.ArgVector.Count -eq 2 -and $plan.ArgVector[0] -ceq '--config' -and $plan.ArgVector[1] -ceq $default -and
        $plan.ExplicitConfigFlag -and -not $plan.AmbientConfigRead -and -not $plan.ConfigContentRead -and -not $plan.ConfigWritten -and
        -not [IO.File]::Exists($default)) 'safe default ignores ambient and does not create config'
    $plan=Resolve-Auth01ExplicitPlan @planArgs -EnvironmentConfigPath $privateEnv
    Assert-ConfigCase ($plan.Selection -ceq 'private-environment' -and $plan.ConfigPath -ceq $privateEnv -and
        $plan.ArgVector[1] -ceq $privateEnv -and -not $plan.Exists) 'caller-supplied private environment default is explicit flag'
    $plan=Resolve-Auth01ExplicitPlan @planArgs -ConfigPath $explicit -EnvironmentConfigPath $privateEnv
    Assert-ConfigCase ($plan.Selection -ceq 'explicit-flag' -and $plan.ConfigPath -ceq $explicit -and $plan.ArgVector.Count -eq 2 -and
        $plan.ArgVector[1] -ceq $explicit) 'explicit config takes precedence; spaces remain one argument'
    $plan=Resolve-Auth01ExplicitPlan @planArgs -ConfigPath $explicit -EnvironmentConfigPath '\\example.invalid\share\not-probed.conf'
    Assert-ConfigCase ($plan.ConfigPath -ceq $explicit -and $plan.Selection -ceq 'explicit-flag') 'unselected hostile environment value never inspected'
    [IO.File]::WriteAllText($explicit,'synthetic fixture content; never returned by AUTH-01')
    $beforeHash=Get-Sha256 -Path $explicit
    $plan=Resolve-Auth01ExplicitPlan @planArgs -ConfigPath $explicit
    Assert-ConfigCase ($plan.Exists -and $plan.ConfigPath -ceq $explicit -and -not $plan.ConfigContentRead -and -not $plan.ConfigWritten -and
        (Get-Sha256 -Path $explicit) -ceq $beforeHash -and -not ($plan.PSObject.Properties.Name -contains 'Content')) 'existing private config checked by identity only; content unchanged'
    foreach ($invalid in @($null,'',' ','rclone.conf','--config=C:\unapproved.conf','NUL',($explicit+':ads'),($workspace+'\config\..\config\rclone.conf'),
        ($privateDir+'\CON.conf'),($privateDir+'\bad .conf'),($privateDir+'\subdir\rclone.conf'),
        ($privateDir+'\EXPLICIT CONFIG.conf'),$outside,'\\example.invalid\share\bad.conf',
        [string]::Concat($explicit,[string][char]0),12)) {
        Expect-ConfigRefused {Resolve-Auth01ConfigPath -WorkspaceRoot $workspace -Value $invalid} 'invalid selected path rejected without fallback'
    }
    Expect-ConfigRefused {Resolve-Auth01ExplicitPlan @planArgs -EnvironmentConfigPath $outside} 'private environment outside scope denied'
    Expect-ConfigRefused {Resolve-Auth01ExplicitPlan @planArgs -ConfigPath '' -EnvironmentConfigPath $privateEnv} 'malformed explicit value does not fall back'
    $junction=[IO.Path]::Combine($privateDir,'linked.conf')
    $null=New-Item -ItemType Junction -Path $junction -Target $protected -ErrorAction Stop
    Expect-ConfigRefused {Resolve-Auth01ConfigPath -WorkspaceRoot $workspace -Value $junction} 'junction config denied'
    [IO.Directory]::Delete($junction);$junction=$null
    $hardLink=[IO.Path]::Combine($privateDir,'hardlink.conf')
    $null=New-Item -ItemType HardLink -Path $hardLink -Target $outside -ErrorAction Stop
    Expect-ConfigRefused {Resolve-Auth01ConfigPath -WorkspaceRoot $workspace -Value $hardLink} 'hardlinked config denied before content'
    [IO.File]::Delete($hardLink);$hardLink=$null
    $notActual=[IO.Path]::Combine($workspace,'dist','rclone-stock.exe')
    [IO.File]::WriteAllText($notActual,'synthetic not an executable')
    $denied=Get-ConfigLocation -Path $notActual @planArgs -ConfigPath $explicit -TimeoutSeconds 5
    Assert-ConfigCase ($denied.Status -ne 'PASS' -and -not $denied.ExecutableVerified -and $null -eq $denied.ConfigPath -and $denied.ArgVector.Count -eq 0) 'public command cannot use synthetic EXE'
    $denied=Get-ConfigLocation -Path ($outside) @planArgs -ConfigPath $default -TimeoutSeconds 5
    Assert-ConfigCase ($denied.Status -ne 'PASS' -and $null -eq $denied.ConfigPath -and $denied.NoExecutableRun) 'outside executable refused'
    Assert-ConfigCase ([IO.File]::ReadAllText($outside) -ceq 'protected synthetic sentinel') 'protected fixture unchanged'
    Write-Output 'FIXTURE AUTH-01 PASS: private default, explicit flag > caller private environment, typed paths with spaces, existing file identity only, malicious path/case/alias/link and synthetic EXE refused; no real EXE execution/config contents/remote/auth.'
} finally {
    [Environment]::SetEnvironmentVariable('RCLONE_CONFIG',$oldEnv,'Process')
    if ($null -ne $junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    if ($null -ne $hardLink -and [IO.File]::Exists($hardLink)) { [IO.File]::Delete($hardLink) }
    [IO.Directory]::Delete($base,$true)
}

if ($Live) {
    # Exact reviewed grouped task only; the shared BUILD08 artifact runtime
    # verifies all three task tokens, exact branch/head, clears token and
    # materializes the reviewed inputs. No execution is added here.
    if (-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
        $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_ARTIFACT_APPROVED -cne 'true' -or
        -not (Test-Auth01ExactString -Actual $env:GGDP_ARTIFACT_TASK -Expected '099-174-210') -or
        $env:GGDP_ARTIFACT_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
        $env:GGDP_ARTIFACT_BRANCH -cnotmatch '-099(?:-|\z)' -or
        $env:GGDP_ARTIFACT_SHA -cnotmatch '\A[0-9a-f]{40}\z') {
        throw 'ACTUAL AUTH-01 BLOCKED: exact approved hosted 099-174-210 artifact lab required.'
    }
    # Only independently materialized exact retained artifacts; this is
    # the explicit --config plan, not execution or process-path query.
    if ([string]::IsNullOrWhiteSpace($ArtifactWorkspaceRoot) -or [string]::IsNullOrWhiteSpace($LabRoot) -or
        $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1) { throw 'ACTUAL AUTH-01 BLOCKED: accepted materialized artifacts unavailable.' }
    $workspace=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $location=[IO.Path]::Combine($workspace,'config','auth01-selected.conf')
    $unselected=[IO.Path]::Combine($workspace,'config','auth01-env.conf')
    if ([IO.File]::Exists($location) -or [IO.Directory]::Exists($location) -or [IO.File]::Exists($unselected) -or [IO.Directory]::Exists($unselected)) { throw 'Fresh private config plan paths required.' }
    $actualRows=@(foreach ($profileName in @('stock','core','plus')) {
        $exe=[IO.Path]::GetFullPath((Join-Path $workspace (Get-Build08ProfilePath -Profile $profileName)))
        $r=Get-ConfigLocation -Path $exe -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ConfigPath $location -EnvironmentConfigPath $unselected
        Assert-ConfigCase ($r.Status -ceq 'PASS' -and $r.ExecutableVerified -and $r.Profile -ceq $profileName -and
            $r.Selection -ceq 'explicit-flag' -and $r.ConfigPath -ceq $location -and $r.RelativeConfigPath -ceq 'config/auth01-selected.conf' -and
            -not $r.ConfigExists -and $r.ExplicitConfigFlag -and $r.ArgVector.Count -eq 2 -and $r.ArgVector[0] -ceq '--config' -and $r.ArgVector[1] -ceq $location -and
            $r.NoExecutableRun -and -not $r.RuntimePathObserved -and -not $r.AmbientConfigRead -and -not $r.ConfigContentRead -and -not $r.ConfigWritten -and
            $r.NoUserConfig -and $r.NoRemoteCommand -and -not $r.AuthenticationAttempted) 'exact actual executable bound to intended private explicit config flag'
        [ordered]@{Profile=$r.Profile;Artifact=$r.Artifact;ArtifactSha256=$r.ArtifactSha256;ArtifactBytes=$r.ArtifactBytes
            BuildRunId=$r.BuildRunId;ArtifactId=$r.ArtifactId;RelativeConfigPath=$r.RelativeConfigPath;ConfigExists=$r.ConfigExists
            Selection=$r.Selection;ArgVectorRedacted=@('--config',$r.RelativeConfigPath);ExactCanonicalArgumentVerified=$true
            ExplicitConfigFlag=$true;ExecutableVerified=$true;NoExecutableRun=$true;RuntimePathObserved=$false;ConfigContentRead=$false;ConfigWritten=$false
            AmbientConfigRead=$false;NoUserConfig=$true;NoRemoteCommand=$true;AuthenticationAttempted=$false}
    })
    Assert-ConfigCase ($actualRows.Count -eq 3 -and -not [IO.File]::Exists($location) -and -not [IO.File]::Exists($unselected)) 'all actual plans point to same absent private file; no config created'
    $proof=[ordered]@{Id='AUTH-01';Status='PASS';Mode='ExplicitConfigPlan';Task=$env:GGDP_ARTIFACT_TASK;Head=$env:GGDP_ARTIFACT_SHA;RunId=$env:GITHUB_RUN_ID;Results=$actualRows;ExactCanonicalArgumentsVerified=$true
        NoExecutableRun=$true;RuntimePathObserved=$false;NoUserConfig=$true;NoRemoteCommand=$true;AuthenticationAttempted=$false}
    Write-Output ('ACTUAL AUTH-01 PASS: '+(ConvertTo-Json -InputObject $proof -Depth 8 -Compress))
} else {
    Write-Output 'LIVE SKIP AUTH-01: exact real EXE-to-config-plan binding requires separately approved materialized artifact lab. Fixture does not claim actual EXE or running-process config.'
}
Write-Output 'PASS AUTH-01: read-only explicit config path plan; no user config access or authentication.'
