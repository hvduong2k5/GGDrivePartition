#requires -Version 7.2
[CmdletBinding()] param([switch]$Live)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Join-Path $PSScriptRoot '../..'
$facade=Join-Path $root 'scripts/update.ps1'
. $facade
foreach ($command in @('Get-LatestStableRelease','Get-UpstreamChangelog')) {
    if (-not (Get-Command -Name $command -CommandType Function -ErrorAction SilentlyContinue)) {
        throw "Documented update facade did not load $command."
    }
}
function Assert-Case([bool]$Passed,[string]$Label) { if (-not $Passed) { throw "Case failed: $Label" } }
function Assert-Terminating([scriptblock]$Action,[string]$Label) {
    $threw=$false
    try { $null=& $Action } catch {$threw=$true}
    Assert-Case $threw $Label
}
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('n'))))
try {
    $report=Join-Path $fixture.FullName 'changelog.json'
    $metadataPath=Join-Path $fixture.FullName 'latest-stable.json'
    # CI may trigger a live probe only for this issue in a valid shared batch branch.
    $branch = [string]$env:GITHUB_HEAD_REF
    $batchLive = $branch -cmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -and $branch -cmatch '-216(?:-|\z)'
    $release=[pscustomobject]@{tag_name='v1.2.3';draft=$false;prerelease=$false;html_url='https://github.com/rclone/rclone/releases/tag/v1.2.3';published_at='2025-01-02T00:00:00Z'}
    [IO.File]::WriteAllText($metadataPath,(ConvertTo-Json -InputObject $release))
    function Invoke-RcloneChangelogRelease([string]$Tag,[int]$TimeoutSec) {
        $script:calls++
        Assert-Case ($Tag -ceq $release.tag_name) 'uses exact selected tag'
        if ($script:mode -eq 'unavailable') { throw [IO.IOException]::new('fixture unavailable') }
        if ($script:mode -in @('denied','throttled')) {
            $ex=[IO.IOException]::new('synthetic provider refusal')
            $ex.Data['HttpStatus']=if ($script:mode -eq 'denied') {403} else {429}
            $ex.Data['RetryAfter']='120s'
            $ex.Data['RateLimitResetUtc']='2030-01-01T00:00:00.0000000+00:00'
            $ex.Data['RateLimitRemaining']='0'
            throw $ex
        }
        $response=[ordered]@{tag_name=$Tag;draft=$false;prerelease=$false;html_url=$release.html_url;published_at=$release.published_at}
        switch ($script:mode) {
            'wrong-tag' { $response.tag_name='v1.2.4' }
            'wrong-url' { $response.html_url='https://example.invalid/release' }
            'wrong-date' { $response.published_at='2025-01-03T00:00:00Z' }
            'prerelease' { $response.prerelease=$true }
            'missing' { }
            'null' { $response.body=$null }
            'whitespace' { $response.body="  "+[Environment]::NewLine }
            'invalid-body' { $response.body=@('x','y') }
            default { $response.body="## Fixture notes"+[Environment]::NewLine+"Drive: synthetic change." }
        }
        return [pscustomobject]$response
    }
    $script:calls=0; $script:mode='ok'
    $result=Get-UpstreamChangelog -MetadataPath $metadataPath -ReportPath $report
    Assert-Case ($result.status -ceq 'PASS' -and $result.body.Contains('Drive: synthetic change.') -and $result.body_sha256 -cmatch '^[a-f0-9]{64}$') 'read inert fixture notes'
    $saved=[IO.File]::ReadAllText($report)
    Assert-Case ((ConvertFrom-Json -InputObject $saved).body -ceq $result.body) 'persist notes'
    foreach ($mode in @('unavailable','wrong-tag','wrong-url','wrong-date','prerelease','invalid-body')) {
        $script:mode=$mode
        Assert-Terminating { Get-UpstreamChangelog -Release $release -ReportPath $report } "reject $mode"
        Assert-Case ([IO.File]::ReadAllText($report) -ceq $saved) 'failure preserves prior report'
    }
    foreach ($mode in @('missing','null','whitespace')) {
        $script:mode=$mode
        $blocked=Get-UpstreamChangelog -Release $release -ReportPath $report
        Assert-Case ($blocked.status -ceq 'BLOCKED' -and $null -eq $blocked.body -and $blocked.body_length -eq 0 -and $blocked.changelog_url -ceq 'https://rclone.org/changelog/') 'missing notes requires review'
        $loaded=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($report))
        Assert-Case ($loaded.status -ceq 'BLOCKED' -and $null -eq $loaded.body) 'no stale body retained'
    }
    foreach ($mode in @('denied','throttled')) {
        $script:mode=$mode; $before=$script:calls
        $blocked=Get-UpstreamChangelog -Release $release -ReportPath $report
        $expectedCode=if ($mode -eq 'denied') {403} else {429}
        Assert-Case ($blocked.status -ceq 'BLOCKED' -and $blocked.http_status -eq $expectedCode -and $blocked.retry_after -ceq '120s' -and $blocked.rate_limit_remaining -ceq '0' -and $null -eq $blocked.body) 'provider refusal preserves safe BLOCKED metadata'
        Assert-Case ($script:calls -eq ($before+1)) 'provider refusal never retries'
        $loaded=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($report))
        Assert-Case ($loaded.status -ceq 'BLOCKED' -and $null -eq $loaded.body) 'no stale body retained on refusal'
    }
    $response=[Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::TooManyRequests)
    try {
        [void]$response.Headers.TryAddWithoutValidation('Retry-After','120')
        [void]$response.Headers.TryAddWithoutValidation('X-RateLimit-Reset','1893456000')
        [void]$response.Headers.TryAddWithoutValidation('X-RateLimit-Remaining','0')
        [void]$response.Headers.TryAddWithoutValidation('X-Untrusted-Header','synthetic-not-for-output')
        $rate=Get-Upd04RateLimitInfo -Response $response
        Assert-Case ($rate.RetryAfter -ceq '120s' -and $rate.RateLimitResetUtc -ceq '2030-01-01T00:00:00.0000000+00:00' -and $rate.RateLimitRemaining -ceq '0') 'only recognized typed header metadata'
    } finally { $response.Dispose() }
    $unknown=Get-Upd04RateLimitInfo -Response $null
    Assert-Case ($unknown.RetryAfter -ceq 'unknown' -and $unknown.RateLimitResetUtc -ceq 'unknown' -and $unknown.RateLimitRemaining -ceq 'unknown') 'absent headers remain unknown'
    $release.prerelease=$true; $before=$script:calls
    Assert-Terminating { Get-UpstreamChangelog -Release $release -ReportPath $report } 'reject prerelease before GET'
    Assert-Case ($script:calls -eq $before) 'invalid metadata never contacts upstream'
    Write-Output 'UPD-04 FIXTURES PASS: offline only; not live official changelog proof.'
    if ($Live -or $batchLive) {
        . $facade # Restore the real (unmocked) transport via the accepted facade.
        try { $release=Get-LatestStableRelease -ReportPath $metadataPath }
        catch {
            # UPD-02 on main deliberately sanitizes its IOException and exposes
            # only HTTP status. Do not guess rate-limit category or reset time.
            if ($_.Exception.Message -cmatch '\ALatest stable Rclone release unknown \(HTTP (403|429); 0 means unavailable\)\.\z') {
                Write-Output ("UPD-04 LIVE BLOCKED: phase=UPD-02 latest stable; httpStatus={0}; retryAfter=unknown; rateLimitResetUtc=unknown; rateLimitRemaining=unknown; source=https://api.github.com/repos/rclone/rclone/releases/latest; no retry" -f $Matches[1])
                throw [IO.IOException]::new('BLOCKED: official latest release refused by provider; no live changelog proof.')
            }
            throw
        }
        $real=Get-UpstreamChangelog -MetadataPath $metadataPath -ReportPath $report
        if ($real.status -ceq 'BLOCKED') {
            Write-Output ("UPD-04 LIVE BLOCKED: phase=release notes; tag={0}; httpStatus={1}; retryAfter={2}; rateLimitResetUtc={3}; rateLimitRemaining={4}; source={5}; no retry" -f $real.tag_name,$real.http_status,$real.retry_after,$real.rate_limit_reset_utc,$real.rate_limit_remaining,$real.api_url)
            throw [IO.IOException]::new('BLOCKED: official release notes unavailable; no live changelog proof.')
        }
        Assert-Case ($real.status -ceq 'PASS' -and $real.tag_name -ceq $release.tag_name -and $real.body_length -gt 0 -and $real.body_sha256 -cmatch '^[a-f0-9]{64}$') 'live official notes fetched'
        $loaded=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($report))
        Assert-Case ($loaded.body -ceq $real.body -and ([DateTimeOffset]$loaded.published_at) -eq ([DateTimeOffset]$real.published_at) -and $loaded.release_url -ceq $release.html_url) 'live saved notes and date'
        # Notes can contain arbitrary public Markdown; report only provenance, length and hash.
        Write-Output ("UPD-04 LIVE PASS: tag={0}; published={1}; length={2}; bodySha256={3}; source={4}; changelog={5}" -f $real.tag_name,$real.published_at,$real.body_length,$real.body_sha256,$real.release_url,$real.changelog_url)
    }
} finally { $fixture.Delete($true) }
'UPD-04 PASS'
