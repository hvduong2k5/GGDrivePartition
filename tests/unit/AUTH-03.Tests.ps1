#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
foreach ($name in @('Start-DriveConfiguration','Resolve-Auth03PrivateLayout','New-Auth03LaunchSpecification','Get-ConfigLocation')) {
    if (-not (Get-Command -Name $name -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted mount/build facade missing $name." }
}
function Assert-HandoffCase([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "AUTH-03 fixture failed: $Label" } }
function Expect-HandoffRefused([scriptblock]$Action,[string]$Label) {
    $failed=$false;try { $null=& $Action } catch { $failed=$true }
    Assert-HandoffCase $failed $Label
}
if (-not $IsWindows) { throw 'BLOCKED: Windows private handoff fixture required.' }
Assert-HandoffCase (-not (Test-Auth03ArtifactSecurityPlan -Sha256 'f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c')) 'exact flagged artifact cannot receive a launch handoff'
Assert-HandoffCase (-not (Test-Auth03ArtifactSecurityPlan -Sha256 'not-a-digest')) 'malformed digest denied'
Assert-HandoffCase (Test-Auth03ArtifactSecurityPlan -Sha256 ('a'*64)) 'synthetic well-formed digest not on hold, not proof of safety'
$default=Start-DriveConfiguration
Assert-HandoffCase ($default.Status -ceq 'BLOCKED' -and $default.Stage -ceq 'approval' -and -not $default.HandoffReady -and
    $default.NoExecutableRun -and -not $default.AuthenticationAttempted -and -not $default.SecretsCaptured -and -not $default.LocalRemoteAliasVerified -and -not $default.GoogleDriveReadVerified -and -not $default.PriorGrantRevocationVerified -and -not $default.NoExposedGrantReuseAttested -and $null -eq $default.LaunchSpecification) 'no-op default requires explicit user consent'
$noAccount=Start-DriveConfiguration -Path 'not-touched' -WorkspaceRoot 'not-touched' -LabRoot 'not-touched' -HandoffRoot 'not-touched' -PrepareHandoff -ConfirmPrivateNonSyncedLab -ConfirmPrivateTerminal -ConfirmIndependentSecurityReview -ConfirmReadOnlyScope -ConfirmNoExposedGrantReuse
Assert-HandoffCase ($noAccount.Status -ceq 'BLOCKED' -and $noAccount.Stage -ceq 'approval' -and -not $noAccount.HandoffReady) 'missing explicit separate test account blocks before I/O'
$noGrant=Start-DriveConfiguration -Path 'not-touched' -WorkspaceRoot 'not-touched' -LabRoot 'not-touched' -HandoffRoot 'not-touched' -PrepareHandoff -ConfirmSeparateTestAccount -ConfirmPrivateNonSyncedLab -ConfirmPrivateTerminal -ConfirmIndependentSecurityReview -ConfirmReadOnlyScope
Assert-HandoffCase ($noGrant.Status -ceq 'BLOCKED' -and $noGrant.Stage -ceq 'approval' -and -not $noGrant.HandoffReady -and -not $noGrant.NoExposedGrantReuseAttested -and -not $noGrant.LocalRemoteAliasVerified -and -not $noGrant.GoogleDriveReadVerified -and -not $noGrant.PriorGrantRevocationVerified -and -not $noGrant.ConfigContentRead -and -not $noGrant.ConfigWritten) 'missing no-exposed-grant-reuse attestation blocks before I/O'
$oldCI=[Environment]::GetEnvironmentVariable('CI','Process')
try {
    [Environment]::SetEnvironmentVariable('CI','true','Process')
    $ciBlocked=Start-DriveConfiguration -Path 'not-touched' -WorkspaceRoot 'not-touched' -LabRoot 'not-touched' -HandoffRoot 'not-touched' -PrepareHandoff -ConfirmSeparateTestAccount -ConfirmPrivateNonSyncedLab -ConfirmPrivateTerminal -ConfirmIndependentSecurityReview -ConfirmReadOnlyScope -ConfirmNoExposedGrantReuse
    Assert-HandoffCase ($ciBlocked.Status -ceq 'BLOCKED' -and $ciBlocked.Stage -ceq 'terminal' -and -not $ciBlocked.HandoffReady -and $ciBlocked.NoExecutableRun -and $ciBlocked.NoExposedGrantReuseAttested -and -not $ciBlocked.PriorGrantRevocationVerified -and -not $ciBlocked.LocalRemoteAliasVerified -and -not $ciBlocked.GoogleDriveReadVerified) 'all switches cannot enable CI or redirected agent login'
} finally { [Environment]::SetEnvironmentVariable('CI',$oldCI,'Process') }
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-auth03-'+[guid]::NewGuid().ToString('N')))).FullName
$junction=$null
try {
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=[IO.Path]::Combine($protected,'synthetic-sentinel.cfg')
    [IO.File]::WriteAllText($sentinel,'protected synthetic fixture unchanged')
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    $leaf='auth03-'+[guid]::NewGuid().ToString('N')
    $handoff=[IO.Path]::Combine($workspace,'work',$leaf)
    [void][IO.Directory]::CreateDirectory($handoff)
    foreach ($part in @('home','appdata','localappdata','cache','tmp')) {
        [void][IO.Directory]::CreateDirectory((Join-Path $handoff $part))
    }
    $scope=@{WorkspaceRoot=$workspace;LabRoot=$fixtureLab;ProtectedRoots=@($protected);HandoffRoot=$handoff}
    $layout=Resolve-Auth03PrivateLayout @scope
    $expectedConfig=[IO.Path]::Combine($workspace,'config',($leaf+'-test.conf'))
    Assert-HandoffCase ($layout.ConfigPath -ceq $expectedConfig -and -not $layout.ConfigExists -and -not [IO.File]::Exists($expectedConfig) -and
        $layout.HandoffRoot -ceq $handoff -and $layout.RelativeConfigPath -ceq ('config/'+$leaf+'-test.conf')) 'fresh local handoff paths, no config file created'
    $syntheticExe=[IO.Path]::Combine($workspace,'dist','rclone-lite-plus.exe')
    $spec=New-Auth03LaunchSpecification -ExecutablePath $syntheticExe -Layout $layout
    Assert-HandoffCase ($spec.ExecutablePath -ceq $syntheticExe -and $spec.WorkingDirectory -ceq $handoff -and $spec.ArgVector -is [string[]] -and
        $spec.ArgVector.Count -eq 7 -and $spec.ArgVector[0] -ceq '--config' -and $spec.ArgVector[1] -ceq $expectedConfig -and
        $spec.ArgVector[2] -ceq '--cache-dir' -and $spec.ArgVector[3] -ceq $layout.Cache -and
        $spec.ArgVector[4] -ceq '--temp-dir' -and $spec.ArgVector[5] -ceq $layout.Temp -and $spec.ArgVector[6] -ceq 'config' -and
        $spec.ClearInheritedEnvironment -and -not $spec.UseShellExecute -and -not $spec.CreateNoWindow -and -not $spec.RedirectStandardInput -and
        -not $spec.RedirectStandardOutput -and -not $spec.RedirectStandardError -and -not $spec.CaptureOutput -and $spec.NoLogFile -and
        $spec.HumanMustLaunch -and $spec.NoProcessStarted) 'typed interactive data-only wizard specification, no redirect/log/start'
    $allow=@('SystemRoot','WINDIR','ComSpec','PATH','HOME','USERPROFILE','APPDATA','LOCALAPPDATA','XDG_CONFIG_HOME','XDG_CACHE_HOME',
        'TEMP','TMP','RCLONE_CONFIG','RCLONE_CACHE_DIR','RCLONE_TEMP_DIR')
    Assert-HandoffCase (@($spec.ChildEnvironment.Keys).Count -eq $allow.Count -and
        @($spec.ChildEnvironment.Keys | Where-Object {$allow -cnotcontains $_}).Count -eq 0 -and
        $spec.ChildEnvironment.RCLONE_CONFIG -ceq $expectedConfig -and $spec.ChildEnvironment.USERPROFILE -ceq $layout.Home -and
        $spec.ChildEnvironment.RCLONE_CACHE_DIR -ceq $layout.Cache -and $spec.ChildEnvironment.RCLONE_TEMP_DIR -ceq $layout.Temp -and
        -not ($spec.ChildEnvironment.Keys -contains 'GITHUB_TOKEN') -and -not ($spec.ChildEnvironment.Keys -contains 'RCLONE_CONFIG_DRIVE_TOKEN')) 'private minimal child environment, no inherited secret or remote variables'
    foreach ($invalid in @($protected,($workspace+'\work\..\work\'+$leaf),[string]::Concat($handoff,[string][char]0),'\\example.invalid\share\auth03-unknown',
        ($workspace+'\work\AUTH03-'+$leaf.Substring(7)))) {
        $bad=@{WorkspaceRoot=$workspace;LabRoot=$fixtureLab;ProtectedRoots=@($protected);HandoffRoot=$invalid}
        Expect-HandoffRefused {Resolve-Auth03PrivateLayout @bad} 'external, traversal, NUL, UNC or case alias handoff denied'
    }
    $gitFixture=[IO.Path]::Combine($workspace,'.git')
    [void][IO.Directory]::CreateDirectory($gitFixture)
    Expect-HandoffRefused {Resolve-Auth03PrivateLayout @scope} 'another repository marker denied without reading contents'
    [IO.Directory]::Delete($gitFixture)
    $unexpected=[IO.Path]::Combine($layout.Cache,'unexpected.synthetic')
    [IO.File]::WriteAllText($unexpected,'synthetic fixture only')
    Expect-HandoffRefused {Resolve-Auth03PrivateLayout @scope} 'nonempty handoff child denied'
    [IO.File]::Delete($unexpected)
    [IO.File]::WriteAllText($expectedConfig,'existing synthetic config; no secret')
    $before=Get-Sha256 -Path $expectedConfig
    Expect-HandoffRefused {Resolve-Auth03PrivateLayout @scope} 'existing config never reused'
    Assert-HandoffCase ((Get-Sha256 -Path $expectedConfig) -ceq $before) 'existing synthetic config unchanged'
    [IO.File]::Delete($expectedConfig)
    $adjacent=[IO.Path]::Combine($workspace,'dist','rclone.conf')
    [IO.File]::WriteAllText($adjacent,'synthetic adjacent config')
    Expect-HandoffRefused {Resolve-Auth03PrivateLayout @scope} 'adjacent executable config refused'
    [IO.File]::Delete($adjacent)
    [IO.Directory]::Delete($layout.Temp);$junction=$layout.Temp
    $null=New-Item -ItemType Junction -Path $junction -Target $protected -ErrorAction Stop
    Expect-HandoffRefused {Resolve-Auth03PrivateLayout @scope} 'junction private child refused'
    [IO.Directory]::Delete($junction);$junction=$null
    Assert-HandoffCase ([IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture unchanged') 'protected fixture unchanged'
    Write-Output 'FIXTURE AUTH-03 PASS: default no-op, explicit consent/private-human terminal gate, safe fresh layout, exact typed data-only interactive config handoff, no inherited credentials, unsafe/existing paths refused. No EXE/OAuth/user login.'
} finally {
    if ($null -ne $junction -and [IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    [IO.Directory]::Delete($base,$true)
}
if ($Live) {
    throw 'BLOCKED AUTH-03: user must independently approve and personally perform private test-account OAuth; this test cannot launch or verify a login.'
}
Write-Output 'LIVE BLOCKED AUTH-03: actual personal private test Google login and lab-folder selection not performed. Fixture PASS is not OAuth proof.'
Write-Output 'PASS AUTH-03 FIXTURES ONLY: no human login, actual acceptance BLOCKED.'
