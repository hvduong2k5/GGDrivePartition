#requires -Version 7.2
param([Parameter(Mandatory)][ValidateSet('Probe','Gate')][string]$Stage)
$ErrorActionPreference='Stop'; Set-StrictMode -Version 3
$repo='hvduong2k5/GGDrivePartition'; $branch='test/auto-05-lease'; $wf='.github/workflows/windows-unit.yml'
$baseHead='1ef7ae9f47d412c2b3a2b12c914968cd1c47a5b0'; $fixture='AUTO05-TEST-LEASE-v1'
$markerPath='tests/auto05/role.json'; $leasePath='tests/auto05/state/candidate-lease.json'; $proofPath='tests/auto05/state/provenance.json'
function Must([bool]$Condition,[string]$Why) { if (!$Condition) { throw "BLOCKED: $Why" } }
function Sha([byte[]]$Bytes) { [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant() }
function IsSha([string]$Value) { $Value -cmatch '\A[0-9a-f]{40}\z' }
function IsId([string]$Value) { $Value -cmatch '\A[1-9][0-9]{0,19}\z' }
function RequireFields($Object,[string[]]$Names) {
    Must ($Object -is [Collections.IDictionary]) 'Expected JSON object'
    foreach($n in $Names){
        $matched=@($Object.Keys | Where-Object { [string]::Equals([string]$_,$n,[StringComparison]::Ordinal) })
        Must ($matched.Count -eq 1) 'Missing exact ordinal JSON field'
    }
}
function Fields($Object,[string[]]$Names) {
    RequireFields $Object $Names
    Must ($Object.Count -eq $Names.Count) 'Unexpected synthetic schema'
}
function Assert-JsonNames([Text.Json.JsonElement]$Element) {
    if($Element.ValueKind -eq [Text.Json.JsonValueKind]::Object){
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($prop in $Element.EnumerateObject()){
            Must ($prop.Name -cmatch '\A[A-Za-z0-9_+\-]+\z' -and $seen.Add($prop.Name)) 'Duplicate, control or non-ASCII JSON field'
            Assert-JsonNames $prop.Value
        }
    } elseif($Element.ValueKind -eq [Text.Json.JsonValueKind]::Array){
        foreach($value in $Element.EnumerateArray()){ Assert-JsonNames $value }
    }
}
function ParseData([byte[]]$Bytes) {
    Must ($Bytes.Length -gt 0 -and $Bytes.Length -le 8192) 'Synthetic JSON length'
    $s=[Text.UTF8Encoding]::new($false,$true).GetString($Bytes)
    $opt=[Text.Json.JsonDocumentOptions]::new(); $opt.MaxDepth=8
    $doc=[Text.Json.JsonDocument]::Parse($s,$opt)
    try {
        Must ($doc.RootElement.ValueKind -eq [Text.Json.JsonValueKind]::Object) 'Synthetic JSON object'
        Assert-JsonNames $doc.RootElement
    } finally {$doc.Dispose()}
    ConvertFrom-Json -InputObject $s -AsHashtable -Depth 8
}
Must ($IsWindows -and $env:GITHUB_ACTIONS -ceq 'true' -and $env:AUTO05_RUNNER_ENVIRONMENT -ceq 'github-hosted' -and
    $env:GITHUB_EVENT_NAME -ceq 'workflow_dispatch' -and $env:GITHUB_REPOSITORY -ceq $repo -and
    $env:GITHUB_API_URL -ceq 'https://api.github.com' -and $env:GITHUB_REF -ceq "refs/heads/$branch" -and
    $env:GITHUB_WORKFLOW_REF -ceq "$repo/$wf@refs/heads/$branch" -and
    (IsSha $env:GITHUB_SHA) -and $env:GITHUB_WORKFLOW_SHA -ceq $env:GITHUB_SHA -and
    (IsId $env:GITHUB_RUN_ID) -and $env:GITHUB_RUN_ATTEMPT -ceq '1') 'Exact hosted TEST dispatch required'
$checkout=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Must ([IO.Path]::GetFullPath($env:GITHUB_WORKSPACE) -ceq $checkout) 'Exact checkout path'
$head=@(& git -C $checkout rev-parse HEAD)
Must ($LASTEXITCODE -eq 0 -and $head.Count -eq 1 -and $head[0] -ceq $env:GITHUB_SHA) 'Immutable exact checkout SHA'
$run=$env:GITHUB_RUN_ID; $roToken=$env:AUTO05_RO_TOKEN
Remove-Item Env:AUTO05_RO_TOKEN -ErrorAction SilentlyContinue
Must (![string]::IsNullOrWhiteSpace($roToken)) 'Read-only GitHub API token missing'
function Get-Api([string]$Suffix) {
    Must ($Suffix -cmatch '\A/(?:git/ref/heads/(?:main|test/auto-05-lease)|commits/[0-9a-f]{40}|actions/runs/[1-9][0-9]{0,19}|actions/artifacts/[1-9][0-9]{0,19}|contents/tests/auto05/(?:role\.json|state/(?:candidate-lease|provenance)\.json)\?ref=[0-9a-f]{40})\z') 'Forbidden API path'
    try {
        $response=Invoke-WebRequest -Method Get -Uri "https://api.github.com/repos/$repo$Suffix" -Headers @{Authorization="Bearer $roToken";Accept='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28'} -MaximumRedirection 0 -TimeoutSec 8 -ErrorAction Stop
        $json=[string]$response.Content
        Must ($response.StatusCode -eq 200 -and $json.Length -gt 0 -and $json.Length -le 524288) 'Bounded API response'
        $options=[Text.Json.JsonDocumentOptions]::new(); $options.MaxDepth=64
        $doc=[Text.Json.JsonDocument]::Parse($json,$options)
        try {
            Must ($doc.RootElement.ValueKind -eq [Text.Json.JsonValueKind]::Object) 'Expected API object'
            Assert-JsonNames $doc.RootElement
        } finally {$doc.Dispose()}
        ConvertFrom-Json -InputObject $json -AsHashtable -Depth 64
    } catch { throw 'Read-only GitHub API request/schema failed.' }
}
function Get-Ref([string]$Name) {
    $r=Get-Api "/git/ref/heads/$Name"
    RequireFields $r @('ref','object'); RequireFields $r.object @('type','sha')
    Must ($r.ref -ceq "refs/heads/$Name" -and $r.object.type -ceq 'commit' -and (IsSha $r.object.sha)) 'Exact ref invalid'
    [string]$r.object.sha
}
function Get-Data([string]$Path,[string]$Commit) {
    Must ((IsSha $Commit) -and @($markerPath,$leasePath,$proofPath) -ccontains $Path) 'Forbidden data path'
    $r=Get-Api ('/contents/'+$Path+'?ref='+$Commit)
    RequireFields $r @('path','type','encoding','size','content')
    Must ($r.path -ceq $Path -and $r.type -ceq 'file' -and $r.encoding -ceq 'base64' -and $r.size -ge 1 -and $r.size -le 8192) 'Invalid data-only file'
    $bytes=[Convert]::FromBase64String([string]$r.content)
    Must ($bytes.Length -eq $r.size) 'Data file length mismatch'
    return ,$bytes
}
function Test-Commit([string]$Commit,[string]$Parent,[string[]]$Paths) {
    Must ((IsSha $Commit) -and (IsSha $Parent)) 'Invalid exact commit'
    $c=Get-Api "/commits/$Commit"
    RequireFields $c @('sha','parents','files')
    foreach($parentRecord in $c.parents){RequireFields $parentRecord @('sha')}
    foreach($fileRecord in $c.files){RequireFields $fileRecord @('filename','status')}
    Must ($c.sha -ceq $Commit -and @($c.parents).Count -eq 1 -and $c.parents[0].sha -ceq $Parent) 'Unexpected parent / ancestry'
    $files=@($c.files | ForEach-Object {[string]$_.filename} | Sort-Object)
    Must ($files.Count -eq $Paths.Count -and [string]::Equals(($files -join [char]10),(($Paths | Sort-Object) -join [char]10),[StringComparison]::Ordinal)) 'Unexpected changed paths'
    foreach($f in $c.files){Must (@('added','modified') -ccontains $f.status) 'Unexpected file deletion/rename'}
}
function Check-Run([string]$Id,[string]$Commit) {
    Must ((IsId $Id) -and (IsSha $Commit)) 'Invalid expected run'
    $r=Get-Api "/actions/runs/$Id"
    RequireFields $r @('id','run_attempt','workflow_id','head_branch','head_sha','event','repository','head_repository','path','status','conclusion')
    RequireFields $r.repository @('id','full_name'); RequireFields $r.head_repository @('id','full_name')
    Must ([string]$r.id -ceq $Id -and [string]$r.run_attempt -ceq '1' -and [string]$r.workflow_id -ceq '474122738' -and $r.head_branch -ceq $branch -and
        $r.head_sha -ceq $Commit -and $r.event -ceq 'workflow_dispatch' -and
        [string]::Equals([string]$r.repository.full_name,$repo,[StringComparison]::Ordinal) -and [string]::Equals([string]$r.head_repository.full_name,$repo,[StringComparison]::Ordinal) -and
        [string]$r.repository.id -ceq '1517744024' -and [string]$r.head_repository.id -ceq '1517744024' -and [string]::Equals([string]$r.path,$wf,[StringComparison]::Ordinal)) 'Run provenance mismatch'
    $r
}
function Check-BMarker($m,[string]$AHead,[string]$ARun){
    Fields $m @('schemaVersion','role','fixture','producerHead','producerRunId')
    Must ($m.schemaVersion -eq 1 -and $m.role -ceq 'B' -and $m.fixture -ceq $fixture -and $m.producerHead -ceq $AHead -and $m.producerRunId -ceq $ARun) 'B marker provenance'
}
function Check-Promotion([string]$Promoted,[string]$ProducerHead,[string]$ProducerRun,[string]$ConsumerHead,[string]$ConsumerRun) {
    Test-Commit $Promoted $ConsumerHead @($leasePath,$proofPath)
    Test-Commit $ConsumerHead $ProducerHead @($markerPath)
    Check-BMarker (ParseData (Get-Data $markerPath $ConsumerHead)) $ProducerHead $ProducerRun
    $p=ParseData (Get-Data $proofPath $Promoted)
    Fields $p @('schemaVersion','fixture','producerHead','producerRunId','consumerHead','consumerRunId','artifactId','artifactDigest','leaseSha256','leaseBytes')
    Must ($p.schemaVersion -eq 1 -and $p.fixture -ceq $fixture -and $p.producerHead -ceq $ProducerHead -and $p.producerRunId -ceq $ProducerRun -and
        $p.consumerHead -ceq $ConsumerHead -and $p.consumerRunId -ceq $ConsumerRun -and (IsId $p.artifactId) -and
        $p.artifactDigest -cmatch '\Asha256:[0-9a-f]{64}\z' -and $p.leaseSha256 -cmatch '\A[0-9a-f]{64}\z' -and $p.leaseBytes -gt 0 -and $p.leaseBytes -le 8192) 'Promotion provenance'
    $a=Get-Api "/actions/artifacts/$($p.artifactId)"
    RequireFields $a @('id','name','digest','expired','workflow_run'); RequireFields $a.workflow_run @('id','head_sha','head_branch','repository_id','head_repository_id')
    Must ([string]$a.id -ceq $p.artifactId -and $a.name -ceq "auto05-test-A-$ProducerRun-1" -and $a.digest -ceq $p.artifactDigest -and
        $a.expired -eq $false -and [string]$a.workflow_run.id -ceq $ProducerRun -and $a.workflow_run.head_sha -ceq $ProducerHead -and $a.workflow_run.head_branch -ceq $branch -and
        [string]$a.workflow_run.repository_id -ceq '1517744024' -and [string]$a.workflow_run.head_repository_id -ceq '1517744024') 'Producer artifact metadata mismatch'
    $bytes=Get-Data $leasePath $Promoted
    Must ($bytes.Length -eq $p.leaseBytes -and (Sha $bytes) -ceq $p.leaseSha256) 'Exact promoted producer bytes mismatch'
    [pscustomobject]@{Lease=$bytes;Proof=$p}
}
Must ((Get-Ref 'main') -ceq $baseHead) 'Main unchanged invariant'
$role=ParseData (Get-Data $markerPath $env:GITHUB_SHA)
Must (@('A','B') -ccontains $role.role) 'Unknown synthetic role'
if($role.role -ceq 'A'){
    Fields $role @('schemaVersion','role','fixture')
    Must ($role.schemaVersion -eq 1 -and $role.fixture -ceq $fixture) 'A marker provenance'
    Test-Commit $env:GITHUB_SHA $baseHead @('scripts/components/auto/AUTO-05.ps1','tests/unit/AUTO-05.Tests.ps1','docs/AUTO-05-lease.md',$wf,'tests/auto05/Invoke-Auto05TestBranch.ps1',$markerPath)
} else {
    Must ((IsSha $role.producerHead) -and (IsId $role.producerRunId) -and $role.producerRunId -cne $run) 'Invalid B producer identity'
    Check-BMarker $role $role.producerHead $role.producerRunId
    Test-Commit $env:GITHUB_SHA $role.producerHead @($markerPath)
    Test-Commit $role.producerHead $baseHead @('scripts/components/auto/AUTO-05.ps1','tests/unit/AUTO-05.Tests.ps1','docs/AUTO-05-lease.md',$wf,'tests/auto05/Invoke-Auto05TestBranch.ps1',$markerPath)
}
$myRun=Check-Run $run $env:GITHUB_SHA
Must ($myRun.status -ceq 'in_progress') 'Expected actual running self'
if($Stage -ceq 'Gate'){
    Must ($role.role -ceq 'A' -and (IsId $env:AUTO05_ARTIFACT_ID) -and $env:AUTO05_ARTIFACT_DIGEST -cmatch '\A(?:sha256:)?[0-9a-f]{64}\z') 'Producer gate only'
    $expectedDigest='sha256:'+($env:AUTO05_ARTIFACT_DIGEST -creplace '^sha256:','')
    $evidenceDir=[IO.Path]::GetFullPath($env:AUTO05_EVIDENCE_PATH)
    $tempBase=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
    Must ($evidenceDir.StartsWith($tempBase,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($evidenceDir) -ceq 'evidence') 'Unexpected evidence path'
    $ownLease=[IO.File]::ReadAllBytes((Join-Path $evidenceDir 'candidate-lease.json'))
    Must ($ownLease.Length -gt 0 -and $ownLease.Length -le 8192) 'Producer evidence unavailable'
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while($timer.Elapsed.TotalSeconds -lt 480) {
        $cur=Get-Ref $branch
        if($cur -cne $env:GITHUB_SHA){
            $c=Get-Api "/commits/$cur"
            RequireFields $c @('files'); foreach($fileRecord in $c.files){RequireFields $fileRecord @('filename')}
            if(@($c.files).Count -eq 2 -and @($c.files.filename) -ccontains $leasePath -and @($c.files.filename) -ccontains $proofPath){
                $p0=ParseData (Get-Data $proofPath $cur)
                $promotion=Check-Promotion $cur $env:GITHUB_SHA $run $p0.consumerHead $p0.consumerRunId
                Must ($promotion.Proof.artifactId -ceq $env:AUTO05_ARTIFACT_ID -and $promotion.Proof.artifactDigest -ceq $expectedDigest -and
                    (Sha $promotion.Lease) -ceq (Sha $ownLease) -and $promotion.Lease.Length -eq $ownLease.Length) 'Promoted bytes not exact local producer'
                $b=Check-Run $p0.consumerRunId $p0.consumerHead; $a=Check-Run $run $env:GITHUB_SHA
                Must ($a.status -ceq 'in_progress' -and @('queued','pending','waiting') -ccontains $b.status) 'Consumer not queued while producer running'
                Must ((Get-Ref 'main') -ceq $baseHead -and (Get-Ref $branch) -ceq $cur) 'Refs changed before release'
                Write-Output ('ACTUAL AUTO05 PRODUCER GATE '+([ordered]@{ProducerRunId=$run;ProducerStatus=$a.status;ConsumerRunId=[string]$b.id;ConsumerStatus=$b.status;PromotedHead=$cur;LeaseSha256=(Sha $ownLease);Utc=[DateTimeOffset]::UtcNow.ToString('o');NoBuild=$true} | ConvertTo-Json -Compress))
                exit 0
            }
            Test-Commit $cur $env:GITHUB_SHA @($markerPath)
        }
        Start-Sleep -Seconds 5
    }
    throw 'BLOCKED: exact synthetic CAS promotion and concurrent queued consumer not observed before deadline.'
}
. (Join-Path $checkout 'scripts/update.ps1')
if($role.role -ceq 'A'){
    Must ((Get-Ref $branch) -ceq $env:GITHUB_SHA) 'Producer branch already advanced'
    & (Join-Path $checkout 'tests/unit/AUTO-05.Tests.ps1')
}
$latest=[pscustomobject]@{tag_name='v0.0.1';html_url='https://github.com/rclone/rclone/releases/tag/v0.0.1';draft=$false;prerelease=$false;published_at='2026-02-01T00:00:00Z';checked_at='2026-02-01T00:05:00Z'}
$prior=[pscustomobject]@{schemaVersion=1;tag='v0.0.0';commit=('a'*40);profile='core';patchDigest=('b'*64);result='PASS';evaluatedAtUtc='2026-01-31T00:00:00Z'}
$d=Test-UnseenUpstreamRelease -Latest $latest -State $prior -LatestCommit ('a'*40) -PatchDigest ('b'*64) -Profile core
Must ($d.Decision -ceq 'Evaluate') 'Synthetic direct AUTO04 result'
$root=[IO.Directory]::CreateDirectory((Join-Path $env:RUNNER_TEMP ('auto05-ci-'+[Guid]::NewGuid().ToString('N')))).FullName
$scope=[IO.Directory]::CreateDirectory((Join-Path $root 'fixture')).FullName
$ev=[IO.Directory]::CreateDirectory((Join-Path $root 'evidence')).FullName
$runner=[Guid]::NewGuid().ToString('N')
[IO.File]::WriteAllText((Join-Path $scope '.ggdp-auto05-fixture'),'GGDrivePartition AUTO-05 synthetic fixture v1 '+$runner)
$localLease=Join-Path $scope 'candidate-lease.json'
if($role.role -ceq 'B'){
    # Missing/invalid promotion fails BEFORE component invocation, never grants.
    $promoted=Get-Ref $branch
    Must ($promoted -cne $env:GITHUB_SHA -and $promoted -cne $role.producerHead) 'Consumer requires existing promoted state'
    $p=Check-Promotion $promoted $role.producerHead $role.producerRunId $env:GITHUB_SHA $run
    $a=Check-Run $role.producerRunId $role.producerHead
    Must ($a.status -ceq 'completed' -and $a.conclusion -ceq 'success') 'Producer did not complete valid gate'
    $fh=[IO.File]::Open($localLease,'CreateNew','Write','None')
    try{$fh.Write($p.Lease,0,$p.Lease.Length)}finally{$fh.Dispose()}
    $old=Read-Auto05LeaseRecord -Path $localLease
    Must ($old.ownerRunId -ceq $role.producerRunId -and $old.ownerAttempt -ceq '1' -and $old.generation -eq 1 -and $old.runnerInstanceId -cne $runner) 'Producer lease identity mismatch'
    $before=Sha ([IO.File]::ReadAllBytes($localLease))
    $result=Prevent-DuplicateCandidateBuild -Decision $d -WorkspaceRoot $scope -RunnerInstanceId $runner -OwnerRunId $run -OwnerAttempt '1' -FixtureOnly
    $after=Sha ([IO.File]::ReadAllBytes($localLease))
    Must (!$result.AcquireGranted -and $result.LeaseId -ceq $old.leaseId -and $result.Generation -eq 1 -and
        $result.OwnerRunId -ceq $role.producerRunId -and $before -ceq $after -and $before -ceq $p.Proof.leaseSha256 -and
        (($result.Decision -ceq 'DuplicateActive' -and $result.Status -ceq 'SKIP') -or ($result.Decision -ceq 'Hold' -and $result.Reason -ceq 'ExpiredLeaseHold' -and $result.Status -ceq 'BLOCKED'))) 'Consumer duplicate/foreign hold invariant'
    Must ((Get-Ref $branch) -ceq $promoted -and (Get-Ref 'main') -ceq $baseHead) 'Final exact refs changed'
    $receipt=[ordered]@{Fixture=$fixture;Role='B';RunId=$run;Head=$env:GITHUB_SHA;RunnerInstanceId=$runner;ProducerRunId=$role.producerRunId;PromotedHead=$promoted;LeaseSha256=$before;Result=$result;NoBuild=$true}
} else {
    Must (![IO.File]::Exists($localLease)) 'Producer fixture unexpectedly populated'
    $result=Prevent-DuplicateCandidateBuild -Decision $d -WorkspaceRoot $scope -RunnerInstanceId $runner -OwnerRunId $run -OwnerAttempt '1' -TtlSeconds 1800 -FixtureOnly
    Must ($result.AcquireGranted -and $result.Status -ceq 'PASS' -and $result.Generation -eq 1) 'Producer local lease not granted'
    $raw=[IO.File]::ReadAllBytes($localLease)
    Must ($raw.Length -gt 0 -and $raw.Length -le 8192) 'Producer bounded lease'
    [IO.File]::WriteAllBytes((Join-Path $ev 'candidate-lease.json'),$raw)
    $receipt=[ordered]@{Fixture=$fixture;Role='A';RunId=$run;Head=$env:GITHUB_SHA;RunnerInstanceId=$runner;LeaseSha256=(Sha $raw);LeaseBytes=$raw.Length;LeaseBase64=[Convert]::ToBase64String($raw);Result=$result;NoBuild=$true}
}
$receiptText=ConvertTo-Json -InputObject $receipt -Depth 8 -Compress
[IO.File]::WriteAllText((Join-Path $ev 'receipt.json'),$receiptText,[Text.UTF8Encoding]::new($false,$true))
Write-Output ('ACTUAL AUTO05 SYNTHETIC '+$receiptText)
Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "role=$($role.role)"
Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value "evidence_path=$ev"
