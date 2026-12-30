#requires -Version 7.2
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/package.ps1')
if (!$IsWindows) {throw 'BLOCKED: actual local Windows README staging fixture required.'}
function Assert-Pkg05Case([bool]$Condition,[string]$Label) {if (!$Condition) {throw "PKG-05 assertion failed: $Label"}}
function Assert-Pkg05Reject([scriptblock]$Action,[string]$Label) {$failed=$false;try{$null=& $Action}catch{$failed=$true};Assert-Pkg05Case $failed $Label}
Assert-Pkg05Case ($null -ne (Get-Command Generate-Readme -CommandType Function -ErrorAction SilentlyContinue)) 'documented package facade'
$clock=[Diagnostics.Stopwatch]::StartNew()
$template=Get-Pkg05Template -Clock $clock -TimeoutSeconds 30
$text=[Text.UTF8Encoding]::new($false,$true).GetString($template.Bytes)
Assert-Pkg05Case ($template.Bytes.Length -eq 14726 -and $template.SHA256 -ceq 'b93f38a438b350fc5ca6f8c0e906a4b3b4621208a4764c3d8ef839cc4af88573' -and $template.GitBlob -ceq '83d701280b99011be830e6280c44a1dc309b67f9' -and !$text.Contains([char]13) -and $template.Bytes[0] -eq 35) 'actual tracked canonical UTF8 LF user README'
Assert-Pkg05ReadmeText -Text $text
Assert-Pkg05Reject {Assert-Pkg05ReadmeText -Text ($text.Replace('Chưa phải bản phát hành dùng cho dữ liệu thật.',''))} 'missing unverified release caveat refused'
Assert-Pkg05Reject {Assert-Pkg05ReadmeText -Text ($text.Replace('Get-PendingUploadState',''))} 'missing safe pending state instructions refused'
Assert-Pkg05Reject {Assert-Pkg05ReadmeText -Text ($text+[char]10+'access_token=synthetic-fixture-not-a-secret'+[char]10)} 'synthetic embedded credential assignment refused'
Assert-Pkg05Reject {Assert-Pkg05ReadmeText -Text ($text+[char]10+'--rc-no-auth'+[char]10)} 'unauthenticated RC command refused'
Assert-Pkg05Reject {Assert-Pkg05ReadmeText -Text ($text.Replace([string][char]10,([string][char]13+[char]10)))} 'noncanonical CRLF bytes refused in canonical output'
$history=Get-Pkg05AcceptedStageEvidence -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 30
Assert-Pkg05Case ($history.ReportGitBlob -ceq '4e80a83f05ce10780248ac316de3f487ba5c4656' -and $history.FinalRunId -ceq '52823716851') 'exact accepted actual PKG-01 source/final staging evidence'
$fixture=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('ggdp PKG05 '+[Guid]::NewGuid().ToString('N')))).FullName
$lab=[IO.Directory]::CreateDirectory((Join-Path $fixture 'lab')).FullName
$protected=[IO.Directory]::CreateDirectory((Join-Path $fixture 'protected-fixture')).FullName
$sentinel=Join-Path $protected 'untouched.txt'
[IO.File]::WriteAllText($sentinel,'protected synthetic fixture unchanged')
$workspace=New-Workspace -Root (Join-Path $lab 'workspace')
$staging=Join-Path $workspace 'dist/staging'
Assert-Pkg05Case (!(Test-Path -LiteralPath $staging)) 'fresh marked private workspace'
foreach ($bad in @('v1.76.2','v1.76.1-beta','../v1.76.1','v1.76.1:stream')) {
    Assert-Pkg05Reject {Generate-Readme -Version $bad -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)} 'invalid version refused before mutation'
}
foreach ($badName in @('stock','Plus')) {
    Assert-Pkg05Reject {Generate-Readme -Version v1.76.1 -Profile $badName -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)} 'invalid/case profile refused'
}
Assert-Pkg05Reject {Generate-Readme -Version v1.76.1 -Profile plus -WorkspaceRoot $workspace -LabRoot $fixture -ProtectedRoots @($protected)} 'protected overlap refused'
Assert-Pkg05Reject {Generate-Readme -Version v1.76.1 -Profile plus -WorkspaceRoot ($workspace+'\..') -LabRoot $lab -ProtectedRoots @($protected)} 'unsafe workspace alias refused'
Assert-Pkg05Case (!(Test-Path -LiteralPath $staging)) 'all invalid calls made no new stage'
# Earlier package stage contains synthetic file, not touched by Generate-Readme.
$older=New-PackageStagingDirectory -Version v1.76.1 -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
$priorFile=Join-Path $older.Path 'prior-fixture.txt';[IO.File]::WriteAllText($priorFile,'prior synthetic bytes')
$priorHash=(Get-Sha256 -Path $priorFile)
$plus=Generate-Readme -Version v1.76.1 -Profile plus -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
$core=Generate-Readme -Version v1.76.1 -Profile core -WorkspaceRoot $workspace -LabRoot $lab -ProtectedRoots @($protected)
Assert-Pkg05Case ($plus.StagingId -cne $core.StagingId -and $plus.StagingId -cne $older.StagingId -and $core.StagingId -cne $older.StagingId) 'independent fresh UUID stages'
foreach ($one in @($plus,$core)) {
    Assert-Pkg05Case ($one.Id -ceq 'PKG-05' -and $one.Status -ceq 'PASS' -and $one.Stage -ceq 'complete' -and $one.Tag -ceq 'v1.76.1' -and
        $one.RelativePath -ceq ('dist/staging/v1.76.1/'+$one.Profile+'/'+$one.StagingId+'/README-user.md') -and
        $one.TemplateGitBlob -ceq $template.GitBlob -and $one.Bytes -eq $template.Bytes.Length -and $one.Sha256 -ceq $template.SHA256 -and
        $one.TemplateSafetyVerified -and $one.ExactCopyVerified -and $one.NoOverwrite -and $one.NoDelete -and $one.NoExecutableRun -and $one.NoExecutableCopy -and
        $one.NoOAuth -and $one.NoRealDrive -and $one.NoInstall -and $one.NoCacheOrCredentialCopy -and $one.NoPackagePublished -and $one.NoSignatureClaim) 'actual independent scope-safe README receipt'
    $directory=[IO.Path]::GetDirectoryName($one.Path)
    Assert-Pkg05Case (@([IO.Directory]::EnumerateFileSystemEntries($directory)).Count -eq 1 -and (Get-Sha256 -Path $one.Path) -ceq $template.SHA256) 'actual stage contains only matching README'
    $actual=[IO.File]::ReadAllBytes($one.Path)
    Assert-Pkg05Case ([Convert]::ToBase64String($actual) -ceq [Convert]::ToBase64String($template.Bytes)) 'independent exact file bytes readback'
}
Assert-Pkg05Case ((Get-Sha256 -Path $priorFile) -ceq $priorHash -and [IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture unchanged') 'prior stage and protected sentinel unchanged'
# Internal independent stage guard refuses forged path and unexpected old entry.
$forgedFields=[ordered]@{}
foreach ($property in $older.PSObject.Properties) {$forgedFields[$property.Name]=$property.Value}
$forgedFields['Path']=$protected;$forged=[pscustomobject]$forgedFields
Assert-Pkg05Reject {Resolve-Pkg05FreshStage -Receipt $forged -WorkspaceRoot $workspace -Version v1.76.1 -ProfileName plus -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10} 'forged stage path refused'
Assert-Pkg05Reject {Assert-Pkg05StageFiles -Stage $older.Path -Expected @() -WorkspaceRoot $workspace -Clock ([Diagnostics.Stopwatch]::StartNew()) -TimeoutSeconds 10} 'earlier nonempty stage cannot be reused'
Assert-Pkg05Case ((Get-Sha256 -Path $priorFile) -ceq $priorHash -and [IO.File]::ReadAllText($sentinel) -ceq 'protected synthetic fixture unchanged') 'negative checks left bytes intact'
# Only safe relative paths and actual doc digest; no credential or private drive.
$observed=@(foreach ($one in @($plus,$core)) {
    [ordered]@{Profile=$one.Profile;RelativePath=$one.RelativePath;StagingId=$one.StagingId;Bytes=$one.Bytes;Sha256=$one.Sha256;TemplateGitBlob=$one.TemplateGitBlob;ExactCopyVerified=$one.ExactCopyVerified;NoOverwrite=$one.NoOverwrite;NoDelete=$one.NoDelete;NoExecutableRun=$one.NoExecutableRun;NoOAuth=$one.NoOAuth;NoRealDrive=$one.NoRealDrive;NoInstall=$one.NoInstall;NoPackagePublished=$one.NoPackagePublished;NoSignatureClaim=$one.NoSignatureClaim}
})
[pscustomobject][ordered]@{Id='PKG-05';Status='PASS';Stage='complete';ActualReadmeCopies=$observed;DistinctStageUUIDs=$true;PriorStageUnchanged=$true;ProtectedSentinelUnchanged=$true;BeginnerSafetySectionsVerified=$true;TemplateGitBlob=$template.GitBlob;TemplateSHA256=$template.SHA256;StagingEvidence=$history;NoCacheOrCredentialCopy=$true;NoExecutableRun=$true;NoInstall=$true;NoRealOAuth=$true;NoRealDrive=$true;NoPackagePublished=$true;MountRuntimeVerified=$false;UserInstallVerified=$false} | ConvertTo-Json -Depth 8 -Compress
'ACTUAL PKG-05 PASS: fresh isolated Core/Plus stage README files byte-identical to reviewed Vietnamese guide; caveat/secret/path refusal, prior and protected synthetic data unchanged. No installer, EXE, OAuth, Drive, mount, release or user data tested.'
# Disposable hosted fixture is retained until VM disposal; no recursive cleanup.
