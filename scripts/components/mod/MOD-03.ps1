#requires -Version 7.2
# COM-07 owns bounded, strict UTF-8 JSON parsing and payload-safe errors.
. (Join-Path $PSScriptRoot '../com/COM-07.ps1')
function Read-ModuleManifest {
    [CmdletBinding()]
    param([Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Path)
    $m = Read-JsonFile -Path $Path
    if ($m -isnot [System.Collections.IDictionary]) { throw 'Module manifest must be a JSON object.' }
    foreach ($key in @('profile','backends','commands')) {
        if (@($m.Keys) -cnotcontains $key) { throw "Module manifest is missing required field: $key." }
    }
    if ($m['profile'] -isnot [string] -or $m['profile'] -cnotin @('core','plus')) {
        throw 'Module manifest profile must be core or plus.'
    }
    foreach ($key in @('backends','commands')) {
        $values = $m[$key]
        if ($values -isnot [array]) { throw "Module manifest field $key must be an array." }
        foreach ($value in $values) {
            if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
                throw "Module manifest field $key must contain only nonblank strings."
            }
        }
    }
    # Schema validation only: preserve explicit order and spelling. Duplicate
    # normalization/required and forbidden entries are the MOD-04/05 gates.
    [pscustomobject][ordered]@{
        profile = [string]$m['profile']
        backends = [string[]]$m['backends']
        commands = [string[]]$m['commands']
    }
}
