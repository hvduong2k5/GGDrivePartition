#requires -Version 7.2
# Version semantics from locked official source:
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/version/version.go
# https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/cmd/cmd.go (ShowVersion)
# Version only; no --check, --deps, remote, mount, install or build.
$script:Build14RepositoryRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Test-Build14ApprovedRuntimeLab {
    if(-not $IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
        $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
        $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_OS -cne 'Windows' -or
        [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() -cne 'X64' -or
        $env:GGDP_BUILD14_APPROVED -cne 'true' -or $env:GGDP_RUNTIME_LAB_TASK -cne '094' -or
        $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or
        $env:GGDP_RUNTIME_LAB_BRANCH -cnotmatch '-094(?:-|\z)' -or
        $env:GGDP_RUNTIME_LAB_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or
        $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]*\z'){return $false}
    try{
        $head=(& git -C $script:Build14RepositoryRoot rev-parse HEAD | Out-String).Trim()
        if($LASTEXITCODE -ne 0 -or $head -cne $env:GGDP_RUNTIME_LAB_SHA){return $false}
        $branch=(& git -C $script:Build14RepositoryRoot rev-parse --abbrev-ref HEAD | Out-String).Trim()
        return ($LASTEXITCODE -eq 0 -and $branch -ceq $env:GGDP_RUNTIME_LAB_BRANCH)
    }catch{return $false}
}
function Assert-Build14ReviewedArchitecture {
    param([Parameter(Mandatory)][object]$Architecture)
    # Final #90 report c74306ea70cf1c9045dc0678160883e4ff85edfd,
    # actualVerifiedMetadata.Results, run 52811428080; enforce actual PE pins.
    $expectedJson=@'
{"Common":{"Format":"PE32+","Machine":"amd64","MachineCode":"0x8664","OptionalMagic":"0x020b","PeOffset":128,"Sections":7,"Subsystem":3,"Tag":"v1.76.1","Commit":"90b51bb9bccc1df9ab0edb9524b30345315ab00b","NoExecution":true,"BuildExecuted":false,"RuntimeVerified":false},"Fields":["Profile","Artifact","Bytes","Sha256","RunId","TestedHead","DispatchHead","ArtifactId","ArtifactName","ArchiveSha256","ArchiveBytes"],"Rows":[["stock","dist/rclone-stock.exe",84347392,"b7d140f0e31bbf5d26dcbbfaac2bca2157dbf51bc5767f3cfb4f47441b91504d","52778544880","591e9ce813e05ed80330687c553b60e7aa5a9c0d","89aa3973927aa62a926b1d526a4528891b62510e","18251199063","build05-stock-rclone-591e9ce813e05ed80330687c553b60e7aa5a9c0d","5048cb0df26d0f3523b2ff56c92b9c7ddcba3dd4a37ea9c6d87b90bf4d5b29dd",29662912],["core","dist/rclone-lite-core.exe",26610688,"a76f24c8a8e344fca8a3bb16469c2aa579fbebf9b9cea4245e5616f7a5689a06","52804085882","c58eeef2b98804b0442b3e30571bfe1fe8023265","081c7029b5f154ecce3cd9ecfae5f5458f6b75fe","18263312802","lite-rclone-core-c58eeef2b98804b0442b3e30571bfe1fe8023265","ee5b6a79fd4eed4463567dc0a7306e1f1a9ef1f61962936e9cc8f67a4581ddb1",10118831],["plus","dist/rclone-lite-plus.exe",26883584,"f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c","52804144988","c58eeef2b98804b0442b3e30571bfe1fe8023265","081c7029b5f154ecce3cd9ecfae5f5458f6b75fe","18261389592","lite-rclone-plus-c58eeef2b98804b0442b3e30571bfe1fe8023265","0de2b15c3a7a31a6c42b8a2bba61dd7552fa93624f4a25841c74557c5e266f98",10212146]]}
'@
    $pin=ConvertFrom-Json -InputObject $expectedJson -Depth 8 -AsHashtable
    $matched=$null;$count=0
    foreach($row in $pin.Rows){if($row[0] -ceq $Architecture.Profile){$matched=$row;$count++}}
    if($count -ne 1 -or $matched.Count -ne $pin.Fields.Count){throw 'Reviewed actual BUILD-10 architecture row missing.'}
    foreach($field in $pin.Common.Keys){
        if($Architecture.$field -cne $pin.Common[$field]){throw 'Fresh artifact differs from accepted actual BUILD-10 common identity.'}
    }
    for($index=0;$index -lt $pin.Fields.Count;$index++){
        $field=$pin.Fields[$index]
        if($Architecture.$field -cne $matched[$index]){throw 'Fresh artifact differs from accepted actual BUILD-10 profile row.'}
    }
    return $true
}
function ConvertFrom-Build14VersionOutput {
    param([string]$StdOut,[string]$ProfileName)
    $suffix=switch -CaseSensitive ($ProfileName){
        'stock' {'';break}
        'core' {'-lite-core';break}
        'plus' {'-lite-plus';break}
        default {throw 'Unknown version-probe profile.'}
    }
    if([string]::IsNullOrEmpty($StdOut) -or [Text.Encoding]::UTF8.GetByteCount($StdOut) -gt 16384){
        throw 'Version response exceeds bounds or is absent.'
    }
    $lines=@($StdOut -split '\r?\n')
    if($lines.Count -gt 0 -and $lines[-1] -ceq ''){$lines=@($lines[0..($lines.Count-2)])}
    # ShowVersion prints exactly one version line plus seven ordered fields.
    # No ambiguous duplicates, extra lines, escaped control sequences or online
    # check output may masquerade as a successful local version observation.
    if($lines.Count -ne 8 -or $lines[0] -cne ('rclone v1.76.1'+$suffix)){
        throw 'Unexpected exact version suffix or response shape.'
    }
    $keys=@('os/version','os/kernel','os/type','os/arch','go/version','go/linking','go/tags')
    $fields=[ordered]@{}
    for($index=0;$index -lt $keys.Count;$index++){
        $line=$lines[$index+1];$prefix='- '+$keys[$index]+': '
        if(-not $line.StartsWith($prefix,[StringComparison]::Ordinal)){throw 'Unexpected version output field order or spelling.'}
        $value=$line.Substring($prefix.Length)
        if([string]::IsNullOrWhiteSpace($value) -or $value.Length -gt 512 -or $value -cne $value.Trim() -or
            $value -match '[\p{Cc}\p{Cf}\u2028\u2029\ufffd]'){throw 'Invalid version output field.'}
        $fields[$keys[$index]]=$value
    }
    if($fields['os/version'] -ceq 'unknown' -or $fields['os/kernel'] -ceq 'unknown' -or
        $fields['os/type'] -cne 'windows' -or $fields['os/arch'] -cne 'amd64' -or
        $fields['go/version'] -cne 'go1.27.5' -or $fields['go/linking'] -cne 'static' -or
        $fields['go/tags'] -cnotmatch '\A[a-z0-9_-]+(?: [a-z0-9_-]+)*\z'){
        throw 'Observed executable platform/toolchain/tags differ from reviewed build.'
    }
    $tags=@($fields['go/tags'] -csplit ' ')
    $unique=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($tag in $tags){if(-not $unique.Add($tag)){throw 'Duplicate reported build tag.'}}
    if(-not $unique.Contains('cmount')){throw 'Expected compiled cmount build tag not observed.'}
    return [pscustomobject][ordered]@{
        VersionLine=$lines[0];Tag='v1.76.1';Suffix=$suffix;OSVersion=$fields['os/version'];OSKernel=$fields['os/kernel']
        OS=$fields['os/type'];Architecture=$fields['os/arch'];GoVersion=$fields['go/version'];Linking=$fields['go/linking'];BuildTags=$tags
    }
}
function New-Build14PrivateProbeEnvironment {
    param([string]$WorkspaceRoot,[ValidateSet('version')][string]$ProbeName='version')
    # Caller must have independently validated marked private local workspace.
    # New GUID directory only, no real config/cache/credentials or inherited PATH.
    $private=[IO.Path]::Combine($WorkspaceRoot,'work',('build14-'+$ProbeName+'-'+[guid]::NewGuid().ToString('N')))
    if(-not (Test-PathWithinWorkspace -Path $private -WorkspaceRoot $WorkspaceRoot) -or
        [IO.Directory]::Exists($private) -or [IO.File]::Exists($private)){throw 'Fresh private version-probe working directory required.'}
    [void][IO.Directory]::CreateDirectory($private)
    foreach($part in @('home','appdata','localappdata','cache','tmp')){
        $dir=[IO.Path]::Combine($private,$part)
        if(-not (Test-PathWithinWorkspace -Path $dir -WorkspaceRoot $WorkspaceRoot)){throw 'Unsafe private version-probe path.'}
        [void][IO.Directory]::CreateDirectory($dir)
        if(-not (Test-PathWithinWorkspace -Path $dir -WorkspaceRoot $WorkspaceRoot)){throw 'Private directory changed.'}
    }
    $probeHome=[IO.Path]::Combine($private,'home')
    $cache=[IO.Path]::Combine($private,'cache')
    $temp=[IO.Path]::Combine($private,'tmp')
    $appdata=[IO.Path]::Combine($private,'appdata')
    $local=[IO.Path]::Combine($private,'localappdata')
    $config=[IO.Path]::Combine($probeHome,'rclone-version.conf')
    if(-not (Test-PathWithinWorkspace -Path $config -WorkspaceRoot $WorkspaceRoot)){throw 'Unsafe private config path.'}
    $stream=[IO.File]::Open($config,'CreateNew','Write','None')
    $stream.Dispose()
    $system=[Environment]::SystemDirectory
    $windows=[IO.Path]::GetDirectoryName($system)
    $settings=[ordered]@{
        SystemRoot=$windows;WINDIR=$windows;ComSpec=(Join-Path $system 'cmd.exe');PATH=($system+';'+$windows)
        USERPROFILE=$probeHome;HOME=$probeHome;APPDATA=$appdata;LOCALAPPDATA=$local;TEMP=$temp;TMP=$temp
        XDG_CONFIG_HOME=$appdata;XDG_CACHE_HOME=$cache
        RCLONE_CONFIG=$config;RCLONE_CACHE_DIR=$cache;RCLONE_TEMP_DIR=$temp
    }
    return [pscustomobject]@{Root=$private;Home=$probeHome;Config=$config;Settings=$settings}
}
function Open-Build14ArtifactGuard {
    param([string]$Path)
    # Caller has revalidated exact #90/#88 path. OPEN_REPARSE_POINT and
    # share-read-only deny final link, write or delete while process opens.
    if(-not ('Ggdp.Build14.GuardedArtifact' -as [type])){
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace Ggdp.Build14 {
    public static class GuardedArtifact {
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="CreateFileW")]
        private static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        public static FileStream Open(string path) {
            var h=CreateFile(path,0x80000000u,1u,IntPtr.Zero,3u,0x00200000u,IntPtr.Zero);
            if(h.IsInvalid){int err=Marshal.GetLastWin32Error();h.Dispose();throw new Win32Exception(err);}
            try { return new FileStream(h,FileAccess.Read,1048576,false); }
            catch { h.Dispose();throw; }
        }
    }
}
'@
    }
    $stream=[Ggdp.Build14.GuardedArtifact]::Open($Path)
    try{Assert-Build08SingleLinkHandle -Stream $stream;return ,$stream}
    catch{$stream.Dispose();throw}
}
function Get-Build14GuardHash {
    param([IO.FileStream]$Stream,[long]$ExpectedBytes,[ValidateRange(1,30)][int]$TimeoutSeconds=15)
    Assert-Build08SingleLinkHandle -Stream $Stream
    if($ExpectedBytes -lt 1 -or $ExpectedBytes -gt 512MB -or $Stream.Length -ne $ExpectedBytes){throw 'Artifact guard length differs.'}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $Stream.Position=0
    $hasher=[Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
    try{
        $buffer=[byte[]]::new(1048576);[long]$total=0
        while($total -lt $ExpectedBytes){
            $remaining=[int]([Math]::Max(0,$TimeoutSeconds*1000-$timer.ElapsedMilliseconds))
            if($remaining -le 0){throw 'Artifact guard hash timed out.'}
            $limit=[int][Math]::Min($buffer.Length,$ExpectedBytes-$total)
            $pending=$Stream.ReadAsync($buffer,0,$limit)
            if(-not $pending.Wait($remaining)){throw 'Artifact guard read timed out.'}
            $count=$pending.GetAwaiter().GetResult()
            if($count -le 0){throw 'Artifact guard reached early EOF.'}
            $hasher.AppendData($buffer,0,$count);$total+=$count
        }
        Assert-Build08SingleLinkHandle -Stream $Stream
        if($Stream.Length -ne $ExpectedBytes -or $total -ne $ExpectedBytes -or $timer.Elapsed.TotalSeconds -ge $TimeoutSeconds){throw 'Artifact guard changed or timed out.'}
        return [Convert]::ToHexString($hasher.GetHashAndReset()).ToLowerInvariant()
    }finally{$hasher.Dispose()}
}
function Test-ExecutableVersion {
    <#
    .SYNOPSIS
    Approved, isolated hosted Windows version probe ONLY. Requires fresh
    BUILD-10 static PE and accepted BUILD-08 artifact provenance. No --check,
    remote, mount, arbitrary arguments, shell, credential or user config.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][string]$Path,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [switch]$ApprovedDisposableLab
    )
    $result=[ordered]@{Id='BUILD-14';Status='BLOCKED';Stage='approval';Reason=$null;Profile=$null;Artifact=$null
        ArtifactSha256=$null;ArtifactBytes=$null;BuildRunId=$null;BuildTestedHead=$null;BuildDispatchHead=$null;ArtifactId=$null;ArchiveSha256=$null
        InvocationAttempted=$false;ExecutionVerified=$false;VersionExitCode=$null;ObservedVersion=$null;BeforeSHA256=$null;AfterSHA256=$null
        StdOutBytes=$null;StdErrBytes=$null;ElapsedMilliseconds=$null;PrivateConfigUnchanged=$false;VerifiedInputUnchanged=$false
        NoUserConfig=$true;NoRemoteCommand=$true;NoInstall=$true;NoBuild=$true;MountRuntimeVerified=$false;RuntimeVerified=$false}
    if(-not $ApprovedDisposableLab -or -not (Test-Build14ApprovedRuntimeLab)){
        $result.Reason='Explicit approved hosted #094 manual runtime workflow required; no executable invocation.'
        return [pscustomobject]$result
    }
    $guard=$null
    try{
        $result.Stage='architecture and artifact identity'
        $architecture=Get-BinaryArchitecture -Path $Path -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        if($architecture.Id -cne 'BUILD-10' -or $architecture.Status -cne 'PASS' -or $architecture.Path -cne $Path -or
            $architecture.Format -cne 'PE32+' -or $architecture.Machine -cne 'amd64' -or $architecture.MachineCode -cne '0x8664' -or
            $architecture.OptionalMagic -cne '0x020b' -or $architecture.Tag -cne 'v1.76.1' -or
            $architecture.Commit -cne '90b51bb9bccc1df9ab0edb9524b30345315ab00b' -or
            $architecture.Sha256 -cnotmatch '\A[0-9a-f]{64}\z' -or $architecture.Bytes -lt 1 -or $architecture.Bytes -gt 512MB -or
            $architecture.Profile -cnotin @('stock','core','plus') -or -not $architecture.NoExecution -or $architecture.BuildExecuted -or $architecture.RuntimeVerified){
            throw 'Accepted static architecture and artifact provenance unavailable.'
        }
        if(-not (Assert-Build14ReviewedArchitecture -Architecture $architecture)){throw 'Reviewed architecture identity refused.'}
        $workspace=Resolve-Build08Scope -WorkspaceRoot $WorkspaceRoot -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots
        $resolved=Resolve-Build08Path -Path $Path -WorkspaceRoot $workspace
        if($resolved.Profile -cne $architecture.Profile -or $resolved.Path -cne $architecture.Path){throw 'Profile or exact path mismatch.'}
        $result.Profile=$architecture.Profile;$result.Artifact=$architecture.Artifact
        $result.ArtifactSha256=$architecture.Sha256;$result.ArtifactBytes=$architecture.Bytes;$result.BuildRunId=$architecture.RunId
        $result.BuildTestedHead=$architecture.TestedHead;$result.BuildDispatchHead=$architecture.DispatchHead
        $result.ArtifactId=$architecture.ArtifactId;$result.ArchiveSha256=$architecture.ArchiveSha256
        $result.Stage='private environment'
        $private=New-Build14PrivateProbeEnvironment -WorkspaceRoot $workspace
        $result.Stage='locked artifact rehash'
        $dist=Resolve-Build10ExactChild -Parent $workspace -Name 'dist' -Directory $true
        $actual=Resolve-Build10ExactChild -Parent $dist -Name ([IO.Path]::GetFileName($Path)) -Directory $false
        if($actual -cne $architecture.Path -or -not (Test-PathWithinWorkspace -Path $actual -WorkspaceRoot $workspace)){throw 'Artifact path changed before guard.'}
        $guard=Open-Build14ArtifactGuard -Path $actual
        $result.BeforeSHA256=Get-Build14GuardHash -Stream $guard -ExpectedBytes $architecture.Bytes
        if($result.BeforeSHA256 -cne $architecture.Sha256){throw 'Accepted artifact changed before invocation.'}
        # Recheck literal path and scope immediately before fixed local command.
        $verifiedAgain=Resolve-Build08Path -Path $actual -WorkspaceRoot $workspace
        $distAgain=Resolve-Build10ExactChild -Parent $workspace -Name 'dist' -Directory $true
        if($verifiedAgain.Path -cne $actual -or
            (Resolve-Build10ExactChild -Parent $distAgain -Name ([IO.Path]::GetFileName($actual)) -Directory $false) -cne $actual){
            throw 'Artifact path changed before invocation.'
        }
        if(-not (Test-Build14ApprovedRuntimeLab)){throw 'Runtime lab scope changed.'}
        $result.Stage='local version invocation'
        $result.InvocationAttempted=$true
        # Accepted bounded child clears environment, closes stdin, no shell,
        # captures separate limited streams. Exact command does not use network.
        $child=Invoke-Build05BoundedChild -Exe $actual -Arguments @('--config',$private.Config,'version') -WorkingDirectory $private.Root -Settings $private.Settings -TimeoutSeconds 30 -MaxOutputBytes 16384
        $result.ExecutionVerified=$true;$result.VersionExitCode=$child.ExitCode
        if([Text.Encoding]::UTF8.GetByteCount($child.StdOut) -ne $child.StdOutBytes -or $child.StdOut.Contains([string][char]0xfffd)){throw 'Invalid version response UTF-8.'}
        $result.StdOutBytes=$child.StdOutBytes;$result.StdErrBytes=$child.StdErrBytes;$result.ElapsedMilliseconds=$child.ElapsedMilliseconds
        $result.Stage='post-invocation integrity'
        $result.AfterSHA256=Get-Build14GuardHash -Stream $guard -ExpectedBytes $architecture.Bytes
        $result.VerifiedInputUnchanged=$result.BeforeSHA256 -ceq $result.AfterSHA256 -and $result.AfterSHA256 -ceq $architecture.Sha256
        if(-not (Test-PathWithinWorkspace -Path $private.Config -WorkspaceRoot $workspace)){throw 'Private config path changed.'}
        $configItem=Get-Item -LiteralPath $private.Config -Force -ErrorAction Stop
        $result.PrivateConfigUnchanged=$configItem -is [IO.FileInfo] -and $configItem.Length -eq 0 -and
            -not ($configItem.Attributes -band [IO.FileAttributes]::ReparsePoint)
        if(-not $result.VerifiedInputUnchanged -or -not $result.PrivateConfigUnchanged -or $child.ExitCode -ne 0 -or $child.StdErrBytes -ne 0){
            throw 'Version command or post-invocation integrity check failed.'
        }
        $result.Stage='version output'
        $result.ObservedVersion=ConvertFrom-Build14VersionOutput -StdOut $child.StdOut -ProfileName $architecture.Profile
        $result.Status='PASS';$result.Stage='complete';$result.RuntimeVerified=$true
    }catch{
        if($result.InvocationAttempted){$result.Status='FAIL'}
        $result.Reason='Version-only gate refused or failed; no arbitrary execution, install, remote or mount permitted.'
    }finally{
        if($null -ne $guard){$guard.Dispose()}
        # Owned private working data remains only inside disposable runner.
        # No cleanup of real cache/config, no machine/environment changes.
    }
    return [pscustomobject]$result
}
