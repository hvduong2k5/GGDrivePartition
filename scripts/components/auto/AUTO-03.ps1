#requires -Version 7.2
# Durable metadata format (one last evaluation per profile-specific directory).
# Local data lives in an explicitly supplied evaluated-release.json, never CI cache.
# An owner-approved synthetic TEST branch is exercised by two manual Windows CI
# runs, with a trusted operator promoting exact produced state between runs.
# No production state branch or push is configured by this component.
# Caller must provide its selected private local workspace and exclusive writer
# access, and only call Write after its evaluation gate. Hold if unavailable.
# https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule
. (Join-Path $PSScriptRoot '../env/ENV-09.ps1')

function Resolve-Auto03StateTarget {
    param([string]$Path,[string]$WorkspaceRoot)
    if (-not $IsWindows) { throw [IO.IOException]::new('Verified local Windows state directory required.') }
    # Reject provider paths, alias/traversal, network and device roots before
    # resolving shell paths or obtaining any target/ancestor file metadata.
    foreach ($raw in @($Path,$WorkspaceRoot)) {
        if ($raw -cnotmatch '\A[A-Za-z]:\\' -or $raw.Substring(2) -match '[:<>"|?*\p{Cc}/]|(^|\\)\.\.?(\\|$)|~[0-9]+') {
            throw [IO.IOException]::new('Expected ordinary absolute local state paths.')
        }
        foreach ($part in ($raw.Substring(3) -split '\\')) {
            if ([string]::IsNullOrEmpty($part) -or $part -match '[. ]$|^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])(\.|$)') {
                throw [IO.IOException]::new('Unsafe state path component.')
            }
        }
    }
    # Pure path syntax and scope. These .NET calls never access the filesystem.
    $root=[IO.Path]::GetFullPath($WorkspaceRoot)
    $full=[IO.Path]::GetFullPath($Path)
    $volume=[IO.Path]::GetPathRoot($root)
    if ($root -cne $WorkspaceRoot -or $full -cne $Path -or $root -ceq $volume -or
        [IO.Path]::GetFileName($full) -cne 'evaluated-release.json' -or
        -not $full.StartsWith($root+'\',[StringComparison]::Ordinal)) {
        throw [IO.IOException]::new('State path must be a canonical strict workspace descendant.')
    }
    # ENV-09 requires physical logical disk partition metadata and rejects
    # network mappings/subst. It must precede provider or path metadata reads.
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $full.Substring(0,2).ToUpperInvariant())) {
        throw [IO.IOException]::new('Evaluation state requires a verified local fixed partition.')
    }
    $targetProvider=$null;$targetDrive=$null;$rootProvider=$null;$rootDrive=$null
    $target=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path,[ref]$targetProvider,[ref]$targetDrive)
    $resolvedRoot=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($WorkspaceRoot,[ref]$rootProvider,[ref]$rootDrive)
    if ($null -eq $targetProvider -or $targetProvider.Name -cne 'FileSystem' -or $target -cne $full -or
        $null -eq $rootProvider -or $rootProvider.Name -cne 'FileSystem' -or $resolvedRoot -cne $root) {
        throw [IO.IOException]::new('State filesystem provider path does not match canonical input.')
    }
    # Check root ancestors top-down; never traverse a junction/reparse to
    # validate an apparent workspace. COM-13 then checks target descendants.
    $current=$volume
    if (-not (Test-GgdpWorkspaceDirectory -Path $current)) { throw 'State volume unavailable.' }
    foreach ($segment in $root.Substring($volume.Length).Split('\')) {
        $current=[IO.Path]::Combine($current,$segment)
        if (-not (Test-GgdpWorkspaceDirectory -Path $current)) { throw 'State workspace root unavailable.' }
    }
    if (-not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $root)) { throw 'Unsafe state target.' }
    return $target
}
function Read-WriteEvaluatedRelease {
    [CmdletBinding(DefaultParameterSetName='Read')]
    param(
        [Parameter(Mandatory, Position=0)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [Parameter(Mandatory, ParameterSetName='Write')][AllowNull()][object]$State
    )
    if ($PSCmdlet.ParameterSetName -ceq 'Read') {
        $target=Resolve-Auto03StateTarget -Path $Path -WorkspaceRoot $WorkspaceRoot
        # Missing state is unknown, not proof of an unevaluated release.
        try { $attributes = [IO.File]::GetAttributes($target) }
        catch [IO.FileNotFoundException] { return $null }
        catch [IO.DirectoryNotFoundException] { return $null }
        if (($attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) -ne 0) {
            throw [IO.InvalidDataException]::new('State path must be an ordinary local file.')
        }
        # Hold read lock against replacement while validating the bounded
        # persisted object and invoking the accepted COM-07 JSON reader.
        $stateStream=[IO.File]::Open($target,'Open','Read','Read')
        $doc=$null
        try {
            if ($stateStream.Length -lt 2 -or $stateStream.Length -gt 8192) { throw 'State file outside size bound.' }
            $bytes=[byte[]]::new([int]$stateStream.Length)
            $offset=0
            while ($offset -lt $bytes.Length) {
                $count=$stateStream.Read($bytes,$offset,$bytes.Length-$offset)
                if ($count -le 0) { throw 'State file changed during read.' }
                $offset+=$count
            }
            $json=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
            $options=[System.Text.Json.JsonDocumentOptions]::new()
            $options.MaxDepth=8
            $doc=[System.Text.Json.JsonDocument]::Parse($json,$options)
            if ($doc.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { throw 'State must be a JSON object.' }
            $uniqueKeys=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($property in $doc.RootElement.EnumerateObject()) {
                if (-not $uniqueKeys.Add($property.Name)) { throw 'Duplicate or case-aliased state property.' }
            }
            $State = Read-JsonFile -Path $target
        } finally {
            if ($null -ne $doc) { $doc.Dispose() }
            $stateStream.Dispose()
        }
    }
    # On writes validate the in-memory state first; invalid input performs no
    # path or volume queries. Valid writes apply the identical guard twice.
    if ($State -is [System.Collections.IDictionary]) { $record = $State }
    elseif ($State -is [pscustomobject]) {
        $record = [ordered]@{}
        foreach ($p in $State.PSObject.Properties) { $record[$p.Name] = $p.Value }
    } else { throw [IO.InvalidDataException]::new('Evaluation state must be an object.') }
    $keys = @('schemaVersion','tag','commit','profile','patchDigest','result','evaluatedAtUtc')
    foreach ($key in $keys) { if (@($record.Keys) -cnotcontains $key) { throw [IO.InvalidDataException]::new('Evaluation state is missing required fields.') } }
    if (@($record.Keys).Count -ne $keys.Count -or
        ($record['schemaVersion'] -isnot [int] -and $record['schemaVersion'] -isnot [long]) -or $record['schemaVersion'] -ne 1 -or
        $record['tag'] -isnot [string] -or $record['tag'] -cnotmatch '\Av(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\z' -or
        $record['commit'] -isnot [string] -or $record['commit'] -cnotmatch '\A[0-9a-f]{40}\z' -or
        $record['profile'] -isnot [string] -or $record['profile'] -cnotin @('core','plus') -or
        $record['patchDigest'] -isnot [string] -or $record['patchDigest'] -cnotmatch '\A[0-9a-f]{64}\z' -or
        $record['result'] -isnot [string] -or $record['result'] -cnotin @('PASS','FAIL','SKIP','BLOCKED')) {
        throw [IO.InvalidDataException]::new('Invalid or unsupported versioned evaluation state.')
    }
    $time = [DateTimeOffset]::MinValue
    $value = $record['evaluatedAtUtc']
    if ($value -is [DateTimeOffset]) { $time = $value }
    elseif ($value -is [datetime] -and $value.Kind -eq [DateTimeKind]::Utc) { $time = [DateTimeOffset]$value }
    elseif ($value -isnot [string] -or $value -cnotmatch '(Z|\+00:00)\z' -or
        -not [DateTimeOffset]::TryParse($value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$time)) {
        throw [IO.InvalidDataException]::new('Evaluation timestamp must be UTC.')
    }
    if ($time.Offset -ne [TimeSpan]::Zero) { throw [IO.InvalidDataException]::new('Evaluation timestamp must be UTC.') }
    $normalized = [ordered]@{
        schemaVersion = 1
        tag = $record['tag']
        commit = $record['commit']
        profile = $record['profile']
        patchDigest = $record['patchDigest']
        result = $record['result']
        evaluatedAtUtc = $time.UtcDateTime.ToString('o')
    }
    if ($PSCmdlet.ParameterSetName -ceq 'Write') {
        $target=Resolve-Auto03StateTarget -Path $Path -WorkspaceRoot $WorkspaceRoot
        if (-not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($target))) { throw 'State destination unavailable.' }
        try {
            $attributes=[IO.File]::GetAttributes($target)
            if ($attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) {
                throw [IO.InvalidDataException]::new('State path must be an ordinary local file.')
            }
        } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] {}
        # Recheck physical local volume, canonical scope and ancestor chain
        # immediately before calling atomic COM-08. Caller controls races.
        if ((Resolve-Auto03StateTarget -Path $Path -WorkspaceRoot $WorkspaceRoot) -cne $target) { throw 'State destination changed.' }
        Write-JsonFile -Path $target -Data $normalized
    }
    return [pscustomobject]$normalized
}
