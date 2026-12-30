#requires -Version 7.0
[CmdletBinding()] param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot '../..'
$facade = Join-Path $root 'scripts/fetch.ps1'
if (Test-Path -LiteralPath $facade -PathType Leaf) { . $facade }
else { . (Join-Path $root 'scripts/components/src/SRC-01.ps1') }
function Assert-Case([bool]$Passed,[string]$Label) {
    if (-not $Passed) { throw "Case failed: $Label" }
}
function Assert-Terminating([scriptblock]$Action,[string]$Label) {
    $threw=$false
    try { $null=& $Action } catch { $threw=$true }
    Assert-Case $threw $Label
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('n'))))
try {
    $report = Join-Path $fixture.FullName 'reports/upstream/releases.json'
    if ($Live -or $env:GITHUB_HEAD_REF -ceq 'issue-45-src-01') {
        # Live read is exercised on this task's PR; downstream unit CI uses fixed fixtures.
        $real = @(Get-ReleaseMetadata -ReportPath $report)
        $stable = @($real | Where-Object { -not $_.draft -and -not $_.prerelease })[0]
        Assert-Case ($real.Count -gt 0 -and $null -ne $stable -and $stable.published_at) 'live official release metadata'
        Assert-Case ((Test-Path -LiteralPath $report -PathType Leaf) -and
            @(Get-Content -LiteralPath $report -Raw | ConvertFrom-Json).Count -eq $real.Count) 'live saved list'
        Write-Output ("SRC-01 LIVE PASS: count={0}; tag={1}; published={2}; url={3}" -f $real.Count,$stable.tag_name,$stable.published_at,$stable.html_url)
    }

    function Invoke-RcloneReleasePage([int]$Page,[int]$TimeoutSec) {
        if ($script:mockMode -eq 'error') { throw [IO.IOException]::new('Fixture API unavailable.') }
        if ($script:mockMode -eq 'invalid') { return ,@([pscustomobject]@{
            tag_name='v1.0'; prerelease=$false; draft=$false; assets=@()
            html_url='https://example.invalid/untrusted'; published_at='2025-01-02T00:00:00Z'
        }) }
        $makeRelease = {
            param([string]$Tag,[bool]$Prerelease)
            [pscustomobject]@{
                tag_name=$Tag; prerelease=$Prerelease; draft=$false; published_at='2025-01-02T00:00:00Z'
                html_url="https://github.com/rclone/rclone/releases/tag/$Tag"
                assets=@([pscustomobject]@{name='SHA256SUMS';browser_download_url="https://github.com/rclone/rclone/releases/download/$Tag/SHA256SUMS";size=123})
            }
        }
        if ($script:mockMode -eq 'page-full') {
            if ($Page -eq 1) { return ,@(1..100 | ForEach-Object { & $makeRelease "v1.0.$_" $false }) }
            return ,@((& $makeRelease 'v2.0.0' $false))
        }
        return ,@((& $makeRelease 'v1.2.3-beta' $true),(& $makeRelease 'v1.2.2' $false))
    }

    $script:mockMode='normal'
    $result = @(Get-ReleaseMetadata -ReportPath $report)
    Assert-Case ($result.Count -eq 2 -and $result[0].prerelease -and -not $result[1].prerelease) 'metadata retains prerelease flags'
    Assert-Case ($result[1].tag_name -ceq 'v1.2.2' -and $result[1].assets[0].size -eq 123) 'tag and asset evidence'
    $saved = [IO.File]::ReadAllText($report)
    Assert-Case (@($saved | ConvertFrom-Json).Count -eq 2) 'saved report list'
    $script:mockMode='error'
    Assert-Terminating { Get-ReleaseMetadata -ReportPath $report } 'read failure propagates'
    Assert-Case ([IO.File]::ReadAllText($report) -ceq $saved) 'read failure preserves last verified report'
    $script:mockMode='invalid'
    Assert-Terminating { Get-ReleaseMetadata -ReportPath $report } 'untrusted URL rejected'
    Assert-Case ([IO.File]::ReadAllText($report) -ceq $saved) 'invalid response preserves report'
    $script:mockMode='page-full'
    Assert-Terminating { Get-ReleaseMetadata -ReportPath $report -MaxPages 1 } 'bounded pagination fails closed'
    Assert-Case ([IO.File]::ReadAllText($report) -ceq $saved) 'incomplete listing preserves report'
    $all = @(Get-ReleaseMetadata -ReportPath $report -MaxPages 2)
    Assert-Case ($all.Count -eq 101 -and $all[-1].tag_name -ceq 'v2.0.0') 'complete multi-page list'
} finally {
    $fixture.Delete($true)
}
'SRC-01 PASS'
