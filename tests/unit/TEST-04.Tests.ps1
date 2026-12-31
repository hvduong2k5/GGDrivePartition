#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/fixtures.ps1')
function Assert-Test04([bool]$Ok,[string]$Code){if(-not $Ok){throw ('TEST-04 fixture: '+$Code)}}
function Write-Test04SafeFailure([object]$Receipt){
    if($Receipt.LocalPortion -cne 'PASS'){
        $stage=if($Receipt.Stage -cin @('Plan','Capability','NativeInvoke','Receipt','Complete')){$Receipt.Stage}else{'Unknown'}
        $code=if($Receipt.FailureCode -cin @('InvalidPlan','CapabilityRefused','NativeDeadline','NativeGuardOrIoRefused','ReceiptMismatch','None')){$Receipt.FailureCode}else{'Unknown'}
        $ms=if($Receipt.ElapsedMilliseconds -is [long] -and $Receipt.ElapsedMilliseconds -ge 0){$Receipt.ElapsedMilliseconds}else{-1}
        Write-Host ('TEST-04 LOCAL FIXTURE FAILURE '+([ordered]@{Stage=$stage;FailureCode=$code;ElapsedMilliseconds=$ms}|ConvertTo-Json -Compress))
    }
}
$owning=$IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:GITHUB_EVENT_NAME -ceq 'pull_request' -and
    $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and $env:GITHUB_BASE_REF -ceq 'main' -and
    $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:RUNNER_OS -ceq 'Windows' -and
    [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -ceq 'X64' -and
    $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-129(?:-|\z)'
$clock=[Diagnostics.Stopwatch]::StartNew()
$pure=@(Get-Test04DatasetPlan)
Assert-Test04 ($pure.Count -eq 1002 -and $pure[0].RelativePath -ceq 'set-00/small-0000.bin' -and $pure[999].RelativePath -ceq 'set-19/small-0999.bin' -and $pure[1000].Bytes -eq 64MB -and $pure[1001].Bytes -eq 32MB) 'fixed independent plan'
$denied=New-TestFileSet -Count 999
Assert-Test04 ($denied.Status -ceq 'BLOCKED' -and $denied.LocalPortion -ceq 'BLOCKED' -and $denied.Stage -ceq 'Capability' -and $denied.FailureCode -ceq 'CapabilityRefused' -and $denied.ElapsedMilliseconds -ge 0) 'no capability pure refusal'
if(-not $owning){Write-Host 'LIVE SKIP TEST-04: actual owned synthetic dataset requires exact owning hosted PR -129.';return}
. (Join-Path $repo 'scripts/components/patch/PATCH-02.ps1')
$scope=$null
try{
    $receipt=New-IsolatedTestDirectory -FixtureOnly -Task 129 -TimeoutSeconds 20
    Assert-Test04 ($receipt.LocalPortion -ceq 'PASS' -and $receipt.Status -ceq 'BLOCKED') 'actual owned local capability'
    $scope=$receipt.OwnedScope
    $nativeType=[Ggdp.Test01.OwnedScope]
    $createMethod=$nativeType.GetMethod('CreateDataset',[type[]]@([int]))
    $manifestMethod=$nativeType.GetMethod('WriteDatasetManifest',[type[]]@([int]))
    Assert-Test04 ($createMethod.ReturnType -eq [Ggdp.Test01.OwnedScope+DatasetRow[]] -and $manifestMethod.ReturnType -eq [Ggdp.Test01.OwnedScope+DatasetManifestReceipt]) 'exact native API types'
    Assert-Test04 ($null -eq $nativeType.GetMethod('CreateDataset',[type[]]@([string],[byte[]])) -and $null -eq $nativeType.GetMethod('WriteDatasetManifest',[type[]]@([string],[byte[]]))) 'no arbitrary path payload native overload'
    $wrongRole=$false
    try{$null=$manifestMethod.Invoke($scope,[object[]]@([int]1000))}catch{$wrongRole=$true}
    Assert-Test04 $wrongRole 'manifest role denied on 129'
    $script:Test04EtsCallbacks=0
    [psobject]$wrapper=Add-Member -InputObject $scope -MemberType NoteProperty -Name GgdpTest04EtsFixture -Value $true -PassThru
    $wrapper.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('CreateDataset',{ $script:Test04EtsCallbacks++;throw 'Unexpected ETS callback.' }))
    Assert-Test04 ($wrapper.PSObject.Members['GgdpTest04EtsFixture'] -is [System.Management.Automation.PSNoteProperty] -and $wrapper.PSObject.Members['CreateDataset'] -is [System.Management.Automation.PSScriptMethod]) 'retained ETS fixture members attached'
    $reader=Get-Patch02ReaderType
    $sentinel=[IO.Path]::Combine($scope.ProtectedRoot,'sentinel.bin')
    $sentinelHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($reader::ReadBounded($sentinel,4096,3000))).ToLowerInvariant()
    $bad=New-TestFileSet -OwnedScope $scope -SyntheticFixtureOnly -Count 999
    Assert-Test04 ($bad.LocalPortion -ceq 'BLOCKED' -and $bad.FileCount -eq 0 -and $bad.Stage -ceq 'Plan' -and $bad.FailureCode -ceq 'InvalidPlan') 'wrong count refused'
    $refused=$false
    try{$null=$scope.CheckCandidate('set-00\small-0050.bin',5000)}catch{$refused=$true}
    Assert-Test04 $refused 'wrong folder assignment refused by native role'
    $report=New-TestFileSet -OwnedScope $wrapper -SyntheticFixtureOnly -Count 1000 -TimeoutSeconds 80
    Write-Test04SafeFailure $report
    Assert-Test04 ($report.Status -ceq 'BLOCKED' -and $report.ActualAcceptance -ceq 'BLOCKED' -and $report.LocalPortion -ceq 'PASS' -and $report.Stage -ceq 'Complete' -and $report.FailureCode -ceq 'None' -and $report.ElapsedMilliseconds -ge 0 -and $report.FileCount -eq 1002 -and $report.NoRemote -and $report.NoExecutableRun -and $report.NoDelete -and $report.NoOverwrite) 'actual deterministic local fixture only'
    Assert-Test04 ($script:Test04EtsCallbacks -eq 0) 'native invocation bypasses ETS method'
    [long]$expectedTotal=96MB
    for($i=0;$i -lt 1000;$i++){$expectedTotal+=128+$i%257}
    Assert-Test04 ($expectedTotal -eq 100916090 -and $report.TotalBytes -eq $expectedTotal -and @($report.Rows|Where-Object {$_.Category -ceq 'small'}).Count -eq 1000) 'actual exact aggregate'
    $largeHash=$report.Rows[1000].Sha256
    $uploadHash=$report.Rows[1001].Sha256
    Assert-Test04 ($largeHash -ceq '2da490b407e66a74734e58d8601dc934a56124fefbcac4e5c93534bb5f221367' -and $uploadHash -ceq 'f7dfb9d5e99e815b071b2b3ff62f8180a724080702e9f39938178c0b89dc470e') 'independent deterministic large byte identities'
    foreach($i in @(0,49,50,999)){
        $row=$report.Rows[$i];$bytes=[byte[]]::new([int]$row.Bytes)
        for($j=0;$j -lt $bytes.Length;$j++){$bytes[$j]=[byte](($j*131+73+$i+1)%251)}
        $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
        Assert-Test04 ($row.Sha256 -ceq $hash) 'independent small byte identity'
    }
    Assert-Test04 (([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($reader::ReadBounded($sentinel,4096,3000))).ToLowerInvariant()) -ceq $sentinelHash) 'protected synthetic sentinel unchanged'
    Assert-Test04 ($clock.Elapsed.TotalSeconds -lt 110) 'outer deadline'
    Write-Host ('TEST-04 ACTUAL BLOCKED FIXTURE GATE '+([ordered]@{LocalPortion='PASS';Status='BLOCKED';ActualAcceptance='BLOCKED';SmallCount=1000;FileCount=$report.FileCount;TotalBytes=$report.TotalBytes;LargeBytes=64MB;UploadBytes=32MB;LargeSha256=$largeHash;UploadSha256=$uploadHash;DeterministicExpectationMatched=$true;EtsCallbackCount=$script:Test04EtsCallbacks;Stage=$report.Stage;FailureCode=$report.FailureCode;ElapsedMilliseconds=$report.ElapsedMilliseconds;ProtectedSentinelUnchanged=$true;NoRemote=$true;NoExecutableRun=$true}|ConvertTo-Json -Compress))
}finally{if($null -ne $scope){$scope.Dispose()}}
