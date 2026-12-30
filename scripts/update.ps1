# ENV-09 facade: only load its trusted package component files, never invoke a task.
$__ggdpFacadeRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
. (Join-Path $__ggdpFacadeRoot 'scripts/component-loader.ps1')
foreach ($__ggdpFacadeFile in @(Get-GgdpComponentFiles -Directory (Join-Path $__ggdpFacadeRoot 'scripts/components/com') -Prefix 'COM')) {
    . $__ggdpFacadeFile
}
foreach ($__ggdpFacadeFile in @(Get-GgdpComponentFiles -Directory (Join-Path $__ggdpFacadeRoot 'scripts/components/upd') -Prefix 'UPD')) {
    . $__ggdpFacadeFile
}
foreach ($__ggdpFacadeFile in @(Get-GgdpComponentFiles -Directory (Join-Path $__ggdpFacadeRoot 'scripts/components/auto') -Prefix 'AUTO')) {
    . $__ggdpFacadeFile
}
Remove-Variable -Name __ggdpFacadeRoot,__ggdpFacadeFile -ErrorAction SilentlyContinue
