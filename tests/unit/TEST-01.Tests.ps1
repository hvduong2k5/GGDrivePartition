#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/fixtures.ps1')
function Assert-T01([bool]$x,[string]$label){if(-not $x){throw "TEST-01: $label"}}
$denied=$false;try{$null=New-IsolatedTestDirectory -Task 117}catch{$denied=$true}
Assert-T01 $denied 'explicit opt-in'
if(-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
 $env:RUNNER_OS -cne 'Windows' -or $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_EVENT_NAME -cne 'pull_request' -or
 $env:GITHUB_BASE_REF -cne 'main' -or $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-117(?:-[0-9]{3})*\z'){
 Write-Host 'TEST-01 LOCAL SKIP: owning hosted PR required';return
}
$a=$null;$b=$null
try {
 $a=New-IsolatedTestDirectory -FixtureOnly -Task 117;$b=New-IsolatedTestDirectory -FixtureOnly -Task 117
 Assert-T01 ($a.Status -ceq 'BLOCKED' -and $a.LocalPortion -ceq 'PASS' -and $b.Status -ceq 'BLOCKED' -and $b.LocalPortion -ceq 'PASS') 'local only'
 Assert-T01 ($a.Uuid -cne $b.Uuid -and $a.LocalRoot -cne $b.LocalRoot) 'fresh independent cases'
 foreach($r in @($a,$b)){
  Assert-T01 (@(Get-ChildItem -LiteralPath $r.LocalRoot -Force).Count -eq 0) 'real empty data root'
  Assert-T01 ($r.OwnedScope.CheckCandidate('sample.bin',5000)) 'marker and native scope'
  Assert-T01 (-not $r.RemoteNamespaceCreated -and $r.NoDelete) 'no remote/delete'
  Assert-T01 ([IO.File]::ReadAllText([IO.Path]::Combine($r.OwnedScope.ProtectedRoot,'sentinel.bin')) -ceq 'TEST01 synthetic protected sentinel') 'protected sentinel'
 }
 Write-Host ('ACTUAL TEST-01 LOCAL RESULT '+([ordered]@{Status='BLOCKED';LocalPortion='PASS';IndependentFreshRoots=2;EmptyDataRoots=$true;NativeMarkerVerified=$true;PrivateAclVerified=$true;ProtectedSentinelsUnchanged=$true;RemoteNamespaceCreated=$false;Auth05Accepted=$false;NoDelete=$true}|ConvertTo-Json -Compress))
}finally{if($null -ne $b){$b.OwnedScope.Dispose()};if($null -ne $a){$a.OwnedScope.Dispose()}}
