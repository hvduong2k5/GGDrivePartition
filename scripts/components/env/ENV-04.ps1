function Test-PowerShellInstalled {
    [CmdletBinding()]
    param([ValidateRange(1,99)][int]$MinimumMajor = 7)
    $v = $PSVersionTable.PSVersion
    $r = [ordered]@{Id='ENV-04'; Status='FAIL'; Command='PowerShell scriptblock; $PSVersionTable.PSVersion'; Expected="PowerShell >= $MinimumMajor, script execution"; Actual=$null; Reason=$null}
    $proof = & { param($left,$right) $left + $right } 19 23
    $r.Actual = [ordered]@{Version=$v.ToString(); Edition=[string]$PSVersionTable.PSEdition; ScriptResult=$proof}
    if ($v.Major -lt $MinimumMajor) { $r.Status='BLOCKED'; $r.Reason='PowerShell version is below requirement.' }
    elseif ($proof -eq 42) { $r.Status='PASS' }
    else { $r.Reason='PowerShell smoke expression failed.' }
    [pscustomobject]$r
}

