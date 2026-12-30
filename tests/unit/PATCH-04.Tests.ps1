# Standalone test. Snapshot is unchanged rclone v1.76.1 cmd/all/all.go
# upstream blob d17601dfe153bf2a91ee97d2960f701d748e651a, MIT notice in fixtures/PATCH-04/COPYING.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'scripts/components/patch/PATCH-03.ps1')
. (Join-Path $root 'scripts/components/patch/PATCH-04.ps1')
$source = Join-Path $root 'tests/fixtures/PATCH-04/rclone-v1.76.1-cmd-all.go'
function Assert-Offsets($result, $file) {
    $bytes = [IO.File]::ReadAllBytes($file)
    $enc = [Text.UTF8Encoding]::new($false,$true)
    if ($result.SourceLength -ne $bytes.Length) { throw 'Wrong byte length.' }
    foreach ($s in @($result.Imports)) {
        if ($s.DeclStartOffset -lt 0 -or $s.DeclEndOffset -gt $bytes.Length -or
            $s.StartOffset -lt $s.DeclStartOffset -or $s.PathStartOffset -lt $s.StartOffset -or
            $s.PathEndOffset -gt $s.EndOffset -or $s.EndOffset -gt $s.DeclEndOffset -or
            $s.PathStartOffset -ge $s.PathEndOffset) { throw 'Invalid byte range.' }
        $literal = $enc.GetString($bytes, $s.PathStartOffset, $s.PathEndOffset-$s.PathStartOffset)
        if ($literal[0] -notin @([char]34,[char]96) -or $literal[-1] -ne $literal[0]) { throw 'Path range does not cover full literal.' }
    }
    foreach ($c in @($result.Comments)) {
        $raw = $enc.GetString($bytes,$c.StartOffset,$c.EndOffset-$c.StartOffset)
        if ($raw -cne $c.Text) { throw 'Comment range is not original bytes.' }
    }
}
$before = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
$r = Read-RegistryImports $source -Verbose
Assert-Offsets $r $source
if ($r.Package -cne (Read-GoPackageDeclaration $source) -or $r.ImportDeclCount -ne 1 -or
    $r.OtherDeclCount -ne 0 -or $r.Imports.Count -ne 78 -or @($r.Imports | Where-Object Alias -cne '_').Count -ne 0) {
    throw 'Unexpected pinned upstream registry structure.'
}
if (@($r.Imports | Where-Object Path -ceq 'github.com/rclone/rclone/cmd/cmount').Count -ne 1 -or
    @($r.Imports | Where-Object Path -ceq 'github.com/rclone/rclone/cmd/sync').Count -ne 1) {
    throw 'Known upstream imports missing.'
}
if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $before) { throw 'Source changed.' }
$fixture = Join-Path ([IO.Path]::GetTempPath()) ("GGDrivePartition-PATCH-04-" + [guid]::NewGuid().ToString('N') + '.go')
try {
    $code = @'
//go:build windows

// Comment: package ignored.
package all
/* café */
import (
    _ "example.org/one"
    dotAlias "example.org/two"
    . "example.org/three"
    "example.org/four"
)
import rawAlias {{BT}}example.org/five{{BT}}
func x() {}
'@
    [IO.File]::WriteAllText($fixture,($code.Replace('{{BT}}',[string][char]96) -replace '\r?\n',([string][char]13+[char]10)),[Text.UTF8Encoding]::new($false))
    $r = Read-RegistryImports $fixture -Verbose
    Assert-Offsets $r $fixture
    if (($r.Imports.Alias -join ',') -cne '_,dotAlias,.,,rawAlias' -or
        ($r.Imports.Path -join ',') -cne 'example.org/one,example.org/two,example.org/three,example.org/four,example.org/five' -or
        $r.ImportDeclCount -ne 2 -or $r.OtherDeclCount -ne 1 -or
        @($r.Comments | Where-Object { $_.Text.StartsWith('//go:build windows') }).Count -ne 1) {
        throw 'Wrong alias/path/decl/comment parse.'
    }
    [IO.File]::WriteAllText($fixture,'package all; import (')
    $failed = $false
    try { $null = Read-RegistryImports $fixture } catch { $failed = $true }
    if (-not $failed) { throw 'Malformed source was accepted.' }
} finally { if ([IO.File]::Exists($fixture)) { [IO.File]::Delete($fixture) } }
Write-Output 'PASS PATCH-04: pinned 78 upstream imports, source byte offsets, aliases, comments/build constraints, and malformed syntax'
