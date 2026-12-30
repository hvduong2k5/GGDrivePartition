#requires -Version 7.2
# Assessment only. No network request, updater, build, install, execution,
# scheduling, source changes, release approval or release publication.
# Official release URL: https://github.com/rclone/rclone/releases
. (Join-Path $PSScriptRoot 'UPD-01.ps1')
. (Join-Path $PSScriptRoot 'UPD-03.ps1')
. (Join-Path $PSScriptRoot 'UPD-08.ps1')
$script:Upd09RepoRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Upd09Pins {
    return [ordered]@{
        'reports/upd/UPD-03.json'=@{Blob='c44bea940ffc5f7386d08e8093b67a3a780d2e4b';SHA256='ab9c4a6e0efcbba2128a15fb19e4fd7d4f62cf0c543b250ff457eb4ce5cc0590';Bytes=18971;LF=284}
        'scripts/components/upd/UPD-03.ps1'=@{Blob='42bacf2551e0073f9330e5f0e419f7ae282aafb9';SHA256='d8cb0272bdbb1cb1f26caa4b4f5d43d2cd3aaf8b426338560e107f1ba51a4381';Bytes=6996;LF=128}
        'tests/unit/UPD-03.Tests.ps1'=@{Blob='343f18114e78e7b0a44cc2889a2bca318408d025';SHA256='a688bf330ba20d4dc211cf8cb5115a270659cbd4413ef932166a4b1f94afcb0c';Bytes=17793;LF=165}
        'reports/upd/UPD-08.json'=@{Blob='462c5891a964cf3bee64a153c76efed235b99156';SHA256='06b0b80909bf2adf8f1885ae70023e80d1a0c9942ef2574bcaf021617729b165';Bytes=4984;LF=111}
        'scripts/components/upd/UPD-08.ps1'=@{Blob='06d23770eb19c757c6c690f06e784ef705f95b1b';SHA256='add1cfb489f984e787b8c8811c96849c6ff931559c5d8558489b5bef4c1f3927';Bytes=25268;LF=302}
        'tests/unit/UPD-08.Tests.ps1'=@{Blob='526438177bedea3525bea04f3fb46d616ee3cd2d';SHA256='c9b04b5bbceda0a02ed2bb5bfc309203e9602ec57e7ca91c17ce371c736bac50';Bytes=14567;LF=157}
        'reports/upd/UPD-02.json'=@{Blob='9c1973d9725ab67d3a6a51df0a673d91d4009280';SHA256='8d5faf62a1f311aa6130672f679eb050099bb9403963572f4f2e2c323efd00e7';Bytes=1703;LF=34}
        'scripts/components/upd/UPD-02.ps1'=@{Blob='db5cf8f94a50485595d385321defe97fdc797b82';SHA256='b05c6d47967bb9ff8c08fa6413aca8766c56316899aa217994b91eea415a0a08';Bytes=4275;LF=80}
        'tests/unit/UPD-02.Tests.ps1'=@{Blob='4aa452143d7d42c7e06f542eb63a9c9849f293de';SHA256='ca742f02b01ab00712210e10ded96dedfdca7100c585220baa658cf052b73780';Bytes=5451;LF=82}
    }
}
function Read-Upd09PinnedFile {
    param([string]$RelativePath)
    $pins=Get-Upd09Pins
    $known=@($pins.Keys|Where-Object {Test-Patch11ExactString -Actual $_ -Expected $RelativePath})
    if($known.Count -ne 1){throw 'Unreviewed assessment evidence path.'}
    $pin=$pins[$known[0]]
    $root=Resolve-Build01Root -Root $script:Upd09RepoRoot
    $parts=$RelativePath.Split('/');$file=$root
    for($i=0;$i -lt $parts.Count;$i++){$file=Resolve-Patch02ExactChild -Parent $file -Name $parts[$i] -Directory ($i -lt $parts.Count-1)}
    if(-not (Test-PathWithinWorkspace -Path $file -WorkspaceRoot $root)){throw 'Unsafe assessment evidence location.'}
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($file,65536,5000)
    $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes $pin.Bytes -Newlines $pin.LF -ExpectedBlob $pin.Blob -ExpectedSHA256 $pin.SHA256 -Kind $RelativePath
    return [Text.UTF8Encoding]::new($false,$true).GetString($canonical)
}
function Assert-Upd09ReceiptBlobs {
    param([object]$Report,[string]$Id)
    $pins=Get-Upd09Pins
    foreach($p in @("scripts/components/upd/$Id.ps1","tests/unit/$Id.Tests.ps1")){
        $prop=@($Report.tested_blob_shas.PSObject.Properties|Where-Object {Test-Patch11ExactString -Actual $_.Name -Expected $p})
        if($prop.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $prop[0].Value -Expected $pins[$p].Blob)){throw 'Assessment dependency source-test mismatch.'}
    }
}
function Get-Upd09Decision {
    # Pure policy, not an authorization. Require a stable newer version with
    # complete mapping and completed applicable regression gate before
    # recommending a candidate build; historical-only inputs always HOLD.
    param(
        [Parameter(Mandatory)][ValidateRange(0,3)][int]$OlderProfiles,
        [Parameter(Mandatory)][ValidateRange(0,3)][int]$EqualProfiles,
        [Parameter(Mandatory)][ValidateRange(0,3)][int]$NewerProfiles,
        [Parameter(Mandatory)][bool]$LatestStable,
        [Parameter(Mandatory)][bool]$MappingComplete,
        [Parameter(Mandatory)][bool]$RegressionGatePassed,
        [Parameter(Mandatory)][bool]$HistoricalOnly
    )
    if($OlderProfiles+$EqualProfiles+$NewerProfiles -ne 3){throw 'All three assessed profiles required.'}
    $reasonCodes=[Collections.Generic.List[string]]::new()
    if($HistoricalOnly){$reasonCodes.Add('HistoricalEvidenceOnly')}
    if(-not $LatestStable){$reasonCodes.Add('LatestNotStable')}
    if($OlderProfiles -eq 0){$reasonCodes.Add('NoNewerUpstreamVersion')}
    if($NewerProfiles -gt 0){$reasonCodes.Add('DowngradeRisk')}
    if(-not $MappingComplete){$reasonCodes.Add('RequiredTestMappingIncomplete')}
    if(-not $RegressionGatePassed){$reasonCodes.Add('RequiredRegressionEvidenceBlocked')}
    if($reasonCodes.Count -eq 0){$reasonCodes.Add('NewerStableWithCompletedRegressionGate');$decision='should-build'}
    else{$decision='hold'}
    return [pscustomobject]@{Decision=$decision;ReasonCodes=$reasonCodes.ToArray();CandidateBuildRecommended=($decision -ceq 'should-build');BuildAuthorized=$false;ReleaseAuthorized=$false}
}
function ConvertFrom-Upd09PinnedJson {
    param([string]$Text,[int]$Depth)
    # Keep historical timestamp strings on newer PowerShell builds while
    # preserving compatibility with the 7.2 minimum.
    $command=Get-Command ConvertFrom-Json -CommandType Cmdlet -ErrorAction Stop
    if($command.Parameters.ContainsKey('DateKind')){return (ConvertFrom-Json -InputObject $Text -Depth $Depth -DateKind String -ErrorAction Stop)}
    return (ConvertFrom-Json -InputObject $Text -Depth $Depth -ErrorAction Stop)
}
function ConvertTo-Upd09TimeText {
    param([AllowNull()][object]$Value)
    $stamp=[DateTimeOffset]::MinValue
    if($Value -is [datetime] -or $Value -is [DateTimeOffset]){$stamp=[DateTimeOffset]$Value}
    elseif($Value -isnot [string] -or -not [DateTimeOffset]::TryParse($Value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$stamp)){throw 'Invalid historical timestamp.'}
    return $stamp.ToUniversalTime().ToString('o',[Globalization.CultureInfo]::InvariantCulture)
}
function Get-Upd09AcceptedAssessment {
    # Exact accepted historical reports, not live upstream state. All files
    # including dependency source/test bytes are pinned and read-only.
    $pins=Get-Upd09Pins;$texts=[ordered]@{}
    foreach($p in $pins.Keys){$texts[$p]=Read-Upd09PinnedFile -RelativePath $p}
    $comparisonReport=ConvertFrom-Upd09PinnedJson -Text $texts['reports/upd/UPD-03.json'] -Depth 40
    $mappingReport=ConvertFrom-Upd09PinnedJson -Text $texts['reports/upd/UPD-08.json'] -Depth 35
    $releaseReport=ConvertFrom-Upd09PinnedJson -Text $texts['reports/upd/UPD-02.json'] -Depth 24
    Assert-Upd01ExactFields -Record $comparisonReport -Expected ([ordered]@{id='UPD-03';issue=214;status='PASS';tested_head='cf97ca415a1e5525318fdd3c14bec2cbc22eec59';job_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52830195466/job/163537705893'})
    Assert-Upd01ExactFields -Record $mappingReport -Expected ([ordered]@{id='UPD-08';issue=225;status='PASS';mappingStatus='PASS';regressionGate='BLOCKED';verifiedReproductions=0;tested_head='7195c9da3e45d0423585a995e0507ea4c67545ef';job_url='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52744772610/job/163246633487'})
    Assert-Upd01ExactFields -Record $releaseReport -Expected ([ordered]@{id='UPD-02';issue=212;status='PASS';source_head='fb10cb56d7b5d461c085c3a9e8815e8ecc1f78ca';job='https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52722098383/job/163170209703'})
    Assert-Upd09ReceiptBlobs -Report $comparisonReport -Id 'UPD-03'
    Assert-Upd09ReceiptBlobs -Report $mappingReport -Id 'UPD-08'
    Assert-Upd09ReceiptBlobs -Report $releaseReport -Id 'UPD-02'
    $release=$releaseReport.liveRelease
    $tag=$release.tag_name
    if($tag -isnot [string] -or $tag -cnotmatch '\Av(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\z' -or
        -not (Test-Patch11ExactString -Actual $tag -Expected 'v1.76.1') -or
        -not (Test-Patch11ExactString -Actual $release.html_url -Expected "https://github.com/rclone/rclone/releases/tag/$tag")){throw 'Unverified stable upstream tag or release URL.'}
    $comp=$comparisonReport.actualVerifiedMetadata
    Assert-Upd01ExactFields -Record $comp -Expected ([ordered]@{Id='UPD-03';Status='PASS';EvidenceMode='ExactAcceptedHistoricalDependencies';CurrentReceiptScope='ExplicitPrivateLabOnly';
        LatestEvidenceBlob=$pins['reports/upd/UPD-02.json'].Blob;NoFreshInstalledStateClaim=$true;NoFreshLatestReleaseClaim=$true;
        NoNetwork=$true;NoWrites=$true;NoInstall=$true;NoBuild=$true;NoScheduling=$true;NoReleasePublication=$true;RuntimeVerified=$false})
    if(-not (Test-Patch11ExactString -Actual (ConvertTo-Upd09TimeText -Value $comp.LatestHistoricalCheckedAt) -Expected (ConvertTo-Upd09TimeText -Value $release.checked_at))){throw 'Historical release observation time differs.'}
    if($comp.Comparisons.Count -ne 3){throw 'Exact three historical comparisons required.'}
    $profiles=[Collections.Generic.List[object]]::new();$older=0;$equal=0;$newer=0
    foreach($name in @('stock','core','plus')){
        $rows=@($comp.Comparisons|Where-Object {Test-Patch11ExactString -Actual $_.Profile -Expected $name})
        if($rows.Count -ne 1){throw 'Ambiguous historical profile.'}
        $row=$rows[0];$pin=Get-Build08ReviewedPin -Profile $name
        $parsed=ConvertFrom-Upd01VersionLine -VersionLine $pin.Version
        Assert-Upd01ExactFields -Record $row -Expected ([ordered]@{CurrentFullVersion=$parsed.FullVersion;CurrentUpstreamVersion=$parsed.UpstreamVersion;CurrentCustomSuffix=$parsed.CustomSuffix;
            ArtifactSHA256=$pin.Sha256;ArtifactBytes=$pin.Bytes;LatestUpstreamVersion=$tag;LatestStable=$true})
        $result=Compare-ReleaseVersions -Current $row.CurrentFullVersion -Latest $tag
        if($result.Status -cne 'PASS' -or $result.Comparison -ne $row.Comparison -or
            -not (Test-Patch11ExactString -Actual $result.Relation -Expected $row.Relation) -or $result.UpdateAvailable -ne $row.UpdateAvailable){throw 'Historical comparison does not match pure recomputation.'}
        if($result.Comparison -lt 0){$older++}elseif($result.Comparison -gt 0){$newer++}else{$equal++}
        $profiles.Add([pscustomobject][ordered]@{Profile=$name;CurrentFullVersion=$row.CurrentFullVersion;CurrentUpstreamVersion=$row.CurrentUpstreamVersion;CurrentCustomSuffix=$row.CurrentCustomSuffix;
            ArtifactSHA256=$row.ArtifactSHA256;ArtifactBytes=$row.ArtifactBytes;Relation=$result.Relation;Comparison=$result.Comparison;UpdateAvailable=$result.UpdateAvailable})
    }
    $mapping=$mappingReport.actualMapping
    Assert-Upd01ExactFields -Record $mapping -Expected ([ordered]@{version=$tag;mappingStatus='PASS';observedStatusCount=6;regressionGate='BLOCKED';verifiedReproductions=0;appliedPatch=$false;releasedFixVerified=$false})
    $defs=@(Get-Upd08Definitions)
    if($mapping.requirements.Count -ne 6 -or $defs.Count -ne 6){throw 'Exact six regression requirements required.'}
    $requirements=[Collections.Generic.List[object]]::new()
    foreach($definition in $defs){
        $mapped=@($mapping.requirements|Where-Object {$_.number -eq $definition.Number})
        if($mapped.Count -ne 1){throw 'Ambiguous regression requirement.'}
        $one=$mapped[0]
        $kindPath=if($definition.Kind -ceq 'pull_request'){'pull'}else{'issues'}
        $source="https://github.com/rclone/rclone/$kindPath/$($definition.Number)"
        $applicable=if($definition.Number -eq 10731){'Plus only when Union selected'}else{'Core/Plus relevant'}
        Assert-Upd01ExactFields -Record $one -Expected ([ordered]@{number=$definition.Number;kind=$definition.Kind;testId=$definition.TestId;testIssue=$definition.TestIssue;
            source=$source;applicable=$applicable;remoteState='open';reproductionStatus='UNKNOWN';executionStatus='BLOCKED'})
        $requirements.Add([pscustomobject][ordered]@{
            UpstreamNumber=$definition.Number;Kind=$definition.Kind;SourceURL=$source;HistoricalRemoteState=$one.remoteState;ApplicableProfiles=$applicable;
            TestId=$definition.TestId;TestIssue=$definition.TestIssue;TestIssueURL="https://github.com/hvduong2k5/GGDrivePartition/issues/$($definition.TestIssue)";ExpectedEvidencePath=$definition.Evidence;
            Scenario=$definition.Scenario;Expected=$definition.Expected;RequiredLab=$definition.RequiredLab;MaxAttempts=$definition.MaxAttempts;TimeoutSeconds=$definition.TimeoutSeconds;
            ReproductionStatus=$one.reproductionStatus;ExecutionStatus=$one.executionStatus;Required=$true
        })
    }
    $decision=Get-Upd09Decision -OlderProfiles $older -EqualProfiles $equal -NewerProfiles $newer -LatestStable $true -MappingComplete $true -RegressionGatePassed $false -HistoricalOnly $true
    $reasons=@(
        'All three actual historical private-lab Stock/Core/Plus artifacts have the same upstream version as the historical stable release; no newer version is established.',
        'Six regression requirements are mapped but all applicable reproductions remain UNKNOWN and execution BLOCKED; no released fix or runtime regression pass is established.',
        'The assessment uses accepted historical release and artifact receipts only. A new official stable release observation and authorized candidate/regression assessment are required before a build recommendation.'
    )
    return [pscustomobject][ordered]@{
        SchemaVersion=1;Id='UPD-09';EvidenceMode='ExactAcceptedHistoricalDependencies';Tag=$tag;ReleaseURL=$release.html_url;ReleasePublishedAt=(ConvertTo-Upd09TimeText -Value $release.published_at);
        LatestHistoricalCheckedAt=(ConvertTo-Upd09TimeText -Value $release.checked_at);Decision=$decision.Decision;ReasonCodes=$decision.ReasonCodes;Reasons=$reasons;CandidateBuildRecommended=$decision.CandidateBuildRecommended;
        Profiles=$profiles.ToArray();RequiredTests=$requirements.ToArray();MappingStatus=$mapping.mappingStatus;RegressionGate=$mapping.regressionGate;VerifiedReproductions=$mapping.verifiedReproductions;
        Evidence=@(
            [pscustomobject][ordered]@{Id='UPD-03';Report='reports/upd/UPD-03.json';GitBlob=$pins['reports/upd/UPD-03.json'].Blob;SHA256=$pins['reports/upd/UPD-03.json'].SHA256;Job=$comparisonReport.job_url},
            [pscustomobject][ordered]@{Id='UPD-08';Report='reports/upd/UPD-08.json';GitBlob=$pins['reports/upd/UPD-08.json'].Blob;SHA256=$pins['reports/upd/UPD-08.json'].SHA256;Job=$mappingReport.job_url},
            [pscustomobject][ordered]@{Id='UPD-02';Report='reports/upd/UPD-02.json';GitBlob=$pins['reports/upd/UPD-02.json'].Blob;SHA256=$pins['reports/upd/UPD-02.json'].SHA256;Job=$releaseReport.job})
        FreshLatestVerified=$false;UserInstalledStateVerified=$false;BuildAuthorized=$false;ReleaseAuthorized=$false;AppliedPatch=$false;ReleasedFixVerified=$false;
        NoNetwork=$true;NoExecutableRun=$true;NoBuild=$true;NoInstall=$true;NoScheduling=$true;NoReleasePublication=$true;RuntimeVerified=$false
    }
}
function ConvertTo-Upd09Markdown {
    param([object]$Assessment)
    # The public writer calls this only on the exact pinned assessment;
    # no raw issue body, user input, credentials, or source files embedded.
    $lines=[Collections.Generic.List[string]]::new()
    foreach($line in @(('# Upstream update assessment: '+$Assessment.Tag),'',('Decision: **'+$Assessment.Decision+'**'),'',
        ('Official release: '+$Assessment.ReleaseURL),('Historical release checked: '+$Assessment.LatestHistoricalCheckedAt),'',
        '## Reasons','')){$lines.Add($line)}
    foreach($reason in $Assessment.Reasons){$lines.Add('- '+$reason)}
    $lines.Add('');$lines.Add('## Historical profile comparison');$lines.Add('')
    foreach($profileRow in $Assessment.Profiles){$lines.Add('- '+$profileRow.Profile+': '+$profileRow.CurrentFullVersion+' / '+$profileRow.CurrentUpstreamVersion+' = '+$Assessment.Tag+' ('+$profileRow.Relation+')')}
    $lines.Add('');$lines.Add('## Required tests');$lines.Add('')
    foreach($requirement in $Assessment.RequiredTests){
        $lines.Add('- '+$requirement.TestId+' (#'+$requirement.TestIssue+') for upstream #'+$requirement.UpstreamNumber+': '+$requirement.ApplicableProfiles+'; '+$requirement.ReproductionStatus+'/'+$requirement.ExecutionStatus)
        $lines.Add('  - Source: '+$requirement.SourceURL)
        $lines.Add('  - Project test: '+$requirement.TestIssueURL)
        $lines.Add('  - Scenario: '+$requirement.Scenario)
        $lines.Add('  - Expected: '+$requirement.Expected)
        $lines.Add('  - Required lab: '+$requirement.RequiredLab)
        $lines.Add('  - Expected evidence: '+$requirement.ExpectedEvidencePath)
    }
    $lines.Add('');$lines.Add('Regression gate: '+$Assessment.RegressionGate+'; verified reproductions: '+$Assessment.VerifiedReproductions+'.')
    $lines.Add('');$lines.Add('## Scope')
    $lines.Add('Historical private-lab and public release metadata only. No fresh installed-state or latest-release claim, no network request, executable run, build, installation, scheduling, patch or release approval.')
    return (($lines.ToArray() -join [char]10)+[char]10)
}
function Find-Upd09ExactChild {
    param([string]$Parent,[string]$Leaf,[bool]$Directory)
    # Only known output directory and strict stable assessment leaves.
    if(($Directory -and $Leaf -cne 'update') -or (-not $Directory -and $Leaf -cnotmatch '\Aassessment-v(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\.(?:json|md)\z')){throw 'Unreviewed output name.'}
    $expected=[IO.Path]::Combine($Parent,$Leaf)
    $entries=[Collections.Generic.List[string]]::new();$count=0
    foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($Parent)){
        $count++;if($count -gt 4096){throw 'Assessment output directory exceeds bounded enumeration.'}
        if([string]::Equals([IO.Path]::GetFileName($entry),$Leaf,[StringComparison]::OrdinalIgnoreCase)){$entries.Add($entry)}
    }
    if($entries.Count -eq 0){return $null}
    if($entries.Count -ne 1 -or -not (Test-Patch11ExactString -Actual $entries[0] -Expected $expected)){throw 'Assessment output path alias or ambiguity.'}
    $resolved=Resolve-Patch02ExactChild -Parent $Parent -Name $Leaf -Directory $Directory
    if(-not (Test-Patch11ExactString -Actual $resolved -Expected $expected)){throw 'Assessment output path identity changed.'}
    return $resolved
}
function Get-Upd09ByteSHA {
    param([byte[]]$Bytes)
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
}
function Test-Upd09ExactExisting {
    param([string]$Path,[byte[]]$Expected)
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($Path,65536,5000)
    return ($raw.Length -eq $Expected.Length -and (Test-Patch11ExactString -Actual (Get-Upd09ByteSHA -Bytes $raw) -Expected (Get-Upd09ByteSHA -Bytes $Expected)))
}
function Write-Upd09Temporary {
    param([string]$Path,[byte[]]$Bytes,[ValidateRange(1,15)][int]$TimeoutSeconds)
    if($Bytes.Length -lt 1 -or $Bytes.Length -gt 65536){throw 'Assessment bytes exceed write bound.'}
    $stream=$null;$clock=[Diagnostics.Stopwatch]::StartNew()
    try{
        $stream=[IO.FileStream]::new($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::WriteThrough)
        Assert-Build08SingleLinkHandle -Stream $stream
        $pending=$stream.WriteAsync($Bytes,0,$Bytes.Length)
        $wait=[int][Math]::Max(0,$TimeoutSeconds*1000-$clock.ElapsedMilliseconds)
        if($wait -le 0 -or -not $pending.Wait($wait)){throw 'Assessment write timed out.'}
        [void]$pending.GetAwaiter().GetResult()
        $flush=$stream.FlushAsync()
        $wait=[int][Math]::Max(0,$TimeoutSeconds*1000-$clock.ElapsedMilliseconds)
        if($wait -le 0 -or -not $flush.Wait($wait)){throw 'Assessment flush timed out.'}
        [void]$flush.GetAwaiter().GetResult()
        Assert-Build08SingleLinkHandle -Stream $stream
        if($stream.Length -ne $Bytes.Length){throw 'Assessment temporary byte length differs.'}
    }finally{if($null -ne $stream){$stream.Dispose()}}
}
function Write-UpdateAssessment {
    <#
    .SYNOPSIS
    Generate the accepted historical assessment pair in a specifically
    authorized, marked private workspace. Never use arbitrary evidence,
    change tracked repo files, execute a build/EXE, or query latest online.
    Existing matching pair is idempotent; any conflicting/partial pair,
    alias, hardlink, reparse point or out-of-scope path blocks. File
    publication is no-overwrite per file, not a cross-file transaction.
    If interrupted, discard the isolated lab; do not auto-delete any file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(1,15)][int]$TimeoutSeconds=10
    )
    $receipt=[ordered]@{Id='UPD-09';Status='BLOCKED';Stage='scope';Assessment=$null;JSONPath=$null;MarkdownPath=$null;JSONSHA256=$null;MarkdownSHA256=$null;
        JSONBytes=$null;MarkdownBytes=$null;Disposition=$null;OutputPairVerified=$false;PartialOutputPossible=$false;Reason=$null;
        NoNetwork=$true;NoBuild=$true;NoExecutableRun=$true;NoInstall=$true;NoScheduling=$true;NoReleasePublication=$true;NoUserDataWrite=$true;RuntimeVerified=$false}
    try{
        $workspace=Resolve-Upd01PrivateWorkspace -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $repoRoot=Resolve-Build01Root -Root $script:Upd09RepoRoot
        if($workspace.StartsWith($repoRoot+'\',[StringComparison]::OrdinalIgnoreCase) -or $repoRoot.StartsWith($workspace+'\',[StringComparison]::OrdinalIgnoreCase) -or
            [string]::Equals($workspace,$repoRoot,[StringComparison]::OrdinalIgnoreCase)){throw 'Tracked checkout cannot be used as an assessment workspace.'}
        $receipt.Stage='accepted-evidence'
        $assessment=Get-Upd09AcceptedAssessment
        $tag=$assessment.Tag
        $jsonLeaf="assessment-$tag.json";$markdownLeaf="assessment-$tag.md"
        $utf8=[Text.UTF8Encoding]::new($false,$true)
        $jsonText=(ConvertTo-Json -InputObject $assessment -Depth 20)+[char]10
        # ConvertTo-Json on Windows may add CRLF. Normalize only our own
        # newly serialized text; the exact accepted evidence bytes were
        # validated separately. Markdown and JSON output use LF/no BOM.
        $jsonText=$jsonText.Replace(([string][char]13+[char]10),[string][char]10)
        $mdText=ConvertTo-Upd09Markdown -Assessment $assessment
        $jsonBytes=$utf8.GetBytes($jsonText);$mdBytes=$utf8.GetBytes($mdText)
        if($jsonBytes.Length -gt 65536 -or $mdBytes.Length -gt 65536){throw 'Assessment pair exceeds output bound.'}
        $receipt.Stage='output-scope'
        $reports=Resolve-Patch02ExactChild -Parent $workspace -Name 'reports' -Directory $true
        $outDir=Find-Upd09ExactChild -Parent $reports -Leaf 'update' -Directory $true
        if($null -eq $outDir){
            $expectedDir=[IO.Path]::Combine($reports,'update')
            if(-not (Test-PathWithinWorkspace -Path $expectedDir -WorkspaceRoot $workspace)){throw 'Invalid assessment directory.'}
            [void][IO.Directory]::CreateDirectory($expectedDir)
            $outDir=Find-Upd09ExactChild -Parent $reports -Leaf 'update' -Directory $true
            if(-not (Test-Patch11ExactString -Actual $outDir -Expected $expectedDir)){throw 'Assessment directory creation not exact.'}
        }
        if(-not (Test-PathWithinWorkspace -Path $outDir -WorkspaceRoot $workspace)){throw 'Assessment directory escaped workspace.'}
        $jsonPath=Find-Upd09ExactChild -Parent $outDir -Leaf $jsonLeaf -Directory $false
        $mdPath=Find-Upd09ExactChild -Parent $outDir -Leaf $markdownLeaf -Directory $false
        if(($null -eq $jsonPath) -ne ($null -eq $mdPath)){throw 'Partial assessment pair refused; no replacement or deletion.'}
        if($null -ne $jsonPath){
            $receipt.Stage='existing-pair'
            if(-not (Test-Upd09ExactExisting -Path $jsonPath -Expected $jsonBytes) -or -not (Test-Upd09ExactExisting -Path $mdPath -Expected $mdBytes)){throw 'Existing assessment pair differs; no overwrite.'}
            $receipt.Disposition='AlreadyExact'
        }else{
            $receipt.Stage='create-pair'
            $receipt.PartialOutputPossible=$true
            $jsonPath=[IO.Path]::Combine($outDir,$jsonLeaf);$mdPath=[IO.Path]::Combine($outDir,$markdownLeaf)
            $nonce=[guid]::NewGuid().ToString('N')
            $jsonTemp=[IO.Path]::Combine($outDir,('.assessment-'+$nonce+'.json.tmp'))
            $mdTemp=[IO.Path]::Combine($outDir,('.assessment-'+$nonce+'.md.tmp'))
            foreach($p in @($jsonPath,$mdPath,$jsonTemp,$mdTemp)){
                if(-not (Test-PathWithinWorkspace -Path $p -WorkspaceRoot $workspace)){throw 'Assessment output escaped workspace.'}
            }
            Write-Upd09Temporary -Path $jsonTemp -Bytes $jsonBytes -TimeoutSeconds $TimeoutSeconds
            Write-Upd09Temporary -Path $mdTemp -Bytes $mdBytes -TimeoutSeconds $TimeoutSeconds
            $rechecked=Find-Upd09ExactChild -Parent $reports -Leaf 'update' -Directory $true
            if(-not (Test-Patch11ExactString -Actual $rechecked -Expected $outDir) -or
                $null -ne (Find-Upd09ExactChild -Parent $outDir -Leaf $jsonLeaf -Directory $false) -or
                $null -ne (Find-Upd09ExactChild -Parent $outDir -Leaf $markdownLeaf -Directory $false)){throw 'Output path changed before publication.'}
            # Same-directory move without replacement. No claim of an atomic
            # two-file transaction. No deletion/overwrite on interruption.
            [IO.File]::Move($jsonTemp,$jsonPath,$false)
            [IO.File]::Move($mdTemp,$mdPath,$false)
            $receipt.Disposition='CreatedNew'
        }
        $receipt.Stage='verify-pair'
        $verifiedDir=Find-Upd09ExactChild -Parent $reports -Leaf 'update' -Directory $true
        if(-not (Test-Patch11ExactString -Actual $verifiedDir -Expected $outDir) -or
            -not (Test-Patch11ExactString -Actual (Find-Upd09ExactChild -Parent $outDir -Leaf $jsonLeaf -Directory $false) -Expected $jsonPath) -or
            -not (Test-Patch11ExactString -Actual (Find-Upd09ExactChild -Parent $outDir -Leaf $markdownLeaf -Directory $false) -Expected $mdPath) -or
            -not (Test-Upd09ExactExisting -Path $jsonPath -Expected $jsonBytes) -or -not (Test-Upd09ExactExisting -Path $mdPath -Expected $mdBytes)){throw 'Assessment output pair verification failed.'}
        $receipt.PartialOutputPossible=$false
        $receipt.Assessment=$assessment;$receipt.JSONPath="reports/update/$jsonLeaf";$receipt.MarkdownPath="reports/update/$markdownLeaf"
        $receipt.JSONSHA256=Get-Upd09ByteSHA -Bytes $jsonBytes;$receipt.MarkdownSHA256=Get-Upd09ByteSHA -Bytes $mdBytes
        $receipt.JSONBytes=$jsonBytes.Length;$receipt.MarkdownBytes=$mdBytes.Length;$receipt.OutputPairVerified=$true
        $receipt.Status='PASS';$receipt.Stage='complete'
    }catch{
        $receipt.Reason='Assessment refused; see Stage. No existing file replaced; partial new isolated output may require discarding the lab.'
    }
    return [pscustomobject]$receipt
}
