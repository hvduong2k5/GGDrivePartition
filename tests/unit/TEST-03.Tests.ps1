#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/fixtures.ps1')
function Assert-Test03Unit([bool]$Condition,[string]$Label){if(-not $Condition){throw ('TEST-03: '+$Label)}}
function Expect-Test03Refusal([scriptblock]$Action){
    $refused=$false;try{$null=& $Action}catch{$refused=$true}
    Assert-Test03Unit $refused 'Unsafe or duplicate fixture refused.'
}
Expect-Test03Refusal {New-VietnameseFilename}
if(-not (Test-Test02OwningHost) -or $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-127(?:-[0-9]{3})*\z'){
    Write-Host 'TEST-03 LIVE SKIP: non-owning hosted PR; no file created.'
    return
}
# Accepted independent native exact reader; load in owning unit scope.
. (Join-Path $repo 'scripts/components/patch/PATCH-02.ps1')
$owned=New-IsolatedTestDirectory -FixtureOnly -Task 127 -TimeoutSeconds 30
$scope=$owned.OwnedScope
try {
    $names=@(Get-Test02Names)[2..3]
    Expect-Test03Refusal {$scope.CreateKnownFixture('fixture-a.bin',64,5000)}
    Expect-Test03Refusal {$scope.CreateKnownFixture($names[0],65,5000)}
    Expect-Test03Refusal {$scope.CreateKnownFixture('fixture-names.json',4,5000)}
    Expect-Test03Refusal {$scope.CreateKnownNameManifest(5000)}
    Assert-Test03Unit ($owned.LocalPortion -ceq 'PASS' -and $owned.Status -ceq 'BLOCKED') 'Private local scope without remote acceptance.'
    Expect-Test03Refusal {New-VietnameseFilename -OwnedScope ([pscustomobject]@{DataRoot=$scope.DataRoot}) -SyntheticFixtureOnly}
    $actual=New-VietnameseFilename -OwnedScope $scope -SyntheticFixtureOnly
    Assert-Test03Unit ($actual.Status -ceq 'BLOCKED' -and $actual.LocalFixtureCreated -and $actual.NfcVerified -and $actual.SpaceNameVerified -and $actual.NoRemote -and $actual.NoOverwrite -and $actual.NoDelete -and $actual.NoUserData) 'Actual local NFC fixture receipt.'
    $names=@(Get-Test02Names)[2..3]
    $reader=Get-Patch02ReaderType
    for($i=0;$i -lt 2;$i++){
        $name=$names[$i];$one=$actual.Files[$i]
        Assert-Test03Unit ([string]::Equals($one.RelativePath,$name,[StringComparison]::Ordinal) -and $name.IsNormalized([Text.NormalizationForm]::FormC) -and $name -cnotmatch '^[\x00-\x7f]+$') 'Exact Vietnamese NFC name.'
        $file=Resolve-Patch02ExactChild -Parent $scope.DataRoot -Name $name -Directory $false
        $expected=[byte[]]::new(64*($i+1))
        for($j=0;$j -lt $expected.Length;$j++){$expected[$j]=[byte](($j*131+73)%251)}
        [byte[]]$bytes=$reader::ReadBounded($file,128,10000)
        Assert-Test03Unit ([Security.Cryptography.CryptographicOperations]::FixedTimeEquals($expected,$bytes) -and $one.Bytes -eq $expected.Length) 'Actual named file bytes.'
    }
    $manifestPath=Resolve-Patch02ExactChild -Parent $scope.DataRoot -Name 'fixture-names.json' -Directory $false
    [byte[]]$manifestBytes=$reader::ReadBounded($manifestPath,4096,10000)
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $json=$utf8.GetString($manifestBytes)
    $decoded=ConvertFrom-Json -InputObject $json
    $manifestHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($manifestBytes)).ToLowerInvariant()
    Assert-Test03Unit ($manifestBytes[0] -eq 123 -and $manifestBytes[-1] -eq 10 -and $actual.Manifest.Sha256 -ceq $manifestHash -and $decoded.SyntheticOnly -and $decoded.Encoding -ceq 'UTF-8' -and $decoded.Normalization -ceq 'NFC' -and $decoded.Files.Count -eq 2) 'Actual strict UTF8 no BOM LF name manifest.'
    for($i=0;$i -lt 2;$i++){
        Assert-Test03Unit ([string]::Equals($decoded.Files[$i].RelativePath,$names[$i],[StringComparison]::Ordinal) -and $decoded.Files[$i].Sha256 -ceq $actual.Files[$i].Sha256) 'Manifest maps exact real files.'
    }
    Expect-Test03Refusal {New-VietnameseFilename -OwnedScope $scope -SyntheticFixtureOnly}
    [byte[]]$preserved=$reader::ReadBounded($manifestPath,4096,10000)
    Assert-Test03Unit ([Security.Cryptography.CryptographicOperations]::FixedTimeEquals($manifestBytes,$preserved)) 'Existing manifest unchanged.'
    $evidence=[ordered]@{Id='TEST-03';Status='BLOCKED';ActualAcceptance='BLOCKED';FixtureGateTestStatus='PASS';LocalFixtureCreated=$true;Files=$actual.Files;Manifest=$actual.Manifest;NfcVerified=$true;SpaceNameVerified=$true;StrictUtf8NoBom=$true;DuplicateRefused=$true;ExistingManifestPreserved=$true;ForgedScopeRefused=$true;DirectNativeMisuseRefused=$true;NoRemote=$true;NoUserData=$true;NoDelete=$true;NoOverwrite=$true;NoExecutableRun=$true}
    Write-Host ('TEST-03 ACTUAL LOCAL FIXTURE GATE: '+(ConvertTo-Json -InputObject $evidence -Depth 8 -Compress))
}finally{$scope.Dispose()}
