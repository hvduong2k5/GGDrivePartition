#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/fixtures.ps1')
function Assert-Test05([bool]$Ok,[string]$Code){if(-not $Ok){throw ('TEST-05 fixture: '+$Code)}}
function Write-Test05SafeFailure([object]$Receipt){
    if($Receipt.LocalPortion -cne 'PASS'){
        $stage=if($Receipt.Stage -cin @('Plan','Capability','NativeInvoke','Receipt','Complete')){$Receipt.Stage}else{'Unknown'}
        $code=if($Receipt.FailureCode -cin @('InvalidPlan','CapabilityRefused','NativeDeadline','NativeGuardOrIoRefused','ReceiptMismatch','None')){$Receipt.FailureCode}else{'Unknown'}
        $ms=if($Receipt.ElapsedMilliseconds -is [long] -and $Receipt.ElapsedMilliseconds -ge 0){$Receipt.ElapsedMilliseconds}else{-1}
        Write-Host ('TEST-05 LOCAL FIXTURE FAILURE '+([ordered]@{Stage=$stage;FailureCode=$code;ElapsedMilliseconds=$ms}|ConvertTo-Json -Compress))
    }
}
$owning=$IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:GITHUB_EVENT_NAME -ceq 'pull_request' -and
    $env:GITHUB_REPOSITORY -ceq 'hvduong2k5/GGDrivePartition' -and $env:GITHUB_BASE_REF -ceq 'main' -and
    $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:RUNNER_OS -ceq 'Windows' -and
    [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -ceq 'X64' -and
    $env:GITHUB_HEAD_REF -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GITHUB_HEAD_REF -cmatch '-130(?:-|\z)'
$clock=[Diagnostics.Stopwatch]::StartNew()
$denied=New-TestHashManifest
Assert-Test05 ($denied.Status -ceq 'BLOCKED' -and $denied.LocalPortion -ceq 'BLOCKED' -and $denied.Stage -ceq 'Capability' -and $denied.FailureCode -ceq 'CapabilityRefused' -and $denied.ElapsedMilliseconds -ge 0) 'no capability pure refusal'
if(-not $owning){Write-Host 'LIVE SKIP TEST-05: actual owned local dataset manifest requires exact owning hosted PR -130.';return}
. (Join-Path $repo 'scripts/components/patch/PATCH-02.ps1')
$scope=$null
try{
    $receipt=New-IsolatedTestDirectory -FixtureOnly -Task 130 -TimeoutSeconds 20
    Assert-Test05 ($receipt.LocalPortion -ceq 'PASS' -and $receipt.Status -ceq 'BLOCKED') 'actual owned local capability'
    $scope=$receipt.OwnedScope
    $reader=Get-Patch02ReaderType
    $sentinel=[IO.Path]::Combine($scope.ProtectedRoot,'sentinel.bin')
    $sentinelHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($reader::ReadBounded($sentinel,4096,3000))).ToLowerInvariant()
    $missing=New-TestHashManifest -OwnedScope $scope -SyntheticFixtureOnly -TimeoutSeconds 10
    Assert-Test05 ($missing.LocalPortion -ceq 'BLOCKED' -and $missing.Stage -ceq 'NativeInvoke' -and $missing.FailureCode -ceq 'NativeGuardOrIoRefused' -and -not $missing.ManifestReadbackVerified) 'missing dataset refused'
    $dataset=New-TestFileSet -OwnedScope $scope -SyntheticFixtureOnly -TimeoutSeconds 45
    Write-Test05SafeFailure $dataset
    Assert-Test05 ($dataset.LocalPortion -ceq 'PASS' -and $dataset.Stage -ceq 'Complete' -and $dataset.FailureCode -ceq 'None' -and $dataset.ElapsedMilliseconds -ge 0 -and $dataset.FileCount -eq 1002) 'fresh owned dataset'
    $largeHash=$dataset.Rows[1000].Sha256
    $uploadHash=$dataset.Rows[1001].Sha256
    Assert-Test05 ($dataset.TotalBytes -eq 100916090 -and $largeHash -ceq '2da490b407e66a74734e58d8601dc934a56124fefbcac4e5c93534bb5f221367' -and $uploadHash -ceq 'f7dfb9d5e99e815b071b2b3ff62f8180a724080702e9f39938178c0b89dc470e') 'independent deterministic large byte identities'
    $script:Test05EtsCallbacks=0
    [psobject]$wrapper=Add-Member -InputObject $scope -MemberType NoteProperty -Name GgdpTest05EtsFixture -Value $true -PassThru
    $wrapper.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('WriteDatasetManifest',{ $script:Test05EtsCallbacks++;throw 'Unexpected ETS callback.' }))
    Assert-Test05 ($wrapper.PSObject.Members['GgdpTest05EtsFixture'] -is [System.Management.Automation.PSNoteProperty] -and $wrapper.PSObject.Members['WriteDatasetManifest'] -is [System.Management.Automation.PSScriptMethod]) 'retained ETS fixture members attached'
    $remaining=[int][Math]::Floor(105-$clock.Elapsed.TotalSeconds)
    if($remaining -lt 10){throw 'Actual manifest remaining budget unavailable.'}
    $proof=New-TestHashManifest -OwnedScope $wrapper -SyntheticFixtureOnly -TimeoutSeconds ([Math]::Min(55,$remaining))
    Write-Test05SafeFailure $proof
    Assert-Test05 ($proof.Status -ceq 'BLOCKED' -and $proof.ActualAcceptance -ceq 'BLOCKED' -and $proof.LocalPortion -ceq 'PASS' -and $proof.Stage -ceq 'Complete' -and $proof.FailureCode -ceq 'None' -and $proof.ElapsedMilliseconds -ge 0 -and $proof.ManifestReadbackVerified -and $proof.FileCount -eq 1002 -and $proof.TotalBytes -eq $dataset.TotalBytes -and $proof.RelativeManifest -ceq 'tests/manifest.json') 'actual local manifest only'
    Assert-Test05 ($script:Test05EtsCallbacks -eq 0) 'native invocation bypasses ETS method'
    Assert-Test05 ($scope.CheckCandidate('tests\manifest.json',5000)) 'exact owned manifest'
    $reader=Get-Patch02ReaderType
    $path=[IO.Path]::Combine($scope.DataRoot,'tests','manifest.json')
    $bytes=$reader::ReadBounded($path,262144,5000)
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    $json=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    $doc=ConvertFrom-Json -InputObject $json -AsHashtable -Depth 10
    Assert-Test05 ($bytes.Length -eq 159377 -and $hash -ceq '496297a2e0991efb8ce658fc20c0eaaeea6803b02a87425e5c810d28ab078f10' -and $hash -ceq $proof.ManifestSha256 -and $doc.fileCount -eq 1002 -and $doc.files.Count -eq 1002 -and $doc.syntheticOnly -and $doc.actualAcceptance -ceq 'BLOCKED') 'independent actual manifest bytes'
    $map=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach($row in $dataset.Rows){$map.Add($row.RelativePath,$row)}
    $previous=$null
    foreach($row in $doc.files){
        Assert-Test05 ($map.ContainsKey($row.relativePath) -and ($null -eq $previous -or [string]::CompareOrdinal($previous,$row.relativePath) -lt 0)) 'exact sorted relative names'
        $origin=$map[$row.relativePath]
        Assert-Test05 ($origin.Bytes -eq $row.bytes -and $origin.Seed -eq $row.seed -and [string]::Equals($origin.Category,$row.category,[StringComparison]::Ordinal) -and $origin.Sha256 -ceq $row.sha256) 'fresh hash and seed match'
        $previous=$row.relativePath
    }
    $repeat=New-TestHashManifest -OwnedScope $scope -SyntheticFixtureOnly -TimeoutSeconds 10
    Assert-Test05 ($repeat.LocalPortion -ceq 'BLOCKED' -and $repeat.Stage -ceq 'NativeInvoke' -and $repeat.FailureCode -ceq 'NativeGuardOrIoRefused' -and -not $repeat.ManifestReadbackVerified) 'existing manifest refused'
    Assert-Test05 (([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($reader::ReadBounded($path,262144,5000))).ToLowerInvariant()) -ceq $hash) 'prior manifest unchanged'
    Assert-Test05 (([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($reader::ReadBounded($sentinel,4096,3000))).ToLowerInvariant()) -ceq $sentinelHash) 'protected synthetic sentinel unchanged'
    Assert-Test05 ($clock.Elapsed.TotalSeconds -lt 110) 'outer deadline'
    Write-Host ('TEST-05 ACTUAL BLOCKED FIXTURE GATE '+([ordered]@{Status='BLOCKED';ActualAcceptance='BLOCKED';LocalPortion='PASS';FileCount=1002;TotalBytes=$proof.TotalBytes;ManifestBytes=$bytes.Length;ManifestSha256=$hash;LargeSha256=$largeHash;UploadSha256=$uploadHash;DeterministicExpectationMatched=$true;EtsCallbackCount=$script:Test05EtsCallbacks;Stage=$proof.Stage;FailureCode=$proof.FailureCode;ElapsedMilliseconds=$proof.ElapsedMilliseconds;DatasetElapsedMilliseconds=$dataset.ElapsedMilliseconds;NativeReadbackVerified=$true;ProtectedSentinelUnchanged=$true;NoRemote=$true;NoExecutableRun=$true}|ConvertTo-Json -Compress))
}finally{if($null -ne $scope){$scope.Dispose()}}
