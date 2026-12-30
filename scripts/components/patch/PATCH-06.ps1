#requires -Version 7.2
# A pure deterministic renderer. No source or work registry is opened or
# changed here. Before applying a block, callers must freshly pass MOD-08
# Test-ModulePathsExist and PATCH-05 Test-RegistryStructure on their authorized
# selected source/work. A generated record is not proof of either gate.
# https://github.com/rclone/rclone/blob/v1.76.1/backend/all/all.go
function Generate-BackendImportBlock {
    <#
    .SYNOPSIS
    Render exactly one Go import declaration with the reviewed upstream
    comment, selected blank backend imports in ordinal order, LF line breaks
    and tabs. No trailing LF (the caller preserves the registry envelope).
    Invalid/ambiguous manifests throw before any code is returned. Duplicates
    are rejected rather than silently removed. Core and Plus are the only
    profiles; the stock upstream list is the reviewed membership reference.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory,Position=0)][AllowNull()][object]$Manifest)
    if ($null -eq $Manifest) { throw 'Backend import manifest is missing.' }
    $fields=if ($Manifest -is [System.Collections.IDictionary]) { @($Manifest.Keys) }
        elseif ($Manifest -is [pscustomobject]) { @($Manifest.PSObject.Properties.Name) }
        else { @() }
    if ($fields.Count -ne 3 -or $fields -cnotcontains 'profile' -or $fields -cnotcontains 'backends' -or $fields -cnotcontains 'commands') {
        throw 'Backend import manifest schema is ambiguous or invalid.'
    }
    if (-not (Test-Mod08ManifestPolicy -Manifest $Manifest)) { throw 'Backend import manifest violates reviewed module policy.' }
    $backends=Get-Mod08ManifestField -Manifest $Manifest -Name 'backends'
    $layout=Get-Patch05PinnedLayout -Kind backend
    $prefix='github.com/rclone/rclone/backend/'
    if ($layout.ImportComment -cne '// Active file systems' -or $layout.Imports.Count -ne 70 -or
        $layout.SHA256 -cne 'e059ee8a99fb77e9a7f8dfbe48a3baf8e2f183c7c81df53877179193a93dfd35') {
        throw 'Backend import membership reference changed; review required.'
    }
    $unique=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $selected=[Collections.Generic.List[string]]::new()
    foreach ($backend in $backends) {
        # The reviewed module policy already rejects disallowed modules.
        # Recheck the full import path membership and a safe literal grammar
        # before emitting any text, protecting against injection and aliases.
        if ($backend -isnot [string] -or $backend -cnotmatch '\A[a-z][a-z0-9]*\z' -or -not $unique.Add($backend)) {
            throw 'Backend module identifier is ambiguous or invalid.'
        }
        $importPath=$prefix+$backend
        if ($layout.Imports -cnotcontains $importPath) { throw 'Selected backend is absent from the pinned upstream registry.' }
        $selected.Add($importPath)
    }
    if ($selected.Count -lt 2 -or $selected.Count -gt 4) { throw 'Backend selection count violates reviewed module policy.' }
    [string[]]$ordered=$selected.ToArray()
    [Array]::Sort($ordered,[StringComparer]::Ordinal)
    $lf=[string][char]10;$tab=[string][char]9
    $builder=[Text.StringBuilder]::new()
    [void]$builder.Append('import (').Append($lf).Append($tab).Append($layout.ImportComment).Append($lf)
    foreach ($importPath in $ordered) {
        [void]$builder.Append($tab).Append('_ "').Append($importPath).Append('"').Append($lf)
    }
    [void]$builder.Append(')')
    $block=$builder.ToString()
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.UTF8Encoding]::new($false,$true).GetBytes($block))).ToLowerInvariant()
    $encoding=[Text.UTF8Encoding]::new($false,$true)
    $importListDigest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($encoding.GetBytes(($ordered -join [char]10)+[char]10))).ToLowerInvariant()
    $envelopeDigest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($encoding.GetBytes($layout.Prefix+$layout.Suffix))).ToLowerInvariant()
    # SourceCommit and AuthenticatedDigest identify the reviewed reference,
    # not a fresh verification result. The actual gate stays with the caller.
    return [pscustomobject][ordered]@{
        Id='PATCH-06';Status='PASS';Stage='complete';Version='v1.76.1';Profile=[string](Get-Mod08ManifestField -Manifest $Manifest -Name 'profile')
        RelativePath='backend/all/all.go';Block=$block;ImportPaths=$ordered
        RegistrySha256=$layout.SHA256;BlockSha256=$digest;SelectedCount=$ordered.Length;ImportCount=$ordered.Length
        ImportListSha256=$importListDigest;EnvelopeSha256=$envelopeDigest
        SourceCommit='90b51bb9bccc1df9ab0edb9524b30345315ab00b'
        AuthenticatedDigest='94a46df7e1d2ba67c0d7f55e00906f70da14010a449507df8c6b85d59a6fb6f2'
        NoPatch=$true;NoBuild=$true;SourceVerified=$false;RuntimeVerified=$false
    }
}
