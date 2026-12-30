#requires -Version 7.2
# Thin patch only: replace the reviewed grouped Go import declaration in an
# isolated, freshly authenticated work copy. Never patch the immutable source.
# https://github.com/rclone/rclone/blob/v1.76.1/backend/all/all.go
# https://github.com/rclone/rclone/blob/v1.76.1/cmd/all/all.go
function Get-Patch08Hash {
    param([string]$Text)
    return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.UTF8Encoding]::new($false,$true).GetBytes($Text))).ToLowerInvariant()
}
function Assert-Patch08GeneratedInput {
    param([object]$Requested,[object]$Expected)
    # Use only the freshly regenerated record downstream. A supplied record
    # is not an attestation and cannot introduce additional code or paths.
    if ($Requested -is [string]) {
        if ($Requested -cne $Expected.Block) { throw 'Requested import text differs from deterministic selected profile.' }
    } elseif ($Requested -is [pscustomobject]) {
        $expectedNames=@($Expected.PSObject.Properties.Name)
        $requestedNames=@($Requested.PSObject.Properties.Name)
        if ($requestedNames.Count -ne $expectedNames.Count) { throw 'Requested generation record fields changed.' }
        foreach ($fieldName in $expectedNames) {
            if ($requestedNames -cnotcontains $fieldName) { throw 'Requested generation record fields changed.' }
            $wanted=$Expected.$fieldName;$actual=$Requested.$fieldName
            if ($null -eq $wanted) {
                if ($null -ne $actual) { throw 'Requested generation record differs.' }
            } elseif ($wanted -is [array]) {
                if ($actual -isnot [array] -or $actual.Count -ne $wanted.Count) { throw 'Requested generation import list differs.' }
                for ($i=0;$i -lt $wanted.Count;$i++) {
                    if ($actual[$i] -isnot [string] -or $actual[$i] -cne $wanted[$i]) { throw 'Requested generation import list differs.' }
                }
            } elseif ($wanted -is [string]) {
                if ($actual -isnot [string] -or $actual -cne $wanted) { throw 'Requested generation record differs.' }
            } elseif ($wanted -is [bool]) {
                if ($actual -isnot [bool] -or $actual -ne $wanted) { throw 'Requested generation record differs.' }
            } elseif (($actual -isnot [int] -and $actual -isnot [long]) -or $actual -ne $wanted) { throw 'Requested generation record differs.' }
        }
    } else { throw 'Exact generated import record or text is required.' }
}
function New-Patch08ReplacementLayout {
    param([ValidateSet('backend','cmd')][string]$Kind,[object]$Generated,[object]$PristineProof,[string]$PristineText)
    $stock=Get-Patch05PinnedLayout -Kind $Kind
    $enc=[Text.UTF8Encoding]::new($false,$true)
    $stockBytes=$enc.GetBytes($PristineText)
    $start=[int]$PristineProof.DeclStartOffset;$end=[int]$PristineProof.DeclEndOffset
    if ($PristineText -cne $stock.Text -or $stockBytes.Length -ne $stock.Bytes -or (Get-Patch08Hash -Text $PristineText) -cne $stock.SHA256 -or
        $PristineProof.RegistrySha256 -cne $stock.SHA256 -or $PristineProof.Package -cne 'all' -or -not $PristineProof.ExactReviewedLayout -or
        $PristineProof.ImportDeclCount -ne 1 -or $PristineProof.OtherDeclCount -ne 0 -or
        $start -ne $enc.GetByteCount($stock.Prefix) -or $end -ne $enc.GetByteCount($stock.Prefix+$stock.Group) -or
        (Get-Patch05ByteText -Bytes $stockBytes -Start $start -End $end) -cne $stock.Group) { throw 'Pristine registry AST range or exact byte pin changed.' }
    $before=Get-Patch05ByteText -Bytes $stockBytes -Start 0 -End $start
    $after=Get-Patch05ByteText -Bytes $stockBytes -Start $end -End $stockBytes.Length
    $layout=New-Patch05Layout -PackageComment $stock.PackageComment -ImportComment $stock.ImportComment -Imports $Generated.ImportPaths
    if ($layout.Group -cne $Generated.Block -or $layout.Prefix -cne $before -or $layout.Suffix -cne $after -or
        $layout.Text -cne ($before+$Generated.Block+$after) -or $Generated.RegistrySha256 -cne $stock.SHA256 -or
        $Generated.EnvelopeSha256 -cne (Get-Patch08Hash -Text ($before+$after)) -or
        $Generated.BlockSha256 -cne (Get-Patch08Hash -Text $Generated.Block) -or $layout.SHA256 -ceq $stock.SHA256 -or
        $layout.Bytes -ge $stock.Bytes) { throw 'Replacement changes reviewed envelope or differs from exact generated block.' }
    return $layout
}
function Get-Patch08RegistryTarget {
    # Read-only strict resolution. The caller establishes fixed-local private
    # lab isolation before calling this helper; resolve exact names top down.
    param([string]$WorkspaceRoot,[ValidateSet('core','plus')][string]$ProfileName,[ValidateSet('backend','cmd')][string]$Kind,[AllowNull()][string]$StageName)
    $work=Resolve-Patch02ExactChild -Parent $WorkspaceRoot -Name 'work' -Directory $true
    $profileDir=Resolve-Patch02ExactChild -Parent $work -Name $ProfileName -Directory $true
    $versionDir=Resolve-Patch02ExactChild -Parent $profileDir -Name 'v1.76.1' -Directory $true
    $category=Resolve-Patch02ExactChild -Parent $versionDir -Name $Kind -Directory $true
    $registryDir=Resolve-Patch02ExactChild -Parent $category -Name 'all' -Directory $true
    $target=Resolve-Patch02ExactChild -Parent $registryDir -Name 'all.go' -Directory $false
    $expected=[IO.Path]::Combine($WorkspaceRoot,'work',$ProfileName,'v1.76.1',$Kind,'all','all.go')
    if ($target -cne $expected -or -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe exact work registry target.' }
    $allowed=@('all.go')
    if (-not [string]::IsNullOrEmpty($StageName)) {
        if ($StageName -cnotmatch '\A\.ggdp-patch08-[0-9a-f]{32}\.partial\z') { throw 'Unsafe temporary registry name.' }
        $null=Resolve-Patch02ExactChild -Parent $registryDir -Name $StageName -Directory $false
        $allowed+=@($StageName)
    }
    $entryCount=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($registryDir)) {
        $entryCount++
        if ($entryCount -gt $allowed.Count -or $allowed -cnotcontains [IO.Path]::GetFileName($entry)) { throw 'Unexpected alternate registry entry.' }
    }
    if ($entryCount -ne $allowed.Count) { throw 'Registry directory entry count changed.' }
    return $target
}
function Assert-Patch08Scope {
    param([object]$Comparison,[string[]]$ExpectedContentPaths)
    if ($Comparison.Id -cne 'SRC-13' -or $Comparison.Status -cne 'PASS' -or $Comparison.Stage -cne 'complete' -or
        $Comparison.OriginalUnchanged -ne $true -or $Comparison.ChangesTruncated -ne $false -or
        $Comparison.WorkAdded -ne 0 -or $Comparison.WorkRemoved -ne 0 -or $Comparison.WorkTypeChanged -ne 0 -or
        $Comparison.WorkContentChanged -ne $ExpectedContentPaths.Count) { throw 'Work tree or immutable source diff exceeds patch scope.' }
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $seenMetadata=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $allowedMetadata=@(foreach ($relative in $ExpectedContentPaths) { $relative.Substring(0,$relative.Length-'/all.go'.Length) })
    foreach ($change in $Comparison.Changes) {
        if ($change.Kind -ceq 'content' -and $ExpectedContentPaths -ccontains $change.Path -and $seen.Add($change.Path)) { continue }
        # Creating/atomically replacing a file can change only its immediate
        # parent directory mtime. No unrelated file/directory metadata allowed.
        if ($change.Kind -ceq 'metadata' -and $allowedMetadata -ccontains $change.Path -and $seenMetadata.Add($change.Path)) { continue }
        throw 'Unexpected work tree diff or metadata change.'
    }
    if ($seen.Count -ne $ExpectedContentPaths.Count -or $seenMetadata.Count -ne $Comparison.WorkMetadataOnly -or
        $Comparison.Changes.Count -ne ($Comparison.WorkContentChanged+$Comparison.WorkMetadataOnly)) { throw 'Incomplete or inconsistent work tree diff.' }
}
function Get-Patch08Budget {
    param([Diagnostics.Stopwatch]$Timer,[int]$Total,[int]$Max,[int]$Min,[int]$Reserve=0,[int]$Divisor=1)
    $budget=[int][Math]::Min($Max,[Math]::Floor(($Total-$Timer.Elapsed.TotalSeconds-$Reserve)/$Divisor))
    if ($budget -lt $Min) { throw 'Registry operation deadline exhausted; refuse further action.' }
    return $budget
}
function Assert-Patch08ModuleProof {
    param([object]$Proof,[object]$Backend,[object]$Command)
    $expected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($modulePath in @($Backend.ImportPaths)+@($Command.ImportPaths | Where-Object {$_ -cne 'github.com/rclone/rclone/cmd'})) { [void]$expected.Add($modulePath) }
    if ($Proof.Id -cne 'MOD-08' -or $Proof.Status -cne 'PASS' -or $Proof.Valid -ne $true -or $Proof.Profiles.Count -ne 1 -or
        $Proof.Version -cne $Backend.Version -or $Proof.AuthenticatedDigest -cne $Backend.AuthenticatedDigest -or
        $Proof.BackendRegistrySha256 -cne $Backend.RegistrySha256 -or $Proof.CommandRegistrySha256 -cne $Command.RegistrySha256 -or
        $Proof.Checked -ne $expected.Count -or $Proof.Matched -ne $expected.Count) { throw 'Fresh selected source path proof changed.' }
    $selected=$Proof.Profiles[0]
    if ($selected.Profile -cne $Backend.Profile -or $selected.Status -cne 'PASS' -or $selected.Valid -ne $true -or
        $selected.Matched.Count -ne $expected.Count -or $selected.Missing.Count -ne 0 -or $selected.Changed.Count -ne 0) { throw 'Selected profile path proof changed.' }
    foreach ($entry in $selected.Matched) {
        if ($entry.Reason -cne 'ExactRegistryAndPackagePath' -or -not $expected.Remove([string]$entry.ImportPath)) { throw 'Unexpected selected path proof entry.' }
    }
    if ($expected.Count -ne 0) { throw 'Selected path proof incomplete.' }
}
function Replace-RegistryImportBlock {
    <#
    .SYNOPSIS
    Replace both exact work registry import blocks in one preflighted
    operation. Fresh PATCH-05 checks both pristine stock registries, so both
    exact paths and both generated records/texts are required at once.
    Refuse single-target and repeated operations on modified work copies.
    Atomic replacement is per file, not a multi-file filesystem transaction.
    On any failure after a commit attempt the caller gets BLOCKED with
    publication details; do not build/reuse that candidate or assume rollback.
    Requires independently selected private local lab roots; no concurrent
    writer/rename of the lab. No arbitrary paths, source writes or Go build.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string[]]$Path,
        [Parameter(Mandatory,Position=1)][ValidateNotNull()][object[]]$Block,
        [Parameter(Mandatory)][ValidateNotNull()][object]$Manifest,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object]$VerifiedCopy,
        [Parameter(Mandatory)][ValidateNotNull()][object]$VerifiedExtraction,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(5,20)][int]$VerificationTimeoutSeconds=12,
        [ValidateRange(10,100)][int]$HelperTimeoutSeconds=60,
        [ValidateRange(10,60)][int]$ParserTimeoutSeconds=30,
        [ValidateRange(60,300)][int]$TotalTimeoutSeconds=180
    )
    $r=[ordered]@{Id='PATCH-08';Status='BLOCKED';Stage='input';Profile=$null;Version='v1.76.1';SourceCommit=$null;AuthenticatedDigest=$null
        RequestedCount=0;PublishedCount=0;CommitAttempts=0;Files=@();WorkDiff=$null;OnlyImportBlocksChanged=$false;OriginalUnchanged=$false
        AtomicPerFile=$true;MultiFileTransaction=$false;PartialOrUnknown=$false;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Reason=$null}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $plans=[Collections.Generic.List[object]]::new()
    $published=[Collections.Generic.List[object]]::new()
    try {
        if (-not $IsWindows -or $Path.Count -ne 2 -or $Block.Count -ne $Path.Count) { throw 'Exact Windows work registry input required.' }
        $genBackend=Generate-BackendImportBlock -Manifest $Manifest
        $genCommand=Generate-CommandImportBlock -Manifest $Manifest
        $r.Profile=$genBackend.Profile;$r.RequestedCount=$Path.Count
        if ($VerifiedCopy.Id -cne 'SRC-12' -or $VerifiedCopy.Status -cne 'PASS' -or $VerifiedCopy.Stage -cne 'complete' -or
            $VerifiedCopy.Profile -cne $r.Profile -or $VerifiedCopy.Version -cne 'v1.76.1' -or $VerifiedCopy.Commit -cne $genBackend.SourceCommit -or
            $VerifiedCopy.AuthenticatedDigest -cne $genBackend.AuthenticatedDigest -or
            $VerifiedExtraction.Id -cne 'SRC-08' -or $VerifiedExtraction.Status -cne 'PASS' -or $VerifiedExtraction.Stage -cne 'complete' -or
            $VerifiedExtraction.Version -cne $VerifiedCopy.Version -or $VerifiedExtraction.AuthenticatedDigest -cne $VerifiedCopy.AuthenticatedDigest) { throw 'Matching actual extraction/copy receipts required.' }
        $workspace=ConvertTo-Src05LocalPath -RawPath $WorkspaceRoot
        $work=[IO.Path]::Combine($workspace,'work',$r.Profile,'v1.76.1')
        $original=[IO.Path]::Combine($workspace,'upstream','v1.76.1')
        if ($VerifiedCopy.Source -cne $original -or $VerifiedExtraction.Destination -cne $original -or $VerifiedCopy.Destination -cne $work) { throw 'Receipt path does not match selected work tree.' }
        $backendPath=[IO.Path]::Combine($work,'backend','all','all.go')
        $commandPath=[IO.Path]::Combine($work,'cmd','all','all.go')
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        for ($i=0;$i -lt $Path.Count;$i++) {
            $chosen=ConvertTo-Src05LocalPath -RawPath $Path[$i]
            if ($Path[$i] -cne $chosen -or -not $seen.Add($chosen) -or ($chosen -cne $backendPath -and $chosen -cne $commandPath)) { throw 'Only distinct exact work registry targets are permitted.' }
            $kind=if ($chosen -ceq $backendPath) {'backend'} else {'cmd'}
            $generated=if ($kind -ceq 'backend') {$genBackend} else {$genCommand}
            Assert-Patch08GeneratedInput -Requested $Block[$i] -Expected $generated
            $plans.Add([pscustomobject]@{Path=$chosen;Kind=$kind;Generated=$generated;Layout=$null;TempPath=$null;TempName=$null;TempOwned=$false})
        }
        $r.Stage='isolation'
        $verifiedWorkspace=$null;$isolationStatus=$null
        if (-not (Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$verifiedWorkspace) -Status ([ref]$isolationStatus)) -or
            $verifiedWorkspace -cne $workspace -or $isolationStatus -cne 'Isolated') { throw 'Dedicated private lab isolation did not pass.' }
        $r.Stage='structure'
        $parserBudget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $ParserTimeoutSeconds -Min 10 -Reserve 20 -Divisor 2
        $structure=Test-RegistryStructure -Path $plans[0].Path -WorkspaceRoot $workspace -VerifiedCopy $VerifiedCopy -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $parserBudget
        if ($structure.Status -cne 'PASS' -or -not $structure.BothReviewed -or -not $structure.NoPatch -or -not $structure.NoBuild -or
            $structure.Profile -cne $r.Profile -or $structure.AuthenticatedDigest -cne $genBackend.AuthenticatedDigest -or $structure.SourceCommit -cne $genBackend.SourceCommit) { throw 'Fresh pristine structural gate disagrees with selected profile.' }
        $r.Stage='scope-before'
        $helperBudget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $HelperTimeoutSeconds -Min 10 -Reserve ($VerificationTimeoutSeconds+20) -Divisor 2
        $before=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName $r.Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $VerifiedCopy -IncludeRelativeChanges -VerificationTimeoutSeconds $VerificationTimeoutSeconds -HelperTimeoutSeconds $helperBudget
        Assert-Patch08Scope -Comparison $before -ExpectedContentPaths @()
        $r.SourceCommit=$structure.SourceCommit;$r.AuthenticatedDigest=$structure.AuthenticatedDigest
        $r.Stage='module-paths'
        $moduleBudget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max 80 -Min 30 -Reserve 20
        $moduleProof=Test-ModulePathsExist -Manifest @($Manifest) -Source $original -WorkspaceRoot $workspace -VerifiedExtraction $VerifiedExtraction -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds $moduleBudget
        Assert-Patch08ModuleProof -Proof $moduleProof -Backend $genBackend -Command $genCommand
        $r.Stage='plans'
        # Complete both replacement plans from exact native read+AST byte
        # offsets BEFORE creating any temporary file.
        foreach ($plan in $plans) {
            if ((Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $plan.Kind) -cne $plan.Path) { throw 'Work registry target changed.' }
            $stock=Get-Patch05PinnedLayout -Kind $plan.Kind
            $pristine=Read-Patch02ExactFile -Path $plan.Path -ExpectedSHA256 $stock.SHA256 -ExpectedBytes $stock.Bytes -TimeoutSeconds 5
            $shape=if ($plan.Kind -ceq 'backend') {$structure.Backend} else {$structure.Command}
            $plan.Layout=New-Patch08ReplacementLayout -Kind $plan.Kind -Generated $plan.Generated -PristineProof $shape -PristineText $pristine.Text
        }
        $r.Stage='stage'
        foreach ($plan in $plans) {
            $parserBudget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $ParserTimeoutSeconds -Min 5 -Reserve 25
            $plan.TempName='.ggdp-patch08-'+[guid]::NewGuid().ToString('N')+'.partial'
            $plan.TempPath=[IO.Path]::Combine([IO.Path]::GetDirectoryName($plan.Path),$plan.TempName)
            if (-not (Test-PathWithinWorkspace -Path $plan.TempPath -WorkspaceRoot $workspace) -or
                (Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $plan.Kind) -cne $plan.Path) { throw 'Unsafe temporary registry.' }
            $stream=[IO.File]::Open($plan.TempPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            $plan.TempOwned=$true
            try {
                $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($plan.Layout.Text)
                if ($bytes.Length -lt 1 -or $bytes.Length -gt 64KB) { throw 'Generated registry exceeds byte bound.' }
                $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)
            } finally { [void]$stream.Dispose() }
            $null=Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $plan.Kind -StageName $plan.TempName
            $null=Assert-Patch05RegistryShape -Path $plan.TempPath -Layout $plan.Layout -FileDigest $plan.Layout.SHA256 -FileBytes $plan.Layout.Bytes -TimeoutSeconds $parserBudget
        }
        $r.Stage='publish'
        foreach ($plan in $plans) {
            $parserBudget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $ParserTimeoutSeconds -Min 5 -Reserve ($VerificationTimeoutSeconds+25)
            if ((Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $plan.Kind -StageName $plan.TempName) -cne $plan.Path) { throw 'Unsafe replacement target.' }
            $stock=Get-Patch05PinnedLayout -Kind $plan.Kind
            $null=Read-Patch02ExactFile -Path $plan.Path -ExpectedSHA256 $stock.SHA256 -ExpectedBytes $stock.Bytes -TimeoutSeconds 5
            $null=Read-Patch02ExactFile -Path $plan.TempPath -ExpectedSHA256 $plan.Layout.SHA256 -ExpectedBytes $plan.Layout.Bytes -TimeoutSeconds 5
            # Same-directory, CreateNew, flushed temporary file; Windows
            # ReplaceFile via .NET atomically replaces one existing file.
            # No truncate-in-place or delete-then-move. In the exclusive
            # lab the validated paths must not be changed by another writer.
            $r.CommitAttempts++
            [IO.File]::Replace($plan.TempPath,$plan.Path,[NullString]::Value)
            $plan.TempOwned=$false
            $r.PublishedCount++
            $published.Add([pscustomobject]@{RelativePath=$plan.Generated.RelativePath;BeforeSHA256=$stock.SHA256;AfterSHA256=$plan.Layout.SHA256
                EnvelopeSHA256=$plan.Generated.EnvelopeSha256;BlockSHA256=$plan.Generated.BlockSha256;ImportListSHA256=$plan.Generated.ImportListSha256
                ImportCount=$plan.Generated.ImportCount;SelectedCount=$plan.Generated.SelectedCount;Bytes=$plan.Layout.Bytes;Published=$true;Verified=$false})
            $null=Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $plan.Kind
            $null=Assert-Patch05RegistryShape -Path $plan.Path -Layout $plan.Layout -FileDigest $plan.Layout.SHA256 -FileBytes $plan.Layout.Bytes -TimeoutSeconds $parserBudget
            $published[$published.Count-1].Verified=$true
        }
        $r.Stage='scope-after'
        $relativePaths=[string[]]@($plans | ForEach-Object {$_.Generated.RelativePath})
        $helperBudget=Get-Patch08Budget -Timer $timer -Total $TotalTimeoutSeconds -Max $HelperTimeoutSeconds -Min 10 -Reserve $VerificationTimeoutSeconds -Divisor 2
        $after=Test-OriginalSourceUnchanged -WorkspaceRoot $workspace -ProfileName $r.Profile -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CopyEvidence $VerifiedCopy -IncludeRelativeChanges -VerificationTimeoutSeconds $VerificationTimeoutSeconds -HelperTimeoutSeconds $helperBudget
        Assert-Patch08Scope -Comparison $after -ExpectedContentPaths $relativePaths
        foreach ($plan in $plans) {
            $null=Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $plan.Kind
            $null=Read-Patch02ExactFile -Path $plan.Path -ExpectedSHA256 $plan.Layout.SHA256 -ExpectedBytes $plan.Layout.Bytes -TimeoutSeconds 5
        }
        if ($timer.Elapsed.TotalSeconds -ge $TotalTimeoutSeconds) { throw 'Patch operation deadline exceeded.' }
        $r.WorkDiff=[pscustomobject]@{ContentChanged=$after.WorkContentChanged;MetadataOnly=$after.WorkMetadataOnly;Added=0;Removed=0;TypeChanged=0;RelativeChanges=@($after.Changes);OriginalContentHash=$after.SourceAfterContentHash;OriginalMetadataHash=$after.SourceAfterMetadataHash}
        $r.OriginalUnchanged=$true;$r.OnlyImportBlocksChanged=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        # Never expose arbitrary exception/path/credential text. If a replace
        # was attempted, the candidate is not authorized for subsequent use.
        $r.Reason='Registry replacement refused or incomplete; see Stage. Do not build; use a fresh verified work copy.'
    } finally {
        foreach ($plan in $plans) {
            if ($plan.TempOwned) {
                try {
                    # Delete only the exact owned complete staged bytes with
                    # verified native single-link read and exact directory.
                    if ((Get-Patch08RegistryTarget -WorkspaceRoot $workspace -ProfileName $r.Profile -Kind $plan.Kind -StageName $plan.TempName) -cne $plan.Path) { throw 'Unsafe temporary cleanup path.' }
                    $null=Read-Patch02ExactFile -Path $plan.TempPath -ExpectedSHA256 $plan.Layout.SHA256 -ExpectedBytes $plan.Layout.Bytes -TimeoutSeconds 5
                    [IO.File]::Delete($plan.TempPath)
                } catch { $r.Status='BLOCKED';$r.Reason='Owned temporary registry cleanup not safely confirmed; do not build.' }
            }
        }
        $r.Files=$published.ToArray()
        $r.PartialOrUnknown=($r.Status -cne 'PASS' -and $r.CommitAttempts -gt 0)
        # PATCH-09+ and build criteria remain separate even on successful patch.
        $r.DoNotBuild=$true
    }
    return [pscustomobject]$r
}
