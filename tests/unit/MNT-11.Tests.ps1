#requires -Version 7.2
[CmdletBinding()] param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if (-not $IsWindows) { throw 'MNT-11 requires Windows for actual cache-path preflight.' }
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/mount.ps1')
foreach ($command in @('Read-MountProfile','Test-DriveLetterFormat','Test-CacheDirectory','Test-BufferCompatibility','New-MountArguments')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) { throw "Mount facade missing $command." }
}
function Assert-Case([bool]$Passed,[string]$Label) {
    if (-not $Passed) { throw "Case failed: $Label" }
}
function Assert-Rejected([scriptblock]$Action,[string]$Label) {
    $threw=$false
    try { $null=& $Action } catch {$threw=$true}
    Assert-Case $threw $Label
}
function Get-ArgValue([string[]]$Argv,[string]$Flag) {
    $index=[Array]::IndexOf($Argv,$Flag)
    if ($index -lt 0 -or $index -ge $Argv.Length-1) { throw "Missing argument $Flag." }
    return $Argv[$index+1]
}
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('mnt11-'+[Guid]::NewGuid().ToString('N')))).FullName
try {
    $workspace=[IO.Directory]::CreateDirectory((Join-Path $fixture 'approved workspace')).FullName
    $cache=[IO.Directory]::CreateDirectory((Join-Path $workspace 'cache with spaces')).FullName
    $configDir=[IO.Directory]::CreateDirectory((Join-Path $fixture 'config')).FullName
    $config=Join-Path $configDir 'fixture config.conf'
    [IO.File]::WriteAllText($config,'synthetic fixture only, no credentials')
    $marker=Join-Path $cache 'keep.bin'
    [IO.File]::WriteAllText($marker,'do not modify')
    $profilePath=Join-Path $fixture 'profile.json'
    $example=Get-Content -LiteralPath (Join-Path $repo 'config/mount-profile.example.json') -Raw | ConvertFrom-Json -AsHashtable
    $example.remote='fixture drive:lab folder/ảnh'
    $example.letter=if ($cache.StartsWith('X:',[StringComparison]::OrdinalIgnoreCase)) {'z:'} else {'x:'}
    $example.cacheDir=$cache; $example.config=$config
    [IO.File]::WriteAllText($profilePath,(ConvertTo-Json -InputObject $example -Depth 6))
    function Get-Profile { Read-MountProfile $profilePath }

    $p=Get-Profile
    $argv=New-MountArguments $p -WorkspaceRoot $workspace
    Assert-Case ($argv -is [string[]] -and $argv.Count -eq 25) 'flat typed argument vector'
    Assert-Case ($argv[0] -ceq 'mount' -and $argv[1] -ceq $p.remote -and $argv[2] -ceq $p.letter) 'exact mount positional arguments'
    Assert-Case ((Get-ArgValue $argv '--config') -ceq $config -and (Get-ArgValue $argv '--cache-dir') -ceq $cache) 'paths with spaces preserved as single tokens'
    $expected=@{'--vfs-cache-mode'='full';'--vfs-cache-max-size'='5G';'--vfs-cache-min-free-space'='1G';'--buffer-size'='4M';'--max-buffer-memory'='32M';'--vfs-read-ahead'='32M';'--transfers'='2';'--vfs-write-back'='5s'}
    foreach ($flag in $expected.Keys) { Assert-Case ((Get-ArgValue $argv $flag) -ceq $expected[$flag]) "default $flag" }
    Assert-Case ($argv -ccontains '--network-mode=false' -and $argv -ccontains '--rc=false' -and $argv -cnotcontains '--rc') 'fixed and RC disabled explicitly'
    $p.mode='network'; $p.sizes.bufferBytes=[long]12345; $p.writebackSeconds=8
    $network=New-MountArguments $p -WorkspaceRoot $workspace
    Assert-Case ($network -ccontains '--network-mode=true' -and (Get-ArgValue $network '--buffer-size') -ceq '12345B' -and (Get-ArgValue $network '--vfs-write-back') -ceq '8s') 'network mode and exact unaligned byte count'
    Assert-Case ((Convert-Mnt11SizeSuffix 0) -ceq '0B' -and (Convert-Mnt11SizeSuffix 1024) -ceq '1K') 'exact zero and KiB rendering'

    foreach ($bad in @('--rc=evil:foo',':drive:foo','a:folder','fixture:../escape','fixture:/absolute','fixture:foo;bad','fixture:foo$(bad)','fixture:foo" --rc','fixture:foo\bar')) {
        $p=Get-Profile; $p.remote=$bad
        Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'reject invalid/ambiguous remote'
    }
    foreach ($bad in @('Z:\','ZZ:','Z:;command')) {
        $p=Get-Profile; $p.letter=$bad
        Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'reject invalid mount target'
    }
    foreach ($bad in @('relative.conf','\\server\share\fixture.conf',"$($config);evil",("$($config)" + [char]10 + '--rc'),"$configDir\")) {
        $p=Get-Profile; $p.config=$bad
        Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'reject malformed or injection config path'
    }
    $p=Get-Profile; $p.cacheDir=Join-Path $configDir 'escape-cache'
    Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'cache outside approved workspace'
    $p=Get-Profile; $p.config=Join-Path $cache 'overlap.conf'
    Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'config/cache overlap'
    $p=Get-Profile; $p.sizes.maxBufferMemoryBytes=[long]4MB
    Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'incompatible memory cap'
    $p=Get-Profile; $p.sizes.cacheMaxBytes=[long]-1
    Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'negative cache bytes'
    $p=Get-Profile; $p.sizes.cacheMaxBytes=[long]::MaxValue
    Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'precision overflow'
    $p=Get-Profile; $p.writebackSeconds='5s --rc'
    Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'writeback injection'
    $p=Get-Profile; $p['extraArgs']=@('--rc','--rc-no-auth')
    Assert-Rejected { New-MountArguments $p -WorkspaceRoot $workspace } 'unknown arbitrary flags rejected'
    Assert-Case ([IO.File]::ReadAllText($marker) -ceq 'do not modify' -and [IO.Directory]::GetFileSystemEntries($cache).Length -eq 1 -and
        [IO.File]::ReadAllText($config) -ceq 'synthetic fixture only, no credentials') 'cache/config unchanged, no actual mount'
} finally { [IO.Directory]::Delete($fixture,$true) }
Write-Output 'MNT-11 ARGV PASS: Windows local fixture; exact defaults, literal paths, explicit network/RC policy, unsafe profiles rejected; no mount or remote access.'
