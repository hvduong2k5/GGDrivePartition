#requires -Version 7.2
# Read-only Windows preflight, not an atomic reservation and not a WinFsp mount.
# https://rclone.org/commands/rclone_mount/
# https://learn.microsoft.com/windows/win32/api/shellapi/nf-shellapi-commandlinetoargvw
# MNT-12 must use a single atomic reservation before launching any mount and
# record its PID/start-time/identity in .ggdp-mount-lock.json; never remove
# an existing or stale lock automatically. Use rclone*.exe for managed builds.
function Get-Mnt09RemoteKey {
    param([object]$Remote)
    if ($Remote -isnot [string] -or $Remote -cnotmatch '\A([A-Za-z0-9_][A-Za-z0-9_. -]*):(.*)\z') {
        throw 'Expected a named remote.'
    }
    $name = $Matches[1]
    $path = $Matches[2]
    if ($name.Trim() -cne $name -or $path -match '[\\\p{Cc}]|(^|/)\.\.?(/|$)') { throw 'Ambiguous remote syntax.' }
    [pscustomobject]@{ Name=$name; Key=($name + ':' + (($path -split '/+' | Where-Object { $_ -ne '' }) -join '/')) }
}

function Get-Mnt09Argv {
    param([string]$CommandLine)
    if ([string]::IsNullOrWhiteSpace($CommandLine) -or $CommandLine.Length -gt 32767) { throw 'Unavailable process arguments.' }
    if (-not ('Ggdp.Mnt09Argv' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Ggdp {
    public static class Mnt09Argv {
        [DllImport("shell32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        static extern IntPtr CommandLineToArgvW(string commandLine, out int argc);
        [DllImport("kernel32.dll")]
        static extern IntPtr LocalFree(IntPtr memory);
        public static string[] Parse(string commandLine) {
            int argc;
            IntPtr argv = CommandLineToArgvW(commandLine, out argc);
            if (argv == IntPtr.Zero) throw new InvalidOperationException("Unable to parse process arguments.");
            try {
                if (argc < 1 || argc > 1024) throw new InvalidOperationException("Unexpected argument count.");
                string[] result = new string[argc];
                for (int i = 0; i < argc; i++)
                    result[i] = Marshal.PtrToStringUni(Marshal.ReadIntPtr(argv, i * IntPtr.Size));
                return result;
            } finally { LocalFree(argv); }
        }
    }
}
'@ -ErrorAction Stop
    }
    return ,([Ggdp.Mnt09Argv]::Parse($CommandLine))
}

function Get-Mnt09MountProcesses {
    param([int]$TimeoutSeconds)
    # Do not include raw command lines in diagnostics or evidence.
    Get-CimInstance -ClassName Win32_Process -Filter "Name LIKE 'rclone%.exe'" -Property ProcessId,Name,CommandLine -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop
}

function Get-Mnt09MountIdentity {
    param([string]$CommandLine)
    $argv = Get-Mnt09Argv $CommandLine
    if ($argv.Count -lt 4 -or $argv[1] -cnotin @('mount','cmount','mount2','nfsmount') -or
        -not (Test-DriveLetterFormat $argv[3])) { throw 'Unrecognized or ambiguous rclone invocation.' }
    $remote = Get-Mnt09RemoteKey $argv[2]
    $flagsWithValue = @('--config','--cache-dir','--vfs-cache-mode','--vfs-cache-max-size','--vfs-cache-min-free-space',
        '--buffer-size','--max-buffer-memory','--vfs-read-ahead','--transfers','--vfs-write-back',
        '--drive-chunk-size','--volname','--log-file','--log-level','--rc-addr','--rc-user','--rc-pass')
    $switches = @('--network-mode','--rc','--no-console','--use-json-log','--read-only')
    $flags = @{}
    for ($i=4; $i -lt $argv.Count; $i++) {
        $flag = $argv[$i]
        $value = $null
        $equals = $flag.IndexOf('=')
        if ($equals -ge 0) { $value=$flag.Substring($equals+1); $flag=$flag.Substring(0,$equals) }
        if ($flags.ContainsKey($flag)) { throw 'Duplicate or ambiguous process option.' }
        if ($flag -cin $flagsWithValue) {
            if ($null -eq $value) {
                if ($i+1 -ge $argv.Count) { throw 'Missing process option value.' }
                $i++
                $value = $argv[$i]
                if ($value.StartsWith('-')) { throw 'Ambiguous process option value.' }
            }
            if ([string]::IsNullOrEmpty($value)) { throw 'Missing process option value.' }
        } elseif ($flag -cin $switches) {
            if ($null -ne $value -and $value -cnotin @('true','false')) { throw 'Ambiguous switch value.' }
        } else { throw 'Unknown process option.' }
        $flags[$flag] = $value
    }
    foreach ($flag in @('--config','--cache-dir')) {
        if (-not $flags.ContainsKey($flag) -or -not (Test-Mnt04PathSyntax $flags[$flag])) { throw 'Missing or noncanonical process paths.' }
    }
    [pscustomobject]@{
        Remote=$remote
        Letter=$argv[3].ToUpperInvariant()
        Config=[IO.Path]::GetFullPath($flags['--config'])
        Cache=[IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($flags['--cache-dir']))
    }
}

function Test-Mnt09LockIdentity {
    param([object]$Lock, [object]$Remote, [string]$Config, [string]$Cache)
    if ($Lock -isnot [System.Collections.IDictionary]) { return 'LockAmbiguous' }
    foreach ($key in @('schemaVersion','pid','startedAtUtc','remote','config','cacheDir')) {
        if (@($Lock.Keys) -cnotcontains $key) { return 'LockAmbiguous' }
    }
    if (($Lock.schemaVersion -isnot [int] -and $Lock.schemaVersion -isnot [long]) -or $Lock.schemaVersion -ne 1 -or
        ($Lock.pid -isnot [int] -and $Lock.pid -isnot [long]) -or $Lock.pid -le 0 -or $Lock.pid -gt [int]::MaxValue -or
        -not (Test-Mnt04PathSyntax $Lock.config) -or -not (Test-Mnt04PathSyntax $Lock.cacheDir)) { return 'LockAmbiguous' }
    try {
        $identity = Get-Mnt09RemoteKey $Lock.remote
        if (-not $identity.Key.Equals($Remote.Key,[StringComparison]::OrdinalIgnoreCase) -or
            -not ([IO.Path]::GetFullPath($Lock.config)).Equals($Config,[StringComparison]::OrdinalIgnoreCase) -or
            -not ([IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Lock.cacheDir))).Equals($Cache,[StringComparison]::OrdinalIgnoreCase)) {
            return 'LockConflict'
        }
        $started = [DateTimeOffset]::MinValue
        if ($Lock.startedAtUtc -is [DateTimeOffset] -or $Lock.startedAtUtc -is [datetime]) { $started = [DateTimeOffset]$Lock.startedAtUtc }
        elseif ($Lock.startedAtUtc -isnot [string] -or -not [DateTimeOffset]::TryParse($Lock.startedAtUtc,
            [Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$started)) { return 'LockAmbiguous' }
        $proc = Get-Process -Id ([int]$Lock.pid) -ErrorAction SilentlyContinue
        if ($null -eq $proc) { return 'LockUnverified' }
        try {
            # A PID alone is not identity. Any discrepancy remains blocked.
            if ($proc.ProcessName -notlike 'rclone*' -or [Math]::Abs(($proc.StartTime.ToUniversalTime() - $started.UtcDateTime).TotalMilliseconds) -gt 1) {
                return 'LockAmbiguous'
            }
            return 'LockActive'
        } finally { $proc.Dispose() }
    } catch { return 'LockAmbiguous' }
}

function Test-ExistingMountProcess {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory, Position=0)][System.Collections.IDictionary]$Profile,
        [Parameter(Mandatory)][string]$WorkspaceRoot,
        [ValidateRange(1,15)][int]$TimeoutSeconds=5,
        [ref]$Status
    )
    if ($null -ne $Status) { $Status.Value='Invalid' }
    if (-not $IsWindows) { return $false }
    $cache=$null
    try {
        if (-not (Test-CacheDirectory -Path $Profile.cacheDir -Profile $Profile -WorkspaceRoot $WorkspaceRoot -TimeoutSeconds $TimeoutSeconds -CanonicalPath ([ref]$cache))) {
            if ($null -ne $Status) { $Status.Value='CacheBlocked' }; return $false
        }
        $config=[IO.Path]::GetFullPath($Profile.config)
        $remote=Get-Mnt09RemoteKey $Profile.remote
        $lock=Join-Path $cache '.ggdp-mount-lock.json'
        $lockExists=$true
        $attrs=0
        try { $attrs=[IO.File]::GetAttributes($lock) }
        catch [IO.FileNotFoundException] { $lockExists=$false }
        catch { if ($null -ne $Status) { $Status.Value='LockAmbiguous' }; return $false }
        if ($lockExists) {
            try {
                if (($attrs -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) -ne 0 -or
                    ([IO.FileInfo]::new($lock)).Length -gt 64KB) { throw 'Unsafe lock.' }
                $metadata=Read-JsonFile $lock
                $lockStatus=Test-Mnt09LockIdentity -Lock $metadata -Remote $remote -Config $config -Cache $cache
                if ($null -ne $Status) { $Status.Value=$lockStatus }; return $false
            } catch {
                if ($null -ne $Status) { $Status.Value='LockAmbiguous' }; return $false
            }
        }
        $processes=@(Get-Mnt09MountProcesses -TimeoutSeconds $TimeoutSeconds)
        if ($processes.Count -gt 8) { throw 'Unexpected process inventory size.' }
        foreach ($proc in $processes) {
            $other=Get-Mnt09MountIdentity -CommandLine $proc.CommandLine
            if ($other.Letter -ceq $Profile.letter -or (Test-Mnt04PathOverlap -First $other.Cache -Second $cache) -or
                ($other.Config.Equals($config,[StringComparison]::OrdinalIgnoreCase) -and $other.Remote.Name.Equals($remote.Name,[StringComparison]::OrdinalIgnoreCase))) {
                if ($null -ne $Status) { $Status.Value='Duplicate'; }; return $false
            }
            # An unfamiliar path may alias the requested cache through a mapping,
            # junction, or invalid path: reject rather than assuming independence.
            foreach ($otherPath in @($other.Config,$other.Cache)) {
                if (-not (Test-Mnt04LocalVolume -Letter $otherPath.Substring(0,2).ToUpperInvariant() -TimeoutSeconds $TimeoutSeconds)) { throw 'Ambiguous local volume.' }
            }
            if (-not (Test-Mnt04DirectoryChain -Path $other.Cache) -or -not (Test-Mnt04DirectoryChain -Path ([IO.Path]::GetDirectoryName($other.Config)))) { throw 'Ambiguous directory chain.' }
            $configAttrs=[IO.File]::GetAttributes($other.Config)
            if (($configAttrs -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) -ne 0) { throw 'Ambiguous config file.' }
        }
        if ($null -ne $Status) { $Status.Value='Clear' }
        return $true
    } catch {
        if ($null -ne $Status) { $Status.Value='Ambiguous' }
        return $false
    }
}
