#requires -Version 7.2
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
function Assert([bool]$Condition) { if (-not $Condition) { throw 'AUTO-01 assertion failed' } }
# The workflow intentionally uses YAML 1.2's JSON subset, parsed strictly without installing modules.
function Read-Workflow([string]$Text) {
    $doc = [System.Text.Json.JsonDocument]::Parse($Text)
    try { ConvertFrom-Json -InputObject $Text -AsHashtable -ErrorAction Stop -NoEnumerate }
    finally { $doc.Dispose() }
}
function Test-WorkflowSafety($w) {
    if ($w -isnot [System.Collections.IDictionary]) { return $false }
    $permissions = $w['permissions']
    $concurrency = $w['concurrency']
    $on = $w['on']
    $jobs = $w['jobs']
    if ($permissions -isnot [System.Collections.IDictionary] -or @($permissions.Keys).Count -ne 1 -or $permissions['contents'] -cne 'read') { return $false }
    if ($concurrency -isnot [System.Collections.IDictionary] -or $concurrency['group'] -cne 'rclone-upstream-evaluation' -or $concurrency['cancel-in-progress'] -isnot [bool] -or $concurrency['cancel-in-progress']) { return $false }
    if ($on -isnot [System.Collections.IDictionary] -or @($on.Keys) -cnotcontains 'workflow_dispatch') { return $false }
    foreach ($event in $on.Keys) { if ($event -cnotin @('workflow_dispatch','schedule')) { return $false } }
    if ($jobs -isnot [System.Collections.IDictionary] -or @($jobs.Keys) -cnotcontains 'poll') { return $false }
    $poll = $jobs['poll']
    return ($poll['runs-on'] -ceq 'windows-latest' -and $poll['timeout-minutes'] -gt 0)
}

$raw = [IO.File]::ReadAllText((Join-Path $root '.github/workflows/upstream.yml'))
$w = Read-Workflow $raw
Assert (Test-WorkflowSafety $w)
Write-Output 'PASS: YAML 1.2 JSON subset parsed and workflow safety settings verified'

# On the implementation PR, the skeleton must be inert and fail closed.
# AUTO-02 and later explicitly own adding the schedule and real pipeline.
if (@($w['on'].Keys) -cnotcontains 'schedule') {
    Assert (@($w['on'].Keys).Count -eq 1 -and @($w['jobs'].Keys).Count -eq 1)
    $steps = $w['jobs']['poll']['steps']
    Assert ($steps -is [array] -and $steps.Count -eq 1)
    $step = $steps[0]
    $expected = "throw 'BLOCKED: upstream evaluation and durable state are not enabled.'"
    Assert ($step['shell'] -ceq 'pwsh' -and $step['run'] -ceq $expected -and @($step.Keys).Count -eq 3)
    $threw = $false
    try { & ([scriptblock]::Create($step['run'])) } catch {
        $threw = $_.Exception.Message -ceq 'BLOCKED: upstream evaluation and durable state are not enabled.'
    }
    Assert $threw
    Write-Output 'PASS: manual-only skeleton with one throwing PowerShell placeholder, no mutation or dispatch'
}

$bad = Read-Workflow $raw
$bad['permissions']['contents'] = 'write'
Assert (-not (Test-WorkflowSafety $bad))
$bad = Read-Workflow $raw
$bad['on']['push'] = @{}
Assert (-not (Test-WorkflowSafety $bad))
$bad = Read-Workflow $raw
$bad['concurrency']['cancel-in-progress'] = $true
Assert (-not (Test-WorkflowSafety $bad))
$threw = $false
try { $null = Read-Workflow '{ invalid json' } catch { $threw = $true }
Assert $threw
Write-Output 'PASS: malformed syntax, writable defaults, push events and cancel-in-progress rejected'

# Integration path: accepted ENV-09 facade loads the COM/UPD/AUTO functions without execution.
# An unexpected API request during load is a terminating failure, never a real HTTP call.
function Invoke-RestMethod { throw 'Facade must not request the network.' }
. (Join-Path $root 'scripts/update.ps1')
Assert ($null -ne (Get-Command Get-LatestStableRelease -CommandType Function -ErrorAction Stop))
$record = New-TestResult -Id 'AUTO-01' -Status 'BLOCKED' -Evidence 'fixture-only'
Assert ($record.id -ceq 'AUTO-01' -and $record.status -ceq 'BLOCKED')
Write-Output 'PASS: accepted update facade loads without network and records fixture BLOCKED verdict'
