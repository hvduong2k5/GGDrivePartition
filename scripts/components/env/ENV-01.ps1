# Probe only the local OS. No remote CIM, installation, or registry changes.
function Test-WindowsVersion {
    [CmdletBinding()]
    param(
        [string] $ReportRoot = (Join-Path $PSScriptRoot '../../../reports/environment'),
        [ValidateRange(1,60)][int] $TimeoutSeconds = 10
    )
    $r = [ordered]@{Id='ENV-01'; Status='BLOCKED'; Command='Get-CimInstance Win32_OperatingSystem'; Expected='Windows caption, version, build and architecture'; Actual=$null; Reason=$null}
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        $r.Reason = 'Windows lab required.'
        return [pscustomobject]$r
    }
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property Caption,Version,BuildNumber,OSArchitecture -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop
        if (!$os.Caption -or !$os.Version -or !$os.BuildNumber -or !$os.OSArchitecture) { throw 'Incomplete OS metadata.' }
        $r.Actual = [ordered]@{Caption=$os.Caption; Version=$os.Version; Build=$os.BuildNumber; Architecture=$os.OSArchitecture}
        $root = [IO.Path]::GetFullPath($ReportRoot)
        $null = [IO.Directory]::CreateDirectory($root)
        $destination = [IO.Path]::Combine($root,'windows.json')
        $tmp = [IO.Path]::Combine($root,('windows-'+[guid]::NewGuid().ToString('N')+'.tmp'))
        try {
            [IO.File]::WriteAllText($tmp, ($r.Actual | ConvertTo-Json -Compress), [Text.UTF8Encoding]::new($false))
            # Rename on the same volume so concurrent readers never see half a JSON document.
            [IO.File]::Move($tmp,$destination,$true)
        } finally {
            if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
        }
        $r.Status = 'PASS'
    } catch {
        $r.Status = 'FAIL'; $r.Reason = $_.Exception.GetType().Name
    }
    [pscustomobject]$r
}

