#requires -Version 7.2
# Validate exact reviewed import registry structure before any thin patch.
# No upstream Go code is built or run; PATCH-04 uses its own trusted AST helper.
. (Join-Path $PSScriptRoot 'PATCH-01.ps1')
. (Join-Path $PSScriptRoot 'PATCH-02.ps1')
. (Join-Path $PSScriptRoot 'PATCH-04.ps1')
function New-Patch05Layout {
    param([string]$PackageComment,[string]$ImportComment,[string[]]$Imports)
    $lf=[string][char]10;$tab=[string][char]9
    $prefix=$PackageComment+$lf+'package all'+$lf+$lf
    $suffix=$lf
    $group='import ('+$lf+$tab+$ImportComment+$lf
    foreach ($name in $Imports) { $group+=$tab+'_ "'+$name+'"'+$lf }
    $group+=')'
    $text=$prefix+$group+$suffix
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($text)
    [pscustomobject]@{
        PackageComment=$PackageComment;ImportComment=$ImportComment;Imports=$Imports
        Prefix=$prefix;Suffix=$suffix;Group=$group;Text=$text;Bytes=$bytes.Length
        SHA256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    }
}
function Get-Patch05PinnedLayout {
    param([ValidateSet('backend','cmd')][string]$Kind)
    # Exact ordered path lists from official v1.76.1 commit
    # 90b51bb9bccc1df9ab0edb9524b30345315ab00b; validate canonical reconstructed
    # bytes against the accepted inventory and locator SHA pins below.
    $modulePrefix='github.com/rclone/rclone/'
    if ($Kind -ceq 'backend') {
        $names='backend/alias backend/archive backend/azureblob backend/azurefiles backend/b2 backend/box backend/cache backend/chunker backend/cloudinary backend/combine backend/compress backend/crypt backend/doi backend/dosya backend/drime backend/drive backend/dropbox backend/fichier backend/filefabric backend/filelu backend/filen backend/filescom backend/ftp backend/gofile backend/googlecloudstorage backend/googlephotos backend/hasher backend/hdfs backend/hidrive backend/http backend/huaweidrive backend/iclouddrive backend/imagekit backend/internetarchive backend/internxt backend/jottacloud backend/kdrive backend/koofr backend/linkbox backend/local backend/mailru backend/mega backend/memory backend/netstorage backend/onedrive backend/opendrive backend/oracleobjectstorage backend/pcloud backend/pikpak backend/pixeldrain backend/premiumizeme backend/protondrive backend/putio backend/qingstor backend/quatrix backend/s3 backend/seafile backend/sftp backend/shade backend/sharefile backend/sia backend/smb backend/storj backend/sugarsync backend/swift backend/ulozto backend/union backend/webdav backend/yandex backend/zoho'.Split(' ')
        $packageComment='// Package all imports all the backends';$importComment='// Active file systems'
        $pin='e059ee8a99fb77e9a7f8dfbe48a3baf8e2f183c7c81df53877179193a93dfd35';$length=3309
    } else {
        $names='cmd cmd/about cmd/archive cmd/archive/create cmd/archive/extract cmd/archive/list cmd/authorize cmd/backend cmd/bisync cmd/cachestats cmd/cat cmd/check cmd/checksum cmd/cleanup cmd/cmount cmd/config cmd/convmv cmd/copy cmd/copyto cmd/copyurl cmd/cryptcheck cmd/cryptdecode cmd/dedupe cmd/delete cmd/deletefile cmd/genautocomplete cmd/gendocs cmd/gitannex cmd/gui cmd/hashsum cmd/index cmd/link cmd/listremotes cmd/ls cmd/lsd cmd/lsf cmd/lsjson cmd/lsl cmd/md5sum cmd/mkdir cmd/mount cmd/mount2 cmd/move cmd/moveto cmd/ncdu cmd/nfsmount cmd/obscure cmd/purge cmd/rc cmd/rcat cmd/rcd cmd/reveal cmd/rmdir cmd/rmdirs cmd/selfupdate cmd/serve cmd/serve/dlna cmd/serve/docker cmd/serve/ftp cmd/serve/http cmd/serve/nfs cmd/serve/restic cmd/serve/s3 cmd/serve/sftp cmd/serve/webdav cmd/settier cmd/sha1sum cmd/size cmd/sync cmd/test cmd/test/changenotify cmd/test/histogram cmd/test/info cmd/test/makefiles cmd/test/memory cmd/touch cmd/tree cmd/version'.Split(' ')
        $packageComment='// Package all imports all the commands';$importComment='// Active commands'
        $pin='11e0282f2441fd9cde5dcc2944436a36ef23eee6ff1ea65deda4673f4652ebe5';$length=3372
    }
    $imports=[string[]]@($names | ForEach-Object { $modulePrefix+$_ })
    $layout=New-Patch05Layout -PackageComment $packageComment -ImportComment $importComment -Imports $imports
    if ($layout.SHA256 -cne $pin -or $layout.Bytes -ne $length) { throw 'Reviewed registry layout and accepted byte pin disagree.' }
    return $layout
}
function Get-Patch05ByteText {
    param([byte[]]$Bytes,[int]$Start,[int]$End)
    if ($Start -lt 0 -or $End -lt $Start -or $End -gt $Bytes.Length) { throw 'Invalid AST byte range.' }
    return [Text.UTF8Encoding]::new($false,$true).GetString($Bytes,$Start,$End-$Start)
}
function Assert-Patch05RegistryShape {
    # Internal fixture-capable validator. The public function supplies only
    # reviewed fixed pins; synthetic tests may authenticate their own fixture
    # bytes to exercise malformed structure separately from byte-pin failures.
    param([string]$Path,[object]$Layout,[string]$FileDigest,[int]$FileBytes,[ValidateRange(1,120)][int]$TimeoutSeconds=45)
    $item=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $item.LinkType -or $item.Length -ne $FileBytes -or $item.Length -lt 1 -or $item.Length -gt 64KB) { throw 'Unsafe registry file type or size.' }
    $guard=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
        if ($guard.Length -ne $FileBytes) { throw 'Registry length changed.' }
        # PATCH-02's bounded native reader denies reparse/hardlink handles.
        $observed=Read-Patch02ExactFile -Path $Path -ExpectedSHA256 $FileDigest -ExpectedBytes $FileBytes -TimeoutSeconds 5
        $sourceBytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($observed.Text)
        $ast=Read-RegistryImports -Path $Path -TimeoutSeconds $TimeoutSeconds
        if ($ast.Package -cne 'all' -or $ast.ImportDeclCount -ne 1 -or $ast.OtherDeclCount -ne 0 -or $ast.SourceLength -ne $sourceBytes.Length) {
            throw 'Unexpected registry package, import declaration count, other declaration or source length.'
        }
        $specs=@($ast.Imports)
        if ($specs.Count -ne $Layout.Imports.Count -or $specs.Count -lt 2) { throw 'Missing or additional registry imports.' }
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $declStart=[int]$specs[0].DeclStartOffset;$declEnd=[int]$specs[0].DeclEndOffset
        $previousEnd=$declStart
        for ($i=0;$i -lt $specs.Count;$i++) {
            $spec=$specs[$i];$expectedName=$Layout.Imports[$i]
            if ($spec.Alias -cne '_' -or $spec.Path -cne $expectedName -or -not $seen.Add([string]$spec.Path)) {
                throw 'Registry alias, duplicate, path, or reviewed import order changed.'
            }
            if ($spec.DeclStartOffset -ne $declStart -or $spec.DeclEndOffset -ne $declEnd -or
                $spec.StartOffset -lt $previousEnd -or $spec.PathStartOffset -le $spec.StartOffset -or
                $spec.PathEndOffset -le $spec.PathStartOffset -or $spec.EndOffset -ne $spec.PathEndOffset -or $spec.EndOffset -gt $declEnd) {
                throw 'Unexpected registry import AST byte ranges.'
            }
            if ((Get-Patch05ByteText -Bytes $sourceBytes -Start $spec.PathStartOffset -End $spec.PathEndOffset) -cne ('"'+$expectedName+'"') -or
                (Get-Patch05ByteText -Bytes $sourceBytes -Start $spec.StartOffset -End $spec.EndOffset) -cne ('_ "'+$expectedName+'"')) {
                throw 'Registry literal spelling or import spec changed.'
            }
            $previousEnd=$spec.EndOffset
        }
        $comments=@($ast.Comments)
        foreach ($comment in $comments) {
            if ($comment.Text -cmatch '(?m)^\s*(?://\s*(?:go:|\+build|line\s)|/\*line\s)') {
                throw 'Unexpected Go build constraint or directive.'
            }
            if ((Get-Patch05ByteText -Bytes $sourceBytes -Start $comment.StartOffset -End $comment.EndOffset) -cne $comment.Text) {
                throw 'Comment raw byte range changed.'
            }
        }
        if ($comments.Count -ne 2 -or $comments[0].Text -cne $Layout.PackageComment -or $comments[1].Text -cne $Layout.ImportComment -or
            $comments[0].EndOffset -gt $declStart -or $comments[1].StartOffset -le $declStart -or $comments[1].EndOffset -gt $specs[0].StartOffset) {
            throw 'Reviewed registry comments or placement changed.'
        }
        # Explicit envelope and grouped import checks. The exact prefix/suffix
        # are intentionally not normalized: outside-import changes require
        # review, including comments, directives, and formatting.
        if ((Get-Patch05ByteText -Bytes $sourceBytes -Start 0 -End $declStart) -cne $Layout.Prefix -or
            (Get-Patch05ByteText -Bytes $sourceBytes -Start $declEnd -End $sourceBytes.Length) -cne $Layout.Suffix -or
            (Get-Patch05ByteText -Bytes $sourceBytes -Start $declStart -End $declEnd) -cne $Layout.Group -or
            $observed.Text -cne $Layout.Text) { throw 'Registry structure or non-import envelope changed.' }
        $listBytes=[Text.UTF8Encoding]::new($false,$true).GetBytes(($Layout.Imports -join [char]10)+[char]10)
        $envelopeBytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($Layout.Prefix+$Layout.Suffix)
        return [pscustomobject]@{Package='all';ImportCount=$specs.Count;ImportDeclCount=$ast.ImportDeclCount;OtherDeclCount=$ast.OtherDeclCount
            CommentCount=$comments.Count;BlankImportsOnly=$true;BuildConstraints=$false;ExactReviewedLayout=$true;RegistrySha256=$observed.SHA256;Bytes=$sourceBytes.Length
            ImportListSha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($listBytes)).ToLowerInvariant()
            EnvelopeSha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($envelopeBytes)).ToLowerInvariant()
            DeclStartOffset=$declStart;DeclEndOffset=$declEnd}
    } finally { [void]$guard.Dispose() }
}
function Test-RegistryStructure {
    <#
    .SYNOPSIS
    Validate both exact pristine Go import registries in a fresh isolated
    authenticated SRC-12 work copy, before any thin patch. Path selects which
    registry's summary appears at top level; both must pass.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory,Position=0)][ValidateNotNullOrEmpty()][string]$Path,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WorkspaceRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object]$VerifiedCopy,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$LabRoot,
        [Parameter(Mandatory)][ValidateNotNull()][object[]]$ProtectedRoots,
        [ValidateRange(10,120)][int]$TimeoutSeconds=45
    )
    if (-not $IsWindows -or $VerifiedCopy -isnot [pscustomobject] -or $VerifiedCopy.Status -cne 'PASS' -or $VerifiedCopy.Id -cne 'SRC-12' -or
        $VerifiedCopy.Profile -cnotin @('core','plus') -or $VerifiedCopy.Version -cne 'v1.76.1') {
        throw 'Genuine successful SRC-12 copy receipt required.'
    }
    $workspace=ConvertTo-Src05LocalPath -RawPath $WorkspaceRoot
    $chosenPath=ConvertTo-Src05LocalPath -RawPath $Path
    $work=[IO.Path]::Combine($workspace,'work',[string]$VerifiedCopy.Profile,[string]$VerifiedCopy.Version)
    $original=[IO.Path]::Combine($workspace,'upstream',[string]$VerifiedCopy.Version)
    $expectedBackend=[IO.Path]::Combine($work,'backend','all','all.go')
    $expectedCommand=[IO.Path]::Combine($work,'cmd','all','all.go')
    if ($VerifiedCopy.Destination -cne $work -or $VerifiedCopy.Source -cne $original -or
        ($chosenPath -cne $expectedBackend -and $chosenPath -cne $expectedCommand)) { throw 'Select an exact registry path in the verified work copy.' }
    # Accepted locators establish fixed-local isolation, exact path casing, copy
    # receipt, official archive/registry pin and Windows static command facts.
    $backend=Locate-BackendRegistry -Source $work -WorkspaceRoot $workspace -VerifiedCopy $VerifiedCopy -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 60
    $command=Locate-CommandRegistry -Source $work -WorkspaceRoot $workspace -VerifiedCopy $VerifiedCopy -LabRoot $LabRoot -ProtectedRoots $ProtectedRoots -TimeoutSeconds 10
    $backendLayout=Get-Patch05PinnedLayout -Kind backend;$commandLayout=Get-Patch05PinnedLayout -Kind cmd
    if ($backend.Id -cne 'PATCH-01' -or $backend.Status -cne 'PASS' -or $backend.Path -cne $expectedBackend -or
        $backend.RegistrySha256 -cne $backendLayout.SHA256 -or $backend.Bytes -ne $backendLayout.Bytes -or $backend.PackageName -cne 'all' -or
        $backend.AuthenticatedDigest -cne $VerifiedCopy.AuthenticatedDigest -or $backend.SourceCommit -cne $VerifiedCopy.Commit -or $backend.NoPatch -ne $true -or
        $backend.Profile -cne $VerifiedCopy.Profile -or $backend.Version -cne $VerifiedCopy.Version -or
        $command.Id -cne 'PATCH-02' -or $command.Status -cne 'PASS' -or $command.Path -cne $expectedCommand -or
        $command.SHA256 -cne $commandLayout.SHA256 -or $command.Bytes -ne $commandLayout.Bytes -or $command.Package -cne 'all' -or
        $command.RegistryUnconditional -ne $true -or $command.AuthenticatedDigest -cne $VerifiedCopy.AuthenticatedDigest -or $command.UpstreamCommit -cne $VerifiedCopy.Commit -or
        $command.Profile -cne $VerifiedCopy.Profile -or $command.Tag -cne $VerifiedCopy.Version -or $command.SourceMutated -ne $false -or $command.BuildExecuted -ne $false) {
        throw 'Verified registry locator records disagree with reviewed pins.'
    }
    # Backend locator already checked original registry and local signed
    # archive byte pin. Independently confirm exact pristine original command
    # registry, with the accepted hardlink-aware native reader.
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $origCmd=Get-Patch01ExactChild -Directory $original -Name 'cmd' -RequireDirectory $true -Timer $timer -TimeoutSeconds 30
    $origAll=Get-Patch01ExactChild -Directory $origCmd -Name 'all' -RequireDirectory $true -Timer $timer -TimeoutSeconds 30
    $origPath=Get-Patch01ExactChild -Directory $origAll -Name 'all.go' -RequireDirectory $false -Timer $timer -TimeoutSeconds 30
    $null=Read-Patch02ExactFile -Path $origPath -ExpectedSHA256 $commandLayout.SHA256 -ExpectedBytes $commandLayout.Bytes -TimeoutSeconds 5
    foreach ($registryPath in @($expectedBackend,$expectedCommand)) {
        $parent=[IO.Path]::GetDirectoryName($registryPath);$count=0
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($parent)) {
            $count++;if ($count -gt 1 -or $entry -cne $registryPath) { throw 'Unexpected alternate registry directory entry.' }
        }
        if ($count -ne 1) { throw 'Registry directory changed.' }
    }
    $backendResult=Assert-Patch05RegistryShape -Path $expectedBackend -Layout $backendLayout -FileDigest $backendLayout.SHA256 -FileBytes $backendLayout.Bytes -TimeoutSeconds $TimeoutSeconds
    $commandResult=Assert-Patch05RegistryShape -Path $expectedCommand -Layout $commandLayout -FileDigest $commandLayout.SHA256 -FileBytes $commandLayout.Bytes -TimeoutSeconds $TimeoutSeconds
    $selected=if ($chosenPath -ceq $expectedBackend) {$backendResult} else {$commandResult}
    $relative=if ($chosenPath -ceq $expectedBackend) {'backend/all/all.go'} else {'cmd/all/all.go'}
    return [pscustomobject]@{Id='PATCH-05';Status='PASS';Stage='complete';Path=$chosenPath;RelativePath=$relative;Package='all'
        RegistrySha256=$selected.RegistrySha256;Bytes=$selected.Bytes;ImportCount=$selected.ImportCount
        ImportDeclCount=$selected.ImportDeclCount;OtherDeclCount=$selected.OtherDeclCount
        Backend=$backendResult;Command=$commandResult;Profile=$VerifiedCopy.Profile;Version=$VerifiedCopy.Version
        SourceCommit=$VerifiedCopy.Commit;AuthenticatedDigest=$VerifiedCopy.AuthenticatedDigest
        BothReviewed=$true;NoPatch=$true;NoBuild=$true;Reason=$null}
}
