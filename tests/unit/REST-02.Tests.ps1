#requires -Version 7.2
$ErrorActionPreference='Stop';Set-StrictMode -Version 3
if(-not $IsWindows){throw 'BLOCKED: tracked document verification requires the accepted Windows native guard.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
. (Join-Path $repo 'scripts/components/pkg/PKG-01.ps1')
. (Join-Path $repo 'scripts/components/com/COM-13.ps1')
function Must-Rest02([bool]$Condition){if(-not $Condition){throw 'REST-02 static document fixture assertion failed.'}}
$clock=[Diagnostics.Stopwatch]::StartNew()
$root=ConvertTo-Pkg01CanonicalRoot -Root $repo
Must-Rest02 ([string]::Equals($root,$repo,[StringComparison]::Ordinal))
Assert-Pkg01ExistingRoot -Root $root -Clock $clock -TimeoutSeconds 30
$docs=Resolve-Patch02ExactChild -Parent $root -Name 'docs' -Directory $true
$docPath=Resolve-Patch02ExactChild -Parent $docs -Name 'RESTORE-template.md' -Directory $false
Must-Rest02 (Test-PathWithinWorkspace -Path $docPath -WorkspaceRoot $root)
$reader=Get-Patch02ReaderType
$raw=$reader::ReadBounded($docPath,20000,5000)
$pin=@{ExpectedBytes=9177;Newlines=86;ExpectedBlob='49f80e49d5e3988dbc7f41a7c5b198195b2bfee9';ExpectedSHA256='1a90871462672a571ace5a156ebc384b88f020cd1925ea7ff0e6a637d7fd87bb';Kind='REST-02-draft'}
$bytes=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $raw @pin
$utf8=[Text.UTF8Encoding]::new($false,$true)
$doc=$utf8.GetString($bytes)
$required=@(
    'Trạng thái: BLOCKED.','AUTH-05 (#105) vẫn chưa hoàn thành','v1.76.1','example-drive:lab',
    'Ổ mong muốn để dùng hàng ngày: **Z:**','ổ X: trống','--vfs-cache-mode','--vfs-cache-max-size','--vfs-cache-min-free-space',
    '--buffer-size','--max-buffer-memory','--vfs-read-ahead','--transfers','--vfs-write-back','--network-mode=false','--rc=false',
    '5G','1G','4M','32M','5s','không phải tối ưu hiệu năng đã đo','khác phân vùng Windows','ACL hạn chế truy cập','không lưu cạnh ciphertext',
    'Không ghi đè config hiện có','Alias cục bộ tồn tại không chứng minh Google OAuth còn hiệu lực hoặc dữ liệu đọc được',
    'Không gửi token, consent URL, nội dung config, mật khẩu, folder ID, log OAuth hay transcript','drive.readonly',
    'queue rỗng một mình không đủ','UNKNOWN/BLOCKED','dừng kế hoạch cài lại/gỡ cài đặt/thay config/xóa cache',
    'không force kill','không xóa cache bẩn','Cache không phải bản sao lưu đầy đủ','SQLite đang mở','dữ liệu Zalo đang hoạt động',
    'cache NTFS mới trống','Stock chính thức','Không cho Stock ghi/xóa/đồng bộ','không khôi phục từ quarantine','tắt antivirus hay tạo ngoại lệ',
    'Windows PowerShell 5.1','Repo CI dùng pwsh (PowerShell 7)','không cung cấp lệnh khởi chạy',
    'OAuthReadOnlyVerified=UNKNOWN','CloudFixtureReadVerified=UNKNOWN','PendingUploadState=UNKNOWN','Chưa có bằng chứng khôi phục cache trống end-to-end trên Windows'
)
foreach($topic in $required){Must-Rest02 ($doc.IndexOf($topic,[StringComparison]::Ordinal) -ge 0)}
# Only one exact inert JSON example; do not evaluate document text.
$blocks=[regex]::Matches($doc,'(?ms)^```([a-z]+)\n(.*?)^```\n')
Must-Rest02 ($blocks.Count -eq 1 -and [regex]::Matches($doc,'(?m)^```').Count -eq 2)
$json=@'
{
  "remote": "example-drive:lab",
  "config": "C:\\RcloneLiteLab\\example.conf",
  "letter": "X:",
  "cacheDir": "C:\\RcloneLiteLab\\cache",
  "mode": "fixed",
  "vfsCacheMode": "full",
  "sizes": {
    "cacheMaxBytes": 5368709120,
    "bufferBytes": 4194304,
    "maxBufferMemoryBytes": 33554432,
    "readAheadBytes": 33554432,
    "minFreeBytes": 1073741824
  },
  "transfers": 2,
  "writebackSeconds": 5
}
'@
$lf=[string][char]10
$expected=($json.Replace([string]::Concat([char]13,[char]10),$lf).TrimEnd([char[]]@([char]13,[char]10))+$lf)
Must-Rest02 ([string]::Equals($blocks[0].Groups[1].Value,'json',[StringComparison]::Ordinal) -and [string]::Equals($blocks[0].Groups[2].Value,$expected,[StringComparison]::Ordinal))
# Bad byte and checkout cases remain in memory, never mutate files.
$altered=[byte[]]$bytes.Clone();$altered[0]=[byte]($altered[0] -bxor 1)
$refused=$false
try{$null=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $altered @pin}catch{$refused=$true}
Must-Rest02 $refused
$fullCrLf=$utf8.GetBytes($doc.Replace($lf,[string]::Concat([char]13,[char]10)))
$again=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $fullCrLf @pin
Must-Rest02 ([string]::Equals($utf8.GetString($again),$doc,[StringComparison]::Ordinal))
$first=$doc.IndexOf($lf,[StringComparison]::Ordinal)
Must-Rest02 ($first -ge 0)
$mixed=$utf8.GetBytes($doc.Insert($first,[string][char]13))
$refused=$false
try{$null=ConvertFrom-Patch10PinnedCheckoutBytes -Bytes $mixed @pin}catch{$refused=$true}
Must-Rest02 $refused
Assert-Pkg01Deadline -Clock $clock -TimeoutSeconds 30
Write-Output 'ACTUAL REST-02 STATIC DOC FIXTURE: pinned canonical tracked RESTORE-template.md bytes/SHA, exact nonsecret JSON profile, conditional safety/restore topics and in-memory changed/mixed-checkout refusals. No actual restoration, OAuth, config/account/cache inspection, EXE or runtime. Overall BLOCKED pending AUTH-05.'
