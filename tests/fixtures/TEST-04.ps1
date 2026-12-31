#requires -Version 7.2
# TEST-04 deterministic fixed local dataset plan; no remote or executable.
function Get-Test04DatasetPlan {
    param([object]$Count=1000)
    if(($Count -isnot [int] -and $Count -isnot [long]) -or $Count -ne 1000){throw 'Only the reviewed 1000-file synthetic dataset is allowed.'}
    $rows=[Collections.Generic.List[object]]::new()
    for($i=0;$i -lt 1000;$i++){
        $folder='set-'+([int][Math]::Floor($i/50)).ToString('D2',[Globalization.CultureInfo]::InvariantCulture)
        $leaf='small-'+$i.ToString('D4',[Globalization.CultureInfo]::InvariantCulture)+'.bin'
        $rows.Add([pscustomobject][ordered]@{RelativePath=($folder+'/'+$leaf);Bytes=[long](128+($i%257));Seed=[int]($i+1);Category='small'})
    }
    $rows.Add([pscustomobject][ordered]@{RelativePath='set-00/large-64m.bin';Bytes=[long](64MB);Seed=1001;Category='large'})
    $rows.Add([pscustomobject][ordered]@{RelativePath='set-00/upload-32m.bin';Bytes=[long](32MB);Seed=1002;Category='upload'})
    $rows.ToArray()
}
function New-TestFileSet {
    [CmdletBinding()]
    param([object]$Count=1000,[object]$OwnedScope,[switch]$SyntheticFixtureOnly,[ValidateRange(10,90)][int]$TimeoutSeconds=80)
    $elapsed=[Diagnostics.Stopwatch]::StartNew()
    $r=[ordered]@{Id='TEST-04';Status='BLOCKED';ActualAcceptance='BLOCKED';LocalPortion='BLOCKED';Rows=@();FileCount=0;TotalBytes=0;NoRemote=$true;NoExecutableRun=$true;NoDelete=$true;NoOverwrite=$true;PartialFixtureMayRemain=$false;Stage='Capability';FailureCode='CapabilityRefused';ElapsedMilliseconds=[long]0}
    if(-not $SyntheticFixtureOnly -or $null -eq $OwnedScope -or -not ('Ggdp.Test01.OwnedScope' -as [type])){$r.ElapsedMilliseconds=$elapsed.ElapsedMilliseconds;return [pscustomobject]$r}
    try{
        $r.Stage='Plan';$r.FailureCode='InvalidPlan'
        $plan=@(Get-Test04DatasetPlan -Count $Count)
        $r.Stage='Capability';$r.FailureCode='CapabilityRefused'
        $nativeScope=[System.Management.Automation.PSObject].GetProperty('BaseObject').GetValue([System.Management.Automation.PSObject]::AsPSObject($OwnedScope))
        if([object].GetMethod('GetType').Invoke($nativeScope,[object[]]@()) -ne [Ggdp.Test01.OwnedScope]){throw 'Unexpected capability.'}
        $method=[Ggdp.Test01.OwnedScope].GetMethod('CreateDataset',[type[]]@([int]))
        if($null -eq $method -or $method.ReturnType -ne [Ggdp.Test01.OwnedScope+DatasetRow[]]){throw 'Native dataset method mismatch.'}
        $r.Stage='NativeInvoke';$r.FailureCode='NativeGuardOrIoRefused';$r.PartialFixtureMayRemain=$true
        $rows=$method.Invoke($nativeScope,[object[]]@([int]($TimeoutSeconds*1000)))
        $r.Stage='Receipt';$r.FailureCode='ReceiptMismatch'
        if($null -eq $rows -or [object].GetMethod('GetType').Invoke($rows,[object[]]@()) -ne $method.ReturnType){throw 'Native dataset result mismatch.'}
        if($rows.Count -ne $plan.Count){throw 'Incomplete native dataset.'}
        for($i=0;$i -lt $plan.Count;$i++){
            if(-not [string]::Equals($rows[$i].RelativePath,$plan[$i].RelativePath,[StringComparison]::Ordinal) -or $rows[$i].Bytes -ne $plan[$i].Bytes -or
                $rows[$i].Seed -ne $plan[$i].Seed -or -not [string]::Equals($rows[$i].Category,$plan[$i].Category,[StringComparison]::Ordinal) -or $rows[$i].Sha256 -cnotmatch '\A[0-9a-f]{64}\z'){throw 'Dataset row mismatch.'}
            $r.TotalBytes+=$rows[$i].Bytes
        }
        $r.Rows=$rows;$r.FileCount=$rows.Count;$r.LocalPortion='PASS';$r.PartialFixtureMayRemain=$false;$r.Stage='Complete';$r.FailureCode='None'
    }catch{
        if($r.Stage -ceq 'NativeInvoke'){
            $nativeError=$_.Exception
            if($nativeError -is [System.Management.Automation.MethodInvocationException]){$nativeError=$nativeError.InnerException}
            if($nativeError -is [Reflection.TargetInvocationException]){$nativeError=$nativeError.InnerException}
            if($nativeError -is [TimeoutException]){$r.FailureCode='NativeDeadline'}
        }
        $r.Rows=@();$r.FileCount=0;$r.TotalBytes=0
    }finally{$r.ElapsedMilliseconds=$elapsed.ElapsedMilliseconds}
    [pscustomobject]$r
}
