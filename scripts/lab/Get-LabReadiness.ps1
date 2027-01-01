#requires -Version 5.1
# Read-only portable preparation, not an execution or acceptance gate.
# Run only in a separately nominated Windows test guest; no path or payload arguments.
[CmdletBinding(PositionalBinding=$false)]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$WarningPreference='SilentlyContinue'
$r=[ordered]@{
    schemaVersion=1; probe='GGDP-PORTABLE-LAB-READINESS'; observation='NotStarted'
    actualAcceptance='BLOCKED'; canExecuteArtifact=$false; hostIsolationVerified=$false
    artifactVerified=$false; oauthVerified=$false; driveVerified=$false
    windowsWorkstation='Unknown'; x64='Unknown'; hypervisorPresent='Unknown'
    networkMappedDriveCount=$null; ipEnabledAdapterCount=$null
    defenderStatus='Unknown'; defenderService='Unknown'; antivirus='Unknown'
    realtime='Unknown'; behaviorMonitoring='Unknown'; ioav='Unknown'; activeMode='Unknown'
    signatureFreshness='Unknown'; preferenceStatus='Unknown'
    realtimeDisableFlag='Unknown'; behaviorDisableFlag='Unknown'; ioavDisableFlag='Unknown'
    pathExclusionCount=$null; processExclusionCount=$null; extensionExclusionCount=$null
    limitations=@('GuestMetadataCannotVerifyControlPlane','ProtectionStatusNotScanResult','NoArtifactOrAccountRead','IndependentReviewRequired')
}
function ConvertTo-State([object]$Value){
    if($Value -isnot [bool]){return 'Unknown'}
    if($Value){return 'True'};return 'False'
}
function Get-CountOnly([object]$Value){
    if($null -eq $Value){return [int]0}
    if($Value -isnot [string[]]){return $null}
    if($Value.Count -gt 4096){return $null}
    return [int]$Value.Count
}
function Read-LocalCim([string]$Namespace,[string]$Class,[string[]]$Property,[string]$Filter=''){
    # Only internal constant calls; no user-supplied namespace, path, session or computer.
    $p=@{Namespace=$Namespace;ClassName=$Class;Property=$Property;OperationTimeoutSec=8;ErrorAction='Stop'}
    if($Filter){$p.Filter=$Filter}
    @(CimCmdlets\Get-CimInstance @p)
}
function PropertyValue([object]$o,[string]$name){
    $p=$o.CimInstanceProperties[$name]
    if($null -eq $p){return $null}
    Write-Output -NoEnumerate $p.Value
}
function Emit-Result {
    [pscustomobject]$r | ConvertTo-Json -Compress -Depth 4
}
# Ordinary hosted tests must never use this as a private-guest probe.
if($env:GITHUB_ACTIONS -eq 'true' -or $env:TF_BUILD -eq 'True' -or $env:CI -eq 'true'){
    $r.observation='HostedOrCiRefused'
    Emit-Result
    return
}
if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT){
    $r.observation='UnsupportedPlatform';Emit-Result;return
}
$r.observation='ReadAttemptedLocalMetadataOnly'
try {
    $os=@(Read-LocalCim 'root/cimv2' Win32_OperatingSystem @('ProductType'))
    if($os.Count -eq 1){$v=PropertyValue $os[0] 'ProductType';if($null -ne $v){$r.windowsWorkstation=ConvertTo-State ([uint32]$v -eq 1)}}
} catch {}
try {
    $cpu=@(Read-LocalCim 'root/cimv2' Win32_Processor @('Architecture'))
    if($cpu.Count -gt 0 -and $cpu.Count -le 64){
        $known=$true;$onlyX64=$true
        foreach($c in $cpu){$a=PropertyValue $c 'Architecture';if($null -eq $a){$known=$false;break};if([uint16]$a -ne 9){$onlyX64=$false}}
        if($known){$r.x64=ConvertTo-State ($onlyX64 -and [Environment]::Is64BitOperatingSystem)}
    }
} catch {}
try {
    $pc=@(Read-LocalCim 'root/cimv2' Win32_ComputerSystem @('HypervisorPresent'))
    if($pc.Count -eq 1){$r.hypervisorPresent=ConvertTo-State (PropertyValue $pc[0] 'HypervisorPresent')}
} catch {}
try {
    $net=@(Read-LocalCim 'root/cimv2' Win32_LogicalDisk @('DriveType') 'DriveType=4')
    if($net.Count -le 128){$r.networkMappedDriveCount=[int]$net.Count}
} catch {}
try {
    $adapters=@(Read-LocalCim 'root/cimv2' Win32_NetworkAdapterConfiguration @('IPEnabled') 'IPEnabled=True')
    if($adapters.Count -le 128){$r.ipEnabledAdapterCount=[int]$adapters.Count}
} catch {}
# A missing/inactive Defender does not prove that another antivirus is or is not active.
# The named fields reflect Defender only; no user product or exclusion values emitted.
try {
    $status=@(Read-LocalCim 'root/Microsoft/Windows/Defender' MSFT_MpComputerStatus @('AMServiceEnabled','AntivirusEnabled','RealTimeProtectionEnabled','BehaviorMonitorEnabled','IoavProtectionEnabled','AMRunningMode','AntivirusSignatureLastUpdated'))
    if($status.Count -eq 1){
        $m=$status[0];$r.defenderStatus='Observed'
        $r.defenderService=ConvertTo-State (PropertyValue $m 'AMServiceEnabled')
        $r.antivirus=ConvertTo-State (PropertyValue $m 'AntivirusEnabled')
        $r.realtime=ConvertTo-State (PropertyValue $m 'RealTimeProtectionEnabled')
        $r.behaviorMonitoring=ConvertTo-State (PropertyValue $m 'BehaviorMonitorEnabled')
        $r.ioav=ConvertTo-State (PropertyValue $m 'IoavProtectionEnabled')
        $mode=PropertyValue $m 'AMRunningMode'
        if($mode -is [string] -and $mode -ceq 'Normal'){$r.activeMode='Normal'}
        elseif($mode -is [string] -and $mode.Length -gt 0){$r.activeMode='NotNormal'}
        $last=PropertyValue $m 'AntivirusSignatureLastUpdated'
        if($last -is [datetime]){
            $age=([datetime]::UtcNow-$last.ToUniversalTime()).TotalHours
            if($age -ge 0 -and $age -le 24){$r.signatureFreshness='Within24Hours'}
            elseif($age -gt 24){$r.signatureFreshness='OlderThan24Hours'}
        }
    }
} catch {}
try {
    $prefs=@(Read-LocalCim 'root/Microsoft/Windows/Defender' MSFT_MpPreference @('DisableRealtimeMonitoring','DisableBehaviorMonitoring','DisableIOAVProtection','ExclusionPath','ExclusionProcess','ExclusionExtension'))
    if($prefs.Count -eq 1){
        $p=$prefs[0];$r.preferenceStatus='Observed'
        $r.realtimeDisableFlag=ConvertTo-State (PropertyValue $p 'DisableRealtimeMonitoring')
        $r.behaviorDisableFlag=ConvertTo-State (PropertyValue $p 'DisableBehaviorMonitoring')
        $r.ioavDisableFlag=ConvertTo-State (PropertyValue $p 'DisableIOAVProtection')
        # Distinguish missing property (unknown) from present null array (empty).
        foreach($pair in @(@('ExclusionPath','pathExclusionCount'),@('ExclusionProcess','processExclusionCount'),@('ExclusionExtension','extensionExclusionCount'))){
            $member=$p.CimInstanceProperties[$pair[0]]
            if($null -ne $member){$r[$pair[1]]=Get-CountOnly $member.Value}
        }
    }
} catch {}
# No status here is sufficient to authorize an artifact. External isolation, actual active
# protection and scan, artifact provenance and separate runtime approval all remain required.
Emit-Result
