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
if(-not $IsWindows){throw 'BUILD-14 Windows fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
if(-not (Get-Command Test-ExecutableVersion -CommandType Function -ErrorAction SilentlyContinue)){throw 'Build facade missing BUILD-14.'}
function New-SyntheticVersionOutput([string]$Suffix){
    @(
        ('rclone v1.76.1'+$Suffix),
        '- os/version: Windows synthetic fixture (64 bit)',
        '- os/kernel: synthetic x86_64',
        '- os/type: windows',
        '- os/arch: amd64',
        '- go/version: go1.27.5',
        '- go/linking: static',
        '- go/tags: cmount'
    ) -join [Environment]::NewLine
}
function Expect-Build14Refused([scriptblock]$Action){
    $refused=$false
    try{$null=& $Action}catch{$refused=$true}
    if(-not $refused){throw 'Invalid version fixture accepted.'}
}
# Pure parser fixtures are not evidence of real executable execution.
$expectedSuffix=[ordered]@{stock='';core='-lite-core';plus='-lite-plus'}
foreach($profileName in $expectedSuffix.Keys){
    $fixtureOutput=(New-SyntheticVersionOutput $expectedSuffix[$profileName])+[Environment]::NewLine
    $parsed=ConvertFrom-Build14VersionOutput -StdOut $fixtureOutput -ProfileName $profileName
    if($parsed.VersionLine -cne ('rclone v1.76.1'+$expectedSuffix[$profileName]) -or $parsed.Suffix -cne $expectedSuffix[$profileName] -or
        $parsed.OS -cne 'windows' -or $parsed.Architecture -cne 'amd64' -or $parsed.Tag -cne 'v1.76.1' -or
        $parsed.GoVersion -cne 'go1.27.5' -or @($parsed.BuildTags) -cnotcontains 'cmount'){throw 'Synthetic version parser mismatch.'}
}
$sample=New-SyntheticVersionOutput '-lite-plus'
foreach($invalid in @(
    ($sample.Replace('v1.76.1-lite-plus','v1.76.1-lite-core')),
    ($sample.Replace('v1.76.1-lite-plus','v1.76.2-lite-plus')),
    ($sample.Replace('- os/type: windows','- os/type: linux')),
    ($sample.Replace('- os/arch: amd64','- os/arch: arm64')),
    ($sample.Replace('go1.27.5','go1.26.0')),
    ($sample.Replace('- go/linking: static','- go/linking: dynamic')),
    ($sample.Replace('- go/tags: cmount','- go/tags: none')),
    ($sample.Replace('Windows synthetic fixture (64 bit)',('Windows '+[char]0xfffd))),
    ($sample.Replace('- go/tags: cmount','- go/tags: cmount cmount')),
    ($sample.Replace('Windows synthetic fixture (64 bit)','unknown')),
    ($sample.Replace('- os/kernel: synthetic x86_64',('- os/kernel: synthetic '+[char]27+'x86_64'))),
    ($sample+[Environment]::NewLine+'- os/type: windows'),
    ($sample+[Environment]::NewLine+[Environment]::NewLine),
    ('yours: 1.76.1'+[Environment]::NewLine+'latest: 1.76.2'),
    ('x'*17000)
)){
    Expect-Build14Refused {ConvertFrom-Build14VersionOutput -StdOut $invalid -ProfileName plus}
}

# Metadata fixture only: exact reviewed row accepted and changed field refused;
# no inference that real artifact bytes exist or can execute from this fixture.
$reviewedStock=ConvertFrom-Json -InputObject @'
{"Profile":"stock","Artifact":"dist/rclone-stock.exe","Bytes":84347392,"Sha256":"b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d","Format":"PE32+","Machine":"amd64","MachineCode":"0x8664","OptionalMagic":"0x020b","PeOffset":128,"Sections":7,"Subsystem":3,"Tag":"v1.76.1","Commit":"90b51bb9bccc1df9ab0edb9524b30345315ab00b","RunId":"52778544880","TestedHead":"591e9ce813e05ed80330687c553b60e7aa5a9c0d","DispatchHead":"89aa3973927aa62a926b1d526a4528891b62510e","ArtifactId":"18251199063","ArtifactName":"build05-stock-rclone-591e9ce813e05ed80330687c553b60e7aa5a9c0d","ArchiveSha256":"5048cb0df26d0f3523b2ff56c92b9c7ddcba3dd4a37ea9c6d87b90bf4d5b29dd","ArchiveBytes":29662912,"BytesUnchanged":true,"NoExecution":true,"BuildExecuted":false,"RuntimeVerified":false}
'@
if(-not (Assert-Build14ReviewedArchitecture -Architecture $reviewedStock)){throw 'Reviewed architecture pin fixture failed.'}
$reviewedStock.ArtifactId='1'
Expect-Build14Refused {Assert-Build14ReviewedArchitecture -Architecture $reviewedStock}
# Actual disposable filesystem fixture; no EXE is started in ordinary CI.
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-BUILD14-'+[guid]::NewGuid().ToString('N')))).FullName
$guard=$null;$hardlink=$null
try{
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    $fixture=[IO.Directory]::CreateDirectory((Join-Path $workspace 'tests/fixtures/build14')).FullName
    $private=New-Build14PrivateProbeEnvironment -WorkspaceRoot $workspace
    if(-not (Test-PathWithinWorkspace -Path $private.Config -WorkspaceRoot $workspace) -or
        ([IO.FileInfo]::new($private.Config)).Length -ne 0 -or
        $private.Settings.RCLONE_CONFIG -cne $private.Config -or
        $private.Settings.USERPROFILE -cne $private.Home -or
        $private.Settings.Keys -contains 'GITHUB_TOKEN' -or $private.Settings.Keys -contains 'HTTP_PROXY' -or
        $private.Settings.Keys -contains 'RCLONE_CONFIG_DRIVE_TOKEN'){
        throw 'Private child environment isolation fixture failed.'
    }
    $allowed=@('SystemRoot','WINDIR','ComSpec','PATH','USERPROFILE','HOME','APPDATA','LOCALAPPDATA','TEMP','TMP','XDG_CONFIG_HOME','XDG_CACHE_HOME','RCLONE_CONFIG','RCLONE_CACHE_DIR','RCLONE_TEMP_DIR')
    if(@($private.Settings.Keys).Count -ne $allowed.Count -or @($private.Settings.Keys|Where-Object {$allowed -cnotcontains $_}).Count -ne 0){throw 'Unexpected inherited child environment key.'}
    $data=[Text.Encoding]::UTF8.GetBytes('guard fixture only; never executable')
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($data)).ToLowerInvariant()
    $file=Join-Path $fixture 'guard.bin'
    [IO.File]::WriteAllBytes($file,$data)
    $guard=Open-Build14ArtifactGuard -Path $file
    if((Get-Build14GuardHash -Stream $guard -ExpectedBytes $data.Length) -cne $digest){throw 'Guard hash mismatch.'}
    $denied=$false;$writer=$null
    try{$writer=[IO.File]::Open($file,'Open','Write','ReadWrite')}catch{$denied=$true}
    finally{if($null -ne $writer){$writer.Dispose()}}
    if(-not $denied){throw 'Guard failed to deny concurrent write.'}
    if((Get-Build14GuardHash -Stream $guard -ExpectedBytes $data.Length) -cne $digest){throw 'Guard bytes changed.'}
    $guard.Dispose();$guard=$null
    $sentinel=Join-Path $protected 'sentinel.bin'
    [IO.File]::WriteAllBytes($sentinel,$data)
    $hardlink=Join-Path $fixture 'hardlink.bin'
    $null=New-Item -ItemType HardLink -Path $hardlink -Target $sentinel -ErrorAction Stop
    Expect-Build14Refused {$one=Open-Build14ArtifactGuard -Path $hardlink;try{}finally{$one.Dispose()}}
    [IO.File]::Delete($hardlink);$hardlink=$null
    $blocked=Test-ExecutableVersion -Path $file -WorkspaceRoot $workspace -LabRoot $fixtureLab -ProtectedRoots @($protected)
    if($blocked.Status -cne 'BLOCKED' -or $blocked.InvocationAttempted -or $blocked.ExecutionVerified){throw 'Unapproved version execution did not fail closed.'}
    if((Get-Sha256 -Path $sentinel) -cne $digest){throw 'Protected fixture modified.'}
    Write-Output 'FIXTURE BUILD-14 PASS: synthetic exact version/OS/arch/tag parser, private environment, read-only single-link guard, unapproved invocation refusal; no EXE executed.'
}finally{
    if($null -ne $guard){$guard.Dispose()}
    if($null -ne $hardlink -and [IO.File]::Exists($hardlink)){[IO.File]::Delete($hardlink)}
    [IO.Directory]::Delete($base,$true)
}
if($Live){
    if(-not (Test-Build14ApprovedRuntimeLab) -or [string]::IsNullOrWhiteSpace($ArtifactWorkspaceRoot) -or
        [string]::IsNullOrWhiteSpace($LabRoot) -or $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1){
        throw 'BLOCKED: explicit approved hosted version-only artifact execution lab required.'
    }
    $canonical=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $names=[ordered]@{stock='rclone-stock.exe';core='rclone-lite-core.exe';plus='rclone-lite-plus.exe'}
    $records=[Collections.Generic.List[object]]::new()
    foreach($profileName in $names.Keys){
        $file=[IO.Path]::Combine($canonical,'dist',$names[$profileName])
        $verified=Test-ExecutableVersion -Path $file -WorkspaceRoot $canonical -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ApprovedDisposableLab
        if($verified.Status -cne 'PASS' -or $verified.Profile -cne $profileName -or $verified.VersionExitCode -ne 0 -or
            -not $verified.ExecutionVerified -or -not $verified.VerifiedInputUnchanged -or -not $verified.PrivateConfigUnchanged -or
            -not $verified.RuntimeVerified -or $verified.MountRuntimeVerified -or -not $verified.NoRemoteCommand -or
            $verified.ObservedVersion.VersionLine -cne ('rclone v1.76.1'+$expectedSuffix[$profileName]) -or
            $verified.ObservedVersion.OS -cne 'windows' -or $verified.ObservedVersion.Architecture -cne 'amd64'){
            Write-Output ('ACTUAL BUILD-14 REFUSED: profile='+$profileName+' stage='+$verified.Stage+' status='+$verified.Status)
            throw 'Actual version-only probe did not pass.'
        }
        $records.Add($verified)
    }
    if($records.Count -ne 3){throw 'All three physically materialized accepted EXEs required.'}
    $proof=[ordered]@{
        Id='BUILD-14';Status='PASS';Task='094';Head=$env:GGDP_RUNTIME_LAB_SHA;Branch=$env:GGDP_RUNTIME_LAB_BRANCH
        DispatchHead=$env:GITHUB_SHA;RunId=$env:GITHUB_RUN_ID;Results=$records.ToArray()
        VersionOnly=$true;MountRuntimeVerified=$false;NoRemoteCommand=$true;NoInstall=$true;NoBuild=$true
    }
    $evidence=[IO.Path]::Combine($canonical,'reports','build','BUILD-14.actual.json')
    if(-not (Test-PathWithinWorkspace -Path $evidence -WorkspaceRoot $canonical) -or [IO.File]::Exists($evidence) -or [IO.Directory]::Exists($evidence)){
        throw 'Fresh private version evidence path required.'
    }
    Write-JsonFile -Path $evidence -Data $proof
    Write-Output ('ACTUAL BUILD-14 PASS: '+(ConvertTo-Json -InputObject $proof -Depth 12 -Compress))
}else{
    Write-Output 'LIVE SKIP BUILD-14: ordinary CI never executes rclone; actual version-only manual disposable lab required.'
}
Write-Output 'PASS BUILD-14: strict version parser and guarded execution policy.'
