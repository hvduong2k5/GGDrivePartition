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
foreach ($commandName in @('Test-RegisteredProviders','Read-Build15ProviderRegistry','Compare-Build15ProviderRegistry','Get-Build15ExpectedRegistry','Test-Build15ApprovedLab','Test-ExecutableExists')) {
    if (-not (Get-Command -Name $commandName -CommandType Function -ErrorAction SilentlyContinue)) { throw "Accepted provider facade missing $commandName." }
}
function Assert-ProviderCase([bool]$Passed,[string]$Label) { if (-not $Passed) {throw "BUILD-15 fixture failed: $Label"} }
function Expect-ProviderRefusal([scriptblock]$Action,[string]$Label) {
    $failed=$false;try {$null=& $Action} catch {$failed=$true}
    Assert-ProviderCase $failed $Label
}
function New-ProviderFixture([string]$Name,[AllowNull()][string[]]$Aliases=$null,[bool]$Hidden=$false,[string]$Prefix=$Name) {
    [ordered]@{Name=$Name;Prefix=$Prefix;Aliases=$Aliases;Hide=$Hidden;Options=@([ordered]@{Name='synthetic';Default='fixture';Help='not actual provider option'});Description='synthetic provider row'}
}
function Read-ProviderFixtures([object[]]$Rows) {
    Read-Build15ProviderRegistry -Json (ConvertTo-Json -InputObject $Rows -Depth 12 -Compress)
}
# Synthetic JSON tests only. The provider command is NEVER executed by this
# fixture block, even if its enclosing workflow is an approved manual lab.
$coreExpectation=Get-Build15ExpectedRegistry -ProfileName core
$plusExpectation=Get-Build15ExpectedRegistry -ProfileName plus
$stockExpectation=Get-Build15ExpectedRegistry -ProfileName stock
Assert-ProviderCase (($coreExpectation.Direct -join '|') -ceq 'drive|local' -and ($coreExpectation.Indirect -join '|') -ceq 'crypt' -and
    ($plusExpectation.Direct -join '|') -ceq 'crypt|drive|local|union' -and $stockExpectation.Direct.Count -eq 70) 'reviewed direct and prior known indirect provider expectation'
$coreRows=@((New-ProviderFixture -Name 'local'),(New-ProviderFixture -Name 'crypt'),(New-ProviderFixture -Name 'drive'))
$core=Compare-Build15ProviderRegistry -Registry (Read-ProviderFixtures -Rows $coreRows) -Expectation $coreExpectation
Assert-ProviderCase ($core.Valid -and $core.TotalCount -eq 3 -and ($core.ObservedDirect -join '|') -ceq 'drive|local' -and
    ($core.ObservedIndirect -join '|') -ceq 'crypt' -and $core.Missing.Count -eq 0 -and $core.Unexpected.Count -eq 0) 'synthetic Core distinguishes indirect crypt from direct manifest'
$plus=Compare-Build15ProviderRegistry -Registry (Read-ProviderFixtures -Rows (@($coreRows)+@((New-ProviderFixture -Name 'union')))) -Expectation $plusExpectation
Assert-ProviderCase ($plus.Valid -and $plus.TotalCount -eq 4 -and $plus.ObservedDirect.Count -eq 4 -and $plus.ObservedIndirect.Count -eq 0) 'synthetic Plus all four direct providers'
$stockRows=@(foreach ($name in $stockExpectation.Direct) {
    if ($name -ceq 'alias') {New-ProviderFixture -Name $name -Aliases @('alias-fixture')}
    else {New-ProviderFixture -Name $name}
})
$stockRows+=@((New-ProviderFixture -Name 'alias-fixture' -Aliases @('alias-fixture') -Hidden $true))
$stock=Compare-Build15ProviderRegistry -Registry (Read-ProviderFixtures -Rows $stockRows) -Expectation $stockExpectation
Assert-ProviderCase ($stock.Valid -and $stock.TotalCount -eq 71 -and $stock.PrimaryNames.Count -eq 70 -and $stock.Aliases.Count -eq 1 -and
    $stock.Aliases[0].Owner -ceq 'alias' -and $stock.Aliases[0].Hidden) 'synthetic stock primary roster and declared hidden alias'
$missing=Compare-Build15ProviderRegistry -Registry (Read-ProviderFixtures -Rows @((New-ProviderFixture -Name 'local'),(New-ProviderFixture -Name 'crypt'))) -Expectation $coreExpectation
Assert-ProviderCase (-not $missing.Valid -and ($missing.Missing -join '|') -ceq 'drive') 'missing required provider'
$extra=Compare-Build15ProviderRegistry -Registry (Read-ProviderFixtures -Rows (@($coreRows)+@((New-ProviderFixture -Name 'union')))) -Expectation $coreExpectation
Assert-ProviderCase (-not $extra.Valid -and ($extra.Unexpected -join '|') -ceq 'union') 'unexpected Core provider reported'
$hidden=Compare-Build15ProviderRegistry -Registry (Read-ProviderFixtures -Rows @((New-ProviderFixture -Name 'local'),(New-ProviderFixture -Name 'crypt'),(New-ProviderFixture -Name 'drive' -Hidden $true))) -Expectation $coreExpectation
Assert-ProviderCase (-not $hidden.Valid -and ($hidden.HiddenRequired -join '|') -ceq 'drive') 'hidden required primary provider reported'
$liteAlias=Compare-Build15ProviderRegistry -Registry (Read-ProviderFixtures -Rows @((New-ProviderFixture -Name 'local'),(New-ProviderFixture -Name 'crypt'),(New-ProviderFixture -Name 'drive' -Aliases @('drive-fixture')),(New-ProviderFixture -Name 'drive-fixture' -Aliases @('drive-fixture') -Hidden $true))) -Expectation $coreExpectation
Assert-ProviderCase (-not $liteAlias.Valid -and ($liteAlias.UnexpectedAliases -join '|') -ceq 'drive-fixture') 'unexpected hidden Lite alias reported'
foreach ($badText in @('{}','[]','not-json','[{"Name":"drive","Name":"local","Prefix":"drive","Aliases":null,"Hide":false,"Options":[{}]}',
    '[{"Name":"drive","name":"local","Prefix":"drive","Aliases":null,"Hide":false,"Options":[{}]}','[{"Name":"DrIvE","Prefix":"drive","Aliases":null,"Hide":false,"Options":[{}]}',
    '[{"Name":"drive\u0000","Prefix":"drive","Aliases":null,"Hide":false,"Options":[{}]}','[{"Name":"drive","Prefix":"drive","Aliases":null,"Hide":"false","Options":[{}]}',
    '[{"Name":"drive","Prefix":"drive","Aliases":null,"Hide":false,"Options":[]}]','[{"Name":"drive","Prefix":"drive","Aliases":{},"Hide":false,"Options":[{}]}]',
    '[{"Name":"drive","Prefix":"drive","Aliases":null,"Hide":false}]','[{"Name":"drive","Prefix":"drive","Aliases":null,"Hide":false,"Options":[{}]}] trailing')) {
    Expect-ProviderRefusal {Read-Build15ProviderRegistry -Json $badText} 'malformed/duplicate/control/schema/trailing JSON refused'
}
foreach ($invalidRows in @(
    [pscustomobject]@{Rows=@((New-ProviderFixture -Name 'drive'),(New-ProviderFixture -Name 'drive'))},
    [pscustomobject]@{Rows=@((New-ProviderFixture -Name 'drive' -Aliases @('missing-alias')))},
    [pscustomobject]@{Rows=@((New-ProviderFixture -Name 'alias' -Aliases @('alias') -Hidden $true))},
    [pscustomobject]@{Rows=@((New-ProviderFixture -Name 'drive' -Aliases @('alias')),(New-ProviderFixture -Name 'alias' -Aliases @('alias') -Hidden $false))},
    [pscustomobject]@{Rows=@((New-ProviderFixture -Name 'drive' -Aliases @('alias','alias')),(New-ProviderFixture -Name 'alias' -Aliases @('alias') -Hidden $true))},
    [pscustomobject]@{Rows=@((New-ProviderFixture -Name 'drive' -Aliases @('alias')),(New-ProviderFixture -Name 'local' -Aliases @('alias')),(New-ProviderFixture -Name 'alias' -Aliases @('alias') -Hidden $true))}
)) {Expect-ProviderRefusal {Read-ProviderFixtures -Rows $invalidRows.Rows} 'duplicate/undeclared/unowned/malformed/ambiguous alias refused'}
Expect-ProviderRefusal {Read-Build15ProviderRegistry -Json ('x'*(8MB+1))} 'provider raw output bound'
# Read-only accepted prior version evidence contract. No process/artifact
# invocation; #94 already ran in a different approved workflow.
foreach ($profileName in @('stock','core','plus')) {
    $historicalPin=Get-Build08AcceptedArtifact -Profile $profileName
    $historical=Get-Build15PriorVersionEvidence -Artifact $historicalPin
    Assert-ProviderCase ($historical.VersionRunId -ceq '52813905748' -and $historical.VersionLine -ceq $historicalPin.Version) 'accepted #94 pinned actual historical version identity; not current provider execution'
    $wrongPin=Get-Build08AcceptedArtifact -Profile $profileName
    $wrongPin.Sha256='0'*64
    Expect-ProviderRefusal {Get-Build15PriorVersionEvidence -Artifact $wrongPin} 'changed artifact digest cannot borrow prior version proof'
}
$blocked=Test-RegisteredProviders -Path 'not-authorized' -WorkspaceRoot 'not-authorized' -LabRoot 'not-authorized' -ProtectedRoots @('not-authorized')
Assert-ProviderCase ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and -not $blocked.ExecutionVerified -and -not $blocked.ProviderRegistryVerified) 'no approval switch cannot trigger executable'
if (-not (Test-Build15ApprovedLab)) {
    $blocked=Test-RegisteredProviders -Path 'not-authorized' -WorkspaceRoot 'not-authorized' -LabRoot 'not-authorized' -ProtectedRoots @('not-authorized') -ApprovedDisposableLab
    Assert-ProviderCase ($blocked.Status -ceq 'BLOCKED' -and $blocked.Stage -ceq 'approval' -and -not $blocked.ExecutionVerified) 'ordinary workflow cannot execute provider probe'
}
Write-Output 'FIXTURE BUILD-15 PASS: strict JSON schema, duplicate/control/output bounds, synthetic Core direct drive/local and indirect crypt, Plus four direct, stock primary roster/declared hidden alias, missing/extra/hidden/alias failures; no executable or provider runtime used.'
if ($Live) {
    if (-not (Test-Build15ApprovedLab) -or [string]::IsNullOrWhiteSpace($ArtifactWorkspaceRoot) -or [string]::IsNullOrWhiteSpace($LabRoot) -or
        $null -eq $ProtectedRoots -or $ProtectedRoots.Count -lt 1) {throw 'ACTUAL BUILD-15 BLOCKED: exact approved manual task -095 materialized artifact lab required.'}
    $workspace=Resolve-Build08Scope -WorkspaceRoot $ArtifactWorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
    $results=@(foreach ($profileName in @('stock','core','plus')) {
        $path=[IO.Path]::GetFullPath((Join-Path $workspace (Get-Build08ProfilePath -Profile $profileName)))
        Test-RegisteredProviders -Path $path -WorkspaceRoot $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -ApprovedDisposableLab -TimeoutSeconds 30
    })
    foreach ($row in $results) {
        # All output is only safe actual parsed registry identity/count/class,
        # bound artifact digests and stage; never raw provider options/config.
        Write-Output ('ACTUAL BUILD-15 REGISTRY: '+(ConvertTo-Json -InputObject $row -Depth 8 -Compress))
    }
    Assert-ProviderCase ($results.Count -eq 3 -and @($results | Where-Object {$_.Status -ceq 'PASS' -and $_.Valid -and $_.ProviderRegistryVerified -and $_.ExecutionVerified -and
        $_.VerifiedInputUnchanged -and $_.PrivateConfigUnchanged -and $_.NoRemoteCommand -and -not $_.RemoteProviderConnectionAttempted -and -not $_.UserConfigUsed -and
        -not $_.DriveRuntimeVerified -and -not $_.MountRuntimeVerified}).Count -eq 3) 'complete real registry inventories; no provider access or runtime claims'
    $public=[ordered]@{Id='BUILD-15';Status='PASS';Task='095';Head=$env:GGDP_RUNTIME_LAB_SHA;Branch=$env:GGDP_RUNTIME_LAB_BRANCH
        DispatchHead=$env:GITHUB_SHA;RunId=$env:GITHUB_RUN_ID;Results=$results;ProviderRegistryVerified=$true;ProviderListOnly=$true
        NoRemoteCommand=$true;RemoteProviderConnectionAttempted=$false;UserConfigUsed=$false;NoInstall=$true;NoBuild=$true;DriveRuntimeVerified=$false;MountRuntimeVerified=$false}
    $evidence=[IO.Path]::Combine($workspace,'reports','build','BUILD-15.actual.json')
    if (-not (Test-PathWithinWorkspace -Path $evidence -WorkspaceRoot $workspace) -or [IO.File]::Exists($evidence) -or [IO.Directory]::Exists($evidence)) {
        throw 'Fresh private provider evidence path required.'
    }
    Write-JsonFile -Path $evidence -Data $public
    Write-Output ('ACTUAL BUILD-15 PASS: '+(ConvertTo-Json -InputObject $public -Depth 10 -Compress))
} else {Write-Output 'LIVE SKIP BUILD-15: actual registered-provider execution requires separate approved hosted task -095 with all three genuine artifacts and accepted prior actual version proof; ordinary fixture PASS is not runtime evidence.'}
Write-Output 'PASS BUILD-15: bounded registry parsing/classification; actual output verification separate.'
