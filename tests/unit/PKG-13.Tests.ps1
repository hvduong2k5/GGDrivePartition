#requires -Version 7.2
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $root 'scripts/package.ps1')
function Assert-Pkg13Test {param([bool]$Condition,[string]$Code) if(-not $Condition){throw "PKG-13 draft fixture assertion: $Code"}}
function Assert-Pkg13Throws {param([scriptblock]$Action,[string]$Code) $ok=$false;try{& $Action | Out-Null}catch{$ok=$true};Assert-Pkg13Test $ok $Code}
$first=Write-ReleaseNotes -TimeoutSeconds 90
$second=Write-ReleaseNotes -TimeoutSeconds 90
Assert-Pkg13Test ($first.Status -ceq 'BLOCKED' -and $first.PackageAcceptance -ceq 'BLOCKED' -and $first.PinnedHistoricalEvidenceRead -and $first.NoWrite -and $first.NoBuild -and $first.NoExecutableRun -and $first.NoRelease -and -not $first.RealPackageVerified) 'draft only'
Assert-Pkg13Test ($first.DraftText.Equals($second.DraftText,[StringComparison]::Ordinal)) 'deterministic same historical records'
Assert-Pkg13Test ($first.HistoricalLocalReadOnlyMount -ceq 'PASS' -and $first.CloudDrive -ceq 'BLOCKED' -and $first.ProductionWindows -ceq 'BLOCKED' -and $first.RAM -ceq 'UNKNOWN') 'strict evidence scope'
Assert-Pkg13Test ($first.Rows.Count -eq 3 -and $first.Rows[0].Bytes -eq 84347392 -and $first.Rows[1].Bytes -eq 26610688 -and $first.Rows[2].Bytes -eq 26883584) 'physical logical size'
Assert-Pkg13Test ($first.DraftText.Contains('| stock | 84347392 | 80.44 | 1657 |') -and $first.DraftText.Contains('| core | 26610688 | 25.38 | 685 |') -and $first.DraftText.Contains('| plus | 26883584 | 25.64 | 691 |')) 'actual historical byte table'
Assert-Pkg13Test ($first.DraftText.Contains('NOT FOR RELEASE') -and $first.DraftText.Contains('RAM: UNKNOWN') -and $first.DraftText.Contains('77-byte local file') -and $first.DraftText.Contains('#207 TUNE-08, #185 REST-10, #197 PERF-15')) 'visible limitations'
$clock=[Diagnostics.Stopwatch]::StartNew()
$raw=@{}
foreach($kind in @('manifest','build','size','mount')){$raw[$kind]=Read-Pkg13PinnedDraftRecord -Kind $kind -Clock $clock -TimeoutSeconds 90}
foreach($case in @('wrong-tag','wrong-size','wrong-mib','wrong-hash','wrong-packages','wrong-mount-artifact','wrong-cloud-flag','write-not-refused','ram-claim','fake-manifest','fake-pass','wrong-type')){
    $m=ConvertFrom-Json -InputObject $raw.manifest -AsHashtable -Depth 48
    $b=ConvertFrom-Json -InputObject $raw.build -AsHashtable -Depth 48
    $s=ConvertFrom-Json -InputObject $raw.size -AsHashtable -Depth 48
    $l=ConvertFrom-Json -InputObject $raw.mount -AsHashtable -Depth 48
    switch($case){
        'wrong-tag' {$m.source.tag='v1.76.2'}
        'wrong-size' {$m.profiles[1].bytes=1}
        'wrong-mib' {$s.actualVerifiedMetadata.Benchmark.Rows[2].MiB=1}
        'wrong-hash' {$l.actualVerifiedMetadata.Results[0].Sha256=('0'*64)}
        'wrong-packages' {$m.profiles[2].goDependencies.packageCount=1}
        'wrong-mount-artifact' {$l.actualVerifiedMetadata.Results[0].ArtifactId='1'}
        'wrong-cloud-flag' {$l.actualVerifiedMetadata.NoCloudRemote=$false}
        'write-not-refused' {$l.actualVerifiedMetadata.Results[2].WriteRefused=$false}
        'ram-claim' {$s.actualVerifiedMetadata.Benchmark.RamMeasured=$true}
        'fake-manifest' {$b.actualVerifiedMetadata.ManifestGitBlob=('0'*40)}
        'fake-pass' {$b.status='BLOCKED'}
        'wrong-type' {$m.profiles[0].bytes='84347392'}
    }
    Assert-Pkg13Throws {ConvertTo-Pkg13HistoricalDraft -Manifest (ConvertTo-Json -InputObject $m -Depth 48 -Compress) -Build (ConvertTo-Json -InputObject $b -Depth 48 -Compress) -Size (ConvertTo-Json -InputObject $s -Depth 48 -Compress) -Mount (ConvertTo-Json -InputObject $l -Depth 48 -Compress)} $case
}
$script:Pkg13GetterCalls=0
$callerMap=[ordered]@{schemaVersion=1}
$callerMap.PSObject.Members.Add([System.Management.Automation.PSScriptProperty]::new('Count',{$script:Pkg13GetterCalls++;throw 'Caller map getter invoked.'}))
Assert-Pkg13Throws {ConvertTo-Pkg13HistoricalDraft -Manifest $callerMap -Build $raw.build -Size $raw.size -Mount $raw.mount} 'caller evidence map refused before getter'
Assert-Pkg13Throws {ConvertTo-Pkg13HistoricalDraft -Manifest (' '*65537) -Build $raw.build -Size $raw.size -Mount $raw.mount} 'internal JSON text length bound'
Assert-Pkg13Test ($script:Pkg13GetterCalls -eq 0) 'no arbitrary evidence map getter invoked'
Write-Host 'PKG-13 ACTUAL BLOCKED FIXTURE GATE: pinned historical manifest and reports, deterministic data-only draft; tune/restore/performance/security gates remain blocked; no package or release.'
