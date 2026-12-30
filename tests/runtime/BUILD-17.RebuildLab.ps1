#requires -Version 7.2
[CmdletBinding()]param()
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
# Dedicated workflow only; before any facade load or provisioning.
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
    $env:GITHUB_REPOSITORY -cne 'hvduong2k5/GGDrivePartition' -or $env:GITHUB_REF -cne 'refs/heads/main' -or
    $env:GITHUB_WORKFLOW_REF -cne 'hvduong2k5/GGDrivePartition/.github/workflows/build17-rebuild-lab.yml@refs/heads/main' -or
    $env:GGDP_RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GGDP_BUILD17_APPROVED -cne 'true' -or $env:GGDP_BUILD17_PROFILE -cnotin @('stock','core','plus') -or
    $env:GGDP_BUILD17_BRANCH -cnotmatch '\Abatch/[0-9]{8}(?:-[0-9]{3})+\z' -or $env:GGDP_BUILD17_BRANCH -cnotmatch '-098(?:-|\z)' -or
    $env:GGDP_BUILD17_SHA -cnotmatch '\A[0-9a-f]{40}\z' -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne [Runtime.InteropServices.Architecture]::X64) {throw 'BLOCKED: exact approved hosted BUILD-17 rebuild task required.'}
$repo=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$git=Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1
$head=& $git.Source -C $repo rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or @($head).Count -ne 1 -or ([string]$head).Trim() -cne $env:GGDP_BUILD17_SHA) {throw 'BLOCKED: reviewed actual checkout HEAD changed.'}
$branch=& $git.Source -C $repo symbolic-ref --short HEAD
if ($LASTEXITCODE -ne 0 -or @($branch).Count -ne 1 -or ([string]$branch).Trim() -cne $env:GGDP_BUILD17_BRANCH) {throw 'BLOCKED: reviewed actual checkout branch changed.'}
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/fetch.ps1')
. (Join-Path $repo 'scripts/prepare.ps1')
. (Join-Path $repo 'scripts/build.ps1')
if (!(Test-Build17ApprovedLab -ProfileName $env:GGDP_BUILD17_PROFILE)) {throw 'BLOCKED: BUILD17 facade admission mismatch.'}
$null=Read-Build17Baseline
& (Join-Path $repo 'tests/unit/BUILD-17.Tests.ps1')
# Dedicated task-owned reviewed copies of accepted real signed provisioning
# and compile recipes. No invocation or modification of old gated runtimes.
if ($env:GGDP_BUILD17_PROFILE -ceq 'stock') {& (Join-Path $repo 'tests/runtime/BUILD-17.StockLab.ps1')}
else {& (Join-Path $repo 'tests/runtime/BUILD-17.LiteLab.ps1')}
