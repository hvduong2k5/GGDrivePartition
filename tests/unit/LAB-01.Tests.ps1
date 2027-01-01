#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
# Standalone test. Does not start a guest or access guest status; CI refusal is actual.
$scriptPath=Join-Path $PSScriptRoot '../../scripts/lab/Get-LabReadiness.ps1'
function Assert-Check([bool]$ok,[string]$reason){if(-not $ok){throw "Lab readiness test: $reason"}}
if($env:GITHUB_ACTIONS -ne 'true' -and $env:CI -ne 'true'){throw 'This unit fixture requires an actual CI environment; no local host probe.'}
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($scriptPath,[ref]$tokens,[ref]$errors)
Assert-Check ($errors.Count -eq 0) 'source parses'
$commands=@($ast.FindAll({ param($node) $node -is [Management.Automation.Language.CommandAst] },$true))
$allowed=@('Set-StrictMode','ConvertTo-Json','ConvertTo-State','Get-CountOnly','Read-LocalCim','PropertyValue','Emit-Result','Write-Output','CimCmdlets\Get-CimInstance')
foreach($command in $commands){Assert-Check ($command.GetCommandName() -cin $allowed) 'only fixed metadata commands'}
$lines=@(& $scriptPath)
Assert-Check ($lines.Count -eq 1 -and $lines[0] -is [string]) 'one JSON line'
$o=ConvertFrom-Json -InputObject $lines[0] -AsHashtable
Assert-Check ($o.probe -ceq 'GGDP-PORTABLE-LAB-READINESS') 'exact probe identifier'
$fields=@('schemaVersion','probe','observation','actualAcceptance','canExecuteArtifact','hostIsolationVerified','artifactVerified','oauthVerified','driveVerified','windowsWorkstation','x64','hypervisorPresent','networkMappedDriveCount','ipEnabledAdapterCount','defenderStatus','defenderService','antivirus','realtime','behaviorMonitoring','ioav','activeMode','signatureFreshness','preferenceStatus','realtimeDisableFlag','behaviorDisableFlag','ioavDisableFlag','pathExclusionCount','processExclusionCount','extensionExclusionCount','limitations')
Assert-Check ($o.Count -eq $fields.Count) 'fixed output schema'
foreach($f in $fields){Assert-Check ($o.Contains($f)) 'expected exact field'}
Assert-Check ($o.schemaVersion -eq 1 -and $o.observation -ceq 'HostedOrCiRefused' -and $o.actualAcceptance -ceq 'BLOCKED') 'actual refusal'
foreach($f in @('canExecuteArtifact','hostIsolationVerified','artifactVerified','oauthVerified','driveVerified')){Assert-Check ($o[$f] -is [bool] -and $o[$f] -eq $false) 'unverified gates false'}
foreach($f in @('networkMappedDriveCount','ipEnabledAdapterCount','pathExclusionCount','processExclusionCount','extensionExclusionCount')){Assert-Check ($null -eq $o[$f]) 'no metadata probe in hosted CI'}
foreach($f in @('windowsWorkstation','x64','hypervisorPresent','defenderStatus','defenderService','antivirus','realtime','behaviorMonitoring','ioav','activeMode','signatureFreshness','preferenceStatus','realtimeDisableFlag','behaviorDisableFlag','ioavDisableFlag')){Assert-Check ($o[$f] -ceq 'Unknown') 'no metadata probe in hosted CI'}
Write-Host 'LAB READINESS ACTUAL CI REFUSAL: hosted metadata probe skipped; no artifact or runtime acceptance.'
