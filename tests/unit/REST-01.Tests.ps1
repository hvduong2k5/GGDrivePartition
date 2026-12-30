#requires -Version 7.2
[CmdletBinding()]
param([switch]$Live,[string]$ArtifactWorkspaceRoot,[string]$LabRoot,[object[]]$ProtectedRoots)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
. (Join-Path $repo 'scripts/backup-config.ps1')
function Assert-Rest01Case([bool]$Condition,[string]$Label) {if (!$Condition) {throw "REST-01 fixture failed: $Label"}}
function Assert-Rest01Reject([scriptblock]$Action,[string]$Label) {$rejected=$false;try {$null=& $Action}catch{$rejected=$true};Assert-Rest01Case $rejected $Label}
Assert-Rest01Case ($null -ne (Get-Command Get-ActiveConfigPath -CommandType Function -ErrorAction SilentlyContinue)) 'backup-config facade'
$cfg='C:\Synthetic Lab\config\explicit.conf';$cache='C:\Synthetic Lab\cache';$temp='C:\Synthetic Lab\tmp'
$paths='Config file: '+$cfg+[char]10+'Cache dir:   '+$cache+[char]10+'Temp dir:    '+$temp+[char]10
$parsed=ConvertFrom-Rest01PathsOutput -Text $paths -ExpectedConfig $cfg -ExpectedCache $cache -ExpectedTemp $temp
Assert-Rest01Case ($parsed.ConfigPath -ceq $cfg -and $parsed.CachePath -ceq $cache -and $parsed.TempPath -ceq $temp) 'exact synthetic path parser'
$crlf=$paths.Replace([string][char]10,([string][char]13+[char]10))
$parsed=ConvertFrom-Rest01PathsOutput -Text $crlf -ExpectedConfig $cfg -ExpectedCache $cache -ExpectedTemp $temp
Assert-Rest01Case ($parsed.ConfigPath -ceq $cfg) 'CRLF output accepted'
foreach ($bad in @($paths.Replace($cfg,'C:\outside\real.conf'),$paths.Replace('Config file:','Config:'),$paths.Replace('Cache dir:','Config file:'),$paths.Replace('Cache dir:   ','Cache dir: '),$paths.Replace('Cache dir:   ','Cache dir:    '),$paths.Replace('Temp dir:    ','Temp dir:   '),$paths.Replace('Temp dir:    ','Temp dir:     '),($paths+'unexpected'+[char]10),($paths.TrimEnd([char]10)),($paths+[char]0),$paths.Replace($cfg,($cfg+[char]0x200b)),$paths.Replace($cache,($cache+[char]0x202e)),$paths.Replace($temp,($temp+[char]0x0085)))) {
    Assert-Rest01Reject {ConvertFrom-Rest01PathsOutput -Text $bad -ExpectedConfig $cfg -ExpectedCache $cache -ExpectedTemp $temp} 'unmatched/malformed/sensitive extra output refused'
}
Assert-Rest01Case ((ConvertFrom-Rest01AliasOutput -Text ('rest01-explicit:'+[char]10) -ExpectedAlias 'rest01-explicit:') -ceq 'rest01-explicit:') 'sole synthetic alias exact'
foreach ($bad in @(('real-user:'+[char]10),('rest01-default:'+[char]10),('rest01-explicit:'+[char]10+'unexpected:'+[char]10),('REST01-EXPLICIT:'+[char]10),('rest01-explicit:'+[char]0+[char]10),('rest01-explicit:'+[char]0x200b+[char]10),('rest01-explicit:'+[char]0x202e+[char]10))) {
    Assert-Rest01Reject {ConvertFrom-Rest01AliasOutput -Text $bad -ExpectedAlias 'rest01-explicit:'} 'unselected or unknown alias refused'
}
$blocked=Get-ActiveConfigPath -Path 'not-approved' -WorkspaceRoot 'not-approved' -LabRoot 'not-approved' -ProtectedRoots @('not-approved') -Mode explicit
Assert-Rest01Case ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and !$blocked.PathInvocationAttempted -and !$blocked.AliasInvocationAttempted -and $null -eq $blocked.ConfigPath -and $null -eq $blocked.SelectedRemote) 'explicit approval required before any path read'
if (!$IsWindows) {throw 'BLOCKED: Windows isolated config fixture required.'}
$history=Get-Rest01AuthEvidence
Assert-Rest01Case ($history.ReportGitBlob -ceq '61ee12c2a7e0894499e20c05b5e43bb313fa7975' -and $history.FinalManualRunId -ceq '52827928916' -and !$history.PriorRuntimePathObserved) 'accepted previous intended config proof only'
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-rest01-'+[Guid]::NewGuid().ToString('N')))).FullName
$fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $fixture 'lab')).FullName
$protected=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected-fixture')).FullName
$sentinel=Join-Path $protected 'untouched.txt';[IO.File]::WriteAllText($sentinel,'protected synthetic fixture unchanged')
$fixtureRoot=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
$null=Resolve-Build08Scope -WorkspaceRoot $fixtureRoot -LabRoot $fixtureLab -ProtectedRoots @($protected)
$synthetic=New-Rest01SyntheticEnvironment -WorkspaceRoot $fixtureRoot
Assert-Rest01PrivateEnvironment -Private $synthetic -WorkspaceRoot $fixtureRoot
Assert-Rest01Case ($synthetic.Explicit.Alias -ceq 'rest01-explicit:' -and $synthetic.Default.Alias -ceq 'rest01-default:' -and
    (Get-Sha256 -Path $synthetic.Explicit.Path) -ceq $synthetic.Explicit.Sha256 -and (Get-Sha256 -Path $synthetic.Default.Path) -ceq $synthetic.Default.Sha256 -and
    !$synthetic.Settings.Contains('RCLONE_CONFIG') -and @([IO.Directory]::EnumerateFileSystemEntries($synthetic.Cache)).Count -eq 0) 'actual known synthetic fixtures/private default map/cache empty'
# Actual synthetic executable-neighbor conflict, not a real config, must
# refuse before reading it or making another private environment.
$portable=Join-Path $fixtureRoot 'dist/rclone.conf';[IO.File]::WriteAllText($portable,'synthetic conflict only')
$before=Get-Sha256 -Path $portable
Assert-Rest01Reject {New-Rest01SyntheticEnvironment -WorkspaceRoot $fixtureRoot} 'unexpected portable config refused'
Assert-Rest01Case ((Get-Sha256 -Path $portable) -ceq $before -and [IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture unchanged') 'conflict and protected fixture unchanged'
'FIXTURE REST-01 PASS: exact path and sole alias parser, no arbitrary/default user config, actual synthetic private config setup/cache, portable conflict refusal, prior AUTH01 proof; no real executable launch.'
if ($Live) {
    if (!(Test-Rest01ApprovedLab) -or !$ArtifactWorkspaceRoot -or !$LabRoot -or !$ProtectedRoots) {throw 'BLOCKED: exact approved separate task132 hosted config metadata lab required.'}
    $liveRoot=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $results=[Collections.Generic.List[object]]::new()
    foreach ($name in @('stock','plus')) {
        $path=[IO.Path]::GetFullPath((Join-Path $liveRoot (Get-Build08ProfilePath -Profile $name)))
        foreach ($selection in @('explicit','default')) {
            $one=Get-ActiveConfigPath -Path $path -WorkspaceRoot $liveRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -Mode $selection -ApprovedDisposableLab
            $expectedAlias=if ($selection -ceq 'explicit') {'rest01-explicit:'} else {'rest01-default:'}
            Assert-Rest01Case ($one.Id -ceq 'REST-01' -and $one.Status -ceq 'PASS' -and $one.Stage -ceq 'complete' -and $one.Profile -ceq $name -and $one.Mode -ceq $selection -and
                $one.ExecutableVerified -and $one.RuntimePathObserved -and $one.ConfiguredAliasVerified -and $one.SelectedRemote -ceq $expectedAlias -and
                $one.PathInvocationAttempted -and $one.AliasInvocationAttempted -and $one.PathExitCode -eq 0 -and $one.AliasExitCode -eq 0 -and
                $one.InputArtifactUnchanged -and $one.SyntheticConfigsUnchanged -and $one.CacheInitiallyEmpty -and $one.CacheFinallyEmpty -and
                $one.PrivateEnvironmentOnly -and $one.RcloneConfigEnvAbsent -and !$one.RunningMountObserved -and $one.NoUserConfig -and $one.NoUserData -and $one.NoRemoteConnection -and $one.NoOAuth -and $one.NoMount -and $one.NoSecretLog) 'actual local effective path and sole alias proof'
            Assert-Rest01Case ($one.ConfigPath -ceq [IO.Path]::GetFullPath((Join-Path $liveRoot $one.RelativeConfigPath)) -and
                $one.ExplicitConfigFlag -eq ($selection -ceq 'explicit') -and $one.TruePrivateDefaultObserved -eq ($selection -ceq 'default')) 'actual exact selected mode and observed private path'
            if ($selection -ceq 'explicit') {Assert-Rest01Case ($one.RelativeConfigPath -cmatch '\Aconfig/rest01-[0-9a-f]{32}-explicit\.conf\z') 'explicit private file observed'}
            else {Assert-Rest01Case ($one.RelativeConfigPath -cmatch '\Awork/rest01-[0-9a-f]{32}/appdata/rclone/rclone\.conf\z') 'true private AppData default observed'}
            # Omit absolute paths/child output/config content from evidence.
            $safe=[ordered]@{}
            foreach ($property in $one.PSObject.Properties) {if ($property.Name -cne 'ConfigPath') {$safe[$property.Name]=$property.Value}}
            $results.Add([pscustomobject]$safe)
        }
    }
    Assert-Rest01Case ($results.Count -eq 4 -and @($results | Select-Object -ExpandProperty RelativeConfigPath -Unique).Count -eq 4) 'two independent config modes per actual profile'
    $proof=[ordered]@{Id='REST-01';Status='PASS';Stage='complete';Head=$env:GGDP_REST01_SHA;Branch=$env:GGDP_REST01_BRANCH;RunId=$env:GITHUB_RUN_ID;Results=$results.ToArray()
        ActualPathAndAliasVerified=$true;StockAndPlusVerified=$true;TrueDefaultAndExplicitVerified=$true;NoUserConfig=$true;NoRealAlias=$true;NoRemoteConnection=$true;NoOAuth=$true;NoMount=$true;RunningMountObserved=$false}
    $actual=Join-Path $liveRoot 'reports/rest/REST-01.actual.json'
    if (!(Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $liveRoot) -or (Test-Path -LiteralPath $actual)) {throw 'Fresh private REST-01 report required.'}
    Write-JsonFile -Path $actual -Data $proof
    'ACTUAL REST-01 PASS: '+(ConvertTo-Json -InputObject $proof -Depth 12 -Compress)
} else {'LIVE SKIP REST-01: actual retained Stock/Plus local metadata commands require separate explicit hosted task132 approval.'}
# No recursive cleanup; disposable hosted fixture and all synthetic config
# files remain within private lab until VM disposal.
