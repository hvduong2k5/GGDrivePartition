#requires -Version 7.2
[CmdletBinding()]
param(
    [switch]$Live,
    [string]$ArtifactWorkspaceRoot,
    [string]$LabRoot,
    [object[]]$ProtectedRoots
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
foreach ($name in @('Get-ConfiguredRemotes','Get-ConfigLocation','Read-Auth02FixtureRemoteNames','Get-Auth02FixtureFacts','Get-Auth02ExpectedFixture','Test-Auth02ApprovedLab')) {
    if (-not (Get-Command -Name $name -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted mount/build facade missing $name." }
}
function Assert-RemoteCase([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "AUTH-02 fixture failed: $Label" } }
function Expect-RemoteRefused([scriptblock]$Action,[string]$Label) {
    $failed=$false;try { $null=& $Action } catch { $failed=$true }
    Assert-RemoteCase $failed $Label
}
if (-not $IsWindows) { throw 'BLOCKED: Windows private fixture environment required.' }
$empty=Read-Auth02FixtureRemoteNames -Text '' -FixtureKind empty
Assert-RemoteCase ($empty.Count -eq 0 -and $empty.Names.Count -eq 0) 'empty output gives empty list'
foreach ($newLine in @("`n","`r`n")) {
    $parsed=Read-Auth02FixtureRemoteNames -Text ('ggdp_fixture_local:'+$newLine+'ggdp_fixture_drive:'+$newLine) -FixtureKind synthetic
    Assert-RemoteCase ($parsed.Count -eq 2 -and ($parsed.Names -join '|') -ceq 'ggdp_fixture_drive|ggdp_fixture_local') 'synthetic exact aliases plain text, ordinal order'
}
foreach ($invalid in @($null,32,'',('ggdp_fixture_drive:'+"`n"),('ggdp_fixture_drive:'+"`n"+'ggdp_fixture_drive:'+"`n"),
    ('ggdp_fixture_drive:'+"`n"+'ggdp_fixture_local:'),('ggdp_fixture_drive:'+"`r`n"+'ggdp_fixture_local:'+"`n"),
    ('ggdp_fixture_drive:'+"`n"+'ggdp_fixture_local:'+"`n"+"`n"),('ggdp_fixture_drive: synthetic-description'+"`n"+'ggdp_fixture_local:'+"`n"),
    ('real-alias-placeholder:'+"`n"+'ggdp_fixture_local:'+"`n"),('token=fake-not-secret'+"`n"+'ggdp_fixture_local:'+"`n"),
    ('GGDP_FIXTURE_DRIVE:'+"`n"+'ggdp_fixture_local:'+"`n"),([string]::Concat('ggdp_fixture_drive:',[string][char]0)+"`n"+'ggdp_fixture_local:'+"`n"),('x'*16385))) {
    Expect-RemoteRefused {Read-Auth02FixtureRemoteNames -Text $invalid -FixtureKind synthetic} 'unexpected/duplicate/redaction-sensitive/malformed output refused without exposing input'
}
Expect-RemoteRefused {Read-Auth02FixtureRemoteNames -Text ("ggdp_fixture_drive:`n") -FixtureKind empty} 'nonempty result invalid for empty config'
$blocked=Get-ConfiguredRemotes -Path 'not-authorized' -WorkspaceRoot 'not-authorized' -LabRoot 'not-authorized' -ProtectedRoots @('not-authorized') -ConfigPath 'not-authorized' -FixtureKind synthetic
Assert-RemoteCase ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and -not $blocked.InvocationAttempted -and -not $blocked.ExecutionVerified -and $blocked.RemoteCount -eq 0) 'unapproved call cannot execute'
if (-not (Test-Auth02ApprovedLab)) {
    $blocked=Get-ConfiguredRemotes -Path 'not-authorized' -WorkspaceRoot 'not-authorized' -LabRoot 'not-authorized' -ProtectedRoots @('not-authorized') -ConfigPath 'not-authorized' -FixtureKind synthetic -ApprovedDisposableLab
    Assert-RemoteCase ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and -not $blocked.InvocationAttempted) 'normal workflow cannot execute'
}
# Ordinary CI fixture does not invoke any EXE. Native guard and bounded
# exact synthetic content check are actual local fixture operations only.
$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-auth02-'+[guid]::NewGuid().ToString('N')))).FullName
$guard=$null;$link=$null
try {
    $fixtureLab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=[IO.Path]::Combine($protected,'synthetic-sentinel.conf')
    [IO.File]::WriteAllText($sentinel,'protected synthetic fixture')
    $workspace=New-Workspace -Root (Join-Path $fixtureLab 'workspace')
    foreach ($kind in @('empty','synthetic')) {
        $expected=Get-Auth02ExpectedFixture -FixtureKind $kind
        $file=[IO.Path]::Combine($workspace,'config',$expected.FileName)
        [IO.File]::WriteAllBytes($file,$expected.Bytes)
        $guard=Open-Build14ArtifactGuard -Path $file
        $facts=Get-Auth02FixtureFacts -Stream $guard -Expected $expected
        Assert-RemoteCase ($facts.Bytes -eq $expected.Bytes.Length -and $facts.Sha256 -ceq ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($expected.Bytes)).ToLowerInvariant())) 'exact known private synthetic config bytes under guard'
        $writer=$null;$denied=$false
        try {$writer=[IO.File]::Open($file,'Open','Write','ReadWrite')} catch {$denied=$true}
        finally {if ($null -ne $writer) {$writer.Dispose()}}
        Assert-RemoteCase $denied 'native guard prevents concurrent config write'
        $guard.Dispose();$guard=$null
        if ($kind -ceq 'synthetic') {
            [byte[]]$tampered=$expected.Bytes.Clone();$tampered[0]=0x58
            [IO.File]::WriteAllBytes($file,$tampered)
            $guard=Open-Build14ArtifactGuard -Path $file
            Expect-RemoteRefused {Get-Auth02FixtureFacts -Stream $guard -Expected $expected} 'same-length nonfixture bytes refused'
            $guard.Dispose();$guard=$null
        }
    }
    $link=[IO.Path]::Combine($workspace,'config','fixture-hardlink.conf')
    $null=New-Item -ItemType HardLink -Path $link -Target $sentinel -ErrorAction Stop
    Expect-RemoteRefused { $testGuard=Open-Build14ArtifactGuard -Path $link;try{}finally{$testGuard.Dispose()} } 'hardlinked config refused without reading protected fixture'
    [IO.File]::Delete($link);$link=$null
    Assert-RemoteCase ([IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture') 'protected fixture unchanged'
    Write-Output 'FIXTURE AUTH-02 PASS: exact synthetic names-only parser, empty, output bounds, sensitive/unknown/duplicate/control refusal, exact config byte guard and unchanged protected fixture, unapproved execution refusal. No EXE executed.'
} finally {
    if ($null -ne $guard) {$guard.Dispose()}
    if ($null -ne $link -and [IO.File]::Exists($link)) {[IO.File]::Delete($link)}
    [IO.Directory]::Delete($base,$true)
}

if ($Live) {
    if (-not (Test-Auth02ApprovedLab) -or [string]::IsNullOrWhiteSpace($ArtifactWorkspaceRoot) -or [string]::IsNullOrWhiteSpace($LabRoot) -or
        $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1) { throw 'ACTUAL AUTH-02 BLOCKED: exact approved hosted -100 artifact lab required.' }
    $workspace=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $configPaths=[ordered]@{}
    foreach ($kind in @('missing','empty','synthetic')) {
        $expected=Get-Auth02ExpectedFixture -FixtureKind $kind
        $file=[IO.Path]::Combine($workspace,'config',$expected.FileName)
        $selected=Resolve-Auth01ExplicitPlan -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ConfigPath $file
        if ($selected.Exists -or -not (Test-Auth02ExactString -Actual $selected.ConfigPath -Expected $file) -or
            [IO.File]::Exists($file) -or [IO.Directory]::Exists($file)) { throw 'Fresh exact synthetic config fixture path required.' }
        $configPaths[$kind]=$file
        if ($kind -cne 'missing') {
            $output=[IO.File]::Open($file,'CreateNew','Write','None')
            try { Assert-Build08SingleLinkHandle -Stream $output; $output.Write($expected.Bytes,0,$expected.Bytes.Length); $output.Flush($true) }
            finally {$output.Dispose()}
        }
    }
    $results=[Collections.Generic.List[object]]::new()
    foreach ($profileName in @('stock','core','plus')) {
        $exe=[IO.Path]::GetFullPath((Join-Path $workspace (Get-Build08ProfilePath -Profile $profileName)))
        foreach ($kind in @('missing','empty','synthetic')) {
            $r=Get-ConfiguredRemotes -Path $exe -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ConfigPath $configPaths[$kind] -FixtureKind $kind -ApprovedDisposableLab
            # Safe actual row only: known fake aliases, relative fixture path,
            # verified digest/size, flags/stage. No raw config or child output.
            Write-Output ('ACTUAL AUTH-02 ROW: '+(ConvertTo-Json -InputObject $r -Depth 7 -Compress))
            Assert-RemoteCase ($r.Status -ceq 'PASS' -and $r.Profile -ceq $profileName -and $r.ExecutableVerified -and $r.SyntheticAliasesOnly -and $r.ConfigUnchanged -and
                $r.NoUserConfig -and $r.NoRemoteCommand -and -not $r.RemoteAccessAttempted -and -not $r.AuthenticationAttempted -and -not $r.RawOutputRetained -and
                $r.NoInstall -and $r.NoBuild -and -not $r.MountRuntimeVerified) 'actual same-profile synthetic-only receipt'
            if ($kind -ceq 'missing') {
                Assert-RemoteCase ($r.MissingConfigHandled -and -not $r.ConfigExists -and $r.RemoteCount -eq 0 -and -not $r.InvocationAttempted -and
                    -not $r.ExecutionVerified -and -not [IO.File]::Exists($configPaths[$kind])) 'missing empty result with no invocation or file creation'
            } else {
                Assert-RemoteCase ($r.Stage -ceq 'complete' -and $r.ConfigExists -and $r.InvocationAttempted -and $r.ExecutionVerified -and
                    $r.InputArtifactUnchanged -and $r.ArtifactBeforeSha256 -ceq $r.ArtifactSha256 -and $r.ArtifactAfterSha256 -ceq $r.ArtifactSha256 -and
                    $r.ConfigBeforeSha256 -ceq $r.ConfigAfterSha256 -and $r.ExitCode -eq 0 -and $r.StderrBytes -eq 0) 'actual local listremotes exit and input config/EXE unchanged'
                if ($kind -ceq 'empty') { Assert-RemoteCase ($r.RemoteCount -eq 0 -and $r.RemoteNames.Count -eq 0 -and $r.StdoutBytes -eq 0) 'actual empty fixture list' }
                else { Assert-RemoteCase ($r.RemoteCount -eq 2 -and ($r.RemoteNames -join '|') -ceq 'ggdp_fixture_drive|ggdp_fixture_local' -and $r.StdoutBytes -gt 0) 'actual two known fake aliases only' }
            }
            $results.Add($r)
        }
    }
    Assert-RemoteCase ($results.Count -eq 9 -and @($results | Where-Object ExecutionVerified).Count -eq 6 -and @($results | Where-Object MissingConfigHandled).Count -eq 3 -and
        -not [IO.File]::Exists($configPaths['missing'])) 'six actual executions and three no-execution missing-config cases'
    $proof=[ordered]@{Id='AUTH-02';Status='PASS';Task='100';Head=$env:GGDP_RUNTIME_LAB_SHA;Branch=$env:GGDP_RUNTIME_LAB_BRANCH
        DispatchHead=$env:GITHUB_SHA;RunId=$env:GITHUB_RUN_ID;Results=$results.ToArray();ActualListRemotesCount=6;MissingConfigNoExecutionCount=3
        SyntheticOnly=$true;RawOutputRetained=$false;NoUserConfig=$true;NoRemoteCommand=$true;RemoteAccessAttempted=$false;AuthenticationAttempted=$false
        NoInstall=$true;NoBuild=$true;MountRuntimeVerified=$false}
    $evidence=[IO.Path]::Combine($workspace,'reports','auth','AUTH-02.actual.json')
    if (-not (Test-PathWithinWorkspace -Path $evidence -WorkspaceRoot $workspace) -or [IO.File]::Exists($evidence) -or [IO.Directory]::Exists($evidence)) { throw 'Fresh private synthetic listremotes evidence required.' }
    Write-JsonFile -Path $evidence -Data $proof
    Write-Output ('ACTUAL AUTH-02 PASS: '+(ConvertTo-Json -InputObject $proof -Depth 10 -Compress))
} else {
    Write-Output 'LIVE SKIP AUTH-02: actual listremotes requires separate approved hosted synthetic -100 task and verified retained artifacts. Ordinary fixture PASS is not executable proof.'
}
Write-Output 'PASS AUTH-02: bounded synthetic-only listremotes parser/guard; actual execution separate.'
