#requires -Version 7.2
# Pure verification of the exact PATCH-10 unified diff protocol. Never apply
# a diff, read user files, execute Go, modify a registry or build Rclone.
# https://github.com/rclone/rclone/blob/v1.76.1/cmd/all/all.go
function Test-Patch11Integer {
    param([object]$Value,[int]$Expected)
    # Measure-Object.Sum in PATCH-10 may be a Double; refuse strings and
    # require the precise integral value independently computed by parser.
    if ($Value -isnot [int] -and $Value -isnot [long] -and $Value -isnot [double] -and $Value -isnot [decimal]) { return $false }
    return ($Value -eq $Expected)
}
function Test-Patch11ExactString {
    param([AllowNull()][object]$Actual,[AllowNull()][object]$Expected)
    return ($Actual -is [string] -and $Expected -is [string] -and
        [string]::Equals($Actual,$Expected,[StringComparison]::Ordinal))
}
function Assert-Patch11ReceiptFields {
    param([AllowNull()][object]$Record,[string[]]$Required)
    if ($null -eq $Record -or $Record -is [array]) { throw 'Missing or ambiguous diff receipt.' }
    $names=if ($Record -is [Collections.IDictionary]) {@($Record.Keys)} else {@($Record.PSObject.Properties.Name)}
    foreach ($name in $names) {
        if ($name -isnot [string] -or $name -cnotmatch '\A[A-Za-z][A-Za-z0-9]*\z') { throw 'Malformed receipt field name.' }
    }
    foreach ($keyName in $Required) {
        if (@($names | Where-Object {[string]::Equals($_,$keyName,[StringComparison]::Ordinal)}).Count -ne 1 -or
            @($names | Where-Object {[string]::Equals($_,$keyName,[StringComparison]::OrdinalIgnoreCase)}).Count -ne 1) {
            throw 'Missing, duplicate or case-ambiguous diff receipt field.'
        }
    }
}
function Read-Patch11UnifiedDiff {
    # Internal strict parser. The only admitted protocol is the complete
    # two-file LF unified diff emitted by PATCH-10. A general Git patch
    # parser would unnecessarily allow rename/mode/binary/additional hunks.
    param([string]$Text,[object[]]$Plan)
    if ($null -eq $Text -or $Text.Length -lt 1 -or $Text.Length -gt 128KB -or
        [Text.Encoding]::UTF8.GetByteCount($Text) -gt 128KB -or
        $Text -cmatch '[^\x09\x0a\x20-\x7e]' -or
        -not $Text.EndsWith([string][char]10,[StringComparison]::Ordinal) -or
        $Plan.Count -ne 2) { throw 'Diff text is empty, too large, malformed or not canonical LF ASCII.' }
    $lines=$Text.Substring(0,$Text.Length-1).Split([char]10)
    if ($lines.Count -gt 1024) { throw 'Diff line count exceeds bound.' }
    foreach ($line in $lines) {
        if ($line.Length -lt 1 -or $line.Length -gt 512) { throw 'Diff line length outside admitted range.' }
    }
    $position=0
    $files=[Collections.Generic.List[object]]::new()
    foreach ($expectedPath in @('backend/all/all.go','cmd/all/all.go')) {
        $entry=$Plan[$files.Count]
        if (-not (Test-Patch11ExactString -Actual $entry.RelativePath -Expected $expectedPath)) { throw 'Internal expected registry order changed.' }
        $sectionStart=$position
        if ($lines.Count-$position -lt 5) { throw 'Missing required complete diff section.' }
        # Exact literals deliberately reject path escaping, case, slash aliases,
        # quoted/absolute/device paths, timestamps, rename/mode headers,
        # repeated sections, and every file outside the authorized pair.
        if (-not (Test-Patch11ExactString -Actual $lines[$position] -Expected "diff --git a/$expectedPath b/$expectedPath") -or
            -not (Test-Patch11ExactString -Actual $lines[$position+1] -Expected "--- a/$expectedPath") -or
            -not (Test-Patch11ExactString -Actual $lines[$position+2] -Expected "+++ b/$expectedPath")) { throw 'Unexpected, ambiguous or disallowed diff header/path.' }
        $oldExpected=$entry.Stock.Text.Substring(0,$entry.Stock.Text.Length-1).Split([char]10)
        $newExpected=$entry.Modified.Text.Substring(0,$entry.Modified.Text.Length-1).Split([char]10)
        if ($oldExpected.Count -gt 512 -or $newExpected.Count -gt 512 -or $oldExpected.Count -le $newExpected.Count -or
            -not (Test-Patch11ExactString -Actual $lines[$position+3] -Expected "@@ -1,$($oldExpected.Count) +1,$($newExpected.Count) @@")) { throw 'Invalid or incomplete unified hunk range.' }
        $position+=4
        $oldIndex=0;$newIndex=0;$removed=0
        $oldRows=[Collections.Generic.List[string]]::new()
        $newRows=[Collections.Generic.List[string]]::new()
        $modulePrefix=if ($entry.Kind -ceq 'backend') {'github.com/rclone/rclone/backend/'} else {'github.com/rclone/rclone/cmd/'}
        while ($oldIndex -lt $oldExpected.Count) {
            if ($position -ge $lines.Count) { throw 'Truncated unified hunk.' }
            $line=$lines[$position];$position++
            $operation=$line[0]
            $body=$line.Substring(1)
            if ($operation -eq [char]32) {
                if ($newIndex -ge $newExpected.Count -or -not (Test-Patch11ExactString -Actual $body -Expected $oldExpected[$oldIndex]) -or -not (Test-Patch11ExactString -Actual $body -Expected $newExpected[$newIndex])) { throw 'Unified context differs from exact source/selected text.' }
                $oldRows.Add($body);$newRows.Add($body);$oldIndex++;$newIndex++
            } elseif ($operation -eq [char]45) {
                if (-not (Test-Patch11ExactString -Actual $body -Expected $oldExpected[$oldIndex]) -or
                    -not $body.StartsWith(([string][char]9+'_ "'+$modulePrefix),[StringComparison]::Ordinal) -or
                    $body -cnotmatch '\A\t_ "github\.com/rclone/rclone/(?:backend|cmd)/[a-z0-9]+(?:/[a-z0-9]+)*"\z') { throw 'Deletion is not a reviewed blank import from this registry.' }
                $oldRows.Add($body);$oldIndex++;$removed++
            } else {
                # PATCH-10 is pruning only. Additions, escape markers, extra
                # hunks and metadata are all prohibited, not silently ignored.
                throw 'Unexpected addition, hunk or diff control line.'
            }
        }
        if ($newIndex -ne $newExpected.Count -or $removed -ne ($oldExpected.Count-$newExpected.Count) -or $removed -lt 1) { throw 'Unified hunk count or selected import membership differs.' }
        $before=($oldRows -join [char]10)+[char]10
        $after=($newRows -join [char]10)+[char]10
        if (-not (Test-Patch11ExactString -Actual $before -Expected $entry.Stock.Text) -or -not (Test-Patch11ExactString -Actual $after -Expected $entry.Modified.Text) -or
            -not (Test-Patch11ExactString -Actual (Get-Patch10Hash -Text $before) -Expected $entry.Stock.SHA256) -or -not (Test-Patch11ExactString -Actual (Get-Patch10Hash -Text $after) -Expected $entry.Modified.SHA256)) { throw 'Unified hunk round-trip fails exact source/selected byte pins.' }
        $section=($lines[$sectionStart..($position-1)] -join [char]10)+[char]10
        $files.Add([pscustomobject]@{RelativePath=$expectedPath;BeforeSHA256=$entry.Stock.SHA256;AfterSHA256=$entry.Modified.SHA256
            BeforeBytes=$entry.Stock.Bytes;AfterBytes=$entry.Modified.Bytes;OldLines=$oldRows.Count;NewLines=$newRows.Count
            RemovedLines=$removed;AddedLines=0;DiffSHA256=(Get-Patch10Hash -Text $section);UnifiedDiff=$section})
    }
    if ($position -ne $lines.Count) { throw 'Additional diff section, metadata or trailing bytes.' }
    return ,($files.ToArray())
}
function Test-AllowedChangedPaths {
    <#
    .SYNOPSIS
    Pure, fail-closed validator for an immediately preceding successful
    Get-SourceDiff result and selected manifest. Independently reconstruct
    both before/after texts and their SHA-256 pins; check exact headings,
    counts, order, receipt bindings and allowed metadata-only parent paths.
    The actual tree proof belongs to PATCH-10/SRC-13. This is not a new
    filesystem scan, an authorization token, or a general Git patch parser.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][AllowNull()][object]$Diff,
        [Parameter(Mandatory)][AllowNull()][object]$Manifest
    )
    $result=[ordered]@{Id='PATCH-11';Status='BLOCKED';Stage='input';Valid=$false;Profile=$null;Version=$null;SourceCommit=$null;AuthenticatedDigest=$null
        DiffSha256=$null;ChangedPaths=@();ChangedCount=0;Files=@();RemovedLines=0;AddedLines=0;MetadataOnlyPaths=@()
        OriginalUnchanged=$false;OnlyImportBlocksChanged=$false;SourceScopeReceiptValidated=$false;ActualTreeRechecked=$false
        WorkContentHash=$null;WorkMetadataHash=$null;NoPatch=$true;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
    try {
        # The accepted upstream manifest policy is reused by the plan, but
        # first refuse culture-ignorable/control aliases in its selectors.
        Assert-Patch11ReceiptFields -Record $Manifest -Required @('profile','backends','commands')
        if ((-not (Test-Patch11ExactString -Actual $Manifest.profile -Expected 'core') -and
            -not (Test-Patch11ExactString -Actual $Manifest.profile -Expected 'plus')) -or
            $Manifest.backends -isnot [array] -or $Manifest.commands -isnot [array]) { throw 'Invalid exact profile manifest.' }
        foreach ($identifier in @($Manifest.backends)+@($Manifest.commands)) {
            if ($identifier -isnot [string] -or $identifier -cnotmatch '\A[a-z0-9]+\z') { throw 'Malformed module identifier.' }
        }
        $plan=@(New-Patch10Plan -Manifest $Manifest)
        $ref=$plan[0].Generated
        $result.Profile=$ref.Profile;$result.Version=$ref.Version;$result.SourceCommit=$ref.SourceCommit;$result.AuthenticatedDigest=$ref.AuthenticatedDigest
        Assert-Patch11ReceiptFields -Record $Diff -Required @('Id','Status','Stage','Profile','Version','SourceCommit','AuthenticatedDigest','ChangedPaths','Files',
            'UnifiedDiff','DiffSha256','ChangedCount','RemovedLines','AddedLines','MetadataOnlyPaths','OriginalUnchanged','OnlyImportBlocksChanged','SourceScopeRechecked',
            'FormatterRerun','FormatEvidenceMode','WorkContentHash','WorkMetadataHash','NoPatch','NoBuild','RuntimeVerified','DoNotBuild','Reason')
        Assert-Patch10True -Record $Diff -Names @('OriginalUnchanged','OnlyImportBlocksChanged','SourceScopeRechecked','NoPatch','NoBuild','DoNotBuild')
        if (-not (Test-Patch11ExactString -Actual $Diff.Id -Expected 'PATCH-10') -or -not (Test-Patch11ExactString -Actual $Diff.Status -Expected 'PASS') -or -not (Test-Patch11ExactString -Actual $Diff.Stage -Expected 'complete') -or $null -ne $Diff.Reason -or
            -not (Test-Patch11ExactString -Actual $Diff.Profile -Expected $ref.Profile) -or -not (Test-Patch11ExactString -Actual $Diff.Version -Expected $ref.Version) -or $Diff.SourceCommit -cnotmatch '\A[0-9a-f]{40}\z' -or -not (Test-Patch11ExactString -Actual $Diff.SourceCommit -Expected $ref.SourceCommit) -or $Diff.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z' -or -not (Test-Patch11ExactString -Actual $Diff.AuthenticatedDigest -Expected $ref.AuthenticatedDigest) -or
            $Diff.RuntimeVerified -isnot [bool] -or $Diff.RuntimeVerified -or $Diff.FormatterRerun -isnot [bool] -or $Diff.FormatterRerun -or
            (-not (Test-Patch11ExactString -Actual $Diff.FormatEvidenceMode -Expected 'DirectSuccessfulReceipt') -and -not (Test-Patch11ExactString -Actual $Diff.FormatEvidenceMode -Expected 'PreviouslyVerifiedIdenticalBytes')) -or
            $Diff.WorkContentHash -isnot [string] -or $Diff.WorkContentHash -cnotmatch '\A[0-9a-f]{64}\z' -or
            $Diff.WorkMetadataHash -isnot [string] -or $Diff.WorkMetadataHash -cnotmatch '\A[0-9a-f]{64}\z' -or
            $Diff.UnifiedDiff -isnot [string] -or $Diff.UnifiedDiff.Length -gt 128KB -or $Diff.DiffSha256 -isnot [string] -or $Diff.DiffSha256 -cnotmatch '\A[0-9a-f]{64}\z' -or
            $Diff.ChangedPaths -isnot [array] -or $Diff.ChangedPaths.Count -ne 2 -or -not (Test-Patch11ExactString -Actual $Diff.ChangedPaths[0] -Expected 'backend/all/all.go') -or -not (Test-Patch11ExactString -Actual $Diff.ChangedPaths[1] -Expected 'cmd/all/all.go') -or
            -not (Test-Patch11Integer -Value $Diff.ChangedCount -Expected 2) -or $Diff.Files -isnot [array] -or $Diff.Files.Count -ne 2 -or
            -not (Test-Patch11Integer -Value $Diff.AddedLines -Expected 0) -or $Diff.MetadataOnlyPaths -isnot [array] -or $Diff.MetadataOnlyPaths.Count -gt 2) { throw 'Missing, changed or mismatched exact PATCH-10 result.' }
        $metadataSeen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($metadataPath in $Diff.MetadataOnlyPaths) {
            if ((-not (Test-Patch11ExactString -Actual $metadataPath -Expected 'backend/all') -and -not (Test-Patch11ExactString -Actual $metadataPath -Expected 'cmd/all')) -or -not $metadataSeen.Add($metadataPath)) { throw 'Disallowed or duplicate metadata-only path.' }
        }
        $result.Stage='parse'
        if (-not (Test-Patch11ExactString -Actual (Get-Patch10Hash -Text $Diff.UnifiedDiff) -Expected $Diff.DiffSha256)) { throw 'Combined diff digest mismatch.' }
        $parsed=Read-Patch11UnifiedDiff -Text $Diff.UnifiedDiff -Plan $plan
        $result.Stage='binding'
        $fileResults=[Collections.Generic.List[object]]::new()
        $removedTotal=0
        for ($i=0;$i -lt 2;$i++) {
            $observed=$parsed[$i];$record=$Diff.Files[$i]
            Assert-Patch11ReceiptFields -Record $record -Required @('RelativePath','BeforeSHA256','AfterSHA256','BeforeBytes','AfterBytes','OldLines','NewLines','RemovedLines','AddedLines','UnifiedDiff','DiffSHA256')
            foreach ($fieldName in @('RelativePath','BeforeSHA256','AfterSHA256','UnifiedDiff','DiffSHA256')) {
                if (-not (Test-Patch11ExactString -Actual $record.$fieldName -Expected $observed.$fieldName)) { throw 'Per-file diff text/path/digest differs from reconstructed section.' }
                if ($fieldName -cin @('BeforeSHA256','AfterSHA256','DiffSHA256') -and $record.$fieldName -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Malformed per-file SHA-256.' }
            }
            foreach ($fieldName in @('BeforeBytes','AfterBytes','OldLines','NewLines','RemovedLines','AddedLines')) {
                if (-not (Test-Patch11Integer -Value $record.$fieldName -Expected $observed.$fieldName)) { throw 'Per-file diff count differs from reconstructed section.' }
            }
            $removedTotal+=$observed.RemovedLines
            # Do not echo raw content, paths or unexpected input: only known
            # reviewed paths, independently matched pins and numeric counts.
            $fileResults.Add([pscustomobject]@{RelativePath=$observed.RelativePath;BeforeSHA256=$observed.BeforeSHA256;AfterSHA256=$observed.AfterSHA256
                DiffSHA256=$observed.DiffSHA256;RemovedLines=$observed.RemovedLines;AddedLines=0;RoundTripVerified=$true})
        }
        if (-not (Test-Patch11Integer -Value $Diff.RemovedLines -Expected $removedTotal) -or -not (Test-Patch11ExactString -Actual ($parsed.UnifiedDiff -join '') -Expected $Diff.UnifiedDiff)) { throw 'Combined diff does not equal both exact parsed sections.' }
        $result.DiffSha256=$Diff.DiffSha256;$result.ChangedPaths=@($parsed | ForEach-Object {$_.RelativePath})
        $result.ChangedCount=2;$result.Files=$fileResults.ToArray();$result.RemovedLines=$removedTotal;$result.AddedLines=0
        $result.MetadataOnlyPaths=[string[]]@($Diff.MetadataOnlyPaths);$result.WorkContentHash=$Diff.WorkContentHash;$result.WorkMetadataHash=$Diff.WorkMetadataHash
        $result.OriginalUnchanged=$true;$result.OnlyImportBlocksChanged=$true;$result.SourceScopeReceiptValidated=$true
        $result.Valid=$true;$result.Status='PASS';$result.Stage='complete'
    } catch {
        $result.Reason='Changed-path validation refused; see Stage. Do not apply or build from this candidate.'
    }
    return [pscustomobject]$result
}
