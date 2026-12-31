#requires -Version 7.2
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $root 'scripts/package.ps1')
function Assert-Pkg04Test { param([bool]$Condition,[string]$Code) if(-not $Condition){throw "PKG-04 fixture assertion: $Code"} }
function Assert-Pkg04Throws { param([scriptblock]$Action,[string]$Code) $ok=$false;try{& $Action | Out-Null}catch{$ok=$true};Assert-Pkg04Test $ok $Code }
foreach($kind in @('core','plus')){
    $draft=Copy-ExampleMountProfile -BuildProfile $kind
    Assert-Pkg04Test ($draft.Status -ceq 'BLOCKED' -and $draft.BuildProfile -ceq $kind -and $draft.PlaceholderSchemaVerified -and -not $draft.TunedProfileSelected -and -not $draft.MountReady -and -not $draft.FileCopied -and $draft.NoWrite) 'draft only'
    $data=ConvertFrom-Json -InputObject $draft.DraftJson -AsHashtable
    Assert-Pkg04ExactDraftFields -Actual $data -Expected (Get-Pkg04DraftExample)
    Assert-Pkg04Test ($data.remote -ceq 'GGDP_EXAMPLE_REPLACE_ME:' -and $data.cacheDir -ceq 'GGDP_REPLACE_WITH_ABSOLUTE_PRIVATE_CACHE_PATH' -and $data.letter -ceq 'X:') 'placeholders only'
    Assert-Pkg04Test ($draft.DraftJson -ceq (Copy-ExampleMountProfile -BuildProfile $kind).DraftJson) 'deterministic'
}
Assert-Pkg04Throws {Copy-ExampleMountProfile -BuildProfile 'stock'} 'not lite'
Assert-Pkg04Throws {Copy-ExampleMountProfile -BuildProfile 'Plus'} 'case'
foreach($case in @('secret-field','actual-path','real-remote','letter','negative','float','missing','case-alias','control')){
    $data=Get-Pkg04DraftExample
    switch($case){
        'secret-field' {$data['token']='synthetic-secret-canary'}
        'actual-path' {$data.config='C:\SyntheticFixture\config.conf'}
        'real-remote' {$data.remote='synthetic_other_remote:'}
        'letter' {$data.letter='Z:'}
        'negative' {$data.sizes.bufferBytes=-1}
        'float' {$data.sizes.bufferBytes=0.0}
        'missing' {$data.Remove('sizes')}
        'case-alias' {$data.Remove('config');$data['Config']='GGDP_REPLACE_WITH_ABSOLUTE_PRIVATE_CONFIG_PATH'}
        'control' {$data.remote="GGDP_EXAMPLE_REPLACE_ME:$([char]0)"}
    }
    Assert-Pkg04Throws {Assert-Pkg04ExactDraftFields -Actual $data -Expected (Get-Pkg04DraftExample)} $case
}
# A genuine builtin Hashtable is valid too (PS 7.2 JSON return type).
$plain=@{};foreach($entry in (Get-Pkg04DraftExample).GetEnumerator()){$plain[$entry.Key]=$entry.Value}
Assert-Pkg04ExactDraftFields -Actual $plain -Expected (Get-Pkg04DraftExample)
# Exact builtin OrderedDictionary with explicit malicious-looking ETS
# sentinels; successful validation must never execute any callback.
$script:Pkg04EtsCalls=0
$decorated=Get-Pkg04DraftExample
foreach($map in @($decorated,$decorated.sizes)){
    $map.PSObject.Members.Add([System.Management.Automation.PSScriptProperty]::new('Count',{$script:Pkg04EtsCalls++;throw 'Caller Count invoked.'}))
    $map.PSObject.Members.Add([System.Management.Automation.PSScriptProperty]::new('Keys',{$script:Pkg04EtsCalls++;throw 'Caller Keys invoked.'}))
    $map.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('GetType',{$script:Pkg04EtsCalls++;throw 'Caller GetType invoked.'}))
    $map.PSObject.Members.Add([System.Management.Automation.PSScriptMethod]::new('GetEnumerator',{$script:Pkg04EtsCalls++;throw 'Caller GetEnumerator invoked.'}))
    Assert-Pkg04Test ($map.PSObject.Members['Count'] -is [System.Management.Automation.PSScriptProperty] -and
        $map.PSObject.Members['Keys'] -is [System.Management.Automation.PSScriptProperty] -and
        $map.PSObject.Members['GetType'] -is [System.Management.Automation.PSScriptMethod] -and
        $map.PSObject.Members['GetEnumerator'] -is [System.Management.Automation.PSScriptMethod]) 'ETS callbacks attached'
}
Assert-Pkg04ExactDraftFields -Actual $decorated -Expected (Get-Pkg04DraftExample)
Assert-Pkg04ExactDraftFields -Actual (Get-Pkg04DraftExample) -Expected $decorated
$nonbuiltin=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
foreach($entry in (Get-Pkg04DraftExample).GetEnumerator()){$nonbuiltin.Add($entry.Key,$entry.Value)}
Assert-Pkg04Throws {Assert-Pkg04ExactDraftFields -Actual $nonbuiltin -Expected (Get-Pkg04DraftExample)} 'nonbuiltin dictionary refused'
$custom=[pscustomobject]@{Placeholder='not a map'}
$custom.PSObject.Members.Add([System.Management.Automation.PSScriptProperty]::new('Count',{$script:Pkg04EtsCalls++;throw 'Custom getter invoked.'}))
Assert-Pkg04Throws {Assert-Pkg04ExactDraftFields -Actual $custom -Expected (Get-Pkg04DraftExample)} 'custom getter object refused'
Assert-Pkg04Test ($script:Pkg04EtsCalls -eq 0) 'no caller callbacks invoked'
$clock=[Diagnostics.Stopwatch]::StartNew()
$root=ConvertTo-Pkg01CanonicalRoot -Root $root
Assert-Pkg01ExistingRoot -Root $root -Clock $clock -TimeoutSeconds 30
$reader=Get-Patch02ReaderType
$mntDir=Resolve-Patch02ExactChild -Parent (Resolve-Patch02ExactChild -Parent (Resolve-Patch02ExactChild -Parent $root -Name 'scripts' -Directory $true) -Name 'components' -Directory $true) -Name 'mnt' -Directory $true
$mntPath=Resolve-Patch02ExactChild -Parent $mntDir -Name 'MNT-01.ps1' -Directory $false
if(-not (Test-PathWithinWorkspace -Path $mntPath -WorkspaceRoot $root)){throw 'Pinned MNT-01 path escaped checkout.'}
$raw=$reader::ReadBounded($mntPath,16384,5000)
$verified=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes 5136 -Newlines 87 -ExpectedBlob 'b005ebb545e96d5c4b5ebdb42a5e3e49b8667f8c' -ExpectedSHA256 'ef9aa477b710a7c1c314a4c5488dc2a1af71444d682410cc08dde9dad30bb234' -Kind 'MNT-01-schema'
Assert-Pkg04Test ($verified.Length -eq 5136) 'accepted schema source pin'
Write-Host 'PKG-04 ACTUAL BLOCKED FIXTURE GATE: deterministic placeholder schema; no selected tune, no file copied, no actual mount/package.'
