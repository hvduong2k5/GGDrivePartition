# REST-02 — Mẫu kế hoạch khôi phục ổ Google Drive Z:

**Trạng thái: BLOCKED. Đây là mẫu điền thông tin không bí mật, chưa phải hướng dẫn cài đặt hoặc khôi phục đã nghiệm thu.** MNT-01 (#107) đã kiểm tra cấu trúc profile; AUTH-05 (#105) vẫn chưa hoàn thành. Không chạy EXE đang bị giữ để đánh giá an toàn, không khôi phục từ quarantine, tắt antivirus hay tạo ngoại lệ. Không dùng lại phiên OAuth có khả năng đã lộ thông tin. Không thực hiện khôi phục trên máy đang dùng hoặc cài lại Windows thật.

## 1. Thông tin cần ghi nhớ trước khi cài lại

- Source tag của bản đã xây dựng: **v1.76.1**. Ghi riêng tên profile Stock/Core/Plus, bản phát hành đã được duyệt, kích thước và SHA-256 đã kiểm chứng; không coi checksum là bằng chứng phần mềm tuyệt đối an toàn.
- Remote mẫu: **example-drive:lab**. Tên alias mẫu là example-drive, thư mục tương đối mẫu là lab. Đây không phải tài khoản/thư mục thật và không phải folder ID. Người dùng tự xác nhận đúng thư mục trên tài khoản thử nghiệm riêng; không lấy toàn Drive nếu không cần.
- Ổ mong muốn để dùng hàng ngày: **Z:**. Khi nghiệm thu Windows/WinFsp dùng ổ X: trống và không đụng ổ đang hoạt động. Không đổi sang Z: cho tới khi các bước kiểm chứng thật đạt.
- Config phải lưu ở đường dẫn cục bộ rõ ràng, cache NTFS ở đường dẫn riêng không chồng lấn config, ổ mount hay dữ liệu khác. Không đặt bản sao lưu config trong cache.
- Chọn mode fixed hoặc network theo profile đã xác nhận; dùng đúng profile, không tự thay đổi tham số vì đoán sẽ nhanh hơn. Mẫu dưới dùng fixed, VFS full, không bật RC.

## 2. Profile mẫu không chứa bí mật

Đây là JSON mẫu đã được kiểm tra cấu trúc ở MNT-01, chỉ có đường dẫn giả C:\RcloneLiteLab. Không dùng nguyên mẫu để thực hiện mount. Không thêm cấu hình OAuth, khóa, mật khẩu, token, folder ID, chuỗi kết nối hoặc tham số tự do vào JSON này.

```json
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
```

Các số trong sizes là byte nguyên, đây là **mẫu đã được kiểm thử tạo argv, không phải tối ưu hiệu năng đã đo**. MNT-11 kiểm tra ranh giới từng tham số và cache cục bộ trong fixture Windows. Khi thực sự được duyệt, thông số phải được tạo theo đúng profile và kiểm tra trước mỗi lần mount, không ghép thành lệnh shell. Bảng dưới là mô tả tham số, không phải lệnh chạy:

| Trường profile hoặc mục đích | Tham số được tạo ở MNT-11 | Giá trị mẫu |
|---|---|---|
| Config cục bộ | --config | đường dẫn config đã xác nhận |
| Cache NTFS riêng | --cache-dir | đường dẫn cache đã xác nhận |
| vfsCacheMode | --vfs-cache-mode | full |
| sizes.cacheMaxBytes | --vfs-cache-max-size | 5G |
| sizes.minFreeBytes | --vfs-cache-min-free-space | 1G |
| sizes.bufferBytes | --buffer-size | 4M |
| sizes.maxBufferMemoryBytes | --max-buffer-memory | 32M |
| sizes.readAheadBytes | --vfs-read-ahead | 32M |
| transfers | --transfers | 2 |
| writebackSeconds | --vfs-write-back | 5s |
| mode fixed | --network-mode=false | fixed |
| RC | --rc=false | tắt mặc định |

Cache max-size không phải giới hạn ghi cứng tức thì và buffer/memory trong bảng không phải tổng RAM của tiến trình. Không dùng bảng để suy ra RAM, tốc độ hoặc dung lượng offline thực tế. RC chỉ có thể được xem xét sau nghiệm thu xác thực loopback riêng; không bật RC không xác thực.

## 3. Bảo vệ bản sao config

Config Rclone nhạy cảm và có thể chứa thông tin xác thực. Bản sao phải tách khỏi cache, lưu ở nơi đã duyệt khác phân vùng Windows, có ACL hạn chế truy cập, mã hóa xác thực và khóa/mật khẩu giữ riêng không lưu cạnh ciphertext. Không đưa config vào repo, cloud chia sẻ công cộng, nội dung chat hoặc log. Crypt cho dữ liệu Drive là tùy chọn khác với bảo vệ file config.

Chỉ sau khi có quy trình backup/restore thực tế được duyệt và kiểm tra đúng, người dùng mới tự đưa bản sao config vào thư mục cấu hình riêng của môi trường thử nghiệm. Không ghi đè config hiện có. Nếu bản sao hoặc quyền Google có khả năng đã lộ, không dùng lại; người dùng thu hồi quyền cũ và thực hiện xác thực mới trên tài khoản thử nghiệm riêng với quyền drive.readonly. Alias cục bộ tồn tại không chứng minh Google OAuth còn hiệu lực hoặc dữ liệu đọc được. Không gửi token, consent URL, nội dung config, mật khẩu, folder ID, log OAuth hay transcript để làm bằng chứng.

## 4. Chặn nếu còn ghi hoặc upload chưa xác minh

Trước khi gỡ/cài lại, dừng ứng dụng ghi dữ liệu và cần có bằng chứng mọi upload đã bền vững; queue rỗng một mình không đủ. PendingUploadState là UNKNOWN/BLOCKED khi chưa kiểm chứng, còn lỗi, còn app mở file ghi, hoặc không kết nối được. Khi đó dừng kế hoạch cài lại/gỡ cài đặt/thay config/xóa cache; giữ nguyên cache và config cũ, không force kill, không xóa cache bẩn. Cache không phải bản sao lưu đầy đủ. Không đặt SQLite đang mở hoặc dữ liệu Zalo đang hoạt động trên ổ mount rồi giả định an toàn.

## 5. Các bước nghiệm thu sau này (chưa được phép chạy từ tài liệu này)

1. Xác minh bản phát hành, chữ ký WinFsp chính thức và các digest; giữ antivirus hoạt động. Không dùng tệp CI hết hạn hay EXE từng bị chặn khi chưa xử lý xong cảnh báo.
2. Trong Windows lab tách riêng, chọn X: trống, cache NTFS mới trống và config riêng đã phục hồi an toàn. Người dùng tự xác nhận thư mục thử nghiệm, tài khoản riêng và quyền chỉ đọc. Không đọc hoặc thay đổi dữ liệu thật.
3. Chỉ khi được cấp quyền runtime và các gate đạt, xác minh khả năng truy cập chính xác thư mục và đọc file mẫu với cache mới; đối chiếu hash độc lập. Không coi alias được lưu là bằng chứng đọc dữ liệu cloud.
4. Stock chính thức là phương án đối chiếu chỉ đọc khi Lite Plus có lỗi hoặc chưa được phép dùng. Chỉ nhận Stock từ nguồn chính thức, xác minh digest/chữ ký theo thông tin phát hành, dùng môi trường và cache riêng cùng config/remote thử nghiệm đã kiểm chứng, không dùng grant bị lộ. Không cho Stock ghi/xóa/đồng bộ hoặc tự sửa cache Lite. Không mặc định Stock đã nghiệm thu khôi phục; cũng không khẳng định Stock miễn nhiễm cảnh báo bảo mật.
5. Chỉ sau khi đọc được và hash khớp bằng cả Lite Plus lẫn Stock với cache mới trống, xác minh an toàn upload/stop, quyền truy cập, WinFsp, ổ đĩa và cấu hình thực tế, mới xem xét dùng Z: hàng ngày với profile đã duyệt.

Windows PowerShell 5.1 không giống PowerShell 7.2+. Repo CI dùng pwsh (PowerShell 7), các unit script kiểm chứng không phải lệnh dành cho người dùng chạy trong PowerShell 5.1. Tài liệu này không cung cấp lệnh khởi chạy, không cài phần mềm, không tự động điền account hoặc bí mật.

Chỉ lưu lại trạng thái đã lược bỏ dữ liệu nhạy cảm: LocalAliasVerified=UNKNOWN; OAuthReadOnlyVerified=UNKNOWN; CloudFixtureReadVerified=UNKNOWN; CleanCacheVerified=UNKNOWN; LiteHashMatch=UNKNOWN; StockHashMatch=UNKNOWN; PendingUploadState=UNKNOWN. Những trạng thái này không tự chuyển sang TRUE từ nội dung mẫu.

Chưa có bằng chứng khôi phục cache trống end-to-end trên Windows; REST-02 vẫn BLOCKED khi AUTH-05 chưa đạt.

## 6. Nguồn tham chiếu

- [MNT-01: cấu trúc profile đã kiểm tra](../reports/mnt/MNT-01.json) và [profile mẫu](../config/mount-profile.example.json).
- [MNT-11: typed argv đã kiểm tra](../reports/mnt/MNT-11.json).
- [Rclone config ở source tag v1.76.1](https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/docs/content/commands/rclone_config.md).
- [Tài liệu Rclone Drive](https://rclone.org/drive/) và [mount](https://rclone.org/commands/rclone_mount/).

