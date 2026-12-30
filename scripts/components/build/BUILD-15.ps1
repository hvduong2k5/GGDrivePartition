#requires -Version 7.2
# BUILD-15: list actual registered providers, not a backend connectivity test.
# Official v1.76.1 cmd/config/config.go providers -> fs/config/config.go
# JSONListProviders marshals fs.Registry; fs/registry.go Register adds aliases
# as hidden copies. No remote selection, config create, auth, Drive or mount.
# https://github.com/rclone/rclone/blob/v1.76.1/cmd/config/config.go
$script:Build15RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Build15ExactString {
    param([AllowNull()][object]$Actual,[AllowNull()][object]$Expected)
    return ($Actual -is [string] -and $Expected -is [string] -and [string]::Equals($Actual,$Expected,[StringComparison]::Ordinal))
}
function Get-Build15ExpectedRegistry {
    param([object]$ProfileName)
    # Actual accepted MOD-09 metadata-only Go dependency lists include
    # backend/crypt in Core even though its direct manifest is drive/local.
    # crypt.go registers crypt at init, so it is an expected indirect
    # registration; do not misrepresent Core as lacking actual crypt.
    # Stock expected primary package roster comes from exact reviewed
    # PATCH-05/MOD-06 import layout; two reviewed names contain spaces.
    if (Test-Build15ExactString -Actual $ProfileName -Expected 'core') {
        return [pscustomobject]@{Profile='core';Direct=[string[]]@('drive','local');Indirect=[string[]]@('crypt');Expected=[string[]]@('crypt','drive','local');AliasesAllowed=$false}
    }
    if (Test-Build15ExactString -Actual $ProfileName -Expected 'plus') {
        return [pscustomobject]@{Profile='plus';Direct=[string[]]@('crypt','drive','local','union');Indirect=[string[]]@();Expected=[string[]]@('crypt','drive','local','union');AliasesAllowed=$false}
    }
    if (-not (Test-Build15ExactString -Actual $ProfileName -Expected 'stock')) { throw 'Unknown exact provider profile.' }
    $layout=Get-Patch05PinnedLayout -Kind backend
    $direct=[Collections.Generic.List[string]]::new()
    foreach ($importPath in $layout.Imports) {
        if ($importPath -cnotmatch '\Agithub\.com/rclone/rclone/backend/[a-z0-9]+\z') { throw 'Reviewed stock registry package identity changed.' }
        $name=$importPath.Substring('github.com/rclone/rclone/backend/'.Length)
        if ($name -ceq 'googlecloudstorage') {$name='google cloud storage'}
        elseif ($name -ceq 'googlephotos') {$name='google photos'}
        $direct.Add($name)
    }
    if ($direct.Count -ne 70) { throw 'Reviewed stock direct registry count changed.' }
    $direct.Sort([StringComparer]::Ordinal)
    return [pscustomobject]@{Profile='stock';Direct=$direct.ToArray();Indirect=[string[]]@();Expected=$direct.ToArray();AliasesAllowed=$true}
}
function Test-Build15ProviderName {
    param([AllowNull()][object]$Name)
    # Registry names are lower-case ASCII tokens, with reviewed stock names
    # containing a single space. Disallow control/case/Unicode aliases and
    # path syntax; allow lower-case dash/underscore/dot within a token.
    return ($Name -is [string] -and $Name.Length -ge 1 -and $Name.Length -le 80 -and
        $Name -cmatch '\A[a-z0-9]+(?:[ ._-][a-z0-9]+)*\z')
}
function Read-Build15ProviderRegistry {
    # Pure bounded JSON parse. Top-level exactly an array as pinned v1.76.1.
    # Inspect only registry Name/Prefix/Aliases/Hide, not options/default
    # values/credentials. No raw option/description content is returned.
    param([AllowNull()][object]$Json)
    if ($Json -isnot [string] -or $Json.Length -lt 2 -or $Json.Length -gt 8MB -or [Text.UTF8Encoding]::new($false,$true).GetByteCount($Json) -gt 8MB) { throw 'Provider JSON outside bounded input.' }
    $opts=[System.Text.Json.JsonDocumentOptions]::new();$opts.MaxDepth=64
    $document=$null
    try {
        $document=[System.Text.Json.JsonDocument]::Parse([string]$Json,$opts)
        $root=$document.RootElement
        if ($root.ValueKind -ne [System.Text.Json.JsonValueKind]::Array -or $root.GetArrayLength() -lt 1 -or $root.GetArrayLength() -gt 256) { throw 'Expected bounded provider registry array.' }
        $entries=[Collections.Generic.List[object]]::new()
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($element in $root.EnumerateArray()) {
            if ($element.ValueKind -ne [System.Text.Json.JsonValueKind]::Object) { throw 'Provider registry row is not an object.' }
            $fields=[Collections.Generic.Dictionary[string,System.Text.Json.JsonElement]]::new([StringComparer]::Ordinal)
            $fieldNames=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($property in $element.EnumerateObject()) {
                if ($fields.Count -ge 32 -or $property.Name -cnotmatch '\A[A-Za-z][A-Za-z0-9]*\z' -or -not $fieldNames.Add($property.Name)) { throw 'Malformed/duplicate provider row property.' }
                $fields.Add($property.Name,$property.Value)
            }
            foreach ($keyName in @('Name','Prefix','Aliases','Hide','Options')) {
                if (-not $fields.ContainsKey($keyName)) { throw 'Provider row lacks exact required registry field.' }
            }
            if ($fields['Name'].ValueKind -ne [System.Text.Json.JsonValueKind]::String -or $fields['Prefix'].ValueKind -ne [System.Text.Json.JsonValueKind]::String -or
                $fields['Hide'].ValueKind -notin @([System.Text.Json.JsonValueKind]::True,[System.Text.Json.JsonValueKind]::False) -or
                $fields['Options'].ValueKind -ne [System.Text.Json.JsonValueKind]::Array -or $fields['Options'].GetArrayLength() -lt 1 -or $fields['Options'].GetArrayLength() -gt 4096) { throw 'Malformed mandatory registry fields.' }
            $name=$fields['Name'].GetString();$prefix=$fields['Prefix'].GetString();$hidden=$fields['Hide'].GetBoolean()
            if (-not (Test-Build15ProviderName -Name $name) -or -not (Test-Build15ProviderName -Name $prefix) -or -not $seen.Add($name)) { throw 'Malformed, duplicate or case-aliased provider identity.' }
            $aliasRows=[Collections.Generic.List[string]]::new()
            $aliasSeen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $aliasField=$fields['Aliases']
            if ($aliasField.ValueKind -eq [System.Text.Json.JsonValueKind]::Array) {
                if ($aliasField.GetArrayLength() -gt 32) { throw 'Provider alias list exceeds bound.' }
                foreach ($aliasElement in $aliasField.EnumerateArray()) {
                    if ($aliasElement.ValueKind -ne [System.Text.Json.JsonValueKind]::String) { throw 'Malformed provider alias.' }
                    $aliasName=$aliasElement.GetString()
                    if (-not (Test-Build15ProviderName -Name $aliasName) -or -not $aliasSeen.Add($aliasName)) { throw 'Malformed or duplicate provider alias.' }
                    $aliasRows.Add($aliasName)
                }
            } elseif ($aliasField.ValueKind -ne [System.Text.Json.JsonValueKind]::Null) { throw 'Provider aliases must be array or null.' }
            # fs.Register copies the canonical RegInfo including Aliases and
            # writes alias.Name/Prefix plus Hide=true; aliases themselves
            # list their own Name in copied Aliases.
            $isAlias=$aliasRows.Contains($name)
            if ($isAlias -and (-not $hidden -or -not (Test-Build15ExactString -Actual $prefix -Expected $name))) { throw 'Hidden provider alias shape changed.' }
            $entries.Add([pscustomobject]@{Name=$name;Prefix=$prefix;Hidden=$hidden;Aliases=$aliasRows.ToArray();IsAlias=$isAlias})
        }
        $canonical=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        $all=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        foreach ($entry in $entries) {
            $all.Add($entry.Name,$entry)
            if (-not $entry.IsAlias) {$canonical.Add($entry.Name,$entry)}
        }
        $aliases=[Collections.Generic.List[object]]::new()
        $aliasOwners=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        foreach ($entry in $canonical.Values) {
            foreach ($aliasName in $entry.Aliases) {
                if (-not $all.ContainsKey($aliasName) -or -not $all[$aliasName].IsAlias -or $aliasOwners.ContainsKey($aliasName)) {
                    throw 'Declared alias missing, not hidden, or has ambiguous owner.'
                }
                $aliasRow=$all[$aliasName]
                # Copied alias list from fs.Register must equal owner list.
                if ($aliasRow.Aliases.Count -ne $entry.Aliases.Count) { throw 'Alias owner roster mismatch.' }
                for ($i=0;$i -lt $entry.Aliases.Count;$i++) {
                    if (-not (Test-Build15ExactString -Actual $aliasRow.Aliases[$i] -Expected $entry.Aliases[$i])) { throw 'Alias owner roster mismatch.' }
                }
                $aliasOwners.Add($aliasName,$entry.Name)
                $aliases.Add([pscustomobject]@{Name=$aliasName;Owner=$entry.Name;Hidden=$true})
            }
        }
        foreach ($entry in $entries) { if ($entry.IsAlias -and -not $aliasOwners.ContainsKey($entry.Name)) { throw 'Unowned hidden alias.' } }
        $primary=[Collections.Generic.List[string]]::new()
        $hiddenPrimary=[Collections.Generic.List[string]]::new()
        foreach ($entry in $canonical.Values) {
            $primary.Add($entry.Name)
            if ($entry.Hidden) {$hiddenPrimary.Add($entry.Name)}
        }
        $primary.Sort([StringComparer]::Ordinal);$hiddenPrimary.Sort([StringComparer]::Ordinal)
        return [pscustomobject]@{PrimaryNames=$primary.ToArray();HiddenPrimaryNames=$hiddenPrimary.ToArray();Aliases=@($aliases | Sort-Object -Property Name -CaseSensitive);TotalCount=$entries.Count}
    } finally {if ($null -ne $document) {$document.Dispose()}}
}
function Compare-Build15ProviderRegistry {
    # Pure classification. Unexpected primary registrations are reported,
    # not silently accepted or described as remote runtime connectivity.
    param([object]$Registry,[object]$Expectation)
    $actual=[Collections.Generic.HashSet[string]]::new([string[]]$Registry.PrimaryNames,[StringComparer]::Ordinal)
    $expected=[Collections.Generic.HashSet[string]]::new([string[]]$Expectation.Expected,[StringComparer]::Ordinal)
    $missing=[string[]]@($Expectation.Expected | Where-Object {-not $actual.Contains($_)})
    $unexpected=[string[]]@($Registry.PrimaryNames | Where-Object {-not $expected.Contains($_)})
    $actualDirect=[string[]]@($Expectation.Direct | Where-Object {$actual.Contains($_)})
    $actualIndirect=[string[]]@($Expectation.Indirect | Where-Object {$actual.Contains($_)})
    $unexpectedAliases=[string[]]@(if (-not $Expectation.AliasesAllowed) {$Registry.Aliases | ForEach-Object {$_.Name}})
    $hiddenRequired=[string[]]@($Registry.HiddenPrimaryNames | Where-Object {$Expectation.Profile -cne 'stock' -and $expected.Contains($_)})
    $valid=$missing.Count -eq 0 -and $unexpected.Count -eq 0 -and $unexpectedAliases.Count -eq 0 -and $hiddenRequired.Count -eq 0
    return [pscustomobject]@{Valid=$valid;PrimaryNames=$Registry.PrimaryNames;HiddenPrimaryNames=$Registry.HiddenPrimaryNames;Aliases=$Registry.Aliases;TotalCount=$Registry.TotalCount
        ExpectedDirect=$Expectation.Direct;ObservedDirect=$actualDirect;ExpectedIndirect=$Expectation.Indirect;ObservedIndirect=$actualIndirect
        Missing=$missing;Unexpected=$unexpected;UnexpectedAliases=$unexpectedAliases;HiddenRequired=$hiddenRequired}
}

function Test-Build15ApprovedLab {
    return ($IsWindows -and [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq [Runtime.InteropServices.Architecture]::X64 -and
        (Test-Build15ExactString -Actual $env:GITHUB_ACTIONS -Expected 'true') -and
        (Test-Build15ExactString -Actual $env:GITHUB_EVENT_NAME -Expected 'workflow_dispatch') -and
        (Test-Build15ExactString -Actual $env:GITHUB_REF -Expected 'refs/heads/main') -and
        (Test-Build15ExactString -Actual $env:GITHUB_REPOSITORY -Expected 'hvduong2k5/GGDrivePartition') -and
        (Test-Build15ExactString -Actual $env:GGDP_RUNNER_ENVIRONMENT -Expected 'github-hosted') -and
        (Test-Build15ExactString -Actual $env:GGDP_RUNTIME_LAB_TASK -Expected '095') -and
        (Test-Build15ExactString -Actual $env:GGDP_BUILD15_APPROVED -Expected 'true') -and
        $env:GGDP_RUNTIME_LAB_BRANCH -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $env:GGDP_RUNTIME_LAB_BRANCH -cmatch '-095(?:-|\z)' -and
        $env:GGDP_RUNTIME_LAB_SHA -cmatch '\A[0-9a-f]{40}\z')
}
function New-Build15PrivateProbeEnvironment {
    param([string]$WorkspaceRoot)
    # Caller already validated dedicated marked artifact workspace, local
    # physical volume, and external protected roots. No ambient config/cache.
    $reports=Resolve-Patch02ExactChild -Parent $WorkspaceRoot -Name 'reports' -Directory $true
    $token=[guid]::NewGuid().ToString('N');$name='.ggdp-providers-'+$token
    $private=[IO.Path]::Combine($reports,$name)
    if (-not (Test-PathWithinWorkspace -Path $private -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe private provider probe path.' }
    $entryCount=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($reports)) {
        $entryCount++;if ($entryCount -gt 4096) {throw 'Provider report directory entry bound exceeded.'}
        if ([string]::Equals([IO.Path]::GetFileName($entry),$name,[StringComparison]::OrdinalIgnoreCase)) { throw 'Private provider probe already exists.' }
    }
    [void][IO.Directory]::CreateDirectory($private)
    $private=Resolve-Patch02ExactChild -Parent $reports -Name $name -Directory $true
    $probeHome=[IO.Directory]::CreateDirectory((Join-Path $private 'home')).FullName
    $cache=[IO.Directory]::CreateDirectory((Join-Path $private 'cache')).FullName
    $temp=[IO.Directory]::CreateDirectory((Join-Path $private 'tmp')).FullName
    foreach ($directory in @($private,$probeHome,$cache,$temp)) {
        if (-not (Test-PathWithinWorkspace -Path $directory -WorkspaceRoot $WorkspaceRoot)) { throw 'Unsafe private provider probe directory.' }
        Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($directory))
    }
    $config=[IO.Path]::Combine($private,'empty-rclone.conf')
    $stream=[IO.File]::Open($config,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    $stream.Dispose()
    $system=[Environment]::SystemDirectory;$windows=[IO.Path]::GetDirectoryName($system)
    return [pscustomobject]@{Root=$private;Home=$probeHome;Cache=$cache;Temp=$temp;Config=$config;Settings=[ordered]@{
        SystemRoot=$windows;WINDIR=$windows;PATH=$system;HOME=$probeHome;USERPROFILE=$probeHome;APPDATA=$probeHome;LOCALAPPDATA=$probeHome;TEMP=$temp;TMP=$temp
    }}
}
function Assert-Build15Checkout {
    param([object]$Private)
    # Local reviewed checkout identity only; no fetch, arbitrary command or
    # user Git configuration. Main's manual workflow approves the exact SHA.
    $repo=Resolve-Build01Root -Root $script:Build15RepositoryRoot
    $git=Get-Patch13TrustedGit
    $settings=[ordered]@{}
    foreach ($keyName in $Private.Settings.Keys) {$settings[$keyName]=$Private.Settings[$keyName]}
    $settings.GIT_CONFIG_NOSYSTEM='1';$settings.GIT_CONFIG_GLOBAL=[IO.Path]::Combine($Private.Root,'nonexistent-git-config')
    $settings.GIT_CONFIG_SYSTEM=$settings.GIT_CONFIG_GLOBAL;$settings.GIT_TERMINAL_PROMPT='0';$settings.GIT_OPTIONAL_LOCKS='0'
    $probe=Invoke-Build05BoundedChild -Exe $git.Path -Arguments @('-C',$repo,'rev-parse','HEAD') -WorkingDirectory $Private.Root -Settings $settings -TimeoutSeconds 5 -MaxOutputBytes 1024
    if ($probe.ExitCode -ne 0 -or $probe.StdErrBytes -ne 0 -or
        -not (Test-Build15ExactString -Actual $probe.StdOut.TrimEnd([char[]]@(13,10)) -Expected $env:GGDP_RUNTIME_LAB_SHA)) { throw 'Exact reviewed provider lab checkout could not be verified.' }
}
function Read-Build15AcceptedVersionReport {
    # Independently reviewed actual #94 source receipt (separate version
    # execution); exact canonical Git blob and SHA256. No external network,
    # arbitrary user path, or unpinned report re-open.
    $repo=Resolve-Build01Root -Root $script:Build15RepositoryRoot
    $path=[IO.Path]::Combine($repo,'reports','build','BUILD-14.json')
    if (-not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)) { throw 'Unsafe accepted prior version report.' }
    $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -lt 1 -or $item.Length -gt 10696) { throw 'Accepted prior version report unavailable.' }
    $stream=[IO.File]::Open($path,'Open','Read','Read')
    try {
        Assert-Build08SingleLinkHandle -Stream $stream
        if ($stream.Length -lt 1 -or $stream.Length -gt 10696) { throw 'Reviewed version report byte bound.' }
        $bytes=[byte[]]::new([int]$stream.Length);$offset=0
        while ($offset -lt $bytes.Length) {
            $count=$stream.Read($bytes,$offset,$bytes.Length-$offset)
            if ($count -le 0) { throw 'Reviewed version report interrupted.' }
            $offset+=$count
        }
        $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $bytes -ExpectedBytes 10490 -Newlines 206 -ExpectedBlob '5182025a926665bb4f2e19120a73edf14f7b7aa6' -ExpectedSHA256 '36cbc67f3af16e04a2bcd697d0453bc3d91207b28d9c052a0ecd937b572b3496' -Kind 'BUILD-14'
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($canonical)
        $params=@{InputObject=$text;AsHashtable=$true;Depth=40;ErrorAction='Stop'}
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $params.DateKind='String' }
        return ,(ConvertFrom-Json @params)
    } finally { $stream.Dispose() }
}
function Get-Build15PriorVersionEvidence {
    param([object]$Artifact)
    # #94 is a separate actual approved version execution. Never repeat it
    # under this task token or infer its result from build metadata.
    $report=Read-Build15AcceptedVersionReport
    $actual=$report.actualVerifiedMetadata
    Assert-Patch10True -Record $actual -Names @('VersionOnly','NoRemoteCommand','NoInstall','NoBuild')
    if (-not (Test-Build15ExactString -Actual $report.id -Expected 'BUILD-14') -or $report.issue -ne 94 -or
        -not (Test-Build15ExactString -Actual $report.status -Expected 'PASS') -or
        -not (Test-Build15ExactString -Actual $report.tested_head -Expected '66748faf8423729339d546980d3e4687703f84fe') -or
        -not (Test-Build15ExactString -Actual $report.manualLab.run_url -Expected 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52813905748') -or
        -not (Test-Build15ExactString -Actual $report.manualLab.job_url -Expected 'https://github.com/hvduong2k5/GGDrivePartition/actions/runs/52813905748/job/163482349649') -or
        -not (Test-Build15ExactString -Actual $actual.Id -Expected 'BUILD-14') -or
        -not (Test-Build15ExactString -Actual $actual.Status -Expected 'PASS') -or
        -not (Test-Build15ExactString -Actual $actual.Task -Expected '094') -or
        -not (Test-Build15ExactString -Actual $actual.Head -Expected $report.tested_head) -or
        -not (Test-Build15ExactString -Actual $actual.RunId -Expected '52813905748') -or
        -not (Test-Build15ExactString -Actual $actual.DispatchHead -Expected $report.manualLab.dispatchMain) -or
        $actual.MountRuntimeVerified -isnot [bool] -or $actual.MountRuntimeVerified -or
        $actual.Results -isnot [array] -or $actual.Results.Count -ne 3) { throw 'Accepted actual BUILD-14 version-only report required.' }
    $matching=@($report.actualVerifiedMetadata.Results | Where-Object { Test-Build15ExactString -Actual $_.Profile -Expected $Artifact.Profile })
    if ($matching.Count -ne 1) { throw 'Unique prior actual profile version result required.' }
    $version=$matching[0];$observed=$version.ObservedVersion
    $suffix=switch -CaseSensitive ($Artifact.Profile) {'stock' {''};'core' {'-lite-core'};'plus' {'-lite-plus'};default {throw 'Unreviewed profile.'}}
    Assert-Patch11ReceiptFields -Record $version -Required @('Id','Status','Stage','Reason','Profile','Artifact','ArtifactSha256','ArtifactBytes','BuildRunId','BuildTestedHead','BuildDispatchHead','ArtifactId','ArchiveSha256',
        'ObservedVersion','BeforeSHA256','AfterSHA256','VersionExitCode','InvocationAttempted','ExecutionVerified','VerifiedInputUnchanged','PrivateConfigUnchanged','RuntimeVerified','MountRuntimeVerified','NoRemoteCommand','NoUserConfig','NoInstall','NoBuild')
    Assert-Patch10True -Record $version -Names @('InvocationAttempted','ExecutionVerified','VerifiedInputUnchanged','PrivateConfigUnchanged','RuntimeVerified','NoRemoteCommand','NoUserConfig','NoInstall','NoBuild')
    if (-not (Test-Build15ExactString -Actual $version.Id -Expected 'BUILD-14') -or -not (Test-Build15ExactString -Actual $version.Status -Expected 'PASS') -or
        -not (Test-Build15ExactString -Actual $version.Stage -Expected 'complete') -or $null -ne $version.Reason -or
        -not (Test-Build15ExactString -Actual $version.Artifact -Expected $Artifact.Artifact) -or -not (Test-Build15ExactString -Actual $version.ArtifactSha256 -Expected $Artifact.Sha256) -or
        $version.ArtifactBytes -ne $Artifact.Bytes -or -not (Test-Build15ExactString -Actual $version.BuildRunId -Expected $Artifact.RunId) -or
        -not (Test-Build15ExactString -Actual $version.BuildTestedHead -Expected $Artifact.TestedHead) -or
        -not (Test-Build15ExactString -Actual $version.BuildDispatchHead -Expected $Artifact.DispatchHead) -or
        -not (Test-Build15ExactString -Actual $version.ArtifactId -Expected $Artifact.ArtifactId) -or
        -not (Test-Build15ExactString -Actual $version.ArchiveSha256 -Expected $Artifact.ArchiveSha256) -or
        -not (Test-Build15ExactString -Actual $version.BeforeSHA256 -Expected $Artifact.Sha256) -or -not (Test-Build15ExactString -Actual $version.AfterSHA256 -Expected $Artifact.Sha256) -or
        $version.VersionExitCode -ne 0 -or $version.MountRuntimeVerified -isnot [bool] -or $version.MountRuntimeVerified -or
        -not (Test-Build15ExactString -Actual $observed.VersionLine -Expected ('rclone '+$Artifact.Tag+$suffix)) -or
        -not (Test-Build15ExactString -Actual $observed.Tag -Expected $Artifact.Tag) -or -not (Test-Build15ExactString -Actual $observed.Suffix -Expected $suffix) -or
        -not (Test-Build15ExactString -Actual $observed.OS -Expected 'windows') -or -not (Test-Build15ExactString -Actual $observed.Architecture -Expected 'amd64') -or
        -not (Test-Build15ExactString -Actual $observed.GoVersion -Expected 'go1.27.5') -or
        -not (Test-Build15ExactString -Actual $observed.Linking -Expected 'static') -or
        $observed.BuildTags -isnot [array] -or $observed.BuildTags.Count -ne 1 -or
        -not (Test-Build15ExactString -Actual $observed.BuildTags[0] -Expected 'cmount')) { throw 'Prior actual version evidence differs from exact accepted artifact.' }
    return [pscustomobject]@{RunUrl=$report.manualLab.run_url;VersionLine=$observed.VersionLine;Build14ReportGitBlob='5182025a926665bb4f2e19120a73edf14f7b7aa6';VersionRunId=$actual.RunId;VersionTestedHead=$actual.Head}
}
function Get-Build15GuardedDigest {
    param([IO.FileStream]$Stream,[long]$ExpectedBytes,[ValidateRange(1,45)][int]$TimeoutSeconds=25)
    if ($ExpectedBytes -lt 1 -or $ExpectedBytes -gt 512MB -or $Stream.Length -ne $ExpectedBytes) { throw 'Artifact guarded length mismatch.' }
    $null=Assert-Build08SingleLinkHandle -Stream $Stream
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $hasher=[Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
    try {
        $Stream.Position=0;$buffer=[byte[]]::new(1048576);[long]$total=0
        while ($total -lt $ExpectedBytes) {
            $remaining=[int]([Math]::Max(0,$TimeoutSeconds*1000-$timer.ElapsedMilliseconds))
            if ($remaining -le 0) {throw 'Artifact guard hash deadline.'}
            $limit=[int]([Math]::Min($buffer.Length,$ExpectedBytes-$total))
            $pending=$Stream.ReadAsync($buffer,0,$limit)
            if (-not $pending.Wait($remaining)) {throw 'Artifact guard read deadline.'}
            $count=$pending.GetAwaiter().GetResult()
            if ($count -lt 1) {throw 'Artifact guard read interrupted.'}
            $total+=$count;$hasher.AppendData($buffer,0,$count)
        }
        if ($Stream.Length -ne $ExpectedBytes -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) {throw 'Artifact changed or hash deadline.'}
        return [Convert]::ToHexString($hasher.GetHashAndReset()).ToLowerInvariant()
    } finally {$hasher.Dispose()}
}
function Get-Build15ProbeType {
    if (-not ('Ggdp.Build15.ProviderProbe' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Diagnostics;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
namespace Ggdp.Build15 {
    public static class ProviderProbe {
        private static async Task<byte[]> ReadBounded(Stream stream,int cap,CancellationToken token) {
            using(var buffer=new MemoryStream()) {
                byte[] chunk=new byte[8192];
                for(;;) {
                    int n=await stream.ReadAsync(chunk,0,chunk.Length,token).ConfigureAwait(false);
                    if(n==0) break;
                    if(buffer.Length+n>cap) throw new IOException("Provider stream exceeds bound.");
                    buffer.Write(chunk,0,n);
                }
                return buffer.ToArray();
            }
        }
        public sealed class Result {
            public int ExitCode {get;set;}
            public byte[] StdOut {get;set;}
            public int StderrBytes {get;set;}
        }
        public static Result Probe(string exe,string root,string home,string cache,string temp,string config,int ms) {
            if(ms<1000||ms>45000) throw new TimeoutException("Provider deadline outside bound.");
            using(var proc=new Process()) using(var deadline=new CancellationTokenSource(ms)) {
                var start=proc.StartInfo;
                start.FileName=exe;start.WorkingDirectory=root;
                start.UseShellExecute=false;start.CreateNoWindow=true;
                start.RedirectStandardInput=true;start.RedirectStandardOutput=true;start.RedirectStandardError=true;
                foreach(var arg in new string[]{"--config",config,"--cache-dir",cache,"--log-level","ERROR","config","providers"}) start.ArgumentList.Add(arg);
                start.Environment.Clear();
                string system=Environment.SystemDirectory;string windows=Path.GetDirectoryName(system);
                start.Environment["SystemRoot"]=windows;start.Environment["WINDIR"]=windows;start.Environment["PATH"]=system;
                start.Environment["HOME"]=home;start.Environment["USERPROFILE"]=home;start.Environment["APPDATA"]=home;start.Environment["LOCALAPPDATA"]=home;
                start.Environment["TEMP"]=temp;start.Environment["TMP"]=temp;
                if(!proc.Start()) throw new IOException("Provider probe failed to start.");
                try {
                    proc.StandardInput.Close();
                    var stdout=ReadBounded(proc.StandardOutput.BaseStream,8*1024*1024,deadline.Token);
                    var stderr=ReadBounded(proc.StandardError.BaseStream,128*1024,deadline.Token);
                    var exited=proc.WaitForExitAsync(deadline.Token);
                    if(!Task.WaitAll(new Task[]{stdout,stderr,exited},ms)) throw new TimeoutException("Provider probe deadline.");
                    return new Result{ExitCode=proc.ExitCode,StdOut=stdout.GetAwaiter().GetResult(),StderrBytes=stderr.GetAwaiter().GetResult().Length};
                } finally {
                    deadline.Cancel();
                    if(!proc.HasExited) {
                        try {proc.Kill(true);}catch{}
                        if(!proc.WaitForExit(2000)) throw new TimeoutException("Provider probe termination not confirmed.");
                    }
                }
            }
        }
    }
}
'@
    }
    return [Ggdp.Build15.ProviderProbe]
}
function Test-RegisteredProviders {
    <#
    .SYNOPSIS
    Run only fixed config providers JSON command in explicitly approved
    disposable hosted Windows task -095 against exact accepted executable
    with prior actual BUILD-14 version proof. No account/remote use.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][object[]]$ProtectedRoots,
        [switch]$ApprovedDisposableLab,
        [ValidateRange(1,45)][int]$TimeoutSeconds=30
    )
    $r=[ordered]@{Id='BUILD-15';Status='BLOCKED';Stage='approval';Valid=$false;Profile=$null;Artifact=$null;ArtifactSha256=$null;ArtifactBytes=$null
        BuildRunId=$null;BuildTestedHead=$null;BuildDispatchHead=$null;ArtifactId=$null;ArchiveSha256=$null;PriorVersionRun=$null;PriorVersionRunId=$null;PriorVersionTestedHead=$null;PriorVersionReportGitBlob=$null;VersionLine=$null;Tag=$null;BeforeSHA256=$null;AfterSHA256=$null
        Command='config providers';ExitCode=$null;StdoutBytes=$null;StderrBytes=$null;StdoutSHA256=$null;ExecutionVerified=$false;VerifiedInputUnchanged=$false;PrivateConfigUnchanged=$false
        PrimaryNames=@();HiddenPrimaryNames=@();Aliases=@();TotalCount=0;ExpectedDirect=@();ObservedDirect=@();ExpectedIndirect=@();ObservedIndirect=@();Missing=@();Unexpected=@();UnexpectedAliases=@();HiddenRequired=@()
        RemoteProviderConnectionAttempted=$false;NoRemoteCommand=$true;UserConfigUsed=$false;ProviderRegistryVerified=$false;DriveRuntimeVerified=$false;MountRuntimeVerified=$false;Reason=$null}
    if (-not $ApprovedDisposableLab -or -not (Test-Build15ApprovedLab)) {$r.Reason='Exact approved hosted BUILD-15 task -095 required; no execution.';return [pscustomobject]$r}
    $guard=$null
    try {
        $r.Stage='scope'
        $workspace=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $runnerTemp=Resolve-Build01Root -Root $env:RUNNER_TEMP
        $lab=Resolve-Build01Root -Root $LabRoot
        if (-not $workspace.StartsWith($lab+[IO.Path]::DirectorySeparatorChar,[StringComparison]::Ordinal) -or
            -not $lab.StartsWith($runnerTemp+[IO.Path]::DirectorySeparatorChar,[StringComparison]::Ordinal)) { throw 'Approved disposable runner lab required.' }
        if ($Path -cmatch '[\p{Cc}\p{Cf}]') {throw 'Unsafe artifact path.'}
        $target=Resolve-Build08Path -Path $Path -WorkspaceRoot $workspace
        $expectedPath=[IO.Path]::GetFullPath((Join-Path $workspace (Get-Build08ProfilePath -Profile $target.Profile)))
        if (-not (Test-Build15ExactString -Actual $Path -Expected $expectedPath)) { throw 'Exact artifact path required.' }
        $r.Stage='accepted-artifact'
        $artifact=Test-ExecutableExists -Path $expectedPath -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots $ProtectedRoots -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Build15ExactString -Actual $artifact.Status -Expected 'PASS') -or -not (Test-Build15ExactString -Actual $artifact.Stage -Expected 'complete') -or
            -not (Test-Build15ExactString -Actual $artifact.Profile -Expected $target.Profile) -or
            -not (Test-Build15ExactString -Actual $artifact.Path -Expected $expectedPath) -or
            -not (Test-Build15ExactString -Actual $artifact.Machine -Expected 'amd64') -or
            $artifact.NoExecution -isnot [bool] -or -not $artifact.NoExecution -or
            $artifact.RuntimeVerified -isnot [bool] -or $artifact.RuntimeVerified) { throw 'Actual materialized accepted executable unavailable.' }
        $r.Profile=$artifact.Profile;$r.Artifact=$artifact.Artifact;$r.ArtifactSha256=$artifact.Sha256;$r.ArtifactBytes=$artifact.Bytes
        $r.BuildRunId=$artifact.RunId;$r.BuildTestedHead=$artifact.TestedHead;$r.BuildDispatchHead=$artifact.DispatchHead;$r.ArtifactId=$artifact.ArtifactId;$r.ArchiveSha256=$artifact.ArchiveSha256;$r.Tag=$artifact.Tag
        $r.Stage='prior-version'
        $prior=Get-Build15PriorVersionEvidence -Artifact $artifact
        $r.PriorVersionRun=$prior.RunUrl;$r.PriorVersionRunId=$prior.VersionRunId;$r.PriorVersionTestedHead=$prior.VersionTestedHead;$r.PriorVersionReportGitBlob=$prior.Build14ReportGitBlob;$r.VersionLine=$prior.VersionLine
        $r.Stage='private-environment'
        $private=New-Build15PrivateProbeEnvironment -WorkspaceRoot $workspace
        Assert-Build15Checkout -Private $private
        $r.Stage='guarded-input'
        $dist=Resolve-Patch02ExactChild -Parent $workspace -Name 'dist' -Directory $true
        $exactFile=Resolve-Patch02ExactChild -Parent $dist -Name ([IO.Path]::GetFileName($expectedPath)) -Directory $false
        if (-not (Test-Build15ExactString -Actual $exactFile -Expected $expectedPath)) {throw 'Artifact file case or path changed.'}
        $guard=[IO.FileStream]::new($exactFile,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read,1048576,$true)
        $r.BeforeSHA256=Get-Build15GuardedDigest -Stream $guard -ExpectedBytes $artifact.Bytes -TimeoutSeconds $TimeoutSeconds
        if (-not (Test-Build15ExactString -Actual $r.BeforeSHA256 -Expected $artifact.Sha256)) {throw 'Guarded executable SHA differs from actual accepted artifact.'}
        $r.Stage='provider-command'
        $native=Get-Build15ProbeType
        $result=$native::Probe($exactFile,$private.Root,$private.Home,$private.Cache,$private.Temp,$private.Config,$TimeoutSeconds*1000)
        $r.ExitCode=$result.ExitCode;$r.StdoutBytes=$result.StdOut.Length;$r.StderrBytes=$result.StderrBytes
        $r.StdoutSHA256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($result.StdOut)).ToLowerInvariant()
        $r.ExecutionVerified=$true
        $r.Stage='input-unchanged'
        $r.AfterSHA256=Get-Build15GuardedDigest -Stream $guard -ExpectedBytes $artifact.Bytes -TimeoutSeconds $TimeoutSeconds
        $r.VerifiedInputUnchanged=Test-Build15ExactString -Actual $r.AfterSHA256 -Expected $r.BeforeSHA256
        $configItem=Get-Item -LiteralPath $private.Config -Force -ErrorAction Stop
        $r.PrivateConfigUnchanged=($configItem -is [IO.FileInfo] -and -not ($configItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $configItem.Length -eq 0)
        if (-not $r.VerifiedInputUnchanged -or -not $r.PrivateConfigUnchanged -or $r.ExitCode -ne 0 -or $r.StderrBytes -ne 0) {throw 'Provider command/guard/private config did not complete cleanly.'}
        $r.Stage='parse'
        $json=[Text.UTF8Encoding]::new($false,$true).GetString($result.StdOut)
        $registry=Read-Build15ProviderRegistry -Json $json
        $expectation=Get-Build15ExpectedRegistry -ProfileName $r.Profile
        $compared=Compare-Build15ProviderRegistry -Registry $registry -Expectation $expectation
        foreach ($fieldName in @('PrimaryNames','HiddenPrimaryNames','Aliases','TotalCount','ExpectedDirect','ObservedDirect','ExpectedIndirect','ObservedIndirect','Missing','Unexpected','UnexpectedAliases','HiddenRequired')) {$r[$fieldName]=$compared.$fieldName}
        if (-not $compared.Valid) {$r.Status='FAIL';$r.Stage='registry-mismatch';$r.Reason='Actual registry differs from reviewed direct/indirect provider inventory.';return [pscustomobject]$r}
        $r.Valid=$true;$r.ProviderRegistryVerified=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Provider registry proof blocked or invalid; no backend connectivity/runtime claim.'
    } finally {if ($null -ne $guard) {$guard.Dispose()}}
    return [pscustomobject]$r
}
