#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/com/COM-13.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'Assertion failed' } }
function Get-Thrown([scriptblock]$Action) {
    try { $null = & $Action } catch { return $_.Exception }
    throw 'Expected a terminating error'
}
function Case([string]$Name,[scriptblock]$Body) {
    try { & $Body; Write-Output ("PASS: " + $Name) } catch { throw ("FAIL: " + $Name + ': ' + $_.Exception.Message) }
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-COM-13-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $work = [IO.Directory]::CreateDirectory((Join-Path $fixture 'work')).FullName
    $other = [IO.Directory]::CreateDirectory((Join-Path $fixture 'work-other')).FullName
    $sentinel = Join-Path $other 'marker'
    [IO.File]::WriteAllText($sentinel,'untouched')
    Case 'existing and new descendants accepted, root and sibling rejected' {
        $existing = Join-Path $work 'child.txt'
        [IO.File]::WriteAllText($existing,'fixture')
        Assert (Test-PathWithinWorkspace -Path $existing -WorkspaceRoot $work)
        Assert (Test-PathWithinWorkspace 'future/new.txt' $work)
        Assert (-not (Test-PathWithinWorkspace $other $work))
        Assert (-not (Test-PathWithinWorkspace $work $work))
        Assert (-not (Test-PathWithinWorkspace '../work-other/marker' $work))
        Assert (-not (Test-PathWithinWorkspace 'child.txt/new' $work))
    }
    Case 'reparse-point or symlink subtree rejected' {
        $link = Join-Path $work 'link'
        if ($IsWindows) { [void](New-Item -ItemType Junction -Path $link -Target $other -ErrorAction Stop) }
        else { [void][IO.Directory]::CreateSymbolicLink($link,$other) }
        try {
            Assert (-not (Test-PathWithinWorkspace $link $work))
            Assert (-not (Test-PathWithinWorkspace (Join-Path $link 'future') $work))
            Assert (-not (Test-PathWithinWorkspace (Join-Path $link 'future') $link))
            Assert ([IO.File]::ReadAllText($sentinel) -ceq 'untouched')
        } finally { [IO.Directory]::Delete($link,$false) }
    }
    Case 'invalid roots and Windows namespaces rejected' {
        Assert (-not (Test-PathWithinWorkspace $sentinel ([IO.Path]::GetPathRoot($work))))
        if ($IsWindows) {
            foreach ($bad in @('foo:stream','C:relative','NUL.txt','x. ','\\server\share\file','\\?\C:\file')) {
                Assert (-not (Test-PathWithinWorkspace $bad $work))
            }
        }
    }
} finally {
    [IO.Directory]::Delete($fixture,$true)
}
