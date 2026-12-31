#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'tests/fixtures.ps1')
function Assert-Test02Unit([bool]$Condition,[string]$Label){if(-not $Condition){throw ('TEST-02: '+$Label)}}
function Expect-Test02Refusal([scriptblock]$Action){
    $refused=$false
    try{$null=& $Action}catch{$refused=$true}
    Assert-Test02Unit $refused 'Unsafe or occupied fixture rejected.'
}
Expect-Test02Refusal {New-TestFile -Size 4 -Path 'fixture-a.bin'}
if(-not (Test-Test02OwningHost) -or $env:GITHUB_HEAD_REF -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})*-118(?:-[0-9]{3})*\z'){
    Write-Host 'TEST-02 LIVE SKIP: non-owning hosted PR; no file created.'
    return
}
# Accepted independent native exact reader; load in owning unit scope.
. (Join-Path $repo 'scripts/components/patch/PATCH-02.ps1')
$owned=New-IsolatedTestDirectory -FixtureOnly -Task 118 -TimeoutSeconds 30
$scope=$owned.OwnedScope
try{
    $nativeScope=[Ggdp.Test01.OwnedScope]
    $public=[Reflection.BindingFlags]'Public,Instance,Static,DeclaredOnly'
    Assert-Test02Unit ($null -eq $nativeScope.GetMethod('Create',$public) -and $null -eq $nativeScope.GetMethod('WriteKnownFixture',$public) -and
        $null -ne $nativeScope.GetMethod('CreateKnownFixture',[type[]]@([string],[int],[int])) -and
        $null -ne $nativeScope.GetMethod('CreateKnownNameManifest',[type[]]@([int]))) 'Only role-bound known native APIs exposed.'
    Assert-Test02Unit (-not ('Ggdp.Test02.ExactFixture' -as [type])) 'No separate arbitrary native path and bytes mutator.'
    Expect-Test02Refusal {$scope.CreateKnownFixture('C:\fixture-a.bin',4,5000)}
    Expect-Test02Refusal {$scope.CreateKnownFixture('..\fixture-a.bin',4,5000)}
    Expect-Test02Refusal {$scope.CreateKnownFixture('fixture-a.bin',1048577,5000)}
    Expect-Test02Refusal {$scope.CreateKnownNameManifest(5000)}
    Assert-Test02Unit ($owned.LocalPortion -ceq 'PASS' -and $owned.Status -ceq 'BLOCKED') 'Private local scope without remote acceptance.'
    foreach($bad in @(-1,1048577,'4',4.5)){
        Expect-Test02Refusal {New-TestFile -Size $bad -Path 'fixture-a.bin' -OwnedScope $scope -SyntheticFixtureOnly}
    }
    foreach($bad in @('..\fixture-a.bin','C:\fixture-a.bin','FIXTURE-A.BIN','fixture-a.bin:stream','fixture-a.bin.','fixture-a.bin ')){
        Expect-Test02Refusal {New-TestFile -Size 4 -Path $bad -OwnedScope $scope -SyntheticFixtureOnly}
    }
    Expect-Test02Refusal {New-TestFile -Size 4 -Path 'fixture-a.bin' -OwnedScope ([pscustomobject]@{DataRoot=$scope.DataRoot}) -SyntheticFixtureOnly}
    $a=New-TestFile -Size 65537 -Path 'fixture-a.bin' -OwnedScope $scope -SyntheticFixtureOnly
    $b=New-TestFile -Size 65537 -Path 'fixture-b.bin' -OwnedScope $scope -SyntheticFixtureOnly
    $reader=Get-Patch02ReaderType
    $expected=[byte[]]::new(65537)
    for($i=0;$i -lt $expected.Length;$i++){$expected[$i]=[byte](($i*131+73)%251)}
    $sha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($expected)).ToLowerInvariant()
    foreach($one in @($a,$b)){
        Assert-Test02Unit ($one.Status -ceq 'BLOCKED' -and $one.LocalFixtureCreated -and $one.NoRemote -and $one.NoUserData -and $one.NoExecutableRun -and
            $one.File.Bytes -eq $expected.Length -and $one.File.Sha256 -ceq $sha -and $one.File.CreateNew -and $one.File.FileIdentityVerified) 'Actual native receipt.'
        $file=Resolve-Patch02ExactChild -Parent $scope.DataRoot -Name $one.File.RelativePath -Directory $false
        [byte[]]$actual=$reader::ReadBounded($file,65537,10000)
        Assert-Test02Unit ([Security.Cryptography.CryptographicOperations]::FixedTimeEquals($expected,$actual)) 'Independent exact bytes.'
    }
    Expect-Test02Refusal {New-TestFile -Size 1 -Path 'fixture-a.bin' -OwnedScope $scope -SyntheticFixtureOnly}
    [byte[]]$preserved=$reader::ReadBounded((Resolve-Patch02ExactChild -Parent $scope.DataRoot -Name 'fixture-a.bin' -Directory $false),65537,10000)
    Assert-Test02Unit ([Security.Cryptography.CryptographicOperations]::FixedTimeEquals($expected,$preserved)) 'Existing bytes unchanged.'
    $evidence=[ordered]@{Id='TEST-02';Status='BLOCKED';ActualAcceptance='BLOCKED';FixtureGateTestStatus='PASS';LocalFixtureCreated=$true;Seed=73;Generator=$a.Generator;Files=@($a.File,$b.File);DeterministicBytesVerified=$true;OverwriteRefused=$true;InvalidSizeAndPathRefused=$true;ForgedScopeRefused=$true;DirectNativeMisuseRefused=$true;NoArbitraryNativeWriter=$true;NoRemote=$true;NoUserData=$true;NoExecutableRun=$true;NoDelete=$true}
    Write-Host ('TEST-02 ACTUAL LOCAL FIXTURE GATE: '+(ConvertTo-Json -InputObject $evidence -Depth 8 -Compress))
}finally{$scope.Dispose()}
