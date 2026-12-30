#requires -Version 7.2
# Read only an isolated, freshly authenticated SRC-08 source tree. Never run Go,
# evaluate upstream workflow text, install or select a toolchain from PATH.
function Convert-Src09GoVersion {
    param([string]$Value,[switch]$AllowMinorOnly)
    if ($Value -cnotmatch '\A(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:\.(0|[1-9][0-9]*))?\z' -or $Value.Length -gt 32) { throw [IO.InvalidDataException]::new('Malformed stable Go version.') }
    $parts=$Value.Split('.')
    if ($parts.Count -eq 2 -and !$AllowMinorOnly) { throw [IO.InvalidDataException]::new('Expected an explicit Go patch version.') }
    if ($parts.Count -eq 2) { return [version]($Value+'.0') }
    try { return [version]$Value } catch { throw [IO.InvalidDataException]::new('Invalid Go version number.') }
}
function Read-Src09GoMod {
    param([string]$Text)
    $module=$null; $required=$null; $toolchain=$null; $inBlock=$false
    foreach ($line in ($Text -split '\r?\n')) {
        $trimmed=($line -replace '//.*\z','').Trim()
        if (!$trimmed) { continue }
        if ($trimmed -eq ')') { if (!$inBlock) { throw [IO.InvalidDataException]::new('Unexpected go.mod block close.') }; $inBlock=$false; continue }
        if ($trimmed -match '\A(?:module|go|toolchain)(?:\s|\z)') {
            if ($inBlock) { throw [IO.InvalidDataException]::new('Toolchain directive inside a go.mod block.') }
            if ($trimmed -cmatch '\Amodule\s+github\.com/rclone/rclone\z') {
                if ($module) { throw [IO.InvalidDataException]::new('Duplicate module directive.') }
                $module='github.com/rclone/rclone'
            } elseif ($trimmed -cmatch '\Ago\s+([^\s]+)\z') {
                if ($required) { throw [IO.InvalidDataException]::new('Duplicate go directive.') }
                $required=$Matches[1]
                $null=Convert-Src09GoVersion -Value $required -AllowMinorOnly
            } elseif ($trimmed -cmatch '\Atoolchain\s+(default|go[^\s]+)\z') {
                if ($toolchain) { throw [IO.InvalidDataException]::new('Duplicate toolchain directive.') }
                $toolchain=$Matches[1]
                if ($toolchain -cne 'default') { $null=Convert-Src09GoVersion -Value $toolchain.Substring(2) }
            } else { throw [IO.InvalidDataException]::new('Malformed or unexpected Go module directive.') }
        } elseif ($trimmed -cmatch '\A[a-z][a-z0-9]*\s*\(\z') {
            if ($inBlock) { throw [IO.InvalidDataException]::new('Nested go.mod block.') }
            $inBlock=$true
        }
    }
    if ($inBlock -or !$module -or !$required) { throw [IO.InvalidDataException]::new('Required Go/module directive missing or malformed.') }
    [pscustomobject]@{Module=$module;RequiredGoVersion=$required;ToolchainDirective=$toolchain}
}
function Get-Src09LineMatches {
    param([string[]]$Lines,[string]$Pattern)
    $found=[Collections.Generic.List[int]]::new()
    for ($index=0;$index -lt $Lines.Count;$index++) {
        if ($Lines[$index] -cmatch $Pattern) { $found.Add($index) }
    }
    $found.ToArray()
}
function Get-Src09NestedBlock {
    param([string[]]$Lines,[int]$Start,[int]$Indent)
    # Narrow literal YAML layout of upstream build.yml. Unknown layout fails
    # closed; no YAML evaluation, actions expression interpolation or script execution.
    $stop=$Lines.Count
    for ($index=$Start+1;$index -lt $Lines.Count;$index++) {
        $line=$Lines[$index]
        if ([string]::IsNullOrWhiteSpace($line) -or $line -cmatch '\A *#') { continue }
        $spaces=$line.Length-$line.TrimStart(' ').Length
        if ($spaces -le $Indent) { $stop=$index;break }
    }
    if ($stop -le $Start+1) { throw [IO.InvalidDataException]::new('Expected nonempty release workflow block.') }
    return ,@($Lines[($Start+1)..($stop-1)])
}
function Read-Src09WindowsWorkflow {
    param([string]$Text)
    $lines=@($Text -split '\r?\n')
    $jobs=@(Get-Src09LineMatches $lines '\Ajobs:[ ]*\z')
    if ($jobs.Count -ne 1) { throw [IO.InvalidDataException]::new('Expected one explicit jobs block.') }
    $jobsBlock=Get-Src09NestedBlock -Lines $lines -Start $jobs[0] -Indent 0
    $build=@(Get-Src09LineMatches $jobsBlock '\A {2}build:[ ]*\z')
    if ($build.Count -ne 1) { throw [IO.InvalidDataException]::new('Expected one release build job.') }
    $buildBlock=Get-Src09NestedBlock -Lines $jobsBlock -Start $build[0] -Indent 2
    if (@($buildBlock | Where-Object { $_ -notmatch '\A *#' -and $_ -match '\bGOTOOLCHAIN\b' }).Count) {
        throw [IO.InvalidDataException]::new('Workflow toolchain override requires separate provenance review.')
    }
    $strategy=@(Get-Src09LineMatches $buildBlock '\A {4}strategy:[ ]*\z')
    if ($strategy.Count -ne 1) { throw [IO.InvalidDataException]::new('Release build strategy not explicit.') }
    $strategyBlock=Get-Src09NestedBlock $buildBlock $strategy[0] 4
    $matrix=@(Get-Src09LineMatches $strategyBlock '\A {6}matrix:[ ]*\z')
    if ($matrix.Count -ne 1) { throw [IO.InvalidDataException]::new('Release build matrix not explicit.') }
    $matrixBlock=Get-Src09NestedBlock $strategyBlock $matrix[0] 6
    $include=@(Get-Src09LineMatches $matrixBlock '\A {8}include:[ ]*\z')
    if ($include.Count -ne 1) { throw [IO.InvalidDataException]::new('Release matrix include not explicit.') }
    $includeBlock=Get-Src09NestedBlock $matrixBlock $include[0] 8
    $windowsRows=@(Get-Src09LineMatches $includeBlock '\A {10}- job_name: windows[ ]*\z')
    if ($windowsRows.Count -ne 1) { throw [IO.InvalidDataException]::new('Expected exactly one Windows release matrix row.') }
    $windowsBlock=Get-Src09NestedBlock $includeBlock $windowsRows[0] 10
    $goLine=@($windowsBlock | Where-Object { $_ -cmatch '\A {12}go:[ ]+' })
    $osLine=@($windowsBlock | Where-Object { $_ -cmatch '\A {12}os:[ ]+' })
    $deployLine=@($windowsBlock | Where-Object { $_ -cmatch '\A {12}deploy:[ ]+' })
    if ($goLine.Count -ne 1 -or $osLine.Count -ne 1 -or $deployLine.Count -ne 1 -or
        $osLine[0] -cnotmatch '\A {12}os:[ ]+windows-(?:latest|[0-9]{4})[ ]*\z' -or $deployLine[0] -cnotmatch '\A {12}deploy:[ ]+true[ ]*\z') {
        throw [IO.InvalidDataException]::new('Windows publishing row missing or ambiguous.')
    }
    # Accept only exact stable x.y.z or explicit tilde patch-floor. Quoted,
    # unquoted syntax accepted; reject expressions, aliases, rc, and latest.
    $setting=($goLine[0] -replace '\A {12}go:[ ]+','').Trim()
    if ($setting.Length -gt 1 -and (($setting.StartsWith("'") -and $setting.EndsWith("'")) -or
        ($setting.StartsWith('"') -and $setting.EndsWith('"')))) { $setting=$setting.Substring(1,$setting.Length-2) }
    $isRange=$setting.StartsWith('~'); $pin=if ($isRange) {$setting.Substring(1)} else {$setting}
    $null=Convert-Src09GoVersion -Value $pin
    $steps=@(Get-Src09LineMatches $buildBlock '\A {4}steps:[ ]*\z')
    if ($steps.Count -ne 1) { throw [IO.InvalidDataException]::new('Build steps not explicit.') }
    $stepsBlock=Get-Src09NestedBlock $buildBlock $steps[0] 4
    $setup=@(Get-Src09LineMatches $stepsBlock '\A {8}uses: actions/setup-go@[A-Za-z0-9._-]+[ ]*\z')
    if ($setup.Count -ne 1) { throw [IO.InvalidDataException]::new('Expected one setup-go action in release build.') }
    $withLine=$setup[0]+1
    if ($withLine -ge $stepsBlock.Count -or $stepsBlock[$withLine] -cnotmatch '\A {8}with:[ ]*\z') { throw [IO.InvalidDataException]::new('Expected setup-go inputs immediately after action.') }
    $inputs=Get-Src09NestedBlock $stepsBlock $withLine 8
    $versions=@($inputs | Where-Object { $_ -cmatch '\A {10}go-version:[ ]+' })
    $checkLatest=@($inputs | Where-Object { $_ -cmatch '\A {10}check-latest:[ ]+' })
    if ($versions.Count -ne 1 -or $versions[0] -cnotmatch '\A {10}go-version:[ ]+\$\{\{ matrix\.go \}\}[ ]*\z' -or
        $checkLatest.Count -ne 1 -or $checkLatest[0] -cnotmatch '\A {10}check-latest:[ ]+(true|false)[ ]*\z' -or
        @($inputs | Where-Object { $_ -cmatch '\A {10}go-version-file:' }).Count) {
        throw [IO.InvalidDataException]::new('setup-go input or override not the expected release matrix binding.')
    }
    $latest=($checkLatest[0] -match 'true[ ]*\z')
    [pscustomobject]@{WindowsGoSetting=$setting;PinCandidate=$pin;Range=$isRange;CheckLatest=$latest;SetupGoBinding='matrix.go';WindowsDeploy=$true}
}
function Read-Src09ChangelogGo {
    param([string]$Text,[string]$ReleaseTag)
    if ($ReleaseTag -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z') { throw [IO.InvalidDataException]::new('Invalid exact release tag.') }
    $escaped=[regex]::Escape($ReleaseTag)
    $lines=@($Text -split '\r?\n')
    $heading=@(Get-Src09LineMatches $lines ("\A## "+$escaped+" - [0-9]{4}-[0-9]{2}-[0-9]{2}[ ]*\z"))
    if ($heading.Count -ne 1) { throw [IO.InvalidDataException]::new('Exact release changelog section missing or ambiguous.') }
    $versions=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    for ($index=$heading[0]+1;$index -lt $lines.Count;$index++) {
        if ($lines[$index] -cmatch '\A## ') { break }
        foreach ($item in [regex]::Matches($lines[$index],'\b(?:upgrading|upgrade|upgraded)\s+to\s+go([0-9]+\.[0-9]+\.[0-9]+)\b',[Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
            $value=$item.Groups[1].Value
            $null=Convert-Src09GoVersion -Value $value
            [void]$versions.Add($value)
        }
    }
    return ,@($versions | Sort-Object)
}
function Resolve-Src09Versions {
    param([pscustomobject]$Module,[pscustomobject]$Workflow,[string[]]$ReleaseGoVersions)
    $pin=Convert-Src09GoVersion $Workflow.PinCandidate
    $minimum=Convert-Src09GoVersion $Module.RequiredGoVersion -AllowMinorOnly
    if ($pin -lt $minimum) { throw [IO.InvalidDataException]::new('Release toolchain pin is below go.mod minimum.') }
    if ($Module.ToolchainDirective -and $Module.ToolchainDirective -cne 'default') {
        $recommended=Convert-Src09GoVersion -Value ($Module.ToolchainDirective.Substring(2))
        if ($recommended -gt $pin) { throw [IO.InvalidDataException]::new('go.mod toolchain suggestion would exceed selected release pin.') }
        if ($recommended -lt $minimum) { throw [IO.InvalidDataException]::new('go.mod toolchain suggestion below minimum.') }
    }
    if ($Workflow.Range -and $Workflow.PinCandidate -cnotin $ReleaseGoVersions) {
        throw [IO.InvalidDataException]::new('Workflow range floor not corroborated by exact release changelog.')
    }
    foreach ($publishedGo in $ReleaseGoVersions) {
        if ((Convert-Src09GoVersion $publishedGo) -gt $pin) { throw [IO.InvalidDataException]::new('Release changelog reports a newer Go upgrade than deterministic workflow pin; review upstream.') }
    }
    [pscustomobject]@{
        RequiredGoVersion=$Module.RequiredGoVersion;PinnedGoVersion=$Workflow.PinCandidate
        ToolchainDirective=$Module.ToolchainDirective;WindowsGoSetting=$Workflow.WindowsGoSetting
        CheckLatest=$Workflow.CheckLatest;PinBasis=if ($Workflow.Range) {'Workflow tilde floor corroborated by exact release changelog; deterministic project pin, not observed build compiler.'} else {'Exact Windows release workflow setting; deterministic project pin.'}
        ExactReleaseCompilerVerified=$false;PublishedReleaseGoUpgrades=$ReleaseGoVersions
    }
}
function Read-Src09SourceFile {
    param([string]$SourceRoot,[ValidateSet('VERSION','go.mod','.github/workflows/build.yml','docs/content/changelog.md')][string]$RelativePath,[int]$TimeoutSeconds)
    $path=ConvertTo-Src05LocalPath (Join-Path $SourceRoot $RelativePath)
    if (!$path.StartsWith($SourceRoot.TrimEnd('\','/')+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { throw [IO.InvalidDataException]::new('Read path escaped verified source root.') }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($path)))
    $fileItem=Get-Item -LiteralPath $path -Force -ErrorAction Stop
    $limit=if ($RelativePath -eq 'VERSION') {128} elseif ($RelativePath -eq 'docs/content/changelog.md') {4MB} else {256KB}
    if ($fileItem -isnot [IO.FileInfo] -or ($fileItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $fileItem.Length -lt 1 -or $fileItem.Length -gt $limit) {
        throw [IO.InvalidDataException]::new('Missing, unsafe or oversized source metadata file.')
    }
    $originalLength=$fileItem.Length; $originalWrite=$fileItem.LastWriteTimeUtc
    $handle=$null; $cts=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($TimeoutSeconds))
    $data=[IO.MemoryStream]::new()
    try {
        $handle=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        if ($handle.Length -ne $originalLength) { throw [IO.InvalidDataException]::new('Source metadata changed before read.') }
        $buffer=[byte[]]::new(16384)
        while (($count=$handle.ReadAsync($buffer,0,$buffer.Length,$cts.Token).GetAwaiter().GetResult()) -gt 0) {
            if ($data.Length+$count -gt $limit) { throw [IO.InvalidDataException]::new('Source metadata exceeds read bound.') }
            $data.Write($buffer,0,$count)
        }
        $fileItem.Refresh()
        if (!$fileItem.Exists -or $data.Length -ne $originalLength -or $fileItem.Length -ne $originalLength -or $fileItem.LastWriteTimeUtc -ne $originalWrite) {
            throw [IO.InvalidDataException]::new('Source metadata changed during read.')
        }
        $blob=$data.ToArray()
        [pscustomobject]@{Text=[Text.UTF8Encoding]::new($false,$true).GetString($blob);SHA256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($blob)).ToLowerInvariant();Bytes=$blob.Length}
    } finally {
        if ($handle) { $handle.Dispose() }; $cts.Dispose(); $data.Dispose()
    }
}
function Read-UpstreamGoVersion {
    [CmdletBinding()] param(
        [Parameter(Mandatory,Position=0)][string]$SourcePath,
        [Parameter(Mandatory)][pscustomobject]$Extraction,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(1,15)][int]$TimeoutSeconds=8)
    # Extraction must be the fresh in-memory result of accepted Expand-SourceArchive
    # in the same private lab, not a caller-invented attestation or unrelated checkout.
    $r=[ordered]@{Id='SRC-09';Status='BLOCKED';Stage='proof';Version=$null;Archive=$null;AuthenticatedDigest=$null;RequiredGoVersion=$null;PinnedGoVersion=$null;ToolchainDirective=$null;WindowsGoSetting=$null;CheckLatest=$null;PinBasis=$null;ExactReleaseCompilerVerified=$false;PublishedReleaseGoUpgrades=$null;Sources=$null;Reason=$null}
    try {
        if ($Extraction.Id -cne 'SRC-08' -or $Extraction.Status -cne 'PASS' -or
            $Extraction.Stage -cne 'complete' -or $null -ne $Extraction.Diagnostic -or $null -ne $Extraction.Reason -or
            $Extraction.Version -cnotmatch '\Av[0-9]+\.[0-9]+\.[0-9]+\z' -or $Extraction.Archive -cne "rclone-$($Extraction.Version).tar.gz" -or
            $Extraction.AuthenticatedDigest -cnotmatch '\A[0-9a-f]{64}\z' -or $Extraction.Files -lt 1 -or $Extraction.Bytes -lt 1) {
            throw [IO.InvalidDataException]::new('Fresh authenticated extraction proof required.')
        }
        $r.Version=$Extraction.Version; $r.Archive=$Extraction.Archive; $r.AuthenticatedDigest=$Extraction.AuthenticatedDigest
        $r.Stage='isolation'
        $target=ConvertTo-Src05LocalPath $SourcePath
        if ($target -cne $Extraction.Destination) { throw [IO.InvalidDataException]::new('Source path is not the authenticated extraction destination.') }
        $sourceDir=[IO.DirectoryInfo]::new($target)
        if ($sourceDir.Name -cne $r.Version -or $null -eq $sourceDir.Parent -or $sourceDir.Parent.Name -cne 'upstream' -or $null -eq $sourceDir.Parent.Parent) {
            throw [IO.InvalidDataException]::new('Source path must be dedicated workspace upstream/<tag>.')
        }
        $workspace=$sourceDir.Parent.Parent.FullName
        $canonical=$null; $isolationStatus=$null
        if (!(Test-WorkspaceIsolation -Workspace $workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$isolationStatus)) -or $canonical -cne $workspace) {
            throw [IO.InvalidDataException]::new('Verified source workspace isolation failed.')
        }
        Assert-Src05DirectoryChain -Directory $sourceDir
        $r.Stage='read'
        $sourceRecords=[ordered]@{}
        foreach ($relative in @('VERSION','go.mod','.github/workflows/build.yml','docs/content/changelog.md')) {
            $sourceRecords[$relative]=Read-Src09SourceFile -SourceRoot $target -RelativePath $relative -TimeoutSeconds $TimeoutSeconds
        }
        if ($sourceRecords['VERSION'].Text.Trim() -cne $r.Version) { throw [IO.InvalidDataException]::new('Extracted VERSION does not match authenticated release tag.') }
        $r.Stage='parse'
        $module=Read-Src09GoMod $sourceRecords['go.mod'].Text
        $workflow=Read-Src09WindowsWorkflow $sourceRecords['.github/workflows/build.yml'].Text
        $changes=Read-Src09ChangelogGo -Text $sourceRecords['docs/content/changelog.md'].Text -ReleaseTag $r.Version
        $resolved=Resolve-Src09Versions -Module $module -Workflow $workflow -ReleaseGoVersions $changes
        foreach ($property in @('RequiredGoVersion','PinnedGoVersion','ToolchainDirective','WindowsGoSetting','CheckLatest','PinBasis','ExactReleaseCompilerVerified','PublishedReleaseGoUpgrades')) {
            $r[$property]=$resolved.$property
        }
        $r.Sources=@($sourceRecords.Keys | ForEach-Object {
            [pscustomobject]@{RelativePath=$_;Official="https://github.com/rclone/rclone/blob/$($r.Version)/$_";SHA256=$sourceRecords[$_].SHA256;Bytes=$sourceRecords[$_].Bytes}
        })
        $r.Stage='complete'; $r.Status='PASS'
    } catch {
        $r.Reason=if ($_.Exception -is [IO.InvalidDataException]) {$_.Exception.Message} else {'Metadata check failed ('+$_.Exception.GetType().Name+').'}
    }
    [pscustomobject]$r
}
