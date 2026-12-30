#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $root 'scripts/components/upd/UPD-02.ps1')
function Assert([bool]$Condition) { if (-not $Condition) { throw 'UPD-02 assertion failed' } }
function Assert-Throws([scriptblock]$Action) {
    try { $null = & $Action } catch { return $_.Exception }
    throw 'Expected a terminating error.'
}
function Get-FixtureRelease {
    [pscustomobject]@{ tag_name='v1.99.2'; html_url='https://github.com/rclone/rclone/releases/tag/v1.99.2'; draft=$false; prerelease=$false; published_at='2026-01-01T00:00:00Z'; body='not copied' }
}
# Exercise the real read only on this issue's PR or an explicit local -Live.
# Downstream CI runs only deterministic fixtures; no API request is repeated.
if ($Live -or $env:GITHUB_HEAD_REF -ceq 'feat/issue-212-upd-02') {
    $liveFixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-UPD-02-live-' + [Guid]::NewGuid().ToString('N')))).FullName
    try {
        $liveReport = Join-Path $liveFixture 'latest-stable.json'
        $real = Get-LatestStableRelease -ReportPath $liveReport -TimeoutSec 15
        $savedReal = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($liveReport))
        Assert ($real.tag_name -ceq $savedReal.tag_name -and $real.html_url -ceq $savedReal.html_url -and -not $real.draft -and -not $real.prerelease -and $real.published_at -and $real.checked_at)
        Write-Output ("UPD-02 LIVE PASS: tag={0}; url={1}; published={2}; checked={3}" -f $real.tag_name,$real.html_url,$real.published_at,$real.checked_at)
    } finally { [IO.Directory]::Delete($liveFixture,$true) }
}
$script:reply = Get-FixtureRelease
$script:failure = $null
$script:requestCount = 0
function Invoke-RestMethod {
    [CmdletBinding()]
    param([string]$Uri,[string]$Method,[int]$TimeoutSec,[int]$MaximumRedirection,[int]$MaximumRetryCount,[hashtable]$Headers)
    $script:requestCount++
    Assert ($Uri -ceq 'https://api.github.com/repos/rclone/rclone/releases/latest')
    Assert ($Method -ceq 'Get' -and $TimeoutSec -eq 5 -and $MaximumRedirection -eq 0 -and $MaximumRetryCount -eq 0)
    Assert ($Headers.Accept -ceq 'application/vnd.github+json' -and -not $Headers.ContainsKey('Authorization'))
    if ($null -ne $script:failure) { throw $script:failure }
    return $script:reply
}
$fixture = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp-UPD-02-' + [Guid]::NewGuid().ToString('N')))).FullName
try {
    $report = Join-Path $fixture 'latest-stable.json'
    $latest = Get-LatestStableRelease -ReportPath $report -TimeoutSec 5
    $saved = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($report))
    Assert ($latest.tag_name -ceq 'v1.99.2' -and $saved.html_url -ceq $latest.html_url -and -not $saved.draft -and -not $saved.prerelease)
    Assert ($null -eq $saved.PSObject.Properties['body'] -and $script:requestCount -eq 1)
    $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($report))
    Write-Output 'PASS: exact public latest endpoint, stable tag and URL recorded'

    foreach ($case in @('draft','prerelease','string-flag','beta-tag','foreign-url','mismatched-url','missing-date')) {
        $script:reply = Get-FixtureRelease
        switch ($case) {
            'draft' { $script:reply.draft = $true }
            'prerelease' { $script:reply.prerelease = $true }
            'string-flag' { $script:reply.draft = 'false' }
            'beta-tag' { $script:reply.tag_name = 'v1.99.2-beta'; $script:reply.html_url += '-beta' }
            'foreign-url' { $script:reply.html_url = 'https://example.invalid/tag/v1.99.2' }
            'mismatched-url' { $script:reply.html_url = 'https://github.com/rclone/rclone/releases/tag/v1.99.3' }
            'missing-date' { $script:reply.published_at = $null }
        }
        [void](Assert-Throws { Get-LatestStableRelease -ReportPath $report -TimeoutSec 5 })
    }
    Assert ([Convert]::ToBase64String([IO.File]::ReadAllBytes($report)) -ceq $before)
    Write-Output 'PASS: draft, prerelease, untrusted/mismatched URL and invalid fields refused'

    $script:reply = Get-FixtureRelease
    $script:failure = [TimeoutException]::new('private-payload-fixture')
    $previousCount = $script:requestCount
    $err = Assert-Throws { Get-LatestStableRelease -ReportPath $report -TimeoutSec 5 }
    Assert ($err.Message.Contains('unknown') -and -not $err.Message.Contains('private-payload-fixture') -and $script:requestCount -eq $previousCount+1)
    foreach ($code in @(403,429)) {
        $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]$code)
        try {
            $script:failure = [Microsoft.PowerShell.Commands.HttpResponseException]::new('private-rate-fixture',$response)
            $previousCount = $script:requestCount
            $err = Assert-Throws { Get-LatestStableRelease -ReportPath $report -TimeoutSec 5 }
            Assert ($err.Message.Contains("HTTP $code") -and $script:requestCount -eq $previousCount+1 -and -not $err.Message.Contains('private-rate-fixture'))
        } finally { $response.Dispose() }
    }
    Assert ([Convert]::ToBase64String([IO.File]::ReadAllBytes($report)) -ceq $before)
    Write-Output 'PASS: timeout and 403/429 return unknown without retries or stale overwrite'
} finally { [IO.Directory]::Delete($fixture,$true) }
