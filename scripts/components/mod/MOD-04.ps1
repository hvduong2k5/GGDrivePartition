#requires -Version 7.2
# Duplicate check is per list, not across backend and command namespaces.
function Test-NoDuplicateModules {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory,Position=0)][object]$Manifest)
    $valid = $true
    foreach ($key in @('backends','commands')) {
        $values = if ($Manifest -is [System.Collections.IDictionary]) { ,$Manifest[$key] }
            elseif ($Manifest.PSObject.Properties[$key]) { ,$Manifest.$key }
            else { $null }
        if ($values -isnot [array]) {
            Write-Warning "Invalid module list: $key."
            $valid = $false
            continue
        }
        $first = [Collections.Generic.Dictionary[string,int]]::new([StringComparer]::OrdinalIgnoreCase)
        for ($index=0; $index -lt $values.Length; $index++) {
            $value=$values[$index]
            if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
                Write-Warning "Invalid module identifier at $key[$index]."
                $valid=$false
                continue
            }
            try { $normalized = $value.Trim().Normalize([Text.NormalizationForm]::FormC) }
            catch { Write-Warning "Invalid module identifier encoding at $key[$index]."; $valid=$false; continue }
            $originalIndex=0
            if ($first.TryGetValue($normalized,[ref]$originalIndex)) {
                # Two precise identifier locations, without ever echoing a raw
                # untrusted manifest value (which might accidentally contain a secret).
                Write-Warning "Duplicate module ID: $key[$originalIndex] and $key[$index]."
                $valid=$false
            } else { $first.Add($normalized,$index) }
        }
    }
    return $valid
}
