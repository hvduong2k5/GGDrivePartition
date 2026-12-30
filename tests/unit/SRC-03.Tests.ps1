#requires -Version 7.0
[CmdletBinding()] param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path $PSScriptRoot '../..'
$facade=Join-Path $root 'scripts/fetch.ps1'
if (Test-Path -LiteralPath $facade -PathType Leaf) { . $facade }
else { foreach ($id in @('SRC-01','SRC-02','SRC-03')) { . (Join-Path $root "scripts/components/src/$id.ps1") } }
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Terminating([scriptblock]$Action,[string]$Label) {
    $threw=$false
    try { $null=& $Action } catch { $threw=$true }
    Assert-Case $threw $Label
}
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('n'))))
try {
    $report=Join-Path $fixture.FullName 'upstream-commit.json'
    $selectionPath=Join-Path $fixture.FullName 'selected-release.json'
    $tag='v1.76.1'
    if ($Live -or $env:GITHUB_HEAD_REF -ceq 'issue-47-src-03') {
        $metadata=@(Get-ReleaseMetadata -ReportPath (Join-Path $fixture.FullName 'releases.json'))
        $selected=Select-StableRelease $tag -Releases $metadata -ReportPath $selectionPath
        $actual=Get-UpstreamCommit $tag -SelectionPath $selectionPath -ReportPath $report
        Assert-Case ($actual.upstreamCommit -cmatch '^[0-9a-f]{40}$' -and $actual.tag_name -ceq $tag) 'live exact tag resolves to commit'
        Assert-Case ((ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($report))).upstreamCommit -ceq $actual.upstreamCommit) 'live report persisted'
        Write-Output ("SRC-03 LIVE PASS: tag={0}; commit={1}; refObject={2}; annotatedDepth={3}; officialRef={4}" -f $actual.tag_name,$actual.upstreamCommit,$actual.refObjectSha,$actual.annotatedTagChain.Count,$actual.refUrl)
    }

    $a='a'*40; $b='b'*40; $c='c'*40
    $selected=[pscustomobject]@{tag_name=$tag;draft=$false;prerelease=$false;html_url="https://github.com/rclone/rclone/releases/tag/$tag"}
    [IO.File]::WriteAllText($selectionPath,(ConvertTo-Json $selected))
    function Invoke-RcloneGitObject([string]$ObjectPath,[int]$TimeoutSec) {
        if ($script:mockMode -eq 'unavailable') { throw [IO.IOException]::new('Fixture network unavailable.') }
        if ($ObjectPath -ceq "ref/tags/$tag") {
            $script:refCalls++
            if ($script:mockMode -eq 'wrong-ref') { return [pscustomobject]@{ref='refs/heads/main';object=@{type='commit';sha=$c}} }
            if ($script:mockMode -eq 'retarget' -and $script:refCalls -gt 1) {
                return [pscustomobject]@{ref="refs/tags/$tag";object=@{type='commit';sha=$b}}
            }
            if ($script:mockMode -in @('annotated','cycle','depth','wrong-tag-object','tag-tree')) {
                return [pscustomobject]@{ref="refs/tags/$tag";object=@{type='tag';sha=$a}}
            }
            return [pscustomobject]@{ref="refs/tags/$tag";object=@{type='commit';sha=$c}}
        }
        if ($ObjectPath -ceq "tags/$a") {
            if ($script:mockMode -eq 'cycle') { return [pscustomobject]@{sha=$a;object=@{type='tag';sha=$a}} }
            if ($script:mockMode -eq 'wrong-tag-object') { return [pscustomobject]@{sha=$c;object=@{type='commit';sha=$c}} }
            if ($script:mockMode -eq 'tag-tree') { return [pscustomobject]@{sha=$a;object=@{type='tree';sha=$c}} }
            return [pscustomobject]@{sha=$a;object=@{type='tag';sha=$b}}
        }
        if ($ObjectPath -ceq "tags/$b") { return [pscustomobject]@{sha=$b;object=@{type='commit';sha=$c}} }
        if ($ObjectPath -ceq "commits/$c") {
            if ($script:mockMode -eq 'wrong-commit') { return [pscustomobject]@{sha=$b} }
            return [pscustomobject]@{sha=$c}
        }
        throw "Unexpected fixture object request: $ObjectPath"
    }
    $script:mockMode='lightweight'; $script:refCalls=0
    $r=Get-UpstreamCommit $tag -SelectionPath $selectionPath -ReportPath $report
    Assert-Case ($r.upstreamCommit -ceq $c -and $r.annotatedTagChain.Count -eq 0) 'lightweight tag'
    $script:mockMode='annotated'; $script:refCalls=0
    $r=Get-UpstreamCommit $tag -SelectedRelease $selected -ReportPath $report
    Assert-Case ($r.upstreamCommit -ceq $c -and $r.refObjectSha -ceq $a -and $r.annotatedTagChain.Count -eq 2 -and $r.annotatedTagChain[1] -ceq $b) 'recursive tag peel'
    $saved=[IO.File]::ReadAllText($report)
    Assert-Case ((ConvertFrom-Json -InputObject $saved).upstreamCommit -ceq $c) 'peeled commit saved'
    foreach ($mode in @('unavailable','wrong-ref','retarget','cycle','wrong-tag-object','tag-tree','wrong-commit','depth')) {
        $script:mockMode=$mode; $script:refCalls=0
        $max=if ($mode -eq 'depth') {1} else {5}
        Assert-Terminating { Get-UpstreamCommit $tag -SelectedRelease $selected -ReportPath $report -MaxTagDepth $max } "reject $mode"
        Assert-Case ([IO.File]::ReadAllText($report) -ceq $saved) 'failed resolution preserves report'
    }
    $script:mockMode='lightweight'; $script:refCalls=0
    Assert-Terminating { Get-UpstreamCommit 'main' -SelectedRelease $selected -ReportPath $report } 'reject branch'
    Assert-Terminating { Get-UpstreamCommit 'v1.0.0' -SelectedRelease $selected -ReportPath $report } 'reject unselected tag'
    Assert-Case ($script:refCalls -eq 0) 'reject before API request'
} finally { $fixture.Delete($true) }
'SRC-03 PASS'
