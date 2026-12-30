#requires -Version 7.2
# Read-only public sources: GitHub repository security advisories and the upstream
# versioned changelog. No credential, issue mutation, or automatic release decision.
function Convert-Upd05Version {
    param([string]$Text)
    if ($Text -cnotmatch '\Av?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z') { return $null }
    try { return [version]::new([int]$Matches[1],[int]$Matches[2],[int]$Matches[3]) } catch { return $null }
}
function Test-Upd05AffectedVersion {
    param([version]$Version,[string]$Range)
    if ([string]::IsNullOrWhiteSpace($Range)) { return 'Unknown' }
    $terms = @($Range -split ',')
    $excluded=$false
    foreach ($term in $terms) {
        if ($term.Trim() -notmatch '\A(<=|>=|<|>|=)?\s*(v?[0-9]+\.[0-9]+\.[0-9]+)\z') { return 'Unknown' }
        $op=if ($Matches.ContainsKey(1)) {$Matches[1]} else {''}; $v=Convert-Upd05Version $Matches[2]
        if (!$v) { return 'Unknown' }
        $fits=switch ($op) {
            '<' {$Version -lt $v}; '<=' {$Version -le $v}; '>' {$Version -gt $v}; '>=' {$Version -ge $v}
            default {$Version -eq $v}
        }
        if (!$fits) { $excluded=$true }
    }
    if ($excluded) { return 'OutsidePublishedRange' }
    return 'Affected'
}
function Get-Upd05ComponentRelevance {
    param([string]$Component,[string[]]$Components)
    if (!$Component -or $Component -match '\A(?:github\.com/rclone/rclone|security|core|build|config|fs|local|operations|rc|lib/[^ ]+|cache)\z') { return 'CoreOrUnspecified' }
    foreach ($c in $Components) {
        if ($Component -match ('(?:\A|/|\s)'+[regex]::Escape($c)+'(?:\z|/|\s)')) { return 'SelectedComponent' }
    }
    return 'ReviewOtherComponent'
}
function Convert-Upd05Advisories {
    param([object[]]$Advisories,[version]$Version,[version]$Baseline,[string[]]$Components)
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $items=[Collections.Generic.List[object]]::new()
    foreach ($a in $Advisories) {
        if ($null -eq $a -or $a.ghsa_id -cnotmatch '\AGHSA-[23456789cfghjmpqrvwx]{4}-[23456789cfghjmpqrvwx]{4}-[23456789cfghjmpqrvwx]{4}\z' -or $a.state -ne 'published' -or
            $a.html_url -cne "https://github.com/rclone/rclone/security/advisories/$($a.ghsa_id)" -or !$seen.Add($a.ghsa_id)) {
            throw 'Malformed/duplicate/non-public advisory record.'
        }
        $vulns=[Collections.Generic.List[object]]::new()
        foreach ($v in @($a.vulnerabilities)) {
            if (!$v) { continue }
            $name=[string]$v.package.name
            $isRclone=$name -eq 'github.com/rclone/rclone' -or $name.StartsWith('github.com/rclone/rclone/',[StringComparison]::Ordinal)
            # Never compare an independent dependency's version number to the Rclone release.
            $now=if ($isRclone) {Test-Upd05AffectedVersion $Version $v.vulnerable_version_range} else {'Unknown'}
            $before=if ($isRclone) {Test-Upd05AffectedVersion $Baseline $v.vulnerable_version_range} else {'Unknown'}
            $vulns.Add([pscustomobject]@{
                Package=$name; Ecosystem=$v.package.ecosystem; AffectedRange=$v.vulnerable_version_range; PublishedPatchedVersions=$v.patched_versions
                Baseline=$before; Candidate=$now; Relevance=Get-Upd05ComponentRelevance $name $Components
            })
        }
        # Severity/CVE are copied only from upstream's published fields. Unknown is not low.
        $items.Add([pscustomobject]@{GHSA=$a.ghsa_id;CVE=$a.cve_id;Severity=$a.severity;Summary=$a.summary;Source=$a.html_url;Published=$a.published_at;Updated=$a.updated_at;Vulnerabilities=$vulns.ToArray()})
    }
    return ,$items.ToArray()
}
function Convert-Upd05Changelog {
    param([string]$Markdown,[version]$Version,[version]$Baseline,[string[]]$Components)
    if ($Baseline -gt $Version) { throw 'Baseline newer than candidate.' }
    $found=$false; $current=$null; $section=$null; $child=$null
    $findings=[Collections.Generic.List[object]]::new()
    $lines=@($Markdown -split '\r?\n')
    for ($index=0; $index -lt $lines.Count; $index++) {
        $line=$lines[$index]
        if ($line -match '\A## v([0-9]+\.[0-9]+\.[0-9]+) - [0-9]{4}-[0-9]{2}-[0-9]{2}\s*\z') {
            $current=Convert-Upd05Version $Matches[1]; $section=$null; $child=$null
            if ($current -eq $Version) { $found=$true }
            continue
        }
        if (!$current -or $current -gt $Version -or ($current -le $Baseline -and $current -ne $Version)) { continue }
        if ($line -match '\A- (.+)\z') { $section=$Matches[1]; $child=$null; continue }
        if ($line -notmatch '\A( +)- (.+)\z') { continue }
        $indent=$Matches[1].Length; $message=$Matches[2]
        $genericSection= !$section -or $section -match '\A(?:Security(?: fixes)?|Bug Fixes|Changes to be aware of)\z'
        if ($indent -eq 2) {
            $child=$null
            # A component label is valid within a generic section, not in place
            # of the explicit top-level component (e.g. VFS or Drive).
            if ($genericSection -and $message -match '\A([A-Za-z0-9/ _-]{1,50}):\s') {
                $label=$Matches[1]
                if ($label -notmatch '\A(?:CVE-|GHSA-)') { $child=$label }
            } elseif ($genericSection -and $message -match '\A[A-Za-z0-9/_-]+(?: [A-Za-z0-9/_-]+){0,2}\z') {
                # Bare label is a heading ONLY if the following nonempty
                # Markdown bullet is nested beneath it. A short standalone
                # sentence must remain a finding, not be mistaken for a label.
                $next=$index+1
                while ($next -lt $lines.Count -and [string]::IsNullOrWhiteSpace($lines[$next])) { $next++ }
                if ($next -lt $lines.Count -and $lines[$next] -match '\A( +)- ' -and $Matches[1].Length -gt $indent) {
                    $child=$message
                    continue
                }
            }
        }
        $ghsa=@([regex]::Matches($message,'\bGHSA-[23456789cfghjmpqrvwx]{4}-[23456789cfghjmpqrvwx]{4}-[23456789cfghjmpqrvwx]{4}\b') | ForEach-Object Value | Select-Object -Unique)
        $cves=@([regex]::Matches($message,'\bCVE-[0-9]{4}-[0-9]{4,}\b') | ForEach-Object Value | Select-Object -Unique)
        $explicitSecurity=($section -match '\ASecurity(?: fixes)?\z' -or $ghsa.Count -gt 0 -or $cves.Count -gt 0)
        $component=if (!$genericSection) {$section} elseif ($child) {$child} else {$null}
        $relevance=Get-Upd05ComponentRelevance $component $Components
        # Keep all explicit security entries; selected component non-security
        # changes remain reviewable without inventing CVEs or severity.
        if (!$explicitSecurity -and $relevance -ne 'SelectedComponent') { continue }
        $findings.Add([pscustomobject]@{Release="v$current";Component=$component;Section=$section;SecurityExplicit=[bool]$explicitSecurity;Relevance=$relevance;GHSA=$ghsa;CVE=$cves;Severity=$null;PublishedNote=$message})
    }
    if (!$found) { throw 'Candidate exact stable release not found in official changelog.' }
    return ,$findings.ToArray()
}
function Get-Upd05PublicPage {
    param([uri]$Uri,[int]$TimeoutSeconds)
    if ($Uri.Scheme -cne 'https' -or !$Uri.IsDefaultPort -or $Uri.UserInfo -or $Uri.Fragment -or
        !(($Uri.Host -ceq 'api.github.com' -and $Uri.AbsolutePath -ceq '/repos/rclone/rclone/security-advisories') -or
          ($Uri.Host -ceq 'raw.githubusercontent.com' -and $Uri.AbsolutePath -cmatch '\A/rclone/rclone/v[0-9]+\.[0-9]+\.[0-9]+/docs/content/changelog\.md\z' -and !$Uri.Query))) { throw 'Non-official advisory/changelog URL rejected.' }
    $handler=[Net.Http.HttpClientHandler]::new(); $handler.AllowAutoRedirect=$false; $handler.UseCookies=$false; $handler.UseDefaultCredentials=$false
    $client=[Net.Http.HttpClient]::new($handler); $client.DefaultRequestHeaders.UserAgent.ParseAdd('GGDrivePartition-advisory/1')
    if ($Uri.Host -ceq 'api.github.com') {
        $client.DefaultRequestHeaders.Accept.ParseAdd('application/vnd.github+json')
        $client.DefaultRequestHeaders.Add('X-GitHub-Api-Version','2022-11-28')
    }
    $cts=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($TimeoutSeconds))
    $response=$null; $stream=$null; $out=[IO.MemoryStream]::new()
    try {
        $response=$client.GetAsync($Uri,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$cts.Token).GetAwaiter().GetResult()
        if (!$response.IsSuccessStatusCode) { throw "Official source unavailable: HTTP $([int]$response.StatusCode)." }
        if ($response.Content.Headers.ContentLength -gt 8MB) { throw 'Public response too large.' }
        $stream=$response.Content.ReadAsStreamAsync($cts.Token).GetAwaiter().GetResult()
        $buffer=[byte[]]::new(65536)
        do {
            $n=$stream.ReadAsync($buffer,0,$buffer.Length,$cts.Token).GetAwaiter().GetResult()
            if ($out.Length+$n -gt 8MB) { throw 'Public response too large.' }
            $out.Write($buffer,0,$n)
        } while ($n -gt 0)
        $links=@(); if ($response.Headers.Contains('Link')) { $links=@($response.Headers.GetValues('Link')) }
        [pscustomobject]@{Text=[Text.UTF8Encoding]::new($false,$true).GetString($out.ToArray());Link=($links -join ',')}
    } finally { if ($stream) {$stream.Dispose()}; if ($response) {$response.Dispose()}; $out.Dispose(); $cts.Dispose(); $client.Dispose() }
}
function Get-UpstreamSecurityAdvisories {
    [CmdletBinding()]
    param([ValidateNotNullOrEmpty()][string]$Version='v1.76.1',[string]$BaselineVersion,
          [string[]]$Components=@('drive','vfs','mount','winfsp','crypt','union'),[ValidateRange(5,20)][int]$TimeoutSeconds=12)
    $target=Convert-Upd05Version $Version; $baseline=if ($BaselineVersion) {Convert-Upd05Version $BaselineVersion} else {$target}
    if (!$target -or !$baseline -or $baseline -gt $target) { throw 'Use exact stable versions and baseline <= candidate.' }
    foreach ($c in $Components) { if ($c -notmatch '\A[A-Za-z0-9_/-]{1,64}\z') { throw 'Invalid component name.' } }
    $source='https://api.github.com/repos/rclone/rclone/security-advisories'
    $changelog="https://raw.githubusercontent.com/rclone/rclone/v$target/docs/content/changelog.md"
    $r=[ordered]@{Id='UPD-05';Status='BLOCKED';Version="v$target";Baseline="v$baseline";Components=$Components;AdvisorySource=$source;ChangelogSource=$changelog;CheckedAt=[datetime]::UtcNow.ToString('o');AdvisoryStatus='Unavailable';ChangelogStatus='Unavailable';Advisories=$null;ChangelogFindings=$null;Reasons=[Collections.Generic.List[string]]::new()}
    try {
        $url=$source+'?state=published&per_page=100&sort=published&direction=desc'
        $visited=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $all=[Collections.Generic.List[object]]::new()
        for ($pageNumber=0;$url;$pageNumber++) {
            if ($pageNumber -ge 5 -or !$visited.Add($url)) { throw 'Advisory pagination incomplete or cyclic.' }
            $page=Get-Upd05PublicPage -Uri ([uri]$url) -TimeoutSeconds $TimeoutSeconds
            if (!$page.Text.TrimStart().StartsWith('[')) { throw 'Expected advisory JSON array.' }
            $list=ConvertFrom-Json -InputObject $page.Text -Depth 40 -NoEnumerate
            if ($list -isnot [array]) { throw 'Invalid advisory JSON array.' }
            foreach ($entry in $list) { $all.Add($entry) }
            $next=@([regex]::Matches($page.Link,'<([^>]+)>;\s*rel="next"'))
            if ($next.Count -gt 1) { throw 'Ambiguous pagination.' }
            $url=if ($next.Count -eq 1) {$next[0].Groups[1].Value} else {$null}
            if ($url -and $url -notmatch '\Ahttps://api\.github\.com/repos/rclone/rclone/security-advisories\?[^#]+\z') { throw 'Unexpected advisory next page.' }
        }
        $r.Advisories=Convert-Upd05Advisories -Advisories $all.ToArray() -Version $target -Baseline $baseline -Components $Components
        $r.AdvisoryStatus='Retrieved'
    } catch { $r.Reasons.Add($_.Exception.Message) }
    try {
        $content=Get-Upd05PublicPage -Uri ([uri]$changelog) -TimeoutSeconds $TimeoutSeconds
        $r.ChangelogFindings=Convert-Upd05Changelog -Markdown $content.Text -Version $target -Baseline $baseline -Components $Components
        $r.ChangelogStatus='Retrieved'
    } catch { $r.Reasons.Add($_.Exception.Message) }
    if ($r.AdvisoryStatus -eq 'Retrieved' -and $r.ChangelogStatus -eq 'Retrieved') { $r.Status='PASS' }
    [pscustomobject]$r
}
