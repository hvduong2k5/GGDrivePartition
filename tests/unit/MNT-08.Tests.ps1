#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not $IsWindows){throw 'MNT-08 actual Windows/NTFS ACL fixture required.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
. (Join-Path $repo 'scripts/mount.ps1')
if(-not (Get-Command Test-ConfigPermissions -CommandType Function -ErrorAction SilentlyContinue)){throw 'MNT-08 mount facade unavailable.'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{$current=$identity.User}finally{$identity.Dispose()}
$system=[Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$everyone=[Security.Principal.SecurityIdentifier]::new('S-1-1-0')
$authenticated=[Security.Principal.SecurityIdentifier]::new('S-1-5-11')
$builtinUsers=[Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
function Set-SyntheticDirectoryAcl {
    param([string]$Path,[switch]$BroadWrite,[switch]$InheritBroadRead)
    # Tests ONLY: owned fresh synthetic path, no production/user ACL change.
    $acl=[Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($current);$acl.SetAccessRuleProtection($true,$false)
    $inherit=[Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
    foreach($who in @($current,$system)){
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($who,[Security.AccessControl.FileSystemRights]::FullControl,$inherit,[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    if($BroadWrite){
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($authenticated,[Security.AccessControl.FileSystemRights]::Modify,[Security.AccessControl.InheritanceFlags]::None,[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    if($InheritBroadRead){
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($builtinUsers,[Security.AccessControl.FileSystemRights]::Read,[Security.AccessControl.InheritanceFlags]::ObjectInherit,[Security.AccessControl.PropagationFlags]::InheritOnly,[Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}
function Set-SyntheticFileAcl {
    param([string]$Path,[switch]$BroadRead,[switch]$DenyCurrentRead)
    $acl=[Security.AccessControl.FileSecurity]::new()
    $acl.SetOwner($current);$acl.SetAccessRuleProtection($true,$false)
    foreach($who in @($current,$system)){
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($who,[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    if($BroadRead){
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($everyone,[Security.AccessControl.FileSystemRights]::Read,[Security.AccessControl.AccessControlType]::Allow)
        $acl.AddAccessRule($rule)
    }
    if($DenyCurrentRead){
        $rule=[Security.AccessControl.FileSystemAccessRule]::new($current,[Security.AccessControl.FileSystemRights]::ReadData,[Security.AccessControl.AccessControlType]::Deny)
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}
# Policy-only synthetic descriptors for null/empty and untrusted owner.
$nullDacl=[Security.AccessControl.RawSecurityDescriptor]::new([Security.AccessControl.ControlFlags]::DiscretionaryAclPresent,$current,$current,$null,$null)
$dec=Get-Mnt08AclDecision -Descriptor $nullDacl -CurrentSid $current.Value -TokenSids @($current.Value) -Directory $false
if($dec.Allowed -or $dec.Status -cne 'NullDacl'){throw 'Synthetic null DACL was not refused.'}
$emptyDacl=[Security.AccessControl.RawSecurityDescriptor]::new([Security.AccessControl.ControlFlags]::DiscretionaryAclPresent,$current,$current,$null,[Security.AccessControl.RawAcl]::new(2,0))
$dec=Get-Mnt08AclDecision -Descriptor $emptyDacl -CurrentSid $current.Value -TokenSids @($current.Value) -Directory $false
if($dec.Allowed -or $dec.Status -cne 'AccountAccessDenied'){throw 'Synthetic empty DACL was not refused.'}
$untrusted=[Security.AccessControl.RawSecurityDescriptor]::new([Security.AccessControl.ControlFlags]::DiscretionaryAclPresent,$everyone,$current,$null,[Security.AccessControl.RawAcl]::new(2,0))
$dec=Get-Mnt08AclDecision -Descriptor $untrusted -CurrentSid $current.Value -TokenSids @($current.Value) -Directory $false
if($dec.Allowed -or $dec.Status -cne 'UntrustedOwner'){throw 'Synthetic untrusted owner was not refused.'}

$base=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('GGDP-MNT08-'+[guid]::NewGuid().ToString('N')))).FullName
$hardlink=$null
try{
    $lab=[IO.Directory]::CreateDirectory((Join-Path $base 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $base 'protected')).FullName
    $sentinel=Join-Path $protected 'synthetic.bin'
    [IO.File]::WriteAllText($sentinel,'synthetic protected unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $parent=Join-Path $workspace 'config'
    Set-SyntheticDirectoryAcl -Path $workspace
    Set-SyntheticDirectoryAcl -Path $parent
    $path=Join-Path $parent 'synthetic.conf'
    [IO.File]::WriteAllText($path,'synthetic no account or token')
    Set-SyntheticFileAcl -Path $path
    $profilePath=Join-Path $parent 'mount-profile.json'
    $cache=Join-Path $workspace 'cache'
    $profileData=[ordered]@{remote='fixture:synthetic';config=$path;letter='Z:';cacheDir=$cache;mode='fixed';vfsCacheMode='full'
        sizes=[ordered]@{cacheMaxBytes=5368709120L;bufferBytes=4194304;maxBufferMemoryBytes=33554432;readAheadBytes=33554432;minFreeBytes=1048576};transfers=2;writebackSeconds=5}
    Write-JsonFile -Path $profilePath -Data $profileData
    $mountProfile=Read-MountProfile -Path $profilePath
    $plan=Resolve-Auth01ExplicitPlan -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) -ConfigPath $mountProfile.config
    if(-not $plan.Exists -or $plan.ConfigPath -cne $path -or $plan.ConfigContentRead -or $plan.ConfigWritten){throw 'Accepted AUTH-01 explicit config plan mismatch.'}
    $initialHash=Get-Sha256 -Path $path
    $initialSddl=(Get-Acl -LiteralPath $path).Sddl
    $status=$null;$details=$null
    function Check-Fixture {
        param([string]$Candidate,[System.Collections.IDictionary]$Selected,[bool]$Expected,[string[]]$Statuses)
        $testStatus=$null;$testDetails=$null
        $ok=Test-ConfigPermissions -Path $Candidate -Profile $Selected -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected) -Status ([ref]$testStatus) -Details ([ref]$testDetails)
        if($ok -ne $Expected -or $testStatus -cnotin $Statuses -or $testDetails.Status -cne $testStatus -or
           $testDetails.ConfigContentRead -or $testDetails.ConfigContentHashed -or $testDetails.AclModified -or
           $testDetails.EncryptionStatus -cne 'UnknownNotInspected'){throw "Unexpected MNT-08 fixture status: $testStatus."}
        return $testDetails
    }
    $positive=Check-Fixture -Candidate $path -Selected $mountProfile -Expected $true -Statuses @('Allowed')
    if(-not $positive.ConfigAclChecked -or -not $positive.ParentAclChecked -or -not $positive.WorkspaceAclChecked -or
       $positive.BroadGrantCount -ne 0 -or -not $positive.FileInheritanceProtected -or (Get-Acl -LiteralPath $path).Sddl -cne $initialSddl){throw 'Actual limited config ACL was not verified unchanged.'}
    Set-SyntheticFileAcl -Path $path -BroadRead
    $broadSddl=(Get-Acl -LiteralPath $path).Sddl
    $broad=Check-Fixture -Candidate $path -Selected $mountProfile -Expected $false -Statuses @('BroadFileAccess')
    if($broad.BroadGrantCount -lt 1 -or (Get-Acl -LiteralPath $path).Sddl -cne $broadSddl){throw 'Broad file ACL not reported/preserved.'}
    Set-SyntheticFileAcl -Path $path -DenyCurrentRead
    $denied=Check-Fixture -Candidate $path -Selected $mountProfile -Expected $false -Statuses @('AccountAccessDenied')
    if(-not $denied.ConfigAclChecked){throw 'Actual current-account deny not observed.'}
    Set-SyntheticFileAcl -Path $path
    Set-SyntheticDirectoryAcl -Path $parent -BroadWrite
    $parentSddl=(Get-Acl -LiteralPath $parent).Sddl
    $parentBroad=Check-Fixture -Candidate $path -Selected $mountProfile -Expected $false -Statuses @('BroadParentWrite')
    if(-not $parentBroad.ParentAclChecked -or (Get-Acl -LiteralPath $parent).Sddl -cne $parentSddl){throw 'Broad directory replacement right not reported/preserved.'}
    Set-SyntheticDirectoryAcl -Path $parent -InheritBroadRead
    $inheritPath=Join-Path $parent 'inherited.conf'
    [IO.File]::WriteAllText($inheritPath,'synthetic inherited ACL')
    $inheritAcl=Get-Acl -LiteralPath $inheritPath
    $inheritAcl.SetOwner($current)
    Set-Acl -LiteralPath $inheritPath -AclObject $inheritAcl
    $mountProfile.config=$inheritPath
    $inherited=Check-Fixture -Candidate $inheritPath -Selected $mountProfile -Expected $false -Statuses @('BroadFileAccess')
    if($inherited.InheritedBroadGrantCount -lt 1){throw 'Inherited broad config grant was not observed.'}
    Set-SyntheticDirectoryAcl -Path $parent
    $mountProfile.config=$path
    Set-SyntheticDirectoryAcl -Path $workspace -BroadWrite
    $rootBroad=Check-Fixture -Candidate $path -Selected $mountProfile -Expected $false -Statuses @('BroadParentWrite')
    if(-not $rootBroad.WorkspaceAclChecked){throw 'Broad workspace replacement right not observed.'}
    Set-SyntheticDirectoryAcl -Path $workspace
    $cacheOld=$mountProfile.cacheDir
    $mountProfile.cacheDir=$parent
    $null=Check-Fixture -Candidate $path -Selected $mountProfile -Expected $false -Statuses @('Overlap')
    $mountProfile.cacheDir=$cacheOld
    $mountProfile.config=Join-Path $parent 'missing.conf'
    $null=Check-Fixture -Candidate $mountProfile.config -Selected $mountProfile -Expected $false -Statuses @('NotFound','UnsafePath')
    $mountProfile.config=Join-Path $parent 'SYNTHETIC.CONF'
    $null=Check-Fixture -Candidate $mountProfile.config -Selected $mountProfile -Expected $false -Statuses @('UnsafePath')
    $mountProfile.config=$sentinel
    $null=Check-Fixture -Candidate $sentinel -Selected $mountProfile -Expected $false -Statuses @('UnsafePath')
    $hardlink=Join-Path $parent 'linked.conf'
    $null=New-Item -ItemType HardLink -Path $hardlink -Target $sentinel -ErrorAction Stop
    $mountProfile.config=$hardlink
    $linked=Check-Fixture -Candidate $hardlink -Selected $mountProfile -Expected $false -Statuses @('UnsafePath','Blocked')
    if($linked.ConfigAclChecked){throw 'Hardlinked external ACL was read.'}
    [IO.File]::Delete($hardlink);$hardlink=$null
    $mountProfile.config=$path
    $again=Check-Fixture -Candidate $path -Selected $mountProfile -Expected $true -Statuses @('Allowed')
    if((Get-Sha256 -Path $path) -cne $initialHash -or (Get-Acl -LiteralPath $path).Sddl -cne $initialSddl -or
       [IO.File]::ReadAllText($sentinel) -cne 'synthetic protected unchanged'){throw 'Synthetic original/protected fixture changed.'}
    Write-Output ('ACTUAL MNT-08 PASS: '+(ConvertTo-Json -InputObject ([ordered]@{
        OwnerOnlySystemAllowed=$positive.ConfigAclChecked;ParentAndWorkspaceChecked=$positive.ParentAclChecked -and $positive.WorkspaceAclChecked;BroadExplicitDenied=$broad.BroadGrantCount -gt 0
        BroadInheritedDenied=$inherited.InheritedBroadGrantCount -gt 0;CurrentReadDenyRefused=$true;BroadParentWriteRefused=$true;BroadWorkspaceWriteRefused=$true;HardlinkRefusedBeforeAcl=$true
        OutsideMissingCaseCacheOverlapRefused=$true;FixtureAclAndBytesPreservedByChecker=$true;EncryptionStatus='UnknownNotInspected'
        RealConfigRead=$false;RealAclModified=$false;NoExecutableRun=$true;NoRemote=$true
    }) -Compress))
}finally{
    if($null -ne $hardlink -and [IO.File]::Exists($hardlink)){[IO.File]::Delete($hardlink)}
    [IO.Directory]::Delete($base,$true)
}
Write-Output 'PASS MNT-08: actual Windows private synthetic ACL and no secret reads/ACL changes.'
