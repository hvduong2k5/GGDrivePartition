#requires -Version 7.2
# Exact two reviewed upstream legal notices only, not vendored source bytes.
$script:Pkg07SupplementRepository=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
function Get-Pkg07SupplementPin {
    param([string]$Module,[string]$Version)
    if($Module -ceq 'github.com/onsi/ginkgo' -and $Version -ceq 'v1.16.5'){
        return [pscustomobject]@{Module=$Module;Version=$Version;Repository='onsi/ginkgo';Commit='d38b9d946d52cd175495d30143fbecc5aff98f13';Name='LICENSE'
            Bytes=1062;LF=20;GitBlob='9415ee72c17f87d26fc640a1b198ae12c675704c';Sha256='3da40f6328f42cbc970672f8129e0ecb6e2cc4f5117a072593ba247276354454'
            TagUrl='https://github.com/onsi/ginkgo/blob/v1.16.5/LICENSE';CommitUrl='https://github.com/onsi/ginkgo/blob/d38b9d946d52cd175495d30143fbecc5aff98f13/LICENSE'
            Relative='upstream-supplement/github.com/onsi/ginkgo/v1.16.5/LICENSE'}
    }
    if($Module -ceq 'github.com/smartystreets/goconvey' -and $Version -ceq 'v1.8.1'){
        return [pscustomobject]@{Module=$Module;Version=$Version;Repository='smartystreets/goconvey';Commit='485adb037b3c3c978f3a8e8ad2481d5a4824d9a3';Name='LICENSE.md'
            Bytes=1286;LF=25;GitBlob='99ce426bbaa351c50f05c505e3b787e58f92edbb';Sha256='1781d9a48516850d16ca31d53f15aaea89c588148b1c64c73e3167d0345aa8f2'
            TagUrl='https://github.com/smartystreets/goconvey/blob/v1.8.1/LICENSE.md';CommitUrl='https://github.com/smartystreets/goconvey/blob/485adb037b3c3c978f3a8e8ad2481d5a4824d9a3/LICENSE.md'
            Relative='upstream-supplement/github.com/smartystreets/goconvey/v1.8.1/LICENSE.md'}
    }
    throw 'Only the two independently reviewed exact module-version legal notices are authorized.'
}
function Get-Pkg07SupplementPlan {
    param([object]$Catalog,[System.Collections.IDictionary]$Requirements,[string[]]$Missing)
    # Signed archive actual run52838738977; refuse unreviewed gaps/version
    # drift. Do not assume test-only or silently waive module obligations.
    $expected=@('github.com/onsi/ginkgo','github.com/smartystreets/goconvey')
    if(@($Missing).Count -eq 0){return @()}
    if($Missing.Count -ne 2 -or @($Missing|Where-Object {$_ -ceq $expected[0]}).Count -ne 1 -or
       @($Missing|Where-Object {$_ -ceq $expected[1]}).Count -ne 1){throw 'Standalone notice gap differs from reviewed exact two modules.'}
    foreach($moduleName in $expected){
        if(-not $Catalog.Modules.ContainsKey($moduleName) -or @($Requirements.Keys) -cnotcontains $moduleName){throw 'Signed vendor/go.mod module missing.'}
        $version=$Catalog.Modules[$moduleName].Version
        if($version -cne $Requirements[$moduleName]){throw 'Signed ordinary/vendor module version mismatch.'}
        Get-Pkg07SupplementPin -Module $moduleName -Version $version
    }
}
function ConvertFrom-Pkg07SupplementCheckoutBytes {
    param([string]$Module,[string]$Version,[byte[]]$Bytes)
    # Original ASCII UTF8 no BOM, original LF and final LF. Only exact
    # canonical LF or complete Git CRLF conversion; restore original bytes.
    $pin=Get-Pkg07SupplementPin -Module $Module -Version $Version
    $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $Bytes -ExpectedBytes $pin.Bytes -Newlines $pin.LF -ExpectedBlob $pin.GitBlob -ExpectedSHA256 $pin.Sha256 -Kind 'PKG-07 reviewed exact notice'
    return ,$canonical
}
function Read-Pkg07SupplementOriginal {
    param([string]$Module,[string]$Version)
    $pin=Get-Pkg07SupplementPin -Module $Module -Version $Version
    $repo=Resolve-Build01Root -Root $script:Pkg07SupplementRepository
    $path=$repo
    $segments=@(('licenses/'+$pin.Relative) -split '/')
    for($i=0;$i -lt $segments.Count;$i++){
        $path=Resolve-Patch02ExactChild -Parent $path -Name $segments[$i] -Directory ($i -lt $segments.Count-1)
    }
    $expect=[IO.Path]::GetFullPath((Join-Path $repo ('licenses/'+$pin.Relative)))
    if($path -cne $expect -or -not (Test-PathWithinWorkspace -Path $path -WorkspaceRoot $repo)){throw 'Exact checked-in upstream notice path unavailable.'}
    $reader=Get-Patch02ReaderType
    $raw=$reader::ReadBounded($path,65536,5000)
    return ,(ConvertFrom-Pkg07SupplementCheckoutBytes -Module $Module -Version $Version -Bytes $raw)
}
function Write-Pkg07Supplement {
    param([string]$Module,[string]$Version,[string]$BundleRoot,[string]$WorkspaceRoot,[Diagnostics.Stopwatch]$Clock,[int]$TimeoutSeconds)
    Assert-Pkg01Deadline -Clock $Clock -TimeoutSeconds $TimeoutSeconds
    $pin=Get-Pkg07SupplementPin -Module $Module -Version $Version
    $work=[IO.Path]::GetDirectoryName($BundleRoot)
    if([IO.Path]::GetFileName($BundleRoot) -cne 'licenses' -or [IO.Path]::GetFileName($work) -cnotmatch '\Apkg07-[0-9a-f]{32}\z' -or
       [IO.Path]::GetDirectoryName($work) -cne [IO.Path]::Combine($WorkspaceRoot,'work') -or
       -not (Test-PathWithinWorkspace -Path $BundleRoot -WorkspaceRoot $WorkspaceRoot)){
        throw 'Fresh owned PKG-07 work license bundle required.'
    }
    $bytes=Read-Pkg07SupplementOriginal -Module $Module -Version $Version
    $destination=[IO.Path]::GetFullPath((Join-Path $BundleRoot $pin.Relative))
    if(-not (Test-PathWithinWorkspace -Path $destination -WorkspaceRoot $BundleRoot)){throw 'Unsafe supplement output.'}
    $parent=[IO.Path]::GetDirectoryName($destination);[void][IO.Directory]::CreateDirectory($parent)
    Assert-Pkg07TreeEntry -Path $parent -Root $BundleRoot -Directory $true
    $out=[IO.File]::Open($destination,'CreateNew','Write','None')
    try{$out.Write($bytes,0,$bytes.Length);$out.Flush($true)}finally{$out.Dispose()}
    $reader=Get-Patch02ReaderType
    $copied=$reader::ReadBounded($destination,65536,5000)
    $actual=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($copied)).ToLowerInvariant()
    if($copied.Length -ne $pin.Bytes -or $actual -cne $pin.Sha256 -or (Get-Patch10GitBlobIdentity -Bytes $copied) -cne $pin.GitBlob){throw 'Verbatim supplemental notice copy mismatch.'}
    [pscustomobject]@{Tree='upstream-supplement';Module=$Module;Version=$Version;SourceRelativePath=$pin.Name;BundlePath=$pin.Relative
        Bytes=$copied.Length;Sha256=$actual;GitBlob=$pin.GitBlob;Commit=$pin.Commit;Repository=$pin.Repository;OfficialTagUrl=$pin.TagUrl;OfficialCommitUrl=$pin.CommitUrl
        OriginalLineEndings='LF';OriginalLFCount=$pin.LF;ExactTagCommitNoticeReviewed=$true;NotFromSignedVendorArchive=$true;ExactOriginalBytesCopied=$true}
}
