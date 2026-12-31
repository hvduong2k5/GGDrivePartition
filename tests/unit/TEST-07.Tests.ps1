#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/fixtures.ps1')
function Assert-T07([bool]$x,[string]$label){if(-not $x){throw "TEST-07: $label"}}
function Refuse-T07([scriptblock]$Action,[string]$label){$denied=$false;try{$null=& $Action}catch{$denied=$true};Assert-T07 $denied $label}
if(-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
 $env:RUNNER_OS -cne 'Windows' -or $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_EVENT_NAME -cne 'pull_request' -or
 $env:GITHUB_BASE_REF -cne 'main' -or $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-133(?:-[0-9]{3})*\z'){
 Write-Host 'TEST-07 LOCAL SKIP: owning hosted PR required';return
}
$r=New-IsolatedTestDirectory -FixtureOnly -Task 133;$scope=$r.OwnedScope
try {
 $p=Assert-TestSandbox -OwnedScope $scope -Path 'new.bin'
 Assert-T07 ($p.Status -ceq 'BLOCKED' -and $p.LocalPortion -ceq 'PASS' -and $p.AllowedLocalPreflight -and $p.NoDeleteAuthorized) 'prospective child'
 Refuse-T07 {Assert-TestSandbox -OwnedScope ([pscustomobject]@{DataRoot=$r.LocalRoot}) -Path 'new.bin'} 'forged capability'
 foreach($bad in @('..','..\protected\sentinel.bin','C:\Windows','\\server\share','new.bin:stream','NUL.txt','trailing.','nested\missing.bin',"nul$([char]0).bin",'data/child')){
  Refuse-T07 {Assert-TestSandbox -OwnedScope $scope -Path $bad} 'bad relative path'
 }
 # Create only one harmless test-owned file using a protected explicit owner ACL.
 $file=[IO.Path]::Combine($r.LocalRoot,'source.bin')
 $who=[Security.Principal.WindowsIdentity]::GetCurrent()
 try {
  $security=[Security.AccessControl.FileSecurity]::new()
  $security.SetOwner($who.User);$security.SetAccessRuleProtection($true,$false)
  foreach($sid in @($who.User,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'))){
   $security.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow))
  }
 }finally{$who.Dispose()}
 $bytes=[Text.Encoding]::ASCII.GetBytes('TEST07 fixed synthetic bytes')
 $stream=[IO.FileSystemAclExtensions]::Create([IO.FileInfo]::new($file),[IO.FileMode]::CreateNew,[Security.AccessControl.FileSystemRights]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough,$security)
 try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
 Assert-T07 ((Assert-TestSandbox -OwnedScope $scope -Path 'source.bin').AllowedLocalPreflight) 'existing single-link fixture'
 Refuse-T07 {Assert-TestSandbox -OwnedScope $scope -Path 'SOURCE.bin'} 'case alias'
 $link=[IO.Path]::Combine($r.LocalRoot,'linked.bin')
 $null=New-Item -ItemType HardLink -Path $link -Target $file -ErrorAction Stop
 Refuse-T07 {Assert-TestSandbox -OwnedScope $scope -Path 'linked.bin'} 'hardlink refused'
 Refuse-T07 {Assert-TestSandbox -OwnedScope $scope -Path 'source.bin'} 'multi-link source refused'
 $junction=[IO.Path]::Combine($r.LocalRoot,'junction')
 $null=New-Item -ItemType Junction -Path $junction -Target $scope.ProtectedRoot -ErrorAction Stop
 Refuse-T07 {Assert-TestSandbox -OwnedScope $scope -Path 'junction\sentinel.bin'} 'junction refused'
 Assert-T07 ([IO.File]::ReadAllText([IO.Path]::Combine($scope.ProtectedRoot,'sentinel.bin')) -ceq 'TEST01 synthetic protected sentinel') 'protected sentinel'
 Assert-T07 ([IO.File]::ReadAllText($file) -ceq 'TEST07 fixed synthetic bytes') 'source preserved'
 # No deletion, including fixture links. Owned isolated ephemeral runner root only.
}finally{$scope.Dispose()}
Refuse-T07 {Assert-TestSandbox -OwnedScope $scope -Path 'new.bin'} 'disposed scope'
Write-Host ('ACTUAL TEST-07 LOCAL RESULT '+([ordered]@{Status='BLOCKED';LocalPortion='PASS';RelativePreflight=$true;ForgedDisposedScopeRefused=$true;TraversalAndAliasRefused=$true;HardlinkAndJunctionRefused=$true;ProtectedSentinelUnchanged=$true;SourceUnchanged=$true;NoDelete=$true;RemoteSandboxVerified=$false;Test01FullAccepted=$false}|ConvertTo-Json -Compress))
