#requires -Version 7.2
# Export the exact verified thin diff; only a new relative patch artifact is
# created inside its approved marked workspace. Git runs --check only on a
# separate authenticated pristine work copy, never on upstream/ or user data.
# https://github.com/rclone/rclone/blob/v1.76.1/cmd/all/all.go
function Assert-Patch13CoreEvidence {
    param([object]$Evidence,[object]$Allowed,[object]$Copy,[object[]]$Plan)
    Assert-Patch11ReceiptFields -Record $Evidence -Required @('Id','Status','Stage','Valid','Profile','Version','SourceCommit','AuthenticatedDigest','DiffSha256','ChangedPaths','ChangedCount','MetadataOnlyPaths',
        'OriginalUnchanged','CoreSourceUnchanged','OnlyImportBlocksChanged','SourceScopeRechecked','FreshScopeCompleted','UnauthorizedProtectedChanges','ReferenceContentHash','OriginalContentHash','OriginalMetadataHash',
        'WorkContentHash','WorkMetadataHash','ProtectedChecks','ProtectedCount','RegistryChecks','SourceFiles','SourceDirectories','SourceBytes','NoPatch','NoBuild','FormatterRerun','RuntimeVerified','DoNotBuild','Reason')
    Assert-Patch10True -Record $Evidence -Names @('Valid','OriginalUnchanged','CoreSourceUnchanged','OnlyImportBlocksChanged','SourceScopeRechecked','FreshScopeCompleted','NoPatch','NoBuild','DoNotBuild')
    foreach ($fieldName in @('Profile','Version','SourceCommit','AuthenticatedDigest','DiffSha256','WorkContentHash','WorkMetadataHash')) {
        if (-not (Test-Patch11ExactString -Actual $Evidence.$fieldName -Expected $Allowed.$fieldName)) { throw 'Core integrity proof differs from allowed diff.' }
    }
    if (-not (Test-Patch11ExactString -Actual $Evidence.Id -Expected 'PATCH-12') -or -not (Test-Patch11ExactString -Actual $Evidence.Status -Expected 'PASS') -or
        -not (Test-Patch11ExactString -Actual $Evidence.Stage -Expected 'complete') -or -not (Test-Patch11ExactString -Actual $Evidence.Profile -Expected 'core') -or
        $null -ne $Evidence.Reason -or $Evidence.RuntimeVerified -isnot [bool] -or $Evidence.RuntimeVerified -or $Evidence.FormatterRerun -isnot [bool] -or $Evidence.FormatterRerun -or
        $Evidence.ChangedCount -ne 2 -or $Evidence.ChangedPaths -isnot [array] -or $Evidence.ChangedPaths.Count -ne 2 -or
        $Evidence.MetadataOnlyPaths -isnot [array] -or $Evidence.MetadataOnlyPaths.Count -ne $Allowed.MetadataOnlyPaths.Count -or
        $Evidence.UnauthorizedProtectedChanges -isnot [array] -or $Evidence.UnauthorizedProtectedChanges.Count -ne 0 -or
        $Evidence.SourceFiles -ne $Copy.Files -or $Evidence.SourceDirectories -ne $Copy.Directories -or $Evidence.SourceBytes -ne $Copy.Bytes -or
        -not (Test-Patch11ExactString -Actual $Evidence.ReferenceContentHash -Expected $Copy.ReferenceContentHash) -or
        -not (Test-Patch11ExactString -Actual $Evidence.OriginalContentHash -Expected $Copy.SourceBeforeContentHash) -or
        -not (Test-Patch11ExactString -Actual $Evidence.OriginalMetadataHash -Expected $Copy.SourceBeforeMetadataHash) -or
        $Evidence.ProtectedCount -ne 11 -or $Evidence.ProtectedChecks -isnot [array] -or $Evidence.ProtectedChecks.Count -ne 11 -or
        $Evidence.RegistryChecks -isnot [array] -or $Evidence.RegistryChecks.Count -ne 2) { throw 'Complete fresh Core source integrity result required.' }
    for ($i=0;$i -lt 2;$i++) {
        $entry=$Plan[$i];$check=$Evidence.RegistryChecks[$i]
        Assert-Patch11ReceiptFields -Record $check -Required @('RelativePath','OriginalSHA256','WorkSHA256','OriginalBytes','WorkBytes','AllowedDiffSHA256','Verified')
        Assert-Patch10True -Record $check -Names @('Verified')
        if (-not (Test-Patch11ExactString -Actual $Evidence.ChangedPaths[$i] -Expected $entry.RelativePath) -or
            -not (Test-Patch11ExactString -Actual $check.RelativePath -Expected $entry.RelativePath) -or
            -not (Test-Patch11ExactString -Actual $check.OriginalSHA256 -Expected $entry.Stock.SHA256) -or
            -not (Test-Patch11ExactString -Actual $check.WorkSHA256 -Expected $entry.Modified.SHA256) -or
            -not (Test-Patch11ExactString -Actual $check.AllowedDiffSHA256 -Expected $Allowed.Files[$i].DiffSHA256) -or
            $check.OriginalBytes -ne $entry.Stock.Bytes -or $check.WorkBytes -ne $entry.Modified.Bytes) { throw 'Core registry hash proof does not match exact export.' }
    }
    for ($i=0;$i -lt $Allowed.MetadataOnlyPaths.Count;$i++) {
        if (-not (Test-Patch11ExactString -Actual $Evidence.MetadataOnlyPaths[$i] -Expected $Allowed.MetadataOnlyPaths[$i])) { throw 'Core metadata scope differs.' }
    }
    $pins=@(Get-Patch12ProtectedPins)
    for ($i=0;$i -lt $pins.Count;$i++) {
        $pin=$pins[$i];$check=$Evidence.ProtectedChecks[$i]
        Assert-Patch11ReceiptFields -Record $check -Required @('Area','RelativePath','OfficialGitBlobSHA1','OriginalSHA256','WorkSHA256','Bytes','Unchanged')
        Assert-Patch10True -Record $check -Names @('Unchanged')
        if (-not (Test-Patch11ExactString -Actual $check.Area -Expected $pin.Area) -or -not (Test-Patch11ExactString -Actual $check.RelativePath -Expected $pin.RelativePath) -or
            -not (Test-Patch11ExactString -Actual $check.OfficialGitBlobSHA1 -Expected $pin.GitBlobSHA1) -or
            $check.OriginalSHA256 -cnotmatch '\A[0-9a-f]{64}\z' -or -not (Test-Patch11ExactString -Actual $check.OriginalSHA256 -Expected $check.WorkSHA256) -or
            $check.Bytes -lt 1) { throw 'Protected source proof differs from accepted exact paths.' }
    }
}
function Assert-Patch13Isolation {
    param([string]$Workspace,[string]$LabRoot,[object[]]$ProtectedRoots)
    # Preflight physical fixed volumes and directory chains top-down BEFORE
    # invoking the accepted isolation helper's remaining metadata checks.
    $volumes=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($rootValue in @($LabRoot,$Workspace)+@($ProtectedRoots)) {
        $safeRoot=ConvertTo-Patch12ExactLocalRoot -Root $rootValue
        $letter=$safeRoot.Substring(0,2).ToUpperInvariant()
        if ($volumes.Add($letter) -and -not (Test-GgdpWorkspaceLocalVolume -Letter $letter)) { throw 'Workspace/protected root not on verified fixed local volume.' }
    }
    foreach ($rootValue in @($LabRoot,$Workspace)+@($ProtectedRoots)) { Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($rootValue)) }
    $canonical=$null;$status=$null
    if (-not (Test-WorkspaceIsolation -Workspace $Workspace -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -CanonicalPath ([ref]$canonical) -Status ([ref]$status)) -or
        -not (Test-Patch11ExactString -Actual $canonical -Expected $Workspace) -or -not (Test-Patch11ExactString -Actual $status -Expected 'Isolated')) { throw 'Dedicated local private workspace isolation refused.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($Workspace))
    $marker=Resolve-Patch02ExactChild -Parent $Workspace -Name '.ggdrivepartition-workspace' -Directory $false
    $markerText='GGDrivePartition dedicated workspace v1'
    $reader=Get-Patch02ReaderType
    $bytes=$reader::ReadBounded($marker,128,5000)
    $actualText=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    if (-not (Test-Patch11ExactString -Actual $actualText -Expected $markerText)) { throw 'Dedicated workspace marker invalid.' }
}
function Get-Patch13ExactPatchDirectory {
    param([string]$Workspace,[switch]$Create)
    # Parent already verified before enumerating. Refuse case aliases/links.
    $exact=$null;$count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Workspace)) {
        $count++;if ($count -gt 4096) { throw 'Workspace entry bound exceeded.' }
        $leaf=[IO.Path]::GetFileName($entry)
        if ([string]::Equals($leaf,'patches',[StringComparison]::OrdinalIgnoreCase)) {
            if ($null -ne $exact -or -not (Test-Patch11ExactString -Actual $leaf -Expected 'patches')) { throw 'Patch directory alias or duplicate.' }
            $exact=$entry
        }
    }
    $expected=[IO.Path]::Combine($Workspace,'patches')
    if ($null -eq $exact) {
        if (-not $Create -or -not (Test-PathWithinWorkspace -Path $expected -WorkspaceRoot $Workspace)) { throw 'Approved patches directory missing.' }
        [void][IO.Directory]::CreateDirectory($expected)
    }
    $resolved=Resolve-Patch02ExactChild -Parent $Workspace -Name 'patches' -Directory $true
    if (-not (Test-Patch11ExactString -Actual $resolved -Expected $expected) -or -not (Test-PathWithinWorkspace -Path $resolved -WorkspaceRoot $Workspace)) { throw 'Unsafe patches directory.' }
    return $resolved
}
function Assert-Patch13NewTarget {
    param([string]$Directory,[string]$Name)
    if ($Name -cnotmatch '\A(?:v1\.76\.1-core\.patch|\.ggdp-patch13-[0-9a-f]{32}\.partial)\z') { throw 'Unexpected patch artifact name.' }
    $count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Directory)) {
        $count++;if ($count -gt 4096) { throw 'Patch directory entry bound exceeded.' }
        if ([string]::Equals([IO.Path]::GetFileName($entry),$Name,[StringComparison]::OrdinalIgnoreCase)) { throw 'Patch target already exists; preserve existing data.' }
    }
}
function Get-Patch13TrustedGit {
    # Use only the known installed machine Git, never an arbitrary PATH
    # candidate or workspace binary. Caller has an approved Windows lab.
    $programFiles=[Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
    $install=[IO.Path]::Combine($programFiles,'Git')
    if (-not (Test-GgdpWorkspaceLocalVolume -Letter $install.Substring(0,2).ToUpperInvariant())) { throw 'Git must reside on a fixed local installed tool directory.' }
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($install))
    $cmdDir=Resolve-Patch02ExactChild -Parent $install -Name 'cmd' -Directory $true
    $git=Resolve-Patch02ExactChild -Parent $cmdDir -Name 'git.exe' -Directory $false
    if (-not (Test-Patch11ExactString -Actual $git -Expected ([IO.Path]::Combine($install,'cmd','git.exe')))) { throw 'Installed Git exact path unknown.' }
    $item=Get-Item -LiteralPath $git -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -lt 1 -or $item.Length -gt 256MB) { throw 'Installed Git executable unsafe or unavailable.' }
    $application=Get-Command -Name $git -CommandType Application -ErrorAction Stop
    if (-not (Test-Patch11ExactString -Actual $application.Source -Expected $git)) { throw 'Installed Git application identity did not resolve.' }
    return [pscustomobject]@{Path=$git;Root=$install;SHA256=(Get-Sha256 -Path $git)}
}
function Get-Patch13GitProcessType {
    if (-not ('Ggdp.Patch13.CheckOnlyGit' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.IO;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
namespace Ggdp.Patch13 {
    public static class CheckOnlyGit {
        private static async Task<int> ReadBounded(Stream stream, int cap, CancellationToken token) {
            byte[] chunk=new byte[1024]; int count=0;
            for (;;) {
                int n=await stream.ReadAsync(chunk,0,chunk.Length,token).ConfigureAwait(false);
                if(n==0) return count;
                count+=n;
                if(count>cap) throw new IOException("Git output exceeded bound.");
            }
        }
        public sealed class CheckResult {
            public int ExitCode {get;set;}
            public int StdoutBytes {get;set;}
            public int StderrBytes {get;set;}
        }
        public static CheckResult Check(string executable,string install,string cleanWork,string checkWorkspace,string patch,string noConfig,string temp,int ms) {
            if(ms<1000||ms>30000) throw new IOException("Git timeout outside bound.");
            using(var proc=new Process()) using(var deadline=new CancellationTokenSource(ms)) {
                var start=proc.StartInfo;
                start.FileName=executable;start.WorkingDirectory=cleanWork;
                start.UseShellExecute=false;start.CreateNoWindow=true;
                start.RedirectStandardInput=true;start.RedirectStandardOutput=true;start.RedirectStandardError=true;
                foreach(var arg in new string[]{"--no-pager","-c","core.autocrlf=false","-c","core.safecrlf=true","-c","core.fsmonitor=false","apply","--check","--whitespace=error-all","--",patch})
                    start.ArgumentList.Add(arg);
                start.Environment.Clear();
                string system=Environment.SystemDirectory;
                string windows=Path.GetDirectoryName(system);
                start.Environment["SystemRoot"]=windows;start.Environment["WINDIR"]=windows;
                start.Environment["PATH"]=Path.Combine(install,"cmd")+";"+system;
                start.Environment["HOME"]=checkWorkspace;start.Environment["USERPROFILE"]=checkWorkspace;
                start.Environment["APPDATA"]=checkWorkspace;start.Environment["LOCALAPPDATA"]=checkWorkspace;
                start.Environment["TEMP"]=temp;start.Environment["TMP"]=temp;
                start.Environment["GIT_CONFIG_NOSYSTEM"]="1";
                start.Environment["GIT_CONFIG_GLOBAL"]=noConfig;start.Environment["GIT_CONFIG_SYSTEM"]=noConfig;
                start.Environment["GIT_CONFIG_COUNT"]="0";start.Environment["GIT_OPTIONAL_LOCKS"]="0";
                start.Environment["GIT_TERMINAL_PROMPT"]="0";start.Environment["GIT_CEILING_DIRECTORIES"]=checkWorkspace;
                start.Environment["GCM_INTERACTIVE"]="Never";
                if(!proc.Start()) throw new IOException("Installed Git start refused.");
                try {
                    proc.StandardInput.Close();
                    var stdout=ReadBounded(proc.StandardOutput.BaseStream,8192,deadline.Token);
                    var stderr=ReadBounded(proc.StandardError.BaseStream,8192,deadline.Token);
                    var completed=proc.WaitForExitAsync(deadline.Token);
                    if(!Task.WaitAll(new Task[]{stdout,stderr,completed},ms)) throw new TimeoutException("Git check deadline.");
                    return new CheckResult{ExitCode=proc.ExitCode,StdoutBytes=stdout.GetAwaiter().GetResult(),StderrBytes=stderr.GetAwaiter().GetResult()};
                } finally {
                    deadline.Cancel();
                    if(!proc.HasExited) {
                        try {proc.Kill(true);} catch {}
                        if(!proc.WaitForExit(2000)) throw new TimeoutException("Git termination not confirmed.");
                    }
                }
            }
        }
    }
}
'@
    }
    return [Ggdp.Patch13.CheckOnlyGit]
}
function Invoke-Patch13GitCheck {
    param([object]$Git,[string]$CleanWork,[string]$CheckWorkspace,[string]$PatchPath,[ValidateRange(1,30)][int]$TimeoutSeconds)
    # No user/global/system Git config. Require an explicitly nonexistent
    # private configuration path, without creating it or following aliases.
    # Git must not discover any ancestor repository. The fresh signed clean
    # root is verified; also inspect exact ancestors through check workspace
    # for a .git name without following it or reading any unrelated bytes.
    Assert-Src05DirectoryChain -Directory ([IO.DirectoryInfo]::new($CleanWork))
    $current=[IO.DirectoryInfo]::new($CleanWork)
    $reached=$false
    while ($null -ne $current) {
        $entryCount=0
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($current.FullName)) {
            $entryCount++;if ($entryCount -gt 4096) { throw 'Git ancestor entry bound exceeded.' }
            if ([string]::Equals([IO.Path]::GetFileName($entry),'.git',[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected repository marker in clean check ancestor.' }
        }
        if (Test-Patch11ExactString -Actual $current.FullName -Expected $CheckWorkspace) { $reached=$true;break }
        $current=$current.Parent
    }
    if (-not $reached) { throw 'Clean check root outside dedicated workspace.' }
    $configName='.ggdp-patch13-no-gitconfig'
    $count=0
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($CheckWorkspace)) {
        $count++;if ($count -gt 4096) { throw 'Check workspace entry bound exceeded.' }
        if ([string]::Equals([IO.Path]::GetFileName($entry),$configName,[StringComparison]::OrdinalIgnoreCase)) { throw 'Private absent Git config path is occupied.' }
    }
    $noConfig=[IO.Path]::Combine($CheckWorkspace,$configName)
    if (-not (Test-PathWithinWorkspace -Path $noConfig -WorkspaceRoot $CheckWorkspace)) { throw 'Unsafe private Git config path.' }
    $temp=Resolve-Patch02ExactChild -Parent $CheckWorkspace -Name 'reports' -Directory $true
    $native=Get-Patch13GitProcessType
    return $native::Check($Git.Path,$Git.Root,$CleanWork,$CheckWorkspace,$PatchPath,$noConfig,$temp,$TimeoutSeconds*1000)
}
function Get-Patch13FreshScope {
    param([string]$Workspace,[string]$Lab,[object[]]$ProtectedRoots,[object]$Copy,[string[]]$ContentPaths,[Diagnostics.Stopwatch]$Timer,[int]$TotalTimeoutSeconds,[int]$HelperTimeoutSeconds,[int]$Reserve)
    $budget=Get-Patch08Budget -Timer $Timer -Total $TotalTimeoutSeconds -Max $HelperTimeoutSeconds -Min 10 -Reserve $Reserve -Divisor 1
    $scope=Test-OriginalSourceUnchanged -WorkspaceRoot $Workspace -ProfileName core -LabRoot $Lab -ProtectedRoots $ProtectedRoots -CopyEvidence $Copy -IncludeRelativeChanges -VerificationTimeoutSeconds 10 -HelperTimeoutSeconds $budget
    Assert-Patch08Scope -Comparison $scope -ExpectedContentPaths $ContentPaths
    if (-not (Test-Patch11ExactString -Actual $scope.Profile -Expected 'core') -or
        -not (Test-Patch11ExactString -Actual $scope.Version -Expected $Copy.Version) -or
        -not (Test-Patch11ExactString -Actual $scope.Commit -Expected $Copy.Commit) -or
        -not (Test-Patch11ExactString -Actual $scope.AuthenticatedDigest -Expected $Copy.AuthenticatedDigest) -or
        -not (Test-Patch11ExactString -Actual $scope.ReferenceContentHash -Expected $Copy.ReferenceContentHash) -or
        -not (Test-Patch11ExactString -Actual $scope.SourceBeforeContentHash -Expected $Copy.SourceBeforeContentHash) -or
        -not (Test-Patch11ExactString -Actual $scope.SourceAfterContentHash -Expected $Copy.SourceBeforeContentHash) -or
        -not (Test-Patch11ExactString -Actual $scope.SourceBeforeMetadataHash -Expected $Copy.SourceBeforeMetadataHash) -or
        -not (Test-Patch11ExactString -Actual $scope.SourceAfterMetadataHash -Expected $Copy.SourceBeforeMetadataHash) -or
        $scope.WorkContentHash -cnotmatch '\A[0-9a-f]{64}\z' -or $scope.WorkMetadataHash -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Fresh signed source scope does not match exact source copy.' }
    return $scope
}
function Get-Patch13CleanRegistryPins {
    param([string]$Workspace,[object[]]$Plan)
    $rows=[Collections.Generic.List[object]]::new()
    foreach ($entry in $Plan) {
        $candidate=Get-Patch08RegistryTarget -WorkspaceRoot $Workspace -ProfileName 'core' -Kind $entry.Kind
        $observed=Read-Patch02ExactFile -Path $candidate -ExpectedSHA256 $entry.Stock.SHA256 -ExpectedBytes $entry.Stock.Bytes -TimeoutSeconds 5
        $upstream=Resolve-Patch02ExactChild -Parent $Workspace -Name 'upstream' -Directory $true
        $orig=Resolve-Patch02ExactChild -Parent $upstream -Name 'v1.76.1' -Directory $true
        $category=Resolve-Patch02ExactChild -Parent $orig -Name $entry.Kind -Directory $true
        $all=Resolve-Patch02ExactChild -Parent $category -Name 'all' -Directory $true
        $origPath=Resolve-Patch02ExactChild -Parent $all -Name 'all.go' -Directory $false
        $origObserved=Read-Patch02ExactFile -Path $origPath -ExpectedSHA256 $entry.Stock.SHA256 -ExpectedBytes $entry.Stock.Bytes -TimeoutSeconds 5
        $rows.Add([pscustomobject]@{RelativePath=$entry.RelativePath;OriginalSHA256=$origObserved.SHA256;CleanWorkSHA256=$observed.SHA256})
    }
    return ,($rows.ToArray())
}
function Export-ThinPatch {
    <#
    .SYNOPSIS
    Create one new exact patch artifact within the marked export workspace.
    Require immediately successful Core PATCH-12 and PATCH-11/10 receipts,
    and an independently authenticated pristine work copy in a separate
    marked workspace to check applicability without writing source.
    Refuse existing output; no patch apply, source modification, build,
    formatter rerun or user/machine installation. Caller owns both exclusive
    local labs without concurrent writers or path changes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][object]$Diff,
        [Parameter(Mandatory)][object]$Manifest,
        [Parameter(Mandatory)][object]$AllowedEvidence,
        [Parameter(Mandatory)][object]$CoreEvidence,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [Parameter(Mandatory)][object]$VerifiedCopy,
        [Parameter(Mandatory)][string]$CheckWorkspaceRoot,
        [Parameter(Mandatory)][object]$CheckCopyEvidence,
        [Parameter(Mandatory)][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(30,180)][int]$TimeoutSeconds=120,
        [ValidateRange(1,30)][int]$GitTimeoutSeconds=15,
        [ValidateRange(10,60)][int]$HelperTimeoutSeconds=35
    )
    $r=[ordered]@{Id='PATCH-13';Status='BLOCKED';Stage='input';Valid=$false;Profile=$null;Version=$null;SourceCommit=$null;AuthenticatedDigest=$null
        RelativePath=$null;PatchSHA256=$null;Bytes=0;ChangedPaths=@();RemovedLines=0;AddedLines=0;GitCheckExitCode=$null;GitCheckPassed=$false;GitCommand='git apply --check'
        SourceUnchanged=$false;CleanWorkUnchanged=$false;PatchedWorkUnchanged=$false;CleanContentHashBefore=$null;CleanContentHashAfter=$null;CleanMetadataHashBefore=$null;CleanMetadataHashAfter=$null;OriginalContentHash=$null;PatchedWorkContentHash=$null;GitSHA256=$null;NoApply=$true;NoBuild=$true;RuntimeVerified=$false;DoNotBuild=$true;Published=$false;Reason=$null}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $stage=$null;$ownedStage=$false;$patchDirectory=$null;$stageName=$null;$expectedSha=$null;$writtenBytes=0
    try {
        if (-not $IsWindows) { throw 'Windows private fixed-local lab required.' }
        $allowed=Test-AllowedChangedPaths -Diff $Diff -Manifest $Manifest
        Assert-Patch12AllowedReceipt -Allowed $AllowedEvidence -Fresh $allowed
        $plan=@(New-Patch10Plan -Manifest $Manifest)
        $ref=$plan[0].Generated
        if (-not (Test-Patch11ExactString -Actual $ref.Profile -Expected 'core') -or -not (Test-Patch11ExactString -Actual $ref.Version -Expected 'v1.76.1')) { throw 'Exact reviewed Core export only; Plus requires its own protected-source gate.' }
        Assert-Patch13CoreEvidence -Evidence $CoreEvidence -Allowed $allowed -Copy $VerifiedCopy -Plan $plan
        $r.Profile=$ref.Profile;$r.Version=$ref.Version;$r.SourceCommit=$ref.SourceCommit;$r.AuthenticatedDigest=$ref.AuthenticatedDigest
        $workspace=ConvertTo-Patch12ExactLocalRoot -Root $WorkspaceRoot
        $checkWorkspace=ConvertTo-Patch12ExactLocalRoot -Root $CheckWorkspaceRoot
        $lab=ConvertTo-Patch12ExactLocalRoot -Root $LabRoot
        foreach ($protectedRoot in $ProtectedRoots) {$null=ConvertTo-Patch12ExactLocalRoot -Root $protectedRoot}
        $firstBoundary=$workspace+[IO.Path]::DirectorySeparatorChar
        $secondBoundary=$checkWorkspace+[IO.Path]::DirectorySeparatorChar
        if ([string]::Equals($workspace,$checkWorkspace,[StringComparison]::OrdinalIgnoreCase) -or $checkWorkspace.StartsWith($firstBoundary,[StringComparison]::OrdinalIgnoreCase) -or
            $workspace.StartsWith($secondBoundary,[StringComparison]::OrdinalIgnoreCase)) { throw 'Export and check workspaces must be distinct nonoverlapping labs.' }
        $original=[IO.Path]::Combine($workspace,'upstream',$r.Version)
        $modified=[IO.Path]::Combine($workspace,'work',$r.Profile,$r.Version)
        $checkOriginal=[IO.Path]::Combine($checkWorkspace,'upstream',$r.Version)
        $checkWork=[IO.Path]::Combine($checkWorkspace,'work',$r.Profile,$r.Version)
        Assert-Patch12CopyIdentity -Copy $VerifiedCopy -Reference $ref -Original $original -Work $modified
        Assert-Patch12CopyIdentity -Copy $CheckCopyEvidence -Reference $ref -Original $checkOriginal -Work $checkWork
        $r.Stage='isolation'
        # Both workspaces are independently authorized private lab descendants
        # and disjoint (above). ENV10 protected data roots must remain outside
        # the enclosing lab, so do not mislabel the sibling private workspace.
        Assert-Patch13Isolation -Workspace $workspace -LabRoot $lab -ProtectedRoots $ProtectedRoots
        Assert-Patch13Isolation -Workspace $checkWorkspace -LabRoot $lab -ProtectedRoots $ProtectedRoots
        $lock=Get-Src12VerifiedLock -WorkspaceRoot $workspace
        $checkLock=Get-Src12VerifiedLock -WorkspaceRoot $checkWorkspace
        if ($lock['tag'] -cne $r.Version -or $lock['commit'] -cne $r.SourceCommit -or $lock['sha256'] -cne $r.AuthenticatedDigest -or
            (ConvertTo-Json -InputObject $lock -Depth 20 -Compress) -cne (ConvertTo-Json -InputObject $checkLock -Depth 20 -Compress)) { throw 'Export and clean check source locks differ.' }
        Assert-Src13CopyEvidence -Evidence $VerifiedCopy -Lock $lock -Source $original -Work $modified -ProfileName 'core'
        Assert-Src13CopyEvidence -Evidence $CheckCopyEvidence -Lock $checkLock -Source $checkOriginal -Work $checkWork -ProfileName 'core'

        $r.Stage='precheck'
        # Fail on occupied target before any invocation or reference-stage
        # verification; only approved exact patches directory may be created.
        $patchDirectory=Get-Patch13ExactPatchDirectory -Workspace $workspace -Create
        $targetName='v1.76.1-core.patch'
        $target=[IO.Path]::Combine($patchDirectory,$targetName)
        Assert-Patch13NewTarget -Directory $patchDirectory -Name $targetName
        $cleanBefore=Get-Patch13FreshScope -Workspace $checkWorkspace -Lab $lab -ProtectedRoots $ProtectedRoots -Copy $CheckCopyEvidence -ContentPaths @() -Timer $timer -TotalTimeoutSeconds $TimeoutSeconds -HelperTimeoutSeconds $HelperTimeoutSeconds -Reserve 20
        if (-not (Test-Patch11ExactString -Actual $cleanBefore.WorkContentHash -Expected $CheckCopyEvidence.DestinationContentHash) -or
            -not (Test-Patch11ExactString -Actual $cleanBefore.WorkMetadataHash -Expected $CheckCopyEvidence.DestinationMetadataHash)) { throw 'Git check tree is not pristine.' }
        $prePins=Get-Patch13CleanRegistryPins -Workspace $checkWorkspace -Plan $plan
        $git=Get-Patch13TrustedGit
        $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($Diff.UnifiedDiff)
        $expectedSha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
        if ($bytes.Length -lt 1 -or $bytes.Length -gt 65536 -or -not (Test-Patch11ExactString -Actual $expectedSha -Expected $allowed.DiffSha256)) { throw 'Export bytes differ from approved diff.' }
        $r.Stage='stage'
        if (-not (Test-Patch11ExactString -Actual (Get-Patch13ExactPatchDirectory -Workspace $workspace) -Expected $patchDirectory)) { throw 'Approved patch directory changed.' }
        Assert-Patch13NewTarget -Directory $patchDirectory -Name $targetName
        $stageName='.ggdp-patch13-'+[guid]::NewGuid().ToString('N')+'.partial'
        $stage=[IO.Path]::Combine($patchDirectory,$stageName)
        Assert-Patch13NewTarget -Directory $patchDirectory -Name $stageName
        if (-not (Test-PathWithinWorkspace -Path $stage -WorkspaceRoot $workspace) -or -not (Test-PathWithinWorkspace -Path $target -WorkspaceRoot $workspace)) { throw 'Artifact escaped approved workspace.' }
        $stream=[IO.File]::Open($stage,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $ownedStage=$true
        try { $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true);$writtenBytes=$bytes.Length }
        finally { $stream.Dispose() }
        $null=Read-Patch02ExactFile -Path $stage -ExpectedSHA256 $expectedSha -ExpectedBytes $writtenBytes -TimeoutSeconds 5

        $r.Stage='git-check'
        $budget=[int][Math]::Min($GitTimeoutSeconds,[Math]::Floor($TimeoutSeconds-$timer.Elapsed.TotalSeconds-20))
        if ($budget -lt 1) { throw 'Export deadline exceeded before Git check.' }
        $checked=Invoke-Patch13GitCheck -Git $git -CleanWork $checkWork -CheckWorkspace $checkWorkspace -PatchPath $stage -TimeoutSeconds $budget
        $r.GitCheckExitCode=$checked.ExitCode
        if ($checked.ExitCode -ne 0 -or $checked.StdoutBytes -ne 0 -or $checked.StderrBytes -ne 0) { throw 'Actual Git apply --check did not complete cleanly.' }
        $r.GitCheckPassed=$true
        $r.Stage='postcheck'
        $cleanAfter=Get-Patch13FreshScope -Workspace $checkWorkspace -Lab $lab -ProtectedRoots $ProtectedRoots -Copy $CheckCopyEvidence -ContentPaths @() -Timer $timer -TotalTimeoutSeconds $TimeoutSeconds -HelperTimeoutSeconds $HelperTimeoutSeconds -Reserve 10
        if (-not (Test-Patch11ExactString -Actual $cleanBefore.WorkContentHash -Expected $cleanAfter.WorkContentHash) -or
            -not (Test-Patch11ExactString -Actual $cleanBefore.WorkMetadataHash -Expected $cleanAfter.WorkMetadataHash)) { throw 'Git check changed pristine work scope.' }
        $patchedAfter=Get-Patch13FreshScope -Workspace $workspace -Lab $lab -ProtectedRoots $ProtectedRoots -Copy $VerifiedCopy -ContentPaths @('backend/all/all.go','cmd/all/all.go') -Timer $timer -TotalTimeoutSeconds $TimeoutSeconds -HelperTimeoutSeconds $HelperTimeoutSeconds -Reserve 5
        if (-not (Test-Patch11ExactString -Actual $patchedAfter.WorkContentHash -Expected $CoreEvidence.WorkContentHash) -or
            -not (Test-Patch11ExactString -Actual $patchedAfter.WorkMetadataHash -Expected $CoreEvidence.WorkMetadataHash)) { throw 'Patched work changed since fresh Core proof.' }
        $postPins=Get-Patch13CleanRegistryPins -Workspace $checkWorkspace -Plan $plan
        if ((ConvertTo-Json -InputObject $prePins -Compress -Depth 8) -cne (ConvertTo-Json -InputObject $postPins -Compress -Depth 8)) { throw 'Clean registry/source changed during Git check.' }
        $null=Read-Patch02ExactFile -Path $stage -ExpectedSHA256 $expectedSha -ExpectedBytes $writtenBytes -TimeoutSeconds 5
        $r.Stage='publish'
        if ($timer.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Export deadline exceeded.' }
        if (-not (Test-Patch11ExactString -Actual (Get-Patch13ExactPatchDirectory -Workspace $workspace) -Expected $patchDirectory)) { throw 'Patch directory changed.' }
        Assert-Patch13NewTarget -Directory $patchDirectory -Name $targetName
        [IO.File]::Move($stage,$target)
        $ownedStage=$false;$r.Published=$true
        $final=Read-Patch02ExactFile -Path $target -ExpectedSHA256 $expectedSha -ExpectedBytes $writtenBytes -TimeoutSeconds 5
        $r.RelativePath='patches/v1.76.1-core.patch';$r.PatchSHA256=$final.SHA256;$r.Bytes=$final.Bytes
        $r.ChangedPaths=[string[]]$allowed.ChangedPaths;$r.RemovedLines=$allowed.RemovedLines;$r.AddedLines=$allowed.AddedLines
        $r.CleanContentHashBefore=$cleanBefore.WorkContentHash;$r.CleanContentHashAfter=$cleanAfter.WorkContentHash;$r.CleanMetadataHashBefore=$cleanBefore.WorkMetadataHash;$r.CleanMetadataHashAfter=$cleanAfter.WorkMetadataHash
        $r.OriginalContentHash=$patchedAfter.SourceAfterContentHash;$r.PatchedWorkContentHash=$patchedAfter.WorkContentHash;$r.GitSHA256=$git.SHA256
        $r.SourceUnchanged=$true;$r.CleanWorkUnchanged=$true;$r.PatchedWorkUnchanged=$true
        $r.Valid=$true;$r.Status='PASS';$r.Stage='complete'
    } catch {
        $r.Reason='Thin patch export refused or incomplete; see Stage. Preserve unrelated files; do not build.'
    } finally {
        if ($ownedStage) {
            try {
                if ($writtenBytes -lt 1 -or -not (Test-Patch11ExactString -Actual (Get-Patch13ExactPatchDirectory -Workspace $workspace) -Expected $patchDirectory) -or
                    -not (Test-Patch11ExactString -Actual (Resolve-Patch02ExactChild -Parent $patchDirectory -Name $stageName -Directory $false) -Expected $stage)) { throw 'Unsafe stage cleanup scope.' }
                $null=Read-Patch02ExactFile -Path $stage -ExpectedSHA256 $expectedSha -ExpectedBytes $writtenBytes -TimeoutSeconds 5
                [IO.File]::Delete($stage)
            } catch {$r.Status='BLOCKED';$r.Valid=$false;$r.Reason='Owned temporary patch cleanup not safely confirmed; do not build.'}
        }
    }
    return [pscustomobject]$r
}
