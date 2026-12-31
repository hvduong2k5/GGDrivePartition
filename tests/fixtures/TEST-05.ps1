#requires -Version 7.2
# TEST-05 independently reads and hashes the exact native owned dataset;
# manifest is generated inside the role-bound capability (no caller bytes).
function New-TestHashManifest {
    [CmdletBinding()]
    param([object]$OwnedScope,[switch]$SyntheticFixtureOnly,[ValidateRange(10,90)][int]$TimeoutSeconds=80)
    $elapsed=[Diagnostics.Stopwatch]::StartNew()
    $r=[ordered]@{Id='TEST-05';Status='BLOCKED';ActualAcceptance='BLOCKED';LocalPortion='BLOCKED';RelativeManifest=$null;ManifestSha256=$null;FileCount=0;TotalBytes=0;NoRemote=$true;NoExecutableRun=$true;NoDelete=$true;NoOverwrite=$true;ManifestReadbackVerified=$false;PartialFixtureMayRemain=$false;Stage='Capability';FailureCode='CapabilityRefused';ElapsedMilliseconds=[long]0}
    if(-not $SyntheticFixtureOnly -or $null -eq $OwnedScope -or -not ('Ggdp.Test01.OwnedScope' -as [type])){$r.ElapsedMilliseconds=$elapsed.ElapsedMilliseconds;return [pscustomobject]$r}
    try{
        $nativeScope=[System.Management.Automation.PSObject].GetProperty('BaseObject').GetValue([System.Management.Automation.PSObject]::AsPSObject($OwnedScope))
        if([object].GetMethod('GetType').Invoke($nativeScope,[object[]]@()) -ne [Ggdp.Test01.OwnedScope]){throw 'Unexpected capability.'}
        $method=[Ggdp.Test01.OwnedScope].GetMethod('WriteDatasetManifest',[type[]]@([int]))
        if($null -eq $method -or $method.ReturnType -ne [Ggdp.Test01.OwnedScope+DatasetManifestReceipt]){throw 'Native manifest method mismatch.'}
        $r.Stage='NativeInvoke';$r.FailureCode='NativeGuardOrIoRefused';$r.PartialFixtureMayRemain=$true
        $receipt=$method.Invoke($nativeScope,[object[]]@([int]($TimeoutSeconds*1000)))
        $r.Stage='Receipt';$r.FailureCode='ReceiptMismatch'
        if($null -eq $receipt -or [object].GetMethod('GetType').Invoke($receipt,[object[]]@()) -ne $method.ReturnType){throw 'Native manifest result mismatch.'}
        $plan=@(Get-Test04DatasetPlan)
        [long]$expected=0;foreach($row in $plan){$expected+=$row.Bytes}
        if($receipt.FileCount -ne 1002 -or $receipt.TotalBytes -ne $expected -or $receipt.Bytes -lt 1 -or $receipt.Bytes -gt 262144 -or $receipt.Sha256 -cnotmatch '\A[0-9a-f]{64}\z'){throw 'Manifest native identity mismatch.'}
        $r.RelativeManifest='tests/manifest.json';$r.ManifestSha256=$receipt.Sha256;$r.FileCount=1002;$r.TotalBytes=$receipt.TotalBytes;$r.ManifestReadbackVerified=$true;$r.LocalPortion='PASS';$r.PartialFixtureMayRemain=$false;$r.Stage='Complete';$r.FailureCode='None'
    }catch{
        if($r.Stage -ceq 'NativeInvoke'){
            $nativeError=$_.Exception
            if($nativeError -is [System.Management.Automation.MethodInvocationException]){$nativeError=$nativeError.InnerException}
            if($nativeError -is [Reflection.TargetInvocationException]){$nativeError=$nativeError.InnerException}
            if($nativeError -is [TimeoutException]){$r.FailureCode='NativeDeadline'}
        }
        $r.RelativeManifest=$null;$r.ManifestSha256=$null;$r.FileCount=0;$r.TotalBytes=0;$r.ManifestReadbackVerified=$false
    }finally{$r.ElapsedMilliseconds=$elapsed.ElapsedMilliseconds}
    [pscustomobject]$r
}
