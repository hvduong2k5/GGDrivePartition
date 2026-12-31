#requires -Version 7.2
$ErrorActionPreference='Stop';Set-StrictMode -Version 3
if(-not $IsWindows){throw 'BLOCKED: tracked document verification requires the accepted Windows native guard.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/pkg/PKG-01.ps1')
. (Join-Path $repo 'scripts/components/com/COM-13.ps1')
function Must([bool]$Condition){if(!$Condition){throw 'PKG-06 static document fixture assertion failed.'}}
# Exact repo-local, fixed physical volume and top-down directory checks before
# document metadata. Native read refuses reparse and hardlink, no user files.
$clock=[Diagnostics.Stopwatch]::StartNew()
$root=ConvertTo-Pkg01CanonicalRoot -Root $repo
Must ([string]::Equals($root,$repo,[StringComparison]::Ordinal))
Assert-Pkg01ExistingRoot -Root $root -Clock $clock -TimeoutSeconds 30
$docs=Resolve-Patch02ExactChild -Parent $root -Name 'docs' -Directory $true
$docPath=Resolve-Patch02ExactChild -Parent $docs -Name 'RESTORE.md' -Directory $false
Must (Test-PathWithinWorkspace -Path $docPath -WorkspaceRoot $root)
$reader=Get-Patch02ReaderType
$raw=$reader::ReadBounded($docPath,20000,5000)
$bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw -ExpectedBytes 14216 -Newlines 73 -ExpectedBlob '82f8c29be04b280f048d8b7025113bdf32864b53' -ExpectedSHA256 'f0a0980220ac9d0fd73494f48ace7c19e5cd85e7f5fa7db81b7b56f2101740a2' -Kind 'PKG-06-draft'
$doc=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
$required=@(
    'Chưa phải hướng dẫn cài đặt hay khôi phục đã nghiệm thu.',
    'PKG-06 (#209) đang chờ REST-10 (#185)',
    'cache mới trống',
    'UNKNOWN/BLOCKED',
    'dừng kế hoạch cài lại/gỡ cài đặt/thay config/xóa cache',
    'Cache không phải bản sao lưu đầy đủ',
    'khác phân vùng Windows',
    'ACL hạn chế truy cập',
    'không lưu cạnh ciphertext',
    'Crypt là tùy chọn',
    'giữ riêng khóa/mật khẩu',
    'Stock chính thức',
    'Không cho Stock ghi/xóa/đồng bộ',
    'Windows PowerShell 5.1',
    'Repo CI dùng `pwsh`',
    'Alias cục bộ tồn tại không chứng minh Google OAuth còn hiệu lực hoặc dữ liệu đọc được',
    'Không gửi bất kỳ token, consent URL, nội dung config, mật khẩu, đoạn log OAuth hay transcript',
    'Không dùng tệp CI đã hết hạn hoặc EXE từng bị chặn',
    'không lấy lại từ quarantine',
    'tắt antivirus hay thêm ngoại lệ',
    'Không lưu cơ sở dữ liệu SQLite đang mở',
    'dữ liệu ứng dụng Zalo đang hoạt động',
    'Chưa có bằng chứng khôi phục file thật với cache trống end-to-end trên Windows'
)
foreach($topic in $required){Must ($doc.IndexOf($topic,[StringComparison]::Ordinal) -ge 0)}
# Only the two reviewed fenced examples exist. They are compared as literal
# text; no Invoke-Expression/scriptblock/command evaluation of document.
$blocks=[regex]::Matches($doc,'(?ms)^```([a-z]+)\n(.*?)^```\n')
Must ($blocks.Count -eq 2 -and [regex]::Matches($doc,'(?m)^```').Count -eq 4)
$expectedPowerShell=@'
Get-FileHash -LiteralPath 'C:\Duong Dan\goi-release-da-duyet.zip' -Algorithm SHA256
Get-AuthenticodeSignature -LiteralPath 'C:\Duong Dan\winfsp-phien-ban-da-duyet.msi' |
    Select-Object Status, StatusMessage
'@
$expectedSanitized='LocalAliasVerified=TRUE; OAuthReadOnlyVerified=UNKNOWN; CloudFixtureReadVerified=UNKNOWN; CleanCacheVerified=UNKNOWN; LiteHashMatch=UNKNOWN; StockHashMatch=UNKNOWN; PendingUploadState=UNKNOWN'
Must ([string]::Equals($blocks[0].Groups[1].Value,'powershell',[StringComparison]::Ordinal) -and
      [string]::Equals($blocks[0].Groups[2].Value,(($expectedPowerShell -replace '\r\n',([string][char]10)).TrimEnd([char[]]@([char]13,[char]10))+[char]10),[StringComparison]::Ordinal))
Must ([string]::Equals($blocks[1].Groups[1].Value,'text',[StringComparison]::Ordinal) -and
      [string]::Equals($blocks[1].Groups[2].Value,($expectedSanitized+[char]10),[StringComparison]::Ordinal))
Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds 30
Write-Output 'ACTUAL PKG-06 STATIC DOC FIXTURE: exact canonical Vietnamese RESTORE.md bytes/SHA, required conditional safety topics, exactly read-only hash/signature and sanitized result examples verified. No actual restore, clean-cache recovery, Stock runtime, EXE, installation, account or network. Overall BLOCKED pending REST-10.'
