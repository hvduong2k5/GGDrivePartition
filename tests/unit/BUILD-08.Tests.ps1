#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/env.ps1')
. (Join-Path $repo 'scripts/build.ps1')
if (-not $IsWindows) { throw 'BLOCKED: BUILD-08 requires Windows local fixture lab.' }
function Assert([bool]$Condition) { if (-not $Condition) { throw 'BUILD-08 assertion failed.' } }
function Assert-Throws([scriptblock]$Action) {
    try { $null=& $Action } catch { return }
    throw 'Expected terminating BUILD-08 fixture guard rejection.'
}
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp BUILD08 '+[Guid]::NewGuid().ToString('N')))).FullName
try {
    $lab=[IO.Directory]::CreateDirectory((Join-Path $fixture 'lab')).FullName
    $protected=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected-fixture')).FullName
    $sentinel=Join-Path $protected 'sentinel.txt'
    [IO.File]::WriteAllText($sentinel,'protected synthetic fixture remains unchanged')
    $workspace=New-Workspace -Root (Join-Path $lab 'workspace')
    $scope=Resolve-Build08Scope -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
    # Approved exact checkout normalization accepts only canonical LF or
    # complete CRLF. Synthetic bytes exercise mutation and mixed rejection.
    $textFixture="a"+[char]10+"b"+[char]10+"c"+[char]10
    $lf=[Text.Encoding]::UTF8.GetBytes($textFixture)
    $crlf=[Text.Encoding]::UTF8.GetBytes($textFixture.Replace([string][char]10,([string][char]13+[char]10)))
    $mixed=[Text.Encoding]::UTF8.GetBytes("a"+[char]13+[char]10+"b"+[char]10+"c"+[char]10)
    $blob=Get-Patch10GitBlobIdentity -Bytes $lf
    $sha=([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($lf))).ToLowerInvariant()
    foreach ($checkout in @([pscustomobject]@{Bytes=$lf},[pscustomobject]@{Bytes=$crlf})) {
        $canonical=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $checkout.Bytes -ExpectedBytes $lf.Length -Newlines 3 -ExpectedBlob $blob -ExpectedSHA256 $sha -Kind 'BUILD-08-fixture'
        Assert ([Convert]::ToBase64String($canonical) -ceq [Convert]::ToBase64String($lf))
    }
    Assert-Throws { ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $mixed -ExpectedBytes $lf.Length -Newlines 3 -ExpectedBlob $blob -ExpectedSHA256 $sha -Kind 'BUILD-08-fixture' }
    $altered=[byte[]]$lf.Clone();$altered[0]=90
    Assert-Throws { ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $altered -ExpectedBytes $lf.Length -Newlines 3 -ExpectedBlob $blob -ExpectedSHA256 $sha -Kind 'BUILD-08-fixture' }
    Write-Output 'PASS fixture only: exact LF/full CRLF accepted, mixed and altered report bytes refused.'
    # Non-executable data deliberately named .exe only to exercise exact
    # path/size/read logic. Never execute or claim actual artifact PASS.
    $bytes=[Text.Encoding]::UTF8.GetBytes('BUILD-08 fixture bytes, NOT a real executable.')
    $expected=([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))).ToLowerInvariant()
    $names=@('stock','core','plus')
    foreach ($name in $names) {
        $path=[IO.Path]::GetFullPath((Join-Path $scope (Get-Build08ProfilePath -Profile $name)))
        $missing=Get-Build08FileFacts -Path $path -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 $expected -TimeoutSeconds 5
        Assert (-not $missing.Exists -and -not $missing.Match -and $missing.Bytes -eq 0)
        [IO.File]::WriteAllBytes($path,[byte[]]::new(0))
        $empty=Get-Build08FileFacts -Path $path -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 $expected -TimeoutSeconds 5
        Assert ($empty.Exists -and -not $empty.Match -and $empty.Bytes -eq 0)
        [IO.File]::WriteAllBytes($path,$bytes)
        $facts=Get-Build08FileFacts -Path $path -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 $expected -TimeoutSeconds 5
        Assert ($facts.Exists -and $facts.Match -and $facts.Bytes -eq $bytes.Length -and $facts.Sha256 -ceq $expected)
        $wrong=Get-Build08FileFacts -Path $path -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 ('0'*64) -TimeoutSeconds 5
        Assert ($wrong.Exists -and -not $wrong.Match -and $wrong.Sha256 -ceq $expected)
    }
    Write-Output 'PASS fixture only: exact three file paths, absent/empty/synthetic matched bytes and same-size digest mismatch; no actual artifact proof.'

    $stock=[IO.Path]::GetFullPath((Join-Path $scope 'dist/rclone-stock.exe'))
    Assert-Throws { Get-Build08FileFacts -Path ($stock+':ads') -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 $expected }
    Assert-Throws { Get-Build08FileFacts -Path $sentinel -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 $expected }
    Assert-Throws { Get-Build08FileFacts -Path ($scope+'\dist\..\dist\rclone-stock.exe') -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 $expected }
    Assert-Throws { Resolve-Build08Scope -WorkspaceRoot $workspace -LabRoot $fixture -ProtectedRoots @($protected) }
    # Protect a real junction fixture. Delete only the disposable junction,
    # never its target or user's files.
    $core=[IO.Path]::GetFullPath((Join-Path $scope 'dist/rclone-lite-core.exe'))
    [IO.File]::Delete($core)
    [void](New-Item -ItemType Junction -Path $core -Target $protected -ErrorAction Stop)
    try {
        Assert-Throws { Get-Build08FileFacts -Path $core -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 $expected }
        Assert ([IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture remains unchanged')
    } finally { [IO.Directory]::Delete($core,$false) }
    [IO.File]::WriteAllBytes($core,$bytes)
    Write-Output 'PASS fixture only: unsafe ADS/traversal/outside scope/overlap and junction refused.'

    # Actual accepted stock receipt is already present in main. Synthetic
    # bytes must never be accepted as the stock artifact.
    $stockPin=Get-Build08AcceptedArtifact -Profile stock
    Assert ($stockPin.Id -ceq 'BUILD-05' -and $stockPin.Bytes -eq 84347392 -and $stockPin.ArtifactId -ceq '18251199063')
    $actualCheck=Test-ExecutableExists -Path $stock -WorkspaceRoot $scope -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 5
    Assert ($actualCheck.Status -ceq 'FAIL' -and $actualCheck.Bytes -eq $bytes.Length -and $actualCheck.NoExecution -and -not $actualCheck.RuntimeVerified)
    foreach ($name in @('core','plus')) {
        $pin=Get-Build08AcceptedArtifact -Profile $name
        $actualPath=[IO.Path]::GetFullPath((Join-Path $scope $pin.Artifact))
        $actualCheck=Test-ExecutableExists -Path $actualPath -WorkspaceRoot $scope -LabRoot $lab -ProtectedRoots @($protected) -TimeoutSeconds 5
        Assert ($actualCheck.Status -ceq 'FAIL' -and $actualCheck.Bytes -eq $bytes.Length -and $actualCheck.NoExecution)
    }
    Write-Output 'PASS fixture only: all three accepted build receipts refuse synthetic EXE bytes.'
    # Real hardlink fixture inside selected lab: refuse before reading bytes.
    [IO.File]::Delete($core)
    [void](New-Item -ItemType HardLink -Path $core -Target $sentinel -ErrorAction Stop)
    try {
        Assert-Throws { Get-Build08FileFacts -Path $core -WorkspaceRoot $scope -ExpectedBytes $bytes.Length -ExpectedSha256 $expected }
        Assert ([IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture remains unchanged')
    } finally { [IO.File]::Delete($core) }
    # Actual Windows async FileStream, not just MemoryStream/null stream.
    # Exact receipt count catches leaked VoidTaskResult pipeline objects.
    $copyPath=Join-Path $scope 'work/copy-async.fixture'
    $inputStream=[IO.MemoryStream]::new($bytes,$false)
    $outputStream=[IO.FileStream]::new($copyPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None,4096,$true)
    $copyCts=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(5))
    try {
        $copyReceipt=Copy-Build08ExactStream -InputStream $inputStream -OutputStream $outputStream -ExpectedBytes $bytes.Length -ExpectedSha256 $expected -CancellationToken $copyCts.Token
        Assert (@($copyReceipt).Count -eq 1 -and $copyReceipt -is [pscustomobject] -and $copyReceipt.Bytes -eq $bytes.Length -and $copyReceipt.Sha256 -ceq $expected)
        $outputStream.Flush($true)
    } finally { $inputStream.Dispose();$outputStream.Dispose();$copyCts.Dispose() }
    Assert ((Get-Sha256 -Path $copyPath) -ceq $expected)
    # Short/long/digest/cancel/write error diagnostic fixtures: safe counts,
    # completed digest only; no partial-hash claim.
    foreach ($case in @('short','long','digest','cancel','write')) {
        $inputStream=[IO.MemoryStream]::new($bytes,$false)
        $outputStream=[IO.MemoryStream]::new()
        $copyCts=[Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(5))
        $wantBytes=$bytes.Length;$wantSha=$expected
        if ($case -ceq 'short') { $wantBytes++ }
        elseif ($case -ceq 'long') { $wantBytes-- }
        elseif ($case -ceq 'digest') { $wantSha='0'*64 }
        elseif ($case -ceq 'cancel') { $copyCts.Cancel() }
        elseif ($case -ceq 'write') { $outputStream.Dispose() }
        $diagnostic=$null
        try {
            $null=Copy-Build08ExactStream -InputStream $inputStream -OutputStream $outputStream -ExpectedBytes $wantBytes -ExpectedSha256 $wantSha -CancellationToken $copyCts.Token
        } catch { $diagnostic=Get-Build08CopyDiagnostic -Exception $_.Exception }
        finally { $inputStream.Dispose();$outputStream.Dispose();$copyCts.Dispose() }
        Assert ($null -ne $diagnostic -and $diagnostic.ExpectedBytes -eq $wantBytes -and $diagnostic.ExpectedSha256 -ceq $wantSha)
        switch -CaseSensitive ($case) {
            'short' { Assert ($diagnostic.Code -ceq 'short-input' -and $diagnostic.ReadBytes -eq $bytes.Length -and $null -eq $diagnostic.ActualSha256) }
            'long' { Assert ($diagnostic.Code -ceq 'long-input' -and $diagnostic.ReadBytes -eq $wantBytes -and $null -eq $diagnostic.ActualSha256) }
            'digest' { Assert ($diagnostic.Code -ceq 'digest-mismatch' -and $diagnostic.ReadBytes -eq $bytes.Length -and $diagnostic.WrittenBytes -eq $bytes.Length -and $diagnostic.ActualSha256 -ceq $expected) }
            'cancel' { Assert ($diagnostic.Kind -ceq 'deadline' -and $diagnostic.ReadBytes -eq 0 -and $null -eq $diagnostic.ActualSha256) }
            'write' { Assert ($diagnostic.Phase -ceq 'write' -and $diagnostic.WrittenBytes -eq 0 -and $null -eq $diagnostic.ActualSha256) }
        }
    }
    Write-Output 'PASS fixture only: actual asynchronous Windows FileStream returned one exact receipt; short/long/digest/deadline/write errors report bounded safe facts.'
    # Isolated synthetic ZIP member safety fixture, never an accepted EXE.
    $zipDir=[IO.Directory]::CreateDirectory((Join-Path $scope 'work/artifact-zips')).FullName
    $zipPath=Join-Path $zipDir 'core.zip'
    function New-SyntheticZip([string]$Member) {
        $file=[IO.File]::Open($zipPath,'CreateNew','Write','None')
        try {
            $archive=[IO.Compression.ZipArchive]::new($file,[IO.Compression.ZipArchiveMode]::Create,$true)
            try {
                $entry=$archive.CreateEntry($Member)
                $stream=$entry.Open()
                try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
            } finally { $archive.Dispose() }
        } finally { $file.Dispose() }
        [pscustomobject]@{Profile='core';Artifact='dist/rclone-lite-core.exe';ArtifactId='fixture-only';Bytes=$bytes.Length;Sha256=$expected;ArchiveBytes=([IO.FileInfo]::new($zipPath).Length);ArchiveSha256=(Get-Sha256 -Path $zipPath)}
    }
    $badZip=New-SyntheticZip -Member '../rclone-lite-core.exe'
    Assert-Throws { Expand-Build08VerifiedZip -ZipPath $zipPath -WorkspaceRoot $scope -Pin $badZip -TimeoutSeconds 5 }
    Assert (-not [IO.File]::Exists($core))
    [IO.File]::Delete($zipPath)
    $goodZip=New-SyntheticZip -Member 'rclone-lite-core.exe'
    $materialized=Expand-Build08VerifiedZip -ZipPath $zipPath -WorkspaceRoot $scope -Pin $goodZip -TimeoutSeconds 5
    Assert ($materialized.Bytes -eq $bytes.Length -and $materialized.Sha256 -ceq $expected -and $materialized.ArchiveId -ceq 'fixture-only')
    Assert-Throws { Expand-Build08VerifiedZip -ZipPath $zipPath -WorkspaceRoot $scope -Pin $goodZip -TimeoutSeconds 5 }
    Assert ((Get-Sha256 -Path $core) -ceq $expected)
    Write-Output 'PASS fixture only: real hardlink denied; exact single safe synthetic ZIP member validated, traversal and overwrite refused.'
    Assert ([IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture remains unchanged')
    Write-Output 'LIVE SKIP: actual three artifact bytes are separately retrieved only in explicitly approved shared manual hosted artifact lab; #88 cannot close from fixtures.'
} finally { [IO.Directory]::Delete($fixture,$true) }
