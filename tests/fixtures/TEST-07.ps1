#requires -Version 7.2
# TEST-07: read-only lexical/native preflight within a live TEST-01 capability.
# Never authorizes a delete, a remote operation or a later unguarded mutation.
function Assert-TestSandbox {
 [CmdletBinding()]
 param([Parameter(Mandatory)][object]$OwnedScope,[Parameter(Mandatory)][string]$Path,
       [ValidateRange(1,10)][int]$TimeoutSeconds=5)
 $type=Get-Test01OwnedScopeType
 if($null -eq $OwnedScope -or $OwnedScope.GetType() -ne $type){throw 'Exact live native owned fixture required.'}
 # Native method validates relative syntax before any candidate metadata.
 if(-not $OwnedScope.CheckCandidate($Path,$TimeoutSeconds*1000)){throw 'Fixture preflight refused.'}
 [pscustomobject]@{Id='TEST-07';Status='BLOCKED';LocalPortion='PASS';AllowedLocalPreflight=$true
    IsLiveOwnedFixture=$true;RelativePath=$Path;NoMutation=$true;NoDeleteAuthorized=$true
    RemoteSandboxVerified=$false;Test01FullAccepted=$false}
}
