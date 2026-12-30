#requires -Version 7.2
[CmdletBinding()]
param(
    [switch]$Live,
    [string]$ArtifactWorkspaceRoot,
    [string]$LabRoot,
    [object[]]$ProtectedRoots
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'BUILD-10 Windows parser fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
if(-not (Get-Command Get-BinaryArchitecture -CommandType Function -ErrorAction SilentlyContinue)){throw 'BUILD-10 build facade unavailable.'}
function Set-FixtureU16([byte[]]$Bytes,[int]$Offset,[uint16]$Value){
    [Array]::Copy([BitConverter]::GetBytes($Value),0,$Bytes,$Offset,2)
}
function Set-FixtureU32([byte[]]$Bytes,[int]$Offset,[uint32]$Value){
    [Array]::Copy([BitConverter]::GetBytes($Value),0,$Bytes,$Offset,4)
}
function New-SyntheticPe {
    # Header+single synthetic executable .text section for parser tests only.
    # No native program, no code execution; never call this an accepted EXE.
    $buffer=[byte[]]::new(1024)
    Set-FixtureU16 $buffer 0 0x5a4d
    Set-FixtureU32 $buffer 0x3c 0x80
    Set-FixtureU32 $buffer 0x80 0x00004550
    Set-FixtureU16 $buffer 0x84 0x8664
    Set-FixtureU16 $buffer 0x86 1
    Set-FixtureU16 $buffer 0x94 240
    Set-FixtureU16 $buffer 0x96 0x22
    $opt=0x98
    Set-FixtureU16 $buffer $opt 0x20b
    Set-FixtureU32 $buffer ($opt+16) 0x1000
    Set-FixtureU32 $buffer ($opt+32) 0x1000
    Set-FixtureU32 $buffer ($opt+36) 0x200
    Set-FixtureU32 $buffer ($opt+56) 0x2000
    Set-FixtureU32 $buffer ($opt+60) 0x200
    Set-FixtureU16 $buffer ($opt+68) 3
    Set-FixtureU32 $buffer ($opt+108) 16
    $section=$opt+240
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('.text'),0,$buffer,$section,5)
    Set-FixtureU32 $buffer ($section+8) 0x200
    Set-FixtureU32 $buffer ($section+12) 0x1000
    Set-FixtureU32 $buffer ($section+16) 0x200
    Set-FixtureU32 $buffer ($section+20) 0x200
    Set-FixtureU32 $buffer ($section+36) 0x60000020
    return ,$buffer
}
function Get-FixtureSha([byte[]]$Bytes){
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
}
function Expect-Build10Refused([scriptblock]$Action){
    $refused=$false
    try{$null=& $Action}catch{$refused=$true}
    if(-not $refused){throw 'Malformed or unsafe PE fixture was accepted.'}
}
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-BUILD10-'+[guid]::NewGuid().ToString('N')))).FullName
$hardlink=$null;$junction=$null
try{
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'private-lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    $fixture=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/build10')).FullName
    $validBytes=New-SyntheticPe
    $validSha=Get-FixtureSha $validBytes
    $good=Join-Path $fixture 'valid-synthetic.bin'
    [IO.File]::WriteAllBytes($good,$validBytes)
    $i=Invoke-Build10PeReader -Path $good -ExpectedSHA256 $validSha -ExpectedBytes $validBytes.Length
    if($i.Format -cne 'PE32+' -or $i.Machine -cne 'amd64' -or $i.MachineCode -ne 0x8664 -or $i.OptionalMagic -ne 0x20b -or
        $i.PeOffset -ne 0x80 -or $i.Sections -ne 1 -or $i.Bytes -ne 1024 -or $i.Sha256 -cne $validSha){
        throw 'Valid synthetic PE64 header not recognized.'
    }
    foreach($variant in @('text','truncated','bad-offset','far-offset','bad-signature','pe32','x86','arm64','missing-executable-flag','dll','bad-optional-size','no-sections','bad-raw-extent','bad-entry')){
        $bad=[byte[]]$validBytes.Clone()
        switch($variant){
            'text' {$bad=[Text.Encoding]::UTF8.GetBytes('synthetic text, not PE')}
            'truncated' {$bad=[byte[]]::new(128);[Array]::Copy($validBytes,0,$bad,0,128)}
            'bad-offset' {Set-FixtureU32 $bad 0x3c 0x20}
            'far-offset' {Set-FixtureU32 $bad 0x3c ([uint32]4294967280)}
            'bad-signature' {Set-FixtureU32 $bad 0x80 0x12345678}
            'pe32' {Set-FixtureU16 $bad 0x98 0x10b}
            'x86' {Set-FixtureU16 $bad 0x84 0x14c}
            'arm64' {Set-FixtureU16 $bad 0x84 0xaa64}
            'missing-executable-flag' {Set-FixtureU16 $bad 0x96 0x20}
            'dll' {Set-FixtureU16 $bad 0x96 0x2022}
            'bad-optional-size' {Set-FixtureU16 $bad 0x94 2}
            'no-sections' {Set-FixtureU16 $bad 0x86 0}
            'bad-raw-extent' {Set-FixtureU32 $bad (0x98+240+20) ([uint32]4294967280)}
            'bad-entry' {Set-FixtureU32 $bad (0x98+16) 0x500}
        }
        $badPath=Join-Path $fixture ($variant+'.bin')
        [IO.File]::WriteAllBytes($badPath,$bad)
        $badSha=Get-FixtureSha $bad
        # Correct hash of each malformed file forces failure on format, not
        # merely an intentionally mismatched checksum.
        Expect-Build10Refused {Invoke-Build10PeReader -Path $badPath -ExpectedSHA256 $badSha -ExpectedBytes $bad.Length}
    }
    Expect-Build10Refused {Invoke-Build10PeReader -Path $good -ExpectedSHA256 ('0'*64) -ExpectedBytes $validBytes.Length}
    Expect-Build10Refused {Invoke-Build10PeReader -Path $good -ExpectedSHA256 $validSha -ExpectedBytes ($validBytes.Length+1)}
    $sentinel=Join-Path $protected 'synthetic-protected.bin'
    [IO.File]::WriteAllBytes($sentinel,$validBytes)
    $hardlink=Join-Path $fixture 'linked.bin'
    $null=New-Item -ItemType HardLink -Path $hardlink -Target $sentinel -ErrorAction Stop
    Expect-Build10Refused {Invoke-Build10PeReader -Path $hardlink -ExpectedSHA256 $validSha -ExpectedBytes $validBytes.Length}
    [IO.File]::Delete($hardlink);$hardlink=$null
    $junction=Join-Path $fixture 'linked-parent'
    $null=New-Item -ItemType Junction -Path $junction -Target $protected -ErrorAction Stop
    Expect-Build10Refused {Resolve-Build10ExactChild -Parent $fixture -Name 'linked-parent' -Directory $true}
    [IO.Directory]::Delete($junction,$false);$junction=$null
    Expect-Build10Refused {Resolve-Build10ExactChild -Parent $fixture -Name 'VALID-SYNTHETIC.BIN' -Directory $false}
    Expect-Build10Refused {Resolve-Build10ExactChild -Parent $fixture -Name 'missing.bin' -Directory $false}
    Expect-Build10Refused {Get-BinaryArchitecture -Path (Join-Path $protected 'rclone-stock.exe') -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected)}
    Expect-Build10Refused {Get-BinaryArchitecture -Path (Join-Path $workspace 'dist/RCLONE-STOCK.EXE') -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected)}
    if((Get-Sha256 -Path $good) -cne $validSha -or (Get-Sha256 -Path $sentinel) -cne $validSha){throw 'Synthetic/protected fixture mutated.'}
    Write-Output 'FIXTURE BUILD-10 PASS: synthetic PE32+ AMD64, malformed header/offset/section/machine/PE32 and scope/hardlink/reparse refusals; no binary execution.'
}finally{
    if($null -ne $hardlink -and [IO.File]::Exists($hardlink)){[IO.File]::Delete($hardlink)}
    if($null -ne $junction -and [IO.Directory]::Exists($junction)){[IO.Directory]::Delete($junction,$false)}
    [IO.Directory]::Delete($base,$true)
}

if($Live){
    # The approved artifact-validation lab supplies all three physically
    # materialized outputs of accepted #88. Never fetch arbitrary URLs,
    # reconstruct binaries or call a build/executable in this task.
    if($env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
        $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
        $env:GGDP_ARTIFACT_APPROVED -cne 'true' -or $env:GGDP_ARTIFACT_TASK -cnotin @('090','089-090-092') -or
        $env:GGDP_ARTIFACT_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_ARTIFACT_BRANCH -cnotmatch '-090(?:-|\z)' -or
        $env:GGDP_ARTIFACT_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64' -or
        [string]::IsNullOrWhiteSpace($ArtifactWorkspaceRoot) -or [string]::IsNullOrWhiteSpace($LabRoot) -or
        $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1){
        throw 'BLOCKED: approved isolated hosted artifact materialization lab required.'
    }
    # Exact reviewed #88 report blob c25cccb49fa0c0a8bfacab911a6742e1ec4e5416,
    # actualVerifiedMetadata.Artifacts cross-checked against Transfers (same
    # source runs, ZIP identities and single EXE member). Read-only actual
    # evaluation never substitutes fixtures or metadata for obtained bytes.
    $reviewedJson=@'
[{"Id":"BUILD-08","Status":"PASS","Profile":"stock","Artifact":"dist/rclone-stock.exe","Bytes":84347392,"Sha256":"b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d","RunId":"52778544880","TestedHead":"591e9ce813e05ed80330687c553b60e7aa5a9c0d","DispatchHead":"89aa3973927aa62a926b1d526a4528891b62510e","ArtifactId":"18251199063","ArchiveBytes":29662912,"ArchiveSha256":"5048cb0df26d0f3523b2ff56c92b9c7ddcba3dd4a37ea9c6d87b90bf4d5b29dd","NoExecution":true,"Member":"rclone-stock.exe"},{"Id":"BUILD-08","Status":"PASS","Profile":"core","Artifact":"dist/rclone-lite-core.exe","Bytes":26610688,"Sha256":"a76f24c8a8e344fca8a3bb16469c2aa579fbebf9b9cea4245e5616f7a5689a06","RunId":"52804085882","TestedHead":"c58eeef2b98804b0442b3e30571bfe1fe8023265","DispatchHead":"081c7029b5f154ecce3cd9ecfae5f5458f6b75fe","ArtifactId":"18263312802","ArchiveBytes":10118831,"ArchiveSha256":"ee5b6a79fd4eed4463567dc0a7306e1f1a9ef1f61962936e9cc8f67a4581ddb1","NoExecution":true,"Member":"rclone-lite-core.exe"},{"Id":"BUILD-08","Status":"PASS","Profile":"plus","Artifact":"dist/rclone-lite-plus.exe","Bytes":26883584,"Sha256":"f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c","RunId":"52804144988","TestedHead":"c58eeef2b98804b0442b3e30571bfe1fe8023265","DispatchHead":"081c7029b5f154ecce3cd9ecfae5f5458f6b75fe","ArtifactId":"18261389592","ArchiveBytes":10212146,"ArchiveSha256":"0de2b15c3a7a31a6c42b8a2bba61dd7552fa93624f4a25841c74557c5e266f98","NoExecution":true,"Member":"rclone-lite-plus.exe"}]
'@
    $reviewedRows=@(ConvertFrom-Json -InputObject $reviewedJson -Depth 8)
    if($reviewedRows.Count -ne 3){throw 'Reviewed BUILD-08 identities missing.'}
    $observations=[Collections.Generic.List[object]]::new()
    $expectedNames=[ordered]@{stock='rclone-stock.exe';core='rclone-lite-core.exe';plus='rclone-lite-plus.exe'}
    foreach($profileName in $expectedNames.Keys){
        $file=[IO.Path]::Combine($ArtifactWorkspaceRoot,'dist',$expectedNames[$profileName])
        $before=Test-ExecutableExists -Path $file -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $reviewed=@($reviewedRows | Where-Object { $_.Profile -ceq $profileName })
        if($reviewed.Count -ne 1 -or $reviewed[0].Member -cne $expectedNames[$profileName] -or
            $before.Status -cne 'PASS' -or $before.Profile -cne $profileName){throw 'Accepted real BUILD-08 artifact unavailable.'}
        foreach($field in @('Id','Status','Profile','Artifact','Bytes','Sha256','RunId','TestedHead','DispatchHead','ArtifactId','ArchiveBytes','ArchiveSha256','NoExecution')){
            if($before.$field -cne $reviewed[0].$field){throw "Fresh BUILD-08 receipt differs from reviewed actual $field."}
        }
        $pe=Get-BinaryArchitecture -Path $file -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $after=Test-ExecutableExists -Path $file -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        if($after.Status -cne 'PASS' -or $before.Sha256 -cne $after.Sha256 -or $before.Bytes -ne $after.Bytes -or
            $pe.Status -cne 'PASS' -or $pe.Profile -cne $profileName -or $pe.Machine -cne 'amd64' -or $pe.Format -cne 'PE32+' -or
            $pe.MachineCode -cne '0x8664' -or $pe.OptionalMagic -cne '0x020b' -or $pe.Sha256 -cne $before.Sha256 -or
            $pe.Bytes -ne $before.Bytes -or $pe.RunId -ne $before.RunId -or $pe.ArtifactId -ne $before.ArtifactId -or
            -not $pe.NoExecution -or $pe.RuntimeVerified -or $pe.BuildExecuted){throw 'Real PE architecture/accepted artifact identity mismatch.'}
        foreach($field in @('Profile','Artifact','Bytes','Sha256','RunId','TestedHead','DispatchHead','ArtifactId','ArchiveBytes','ArchiveSha256','NoExecution')){
            if($after.$field -cne $reviewed[0].$field -or $pe.$field -cne $reviewed[0].$field){throw "Postcheck or PE identity differs from reviewed actual $field."}
        }
        $observations.Add([pscustomobject][ordered]@{
            Profile=$profileName;Artifact=$pe.Artifact;Bytes=$pe.Bytes;Sha256=$pe.Sha256;Format=$pe.Format;Machine=$pe.Machine;
            MachineCode=$pe.MachineCode;OptionalMagic=$pe.OptionalMagic;PeOffset=$pe.PeOffset;Sections=$pe.Sections;Subsystem=$pe.Subsystem;
            Tag=$pe.Tag;Commit=$pe.Commit;RunId=$pe.RunId;TestedHead=$pe.TestedHead;DispatchHead=$pe.DispatchHead;
            ArtifactId=$pe.ArtifactId;ArtifactName=$pe.ArtifactName;ArchiveSha256=$pe.ArchiveSha256;ArchiveBytes=$pe.ArchiveBytes;
            BytesUnchanged=$true;NoExecution=$true;BuildExecuted=$false;RuntimeVerified=$false
        })
    }
    if($observations.Count -ne 3){throw 'All three real artifacts required.'}
    Write-Output ('ACTUAL BUILD-10 PASS: '+(ConvertTo-Json -InputObject $observations.ToArray() -Depth 8 -Compress))
} else {
    Write-Output 'LIVE SKIP BUILD-10: synthetic parser fixtures do not verify real stock/Core/Plus artifacts; approved read-only artifact lab required.'
}
Write-Output 'PASS BUILD-10: bounded PE header and identity parser; no executable launch.'
