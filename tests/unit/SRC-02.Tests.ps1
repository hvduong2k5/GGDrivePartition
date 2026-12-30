#requires -Version 7.0
[CmdletBinding()] param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot '../..'
$facade = Join-Path $root 'scripts/fetch.ps1'
if (Test-Path -LiteralPath $facade -PathType Leaf) { . $facade }
else { . (Join-Path $root 'scripts/components/src/SRC-01.ps1'); . (Join-Path $root 'scripts/components/src/SRC-02.ps1') }
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Terminating([scriptblock]$Action,[string]$Label) {
    $threw=$false
    try { $null=& $Action } catch { $threw=$true }
    Assert-Case $threw $Label
}
function New-FixtureRelease([string]$Tag,[bool]$Pre,[bool]$Draft) {
    [pscustomobject]@{
        tag_name=$Tag; prerelease=$Pre; draft=$Draft
        published_at='2025-01-02T00:00:00Z'; html_url="https://github.com/rclone/rclone/releases/tag/$Tag"
        assets=@([pscustomobject]@{name='SHA256SUMS';browser_download_url="https://github.com/rclone/rclone/releases/download/$Tag/SHA256SUMS";size=123})
    }
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('n'))))
try {
    $report = Join-Path $fixture.FullName 'selected-release.json'
    $snapshot = Join-Path $fixture.FullName 'releases.json'
    $all = @(
        (New-FixtureRelease 'v1.3.0-beta' $true $false)
        (New-FixtureRelease 'v1.2.1' $false $false)
        (New-FixtureRelease 'v1.2.2' $true $false)
        (New-FixtureRelease 'v1.2.3' $false $true)
        (New-FixtureRelease 'v1.1.0' $false $false)
    )
    [IO.File]::WriteAllText($snapshot,(ConvertTo-Json -InputObject $all -Depth 10))
    $selected = @(Select-StableRelease '1.2.1' -MetadataPath $snapshot -ReportPath $report)
    Assert-Case ($selected.Count -eq 1 -and $selected[0].tag_name -ceq 'v1.2.1' -and -not $selected[0].prerelease -and -not $selected[0].draft) 'exact stable selection from SRC-01 snapshot'
    $saved = [IO.File]::ReadAllText($report)
    Assert-Case ((ConvertFrom-Json -InputObject $saved).tag_name -ceq 'v1.2.1') 'selected tag persisted'
    Assert-Case ($selected[0].assets[0].name -ceq 'SHA256SUMS') 'asset metadata retained'
    foreach ($tag in @('v1.3.0-beta','v1.2.2','v1.2.3','v9.9.9','latest','V1.2.1')) {
        Assert-Terminating { Select-StableRelease $tag -Releases $all -ReportPath $report } "reject $tag"
        Assert-Case ([IO.File]::ReadAllText($report) -ceq $saved) 'rejected selection preserves report'
    }
    Assert-Terminating { Select-StableRelease 'v1.2.1' -Releases @($all[1],$all[1]) -ReportPath $report } 'duplicate tag'
    $falseFlags = New-FixtureRelease 'v2.0.0' $false $false
    $falseFlags.prerelease = 'false'
    Assert-Terminating { Select-StableRelease 'v2.0.0' -Releases @($falseFlags) -ReportPath $report } 'reject non-Boolean flags'
    $fake = New-FixtureRelease 'v2.0.0' $false $false
    $fake.html_url = 'https://example.invalid/release'
    Assert-Terminating { Select-StableRelease 'v2.0.0' -Releases @($fake) -ReportPath $report } 'reject unofficial release'
    $fakeAsset = New-FixtureRelease 'v2.0.0' $false $false
    $fakeAsset.assets[0].browser_download_url = 'https://github.com/rclone/rclone/releases/download/v9.9.9/SHA256SUMS'
    Assert-Terminating { Select-StableRelease 'v2.0.0' -Releases @($fakeAsset) -ReportPath $report } 'reject unrelated release asset'
    Assert-Case ([IO.File]::ReadAllText($report) -ceq $saved) 'fail closed for malformed metadata'
    $older = Select-StableRelease 'v1.1.0' -Releases $all -ReportPath $report
    Assert-Case ($older.tag_name -ceq 'v1.1.0') 'never fall forward to newer stable'
} finally {
    $fixture.Delete($true)
}
'SRC-02 PASS'
