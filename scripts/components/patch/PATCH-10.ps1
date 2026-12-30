#requires -Version 7.2
# Read-only deterministic unified diff of exactly two reviewed registry files.
# No git subprocess, upstream code execution, formatter, patch or build.
# Accepted SRC-13 scope verifier runs its own trusted bounded lab helper.
# Source: https://github.com/rclone/rclone/blob/v1.76.1/cmd/all/all.go
function Get-Patch10Hash {
    param([string]$Text)
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.UTF8Encoding]::new($false,$true).GetBytes($Text))).ToLowerInvariant()
}
function Assert-Patch10ReceiptFields {
    param([AllowNull()][object]$Record,[string[]]$Required)
    if ($null -eq $Record -or $Record -is [array]) { throw 'Missing or ambiguous required evidence.' }
    $names=if ($Record -is [Collections.IDictionary]) { @($Record.Keys) } else { @($Record.PSObject.Properties.Name) }
    foreach ($keyName in $Required) {
        if (@($names | Where-Object { $_ -is [string] -and $_ -ceq $keyName }).Count -ne 1 -or
            @($names | Where-Object { $_ -is [string] -and $_ -ieq $keyName }).Count -ne 1) { throw 'Missing or case-ambiguous receipt field.' }
    }
}
function Assert-Patch10True {
    param([object]$Record,[string[]]$Names)
    foreach ($keyName in $Names) {
        if ($Record.$keyName -isnot [bool] -or -not $Record.$keyName) { throw 'Required evidence gate did not pass.' }
    }
}

function Get-Patch10GitBlobIdentity {
    param([byte[]]$Bytes)
    # Assemble Git's ASCII type/length then one explicit zero BYTE, not a
    # PowerShell character/string conversion. Hash the exact joined bytes.
    $header=[Text.Encoding]::ASCII.GetBytes(('blob '+$Bytes.Length.ToString([Globalization.CultureInfo]::InvariantCulture)))
    $joined=[byte[]]::new($header.Length+1+$Bytes.Length)
    [Buffer]::BlockCopy($header,0,$joined,0,$header.Length)
    $joined[$header.Length]=[byte]0
    [Buffer]::BlockCopy($Bytes,0,$joined,$header.Length+1,$Bytes.Length)
    return [Convert]::ToHexString([Security.Cryptography.SHA1]::HashData($joined)).ToLowerInvariant()
}
function ConvertFrom-Patch10PinnedCheckoutBytes {
    # Exact tracked text only. This byte-oriented normalizer avoids ambiguous
    # overload resolution/character conversions. Accept only canonical LF
    # or complete checkout CRLF, preserving every other byte verbatim.
    param([byte[]]$Bytes,[int]$ExpectedBytes,[int]$Newlines,[string]$ExpectedBlob,[string]$ExpectedSHA256,[string]$Kind)
    if ($ExpectedBytes -lt 1 -or $ExpectedBytes -gt 64KB -or $Newlines -lt 1 -or $Newlines -gt $ExpectedBytes -or
        $ExpectedBlob -cnotmatch '\A[0-9a-f]{40}\z' -or $ExpectedSHA256 -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid reviewed formatter file pin.' }
    $rawBlob=Get-Patch10GitBlobIdentity -Bytes $Bytes
    $rawSha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
    $canonicalBlob='not-computed';$canonicalSha='not-computed';$canonicalBytes=-1
    $candidate=$null
    $lfCount=0;$crCount=0;$badNewline=$false
    if ($Bytes.Length -eq $ExpectedBytes -or $Bytes.Length -eq ($ExpectedBytes+$Newlines)) {
        $isCrlf=$Bytes.Length -eq ($ExpectedBytes+$Newlines)
        $candidate=[byte[]]::new($ExpectedBytes)
        $position=0
        for ($i=0;$i -lt $Bytes.Length;$i++) {
            $oneByte=$Bytes[$i]
            if ($oneByte -eq 13) {
                if (-not $isCrlf -or $i+1 -ge $Bytes.Length -or $Bytes[$i+1] -ne 10) { $badNewline=$true;break }
                $crCount++
                continue
            }
            if ($oneByte -eq 10) {
                if ($isCrlf -and ($i -lt 1 -or $Bytes[$i-1] -ne 13)) { $badNewline=$true;break }
                $lfCount++
            }
            if ($position -ge $candidate.Length) { $badNewline=$true;break }
            $candidate[$position]=$oneByte;$position++
        }
        if (-not $badNewline -and $position -eq $ExpectedBytes -and $lfCount -eq $Newlines -and
            (($isCrlf -and $crCount -eq $Newlines) -or (-not $isCrlf -and $crCount -eq 0))) {
            $canonicalBytes=$candidate.Length
            $canonicalBlob=Get-Patch10GitBlobIdentity -Bytes $candidate
            $canonicalSha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($candidate)).ToLowerInvariant()
            # SHA-256 is the independently computed strong pin for the exact
            # connector bytes; Git blob must also match, never accept a
            # synthetic header/alternate text as a fallback.
            if ($canonicalBlob -ceq $ExpectedBlob -and $canonicalSha -ceq $ExpectedSHA256) {
                return ,$candidate
            }
        }
    }
    # Only approved labels, byte counts, and digests; never paths/content.
    throw ("Tracked formatter pin mismatch: kind={0}; rawBytes={1}; rawBlob={2}; rawSHA256={3}; canonicalBytes={4}; canonicalBlob={5}; canonicalSHA256={6}; expectedBytes={7}; expectedBlob={8}; expectedSHA256={9}; lf={10}; cr={11}" -f
        $Kind,$Bytes.Length,$rawBlob,$rawSha,$canonicalBytes,$canonicalBlob,$canonicalSha,$ExpectedBytes,$ExpectedBlob,$ExpectedSHA256,$lfCount,$crCount)
}
$script:Patch10RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Read-Patch10PinnedTrackedFile {
    param([ValidateSet('report','source')][string]$Kind)
    # Exact reviewed package checkout only; no caller-supplied paths. Require
    # a local physical volume and top-down non-reparse names before any read.
    $root=ConvertTo-Src05LocalPath -RawPath $script:Patch10RepositoryRoot
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $root.Substring(0,2).ToUpperInvariant())) { throw 'Reviewed formatter evidence checkout not on a verified local volume.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($root))
    if ($Kind -ceq 'report') {
        $parent=Resolve-Patch02ExactChild -Parent $root -Name 'reports' -Directory $true
        $parent=Resolve-Patch02ExactChild -Parent $parent -Name 'patch' -Directory $true
        $path=Resolve-Patch02ExactChild -Parent $parent -Name 'PATCH-09.json' -Directory $false
        $expected='204adc5394b9e0c18916d4e4e6d30ded539c3f6a';$expectedSha='495b7f08a4bd07ebbbd40a5fe53836f9f1c716f8637b2d893fe3c8b90a78ef0f';$expectedBytes=9570;$expectedNewlines=188
    } else {
        $parent=Resolve-Patch02ExactChild -Parent $root -Name 'scripts' -Directory $true
        $parent=Resolve-Patch02ExactChild -Parent $parent -Name 'components' -Directory $true
        $parent=Resolve-Patch02ExactChild -Parent $parent -Name 'patch' -Directory $true
        $path=Resolve-Patch02ExactChild -Parent $parent -Name 'PATCH-09.ps1' -Directory $false
        $expected='10491d5c15bae980153c7f27cffe54143edb0990';$expectedSha='d31bf3f587bedc3789a02ed039937fd7e490638cff55fa40f1f1bb892166f141';$expectedBytes=27154;$expectedNewlines=353
    }
    $reader=Get-Patch02ReaderType
    $bytes=$reader::ReadBounded($path,65536,5000)
    $bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $bytes -ExpectedBytes $expectedBytes -Newlines $expectedNewlines -ExpectedBlob $expected -ExpectedSHA256 $expectedSha -Kind $Kind
    if ($Kind -ceq 'report') {
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        return ,(ConvertFrom-Json -InputObject $text -AsHashtable -Depth 40 -ErrorAction Stop)
    }
}
function Read-Patch10AcceptedFormatReport {
    # Verify exact tracked report and matching implementation source, not
    # ordinary fixture run_url; only the manual Go lab performed gofmt.
    $record=Read-Patch10PinnedTrackedFile -Kind report
    $null=Read-Patch10PinnedTrackedFile -Kind source
    Assert-Patch10ReceiptFields -Record $record -Required @('id','issue','status','tested_head','tested_blob_shas','manualLab','actualVerifiedMetadata','actualManualReceipt')
    $manual=$record.manualLab;$receipt=$record.actualManualReceipt
    Assert-Patch10ReceiptFields -Record $manual -Required @('run_url','job_url','artifacts')
    Assert-Patch10ReceiptFields -Record $receipt -Required @('Id','Status','Stage','Head','Branch','RunId','UnitLiveExit','VerifiedArchive','SelectedVerifiedExecutable','ParentPathRestored','NoBuild','FormatterNoRegistryWrite','PrerequisitePatchPrivateWorkOnly','NoMachineInstall','NoMachinePathChange','Reason','ActualFormat')
    Assert-Patch10True -Record $receipt -Names @('VerifiedArchive','SelectedVerifiedExecutable','ParentPathRestored','NoBuild','FormatterNoRegistryWrite','PrerequisitePatchPrivateWorkOnly','NoMachineInstall','NoMachinePathChange')
    if ($record.id -cne 'PATCH-09' -or $record.issue -ne 74 -or $record.status -cne 'PASS' -or
        $record.tested_head -cne 'a6647e2e4d51c76b8c69d04cb80ebef781994be9' -or
        $record.tested_blob_shas['scripts/components/patch/PATCH-09.ps1'] -cne '10491d5c15bae980153c7f27cffe54143edb0990' -or
        $manual.run_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52779417694' -or
        $manual.job_url -cne 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52779417694/job/163364207532' -or
        $receipt.Id -cne 'PATCH-09' -or $receipt.Status -cne 'PASS' -or $receipt.Stage -cne 'complete' -or
        $receipt.Head -cne $record.tested_head -or $receipt.Branch -cne 'batch/20261230-074' -or $receipt.RunId -cne '52779417694' -or
        $receipt.UnitLiveExit -ne 0 -or $null -ne $receipt.Reason -or
        (ConvertTo-Json -InputObject $receipt.ActualFormat -Depth 40 -Compress) -cne (ConvertTo-Json -InputObject $record.actualVerifiedMetadata -Depth 40 -Compress)) { throw 'Actual manual formatter provenance does not match accepted receipt.' }
    $metadata=$record.actualVerifiedMetadata
    Assert-Patch10ReceiptFields -Record $metadata -Required @('ParentPathUnchanged','MalformedFixtureExit','GoSHA256','GofmtSHA256','GofmtBytes')
    if ($metadata.ParentPathUnchanged -isnot [bool] -or -not $metadata.ParentPathUnchanged -or $metadata.MalformedFixtureExit -ne 2 -or
        $metadata.GoSHA256 -cne $receipt.GoSHA256 -or $metadata.GofmtSHA256 -cne $receipt.GofmtSHA256 -or $metadata.GofmtBytes -ne $receipt.GofmtBytes) { throw 'Manual formatter binary/environment evidence differs.' }
    return ,$record
}

function New-Patch10Plan {
    param([object]$Manifest)
    $backend=Generate-BackendImportBlock -Manifest $Manifest
    $command=Generate-CommandImportBlock -Manifest $Manifest
    foreach ($generated in @($backend,$command)) {
        $kind=if ($generated.RelativePath -ceq 'backend/all/all.go') {'backend'} else {'cmd'}
        $stock=Get-Patch05PinnedLayout -Kind $kind
        $modified=New-Patch05Layout -PackageComment $stock.PackageComment -ImportComment $stock.ImportComment -Imports $generated.ImportPaths
        if ($modified.Group -cne $generated.Block -or $modified.Prefix -cne $stock.Prefix -or $modified.Suffix -cne $stock.Suffix -or
            $modified.Bytes -ge $stock.Bytes -or $modified.SHA256 -ceq $stock.SHA256 -or
            $generated.RegistrySha256 -cne $stock.SHA256 -or $generated.BlockSha256 -cne (Get-Patch10Hash -Text $generated.Block) -or
            $generated.EnvelopeSha256 -cne (Get-Patch10Hash -Text ($stock.Prefix+$stock.Suffix))) { throw 'Generated block differs from exact reviewed import-only layout.' }
        [pscustomobject]@{Kind=$kind;RelativePath=$generated.RelativePath;Stock=$stock;Modified=$modified;Generated=$generated}
    }
}
function Get-Patch10ExactReceiptFile {
    param([object[]]$Files,[string]$RelativePath)
    if ($Files.Count -ne 2) { throw 'Exactly two registry receipt files required.' }
    $matchesFound=@($Files | Where-Object {$null -ne $_ -and $_.RelativePath -is [string] -and $_.RelativePath -ieq $RelativePath})
    if ($matchesFound.Count -ne 1 -or $matchesFound[0].RelativePath -cne $RelativePath) { throw 'Missing, duplicate or case-aliased registry receipt.' }
    return $matchesFound[0]
}
function Assert-Patch10PatchAndFormat {
    param([object[]]$Plan,[object]$PatchEvidence,[object]$FormatEvidence)
    $ref=$Plan[0].Generated
    Assert-Patch10ReceiptFields -Record $PatchEvidence -Required @('Id','Status','Stage','Profile','Version','SourceCommit','AuthenticatedDigest','Files','RequestedCount','PublishedCount','CommitAttempts','PartialOrUnknown','OnlyImportBlocksChanged','OriginalUnchanged','NoBuild','RuntimeVerified','DoNotBuild','Reason')
    Assert-Patch10True -Record $PatchEvidence -Names @('OnlyImportBlocksChanged','OriginalUnchanged','NoBuild','DoNotBuild')
    if ($PatchEvidence.Id -cne 'PATCH-08' -or $PatchEvidence.Status -cne 'PASS' -or $PatchEvidence.Stage -cne 'complete' -or
        $PatchEvidence.Profile -cne $ref.Profile -or $PatchEvidence.Version -cne $ref.Version -or $PatchEvidence.SourceCommit -cne $ref.SourceCommit -or
        $PatchEvidence.AuthenticatedDigest -cne $ref.AuthenticatedDigest -or $PatchEvidence.Files -isnot [array] -or $PatchEvidence.Files.Count -ne 2 -or
        $PatchEvidence.RequestedCount -ne 2 -or $PatchEvidence.PublishedCount -ne 2 -or $PatchEvidence.CommitAttempts -ne 2 -or
        $PatchEvidence.PartialOrUnknown -isnot [bool] -or $PatchEvidence.PartialOrUnknown -or $PatchEvidence.RuntimeVerified -isnot [bool] -or $PatchEvidence.RuntimeVerified -or
        $null -ne $PatchEvidence.Reason) { throw 'Fresh successful complete paired PATCH-08 evidence required.' }

    Assert-Patch10ReceiptFields -Record $FormatEvidence -Required @('Id','Status','Stage','Profile','Version','SourceCommit','AuthenticatedDigest','ToolchainVersion','ToolchainPlatform','GoArchiveSHA256','GoSHA256','GofmtSHA256','GofmtBytes',
        'FormattedCount','Files','OriginalUnchanged','ScopeUnchanged','NoRegistryWrite','NoBuild','RuntimeVerified')
    Assert-Patch10True -Record $FormatEvidence -Names @('OriginalUnchanged','ScopeUnchanged','NoRegistryWrite','NoBuild')
    $fmtNames=if ($FormatEvidence -is [Collections.IDictionary]) {@($FormatEvidence.Keys)} else {@($FormatEvidence.PSObject.Properties.Name)}
    if ($fmtNames -ccontains 'DoNotBuild' -and $fmtNames -ccontains 'Reason') {
        if ($FormatEvidence.DoNotBuild -isnot [bool] -or -not $FormatEvidence.DoNotBuild -or $null -ne $FormatEvidence.Reason) { throw 'Direct format receipt did not complete.' }
        $evidenceMode='DirectSuccessfulReceipt'
    } else {
        # An accepted report projects actual observations and does not include
        # every direct result field. Do not invent missing values. Require
        # exact equality to the accepted manual artifact projection.
        $acceptedReport=Read-Patch10AcceptedFormatReport
        if ((ConvertTo-Json -InputObject $FormatEvidence -Depth 40 -Compress) -cne (ConvertTo-Json -InputObject $acceptedReport.actualVerifiedMetadata -Depth 40 -Compress)) { throw 'Formatter evidence does not equal accepted actual manual projection.' }
        $evidenceMode='PreviouslyVerifiedIdenticalBytes'
    }
    if ($FormatEvidence.Id -cne 'PATCH-09' -or $FormatEvidence.Status -cne 'PASS' -or $FormatEvidence.Stage -cne 'complete' -or
        $FormatEvidence.Profile -cne $ref.Profile -or $FormatEvidence.Version -cne $ref.Version -or $FormatEvidence.SourceCommit -cne $ref.SourceCommit -or
        $FormatEvidence.AuthenticatedDigest -cne $ref.AuthenticatedDigest -or $FormatEvidence.ToolchainVersion -cne '1.27.5' -or
        $FormatEvidence.ToolchainPlatform -cne 'windows/amd64' -or $FormatEvidence.GoArchiveSHA256 -cne 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847' -or
        $FormatEvidence.GoSHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or $FormatEvidence.GofmtSHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or
        $FormatEvidence.GofmtBytes -lt 1 -or $FormatEvidence.GofmtBytes -gt 128MB -or
        $FormatEvidence.FormattedCount -ne 2 -or $FormatEvidence.Files -isnot [array] -or $FormatEvidence.Files.Count -ne 2 -or
        $FormatEvidence.RuntimeVerified -isnot [bool] -or $FormatEvidence.RuntimeVerified) { throw 'Matching accepted successful complete PATCH-09 formatter evidence required.' }
    foreach ($entry in $Plan) {
        $patchFile=Get-Patch10ExactReceiptFile -Files $PatchEvidence.Files -RelativePath $entry.RelativePath
        $fmtFile=Get-Patch10ExactReceiptFile -Files $FormatEvidence.Files -RelativePath $entry.RelativePath
        Assert-Patch10ReceiptFields -Record $patchFile -Required @('RelativePath','BeforeSHA256','AfterSHA256','EnvelopeSHA256','BlockSHA256','ImportListSHA256','ImportCount','SelectedCount','Bytes','Published','Verified')
        Assert-Patch10True -Record $patchFile -Names @('Published','Verified')
        Assert-Patch10ReceiptFields -Record $fmtFile -Required @('RelativePath','ExitCode','StderrBytes','InputSHA256','OutputSHA256','ImportListSHA256','EnvelopeSHA256','ImportCount','Bytes','ByteIdentical','AstUnchanged')
        Assert-Patch10True -Record $fmtFile -Names @('ByteIdentical','AstUnchanged')
        if ($patchFile.BeforeSHA256 -cne $entry.Stock.SHA256 -or $patchFile.AfterSHA256 -cne $entry.Modified.SHA256 -or
            $patchFile.EnvelopeSHA256 -cne $entry.Generated.EnvelopeSha256 -or $patchFile.BlockSHA256 -cne $entry.Generated.BlockSha256 -or
            $patchFile.ImportListSHA256 -cne $entry.Generated.ImportListSha256 -or $patchFile.ImportCount -ne $entry.Generated.ImportCount -or
            $patchFile.SelectedCount -ne $entry.Generated.SelectedCount -or $patchFile.Bytes -ne $entry.Modified.Bytes -or
            $fmtFile.ExitCode -ne 0 -or $fmtFile.StderrBytes -ne 0 -or $fmtFile.InputSHA256 -cne $entry.Modified.SHA256 -or
            $fmtFile.OutputSHA256 -cne $entry.Modified.SHA256 -or $fmtFile.EnvelopeSHA256 -cne $entry.Generated.EnvelopeSha256 -or
            $fmtFile.ImportListSHA256 -cne $entry.Generated.ImportListSha256 -or $fmtFile.ImportCount -ne $entry.Generated.ImportCount -or $fmtFile.Bytes -ne $entry.Modified.Bytes) { throw 'Patch and formatter receipts do not match regenerated exact registry byte pins.' }
    }
    return $evidenceMode
}
function New-Patch10UnifiedFile {
    # This is a genuine unified hunk containing every changed line. Because
    # the reviewed registries differ only by removal of blank imports, a
    # deterministic subsequence comparison provides exact removals and context
    # without an external diff process or platform-specific quoting.
    param([object]$Plan,[string]$BeforeText,[string]$AfterText)
    if ($Plan.RelativePath -cnotin @('backend/all/all.go','cmd/all/all.go') -or $BeforeText -cne $Plan.Stock.Text -or $AfterText -cne $Plan.Modified.Text -or
        $BeforeText.Length -gt 64KB -or $AfterText.Length -gt 64KB -or $BeforeText -cmatch '\r' -or $AfterText -cmatch '\r' -or
        -not $BeforeText.EndsWith([string][char]10,[StringComparison]::Ordinal) -or -not $AfterText.EndsWith([string][char]10,[StringComparison]::Ordinal)) { throw 'Registry bytes or approved relative path mismatch.' }
    $oldLines=$BeforeText.Substring(0,$BeforeText.Length-1).Split([char]10)
    $newLines=$AfterText.Substring(0,$AfterText.Length-1).Split([char]10)
    if ($oldLines.Count -gt 512 -or $newLines.Count -gt 512 -or $oldLines.Count -le $newLines.Count) { throw 'Unexpected registry diff bounds or empty/non-pruning diff.' }
    $lines=[Collections.Generic.List[string]]::new()
    $relative=$Plan.RelativePath
    $lines.Add("diff --git a/$relative b/$relative")
    $lines.Add("--- a/$relative")
    $lines.Add("+++ b/$relative")
    $lines.Add("@@ -1,$($oldLines.Count) +1,$($newLines.Count) @@")
    $afterIndex=0;$removed=0
    foreach ($oldLine in $oldLines) {
        if ($afterIndex -lt $newLines.Count -and $oldLine -ceq $newLines[$afterIndex]) {
            $lines.Add(' '+$oldLine);$afterIndex++
        } else {
            if ($oldLine -cnotmatch '\A\t_ "github\.com/rclone/rclone/(?:backend|cmd)/[a-z0-9]+(?:/[a-z0-9]+)*"\z') { throw 'Diff would remove an unexpected non-import line.' }
            $lines.Add('-'+$oldLine);$removed++
        }
    }
    if ($afterIndex -ne $newLines.Count -or $removed -ne ($oldLines.Count-$newLines.Count) -or $removed -lt 1) { throw 'Patched text is not an exact import-line subsequence.' }
    $diff=($lines -join [char]10)+[char]10
    if ([Text.Encoding]::UTF8.GetByteCount($diff) -gt 64KB) { throw 'Diff output exceeds bound.' }
    return [pscustomobject]@{RelativePath=$relative;BeforeSHA256=$Plan.Stock.SHA256;AfterSHA256=$Plan.Modified.SHA256;BeforeBytes=$Plan.Stock.Bytes;AfterBytes=$Plan.Modified.Bytes
        RemovedLines=$removed;AddedLines=0;OldLines=$oldLines.Count;NewLines=$newLines.Count;UnifiedDiff=$diff;DiffSHA256=(Get-Patch10Hash -Text $diff)}
}
function Get-SourceDiff {
    <#
    .SYNOPSIS
    Generate an auditable unified content diff of the exact original and
    successfully patched/formatted profile copy. Use fresh direct SRC-12 and
    PATCH-08 pipeline evidence; PATCH-09 must be actual accepted formatting
    evidence for the same immutable registry byte hashes and selected profile.
    An accepted previously observed byte-identical formatter result is valid
    for exactly the same bytes; this task does not claim fresh gofmt.
    No external diff, Git exit-code interpretation, source/build execution,
    or registry write. Fresh SRC-13 signed scope verification uses only its
    accepted private reference stage. Valid differences have status PASS;
    read/validation failures
    BLOCKED, with no partial unsafe diff and no raw absolute paths.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Original,
        [Parameter(Mandatory,Position=1)][string]$Modified,
        [Parameter(Mandatory)][object]$Manifest,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][object]$VerifiedCopy,
        [Parameter(Mandatory)][object]$PatchEvidence,
        [Parameter(Mandatory)][object]$FormatEvidence,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(30,120)][int]$TimeoutSeconds=90,
        [ValidateRange(5,20)][int]$VerificationTimeoutSeconds=10,
        [ValidateRange(10,100)][int]$HelperTimeoutSeconds=45
    )
    $r=[ordered]@{Id='PATCH-10';Status='BLOCKED';Stage='input';Profile=$null;Version=$null;SourceCommit=$null;AuthenticatedDigest=$null;ChangedPaths=@();Files=@()
        UnifiedDiff=$null;DiffSha256=$null;ChangedCount=0;RemovedLines=0;AddedLines=0;MetadataOnlyPaths=@();OriginalUnchanged=$false;OnlyImportBlocksChanged=$false
        SourceScopeRechecked=$false;FormatterRerun=$false;FormatEvidenceMode=$null;WorkContentHash=$null;WorkMetadataHash=$null;NoPatch=$true;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    try {
        if (-not $IsWindows) { throw 'Verified diff requires Windows local private lab.' }
        $plan=@(New-Patch10Plan -Manifest $Manifest)
        $ref=$plan[0].Generated
        $r.Profile=$ref.Profile;$r.Version=$ref.Version;$r.SourceCommit=$ref.SourceCommit;$r.AuthenticatedDigest=$ref.AuthenticatedDigest
        $r.FormatEvidenceMode=Assert-Patch10PatchAndFormat -Plan $plan -PatchEvidence $PatchEvidence -FormatEvidence $FormatEvidence
        $workspace=ConvertTo-Src05LocalPath -RawPath $WorkspaceRoot
        $origRoot=ConvertTo-Src05LocalPath -RawPath $Original
        $modRoot=ConvertTo-Src05LocalPath -RawPath $Modified
        $expectedOrig=[IO.Path]::Combine($workspace,'upstream',$r.Version)
        $expectedMod=[IO.Path]::Combine($workspace,'work',$r.Profile,$r.Version)
        if ($origRoot -cne $expectedOrig -or $modRoot -cne $expectedMod -or $VerifiedCopy.Source -cne $origRoot -or $VerifiedCopy.Destination -cne $modRoot) { throw 'Input roots do not match exact immutable and selected work paths.' }

        $r.Stage='isolation'
        $canonical=$null;$isolationStatus=$null
        if (-not (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) -or
            $canonical -cne $workspace -or $isolationStatus -cne 'Isolated') { throw 'Dedicated private lab isolation did not pass.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($workspace))
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $workspace
        if ($lock['tag'] -cne $r.Version -or $lock['commit'] -cne $r.SourceCommit -or $lock['sha256'] -cne $r.AuthenticatedDigest) { throw 'Source lock differs from reviewed exact source.' }
        Assert-Src13CopyEvidence -Evidence $VerifiedCopy -Lock $lock -Source $origRoot -Work $modRoot -ProfileName $r.Profile

        $r.Stage='scope'
        # The caller must own this exclusive private lab throughout the
        # scope verification and subsequent read-only diff, with no concurrent
        # writers or renames; the receipt is not a filesystem transaction.
        # Fresh accepted full-tree signed reference comparison. This existing
        # verifier creates only its separately owned reference stage and
        # uses its trusted bounded helper, never compiles/runs upstream code.
        $scopeBudget=Get-Patch08Budget -Timer $timer -Total $TimeoutSeconds -Max $HelperTimeoutSeconds -Min 10 -Reserve ($VerificationTimeoutSeconds+10) -Divisor 2
        $scopeEvidence=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName $r.Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $VerifiedCopy -IncludeRelativeChanges -VerificationTimeoutSeconds $VerificationTimeoutSeconds -HelperTimeoutSeconds $scopeBudget
        Assert-Patch08Scope -Comparison $scopeEvidence -ExpectedContentPaths @('backend/all/all.go','cmd/all/all.go')
        if ($ScopeEvidence.Profile -cne $r.Profile -or $ScopeEvidence.Version -cne $r.Version -or $ScopeEvidence.Commit -cne $r.SourceCommit -or
            $ScopeEvidence.AuthenticatedDigest -cne $r.AuthenticatedDigest -or $ScopeEvidence.Files -ne $VerifiedCopy.Files -or $ScopeEvidence.Directories -ne $VerifiedCopy.Directories -or
            $ScopeEvidence.Bytes -ne $VerifiedCopy.Bytes -or $ScopeEvidence.SourceAfterContentHash -cne $VerifiedCopy.SourceBeforeContentHash -or
            $ScopeEvidence.SourceBeforeContentHash -cne $VerifiedCopy.SourceBeforeContentHash -or $ScopeEvidence.ReferenceContentHash -cne $VerifiedCopy.ReferenceContentHash -or
            $ScopeEvidence.SourceBeforeMetadataHash -cne $VerifiedCopy.SourceBeforeMetadataHash -or
            $ScopeEvidence.SourceAfterMetadataHash -cne $VerifiedCopy.SourceBeforeMetadataHash -or $ScopeEvidence.WorkContentHash -cnotmatch '\A[0-9a-f]{64}\z' -or
            $ScopeEvidence.WorkMetadataHash -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Fresh SRC-13 scope proof does not match full authenticated copy.' }

        $r.Stage='registry'
        $verifiedUpstream=Resolve-Patch02ExactChild -Parent $workspace -Name 'upstream' -Directory $true
        $verifiedOriginal=Resolve-Patch02ExactChild -Parent $verifiedUpstream -Name $r.Version -Directory $true
        if ($verifiedOriginal -cne $origRoot) { throw 'Original source exact spelling changed.' }
        $files=[Collections.Generic.List[object]]::new()
        foreach ($entry in $plan) {
            if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Diff deadline exceeded.' }
            $origCategory=Resolve-Patch02ExactChild -Parent $verifiedOriginal -Name $entry.Kind -Directory $true
            $origRegistryDir=Resolve-Patch02ExactChild -Parent $origCategory -Name 'all' -Directory $true
            $origPath=Resolve-Patch02ExactChild -Parent $origRegistryDir -Name 'all.go' -Directory $false
            $count=0
            foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($origRegistryDir)) {
                $count++;if ($count -gt 1 -or $child -cne $origPath) { throw 'Original registry directory changed.' }
            }
            if ($count -ne 1) { throw 'Original registry directory missing entry.' }
            $modPath=Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $entry.Kind
            $originalBytes=Read-Patch02ExactFile -Path $origPath -ExpectedSHA256 $entry.Stock.SHA256 -ExpectedBytes $entry.Stock.Bytes -TimeoutSeconds 5
            $modifiedBytes=Read-Patch02ExactFile -Path $modPath -ExpectedSHA256 $entry.Modified.SHA256 -ExpectedBytes $entry.Modified.Bytes -TimeoutSeconds 5
            $files.Add((New-Patch10UnifiedFile -Plan $entry -BeforeText $originalBytes.Text -AfterText $modifiedBytes.Text))
        }
        if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Diff deadline exceeded.' }
        $resultFiles=$files.ToArray()
        $diff=($resultFiles | ForEach-Object {$_.UnifiedDiff}) -join ''
        if ([Text.Encoding]::UTF8.GetByteCount($diff) -gt 128KB) { throw 'Combined diff output exceeds bound.' }
        $r.UnifiedDiff=$diff;$r.DiffSha256=Get-Patch10Hash -Text $diff;$r.Files=$resultFiles;$r.ChangedPaths=@($resultFiles | ForEach-Object {$_.RelativePath})
        $r.ChangedCount=$resultFiles.Count;$r.RemovedLines=($resultFiles | Measure-Object -Property RemovedLines -Sum).Sum
        $r.MetadataOnlyPaths=@($ScopeEvidence.Changes | Where-Object {$_.Kind -ceq 'metadata'} | ForEach-Object {$_.Path})
        $r.WorkContentHash=$scopeEvidence.WorkContentHash;$r.WorkMetadataHash=$scopeEvidence.WorkMetadataHash
        $r.OriginalUnchanged=$true;$r.OnlyImportBlocksChanged=$true;$r.SourceScopeRechecked=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        # Do not disclose untrusted paths or file bytes on failure. A caller
        # must not build/reuse a blocked candidate.
        $r.Reason='Source diff refused or incomplete; see Stage. Do not build.'
    }
    return [pscustomobject]$r
}
