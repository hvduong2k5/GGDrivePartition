# GGDrivePartition Lite: hướng dẫn người mới dùng Windows

> **Chưa phải bản phát hành dùng cho dữ liệu thật.** Hướng dẫn này mô tả quy trình dành cho phiên bản đã được nghiệm thu trong tương lai và một thư mục lab riêng. Hiện đã xác minh các bản EXE Windows x64 dựng từ Rclone v1.76.1, checksum và lệnh version; WinFsp 2.2.26323 đã thử với MEMFS tổng hợp trên máy Windows cô lập. BUILD-16 cũng đã mount cả Stock/Core/Plus ở Y: với nguồn file cục bộ tổng hợp chỉ đọc, kiểm tra đọc 77 byte/hash, từ chối ghi và tháo mount nhẹ nhàng thành công; không kết nối Drive. Chưa xác minh đăng nhập Google Drive thật, mount Google Drive thật, hàng chờ upload, dừng/khôi phục an toàn trên dữ liệu thật, hoặc cài đặt bản ZIP hoàn chỉnh. Không dùng công cụ này cho dữ liệu quan trọng trước khi các bước đó được nghiệm thu.

## 1. Hiểu ổ Z: trước khi sử dụng

Mục tiêu là gắn một thư mục Google Drive thành ổ đĩa ảo Windows để đọc/ghi theo yêu cầu, **không phải đồng bộ hai chiều với một ổ HDD khác**. File sao chép vào ổ ảo có thể còn nằm trong VFS cache trên ổ cứng thật trước khi tải lên cloud. Google Drive không đảm bảo độ trễ, khóa file, ghi ngẫu nhiên và độ bền giao dịch giống NTFS cục bộ.

- Không đặt cơ sở dữ liệu SQLite đang mở, dữ liệu hoạt động của Zalo, máy ảo, file PST hoặc chương trình đang chạy lên ổ ảo. Chỉ lưu bản sao đã đóng của dữ liệu, ảnh/video và tài liệu sau khi upload được xác minh.
- Xóa/đổi tên file trên ổ ảo có thể thay đổi dữ liệu trên Drive. Đây không phải một bản sao lưu độc lập.
- Tốc độ và dung lượng cache phụ thuộc mạng, file đang mở và máy tính. Không thể coi cache là giới hạn cứng, cũng không coi file hiển thị trong Explorer là đã ở cloud.

## 2. Lấy đúng gói và kiểm tra trước khi chạy

1. Dùng Windows 64-bit (amd64). Chỉ lấy gói Lite Core hoặc Lite Plus từ bản release chính thức của [GGDrivePartition](https://github.com/hvduong2k5/GGDrivePartition/releases) sau khi dự án công bố gói đã nghiệm thu. **Hiện chưa có tuyên bố gói release hoàn chỉnh.** Không chạy EXE từ các link ngẫu nhiên, tệp CI hết hạn, hoặc bản zip không rõ nguồn.
2. Trong danh sách module đăng ký trực tiếp đã chọn, Core giữ drive/local; Plus giữ crypt/drive/local/union. Kiểm kê local config providers ở BUILD-15 quan sát Stock có 70 provider chính và một alias ẩn tardigrade; Core có 3 provider: drive/local trực tiếp và crypt gián tiếp; Plus có đúng 4 provider trực tiếp. Việc xuất hiện trong danh sách đăng ký không chứng minh kết nối Google Drive, mã hóa, union hay mọi chức năng runtime đã kiểm thử. Ví dụ ở đây dùng Plus; với Core đổi đúng tên EXE và checksum.
3. Giải nén gói đã được xác minh bằng Explorer vào một thư mục cục bộ mới, ví dụ C:\RcloneLiteLab\package. Không giải nén đè lên bản trước hoặc vào ổ X:/Z:.
4. Trong PowerShell, kiểm tra SHA-256 của EXE tải về. Với đúng build v1.76.1 đã kiểm thử, các hash tham chiếu hiện tại là:

| Tệp EXE | Byte | SHA-256 |
| --- | ---: | --- |
| rclone-lite-core.exe | 26610688 | a76f24c8a8e344fca8a3bb16469c2aa579fbebf9b9cea4245e5616f7a5689a06 |
| rclone-lite-plus.exe | 26883584 | f101f2fcd69dcde2c5dd06cb425f04ee6d3bfdbfb15cc743c4457eff7cd6952c |

```powershell
Get-FileHash -LiteralPath 'C:\RcloneLiteLab\package\rclone-lite-plus.exe' -Algorithm SHA256
```

Đối chiếu hash với checksum của đúng phiên bản công bố; nếu khác, thiếu file hoặc nguồn không rõ thì dừng. Hash chỉ chứng minh nội dung khớp bản tham chiếu, **không chứng minh chữ ký số của EXE/gói**. Không tuyên bố gói đã ký hoặc bỏ qua cảnh báo bảo mật.

## 3. Cài WinFsp riêng từ nguồn chính thức

WinFsp là thành phần hệ thống cần cho mount Windows, không nằm trong ZIP Lite.

1. Mở [trang WinFsp](https://winfsp.dev/) và chọn Download. Xem [release WinFsp chính thức](https://github.com/winfsp/winfsp/releases). Chỉ tải MSI tương thích mà release Lite đã chỉ định.
2. Với phiên bản được kiểm tra trong lab hiện tại, tệp chính thức là winfsp-2.2.26323.msi, [tag v2.2](https://github.com/winfsp/winfsp/releases/tag/v2.2), SHA-256 36ce01f9eedbbe6842b7fb4bedc79d7d4f71983e8aceb6877b46a07b331c7e19. Báo cáo ENV-07 đã xác minh chữ ký MSI tại thời điểm kiểm thử; báo cáo ENV-08 kiểm thử MEMFS riêng, không phải Google Drive.
3. Trước khi tự cài, kiểm tra tệp MSI vừa tải:

```powershell
Get-FileHash -LiteralPath 'C:\RcloneLiteLab\winfsp-2.2.26323.msi' -Algorithm SHA256
Get-AuthenticodeSignature -LiteralPath 'C:\RcloneLiteLab\winfsp-2.2.26323.msi'
```

Chỉ tiếp tục nếu đúng tệp, hash đúng, chữ ký có Status Valid và nhà phát hành khớp thông tin chính thức (bản kiểm tra nêu NAVIMATICS LLC). Nếu không đúng thì dừng. Người dùng tự mở MSI và đọc yêu cầu quyền quản trị; không tắt UAC, không tắt kiểm tra chữ ký, không ép cài driver. Nếu đã có WinFsp hoặc hệ thống yêu cầu khởi động lại, làm theo hướng dẫn của nhà phát hành; đừng thay thế driver khi ổ ảo đang hoạt động.

## 4. Chuẩn bị thư mục và đăng nhập OAuth (người dùng tự thực hiện)

**Chỉ làm với tài khoản thử nghiệm và dữ liệu tổng hợp, sau khi release và luồng OAuth được nghiệm thu.** Ví dụ sau minh họa chức năng Rclone upstream, không phải launcher/OAuth tự động đã được dự án kiểm chứng.

1. Tạo riêng C:\RcloneLiteLab\private và C:\RcloneLiteLab\private\cache trên ổ cứng cục bộ NTFS còn đủ trống. Không đặt config/cache trong gói, X:, Z:, thư mục đồng bộ hoặc thư mục dùng chung. Chỉ tài khoản Windows đang sử dụng được truy cập config riêng.
2. Kiểm tra EXE đúng phiên bản bằng PowerShell. Chỉ định config riêng trong mọi lệnh, không dùng config mặc định của phần mềm khác:

```powershell
$exe = 'C:\RcloneLiteLab\package\rclone-lite-plus.exe'
$cfg = 'C:\RcloneLiteLab\private\lab.conf'
$cache = 'C:\RcloneLiteLab\private\cache'
& $exe --config $cfg version
```

Phiên bản Plus dự kiến là rclone v1.76.1-lite-plus, Core là rclone v1.76.1-lite-core. Nếu thiếu EXE, sai phiên bản hoặc thư mục private chưa được tạo an toàn thì dừng.

3. Người dùng tự tạo remote qua menu config:

```powershell
& $exe --config $cfg config
```

- Chọn tạo remote mới, đặt tên drive-lab, chọn backend Google Drive (drive). Đọc lời nhắc theo [hướng dẫn Google Drive của Rclone](https://rclone.org/drive/).
- Với bài thử đọc đầu tiên chọn scope drive.readonly, không chọn theo số menu cố định vì phiên bản có thể đổi. Rclone mở trình duyệt để người dùng tự chọn tài khoản test, kiểm tra quyền và đồng ý; nếu xuất hiện cảnh báo ứng dụng chưa được xác minh hoặc yêu cầu không rõ, dừng và kiểm tra nguồn, không bỏ qua cảnh báo.
- Không đưa mật khẩu Google, client secret, mã OAuth, access token, refresh token, nội dung lab.conf hoặc ảnh màn hình chứa token vào chat/GitHub/log/package. Không gửi config cho hỗ trợ; chỉ báo lỗi đã che bí mật.
- Nếu sau này thực sự cần ghi, dùng cấu hình riêng được người dùng cấp quyền rõ ràng. Scope drive có thể cho phép đọc/ghi/xóa trên rất nhiều file tài khoản; chọn thư mục để mount không tự giới hạn quyền OAuth. Không dùng tài khoản Drive cá nhân cho bài thử.

## 5. Chọn thư mục lab và mount thử X: chỉ đọc

1. Trên Drive thử nghiệm tạo hoặc chọn thư mục GGDP-Lab có vài file tổng hợp, không có dữ liệu quan trọng. Kiểm tra remote và thư mục bằng lệnh chỉ đọc:

```powershell
& $exe --config $cfg listremotes
& $exe --config $cfg lsd 'drive-lab:'
& $exe --config $cfg lsf 'drive-lab:GGDP-Lab'
Get-PSDrive -PSProvider FileSystem
```

drive-lab là tên remote; phần sau dấu hai chấm là đường dẫn thư mục. Nếu remote/thư mục sai, đăng nhập thất bại hoặc X: đã có ổ đĩa thật/ổ mạng/ổ ảo, dừng. Kiểm tra cả File Explorer và Disk Management; không tháo hay chiếm ký tự ổ của phần mềm khác.

2. Sau khi các tiền kiểm được nghiệm thu, ví dụ lệnh upstream minh họa mount foreground chỉ đọc:

```powershell
& $exe --config $cfg mount 'drive-lab:GGDP-Lab' 'X:' --read-only --cache-dir $cache --vfs-cache-mode full --vfs-cache-max-size 5G --vfs-cache-min-free-space 1G --buffer-size 4M --vfs-read-ahead 32M --transfers 2 --vfs-write-back 5s --rc=false
```

Giữ cửa sổ PowerShell này mở. Trong Explorer mở X: và thử đọc một file tổng hợp nhỏ, không ghi/xóa. Dừng nếu không thấy X:, thiếu WinFsp, cache không ở ổ cứng thật, mạng lỗi hoặc lệnh không được profile hỗ trợ. RC được tắt có chủ đích; không mở cổng điều khiển không xác thực. Không dùng đồng thời hai mount cùng remote/cache.

3. Các giá trị 5 GiB cache, 1 GiB trống mục tiêu, buffer 4 MiB và read-ahead 32 MiB chỉ là ví dụ lab từ config mẫu; cache có thể vượt mức vì file đang mở và công việc đang chờ. Đừng xóa cache để giải phóng dung lượng giữa lúc mount hoạt động.

## 6. Kiểm tra trạng thái và hàng chờ upload

Hiện Get-MountStatus, Get-PendingUploadState, Wait-UploadsComplete và Stop-MountSafely là các bước đang được phát triển/kiểm thử, **không được coi là lệnh người dùng đã sẵn sàng**. Khi chúng được nghiệm thu, dùng đúng launcher và hướng dẫn của release, không tự bật RC mở ra mạng. Tài liệu upstream mô tả vfs/queue và vfs/stats tại [Rclone Remote Control](https://rclone.org/rc/); các API này chỉ được sử dụng qua cơ chế local có xác thực và đã được kiểm chứng khi dự án hỗ trợ.

- Trước khi ghi dữ liệu, phải thấy ổ đúng remote/ký tự, cache đủ trống, trạng thái khỏe, hàng chờ upload có thể đọc được.
- Chỉ định nghĩa trạng thái an toàn sau khi đóng tất cả file: upload đang chờ = 0, upload đang chạy = 0, file lỗi = 0, cache không hết chỗ, không có file còn mở để ghi; kiểm tra lặp lại và kiểm tra file tổng hợp trên Drive qua trình duyệt. Không chỉ chờ 5 giây rồi suy đoán.
- Nếu trạng thái hàng chờ không đọc được, mạng ngắt hoặc báo lỗi, coi là UNKNOWN/chưa an toàn. Không chuyển sang ghi thật, không xóa cache, không dừng ép hay cài lại Windows. Giữ nguyên config/cache/remote/profile, đợi mạng và dùng quy trình khôi phục được nghiệm thu; tránh làm mất dữ liệu đang chờ.

## 7. Dừng an toàn, rồi mới cân nhắc Z:

- Với X: chỉ đọc trong ví dụ: đóng mọi file và cửa sổ Explorer đang dùng X:, sau đó nhấn Ctrl+C trong đúng cửa sổ mount foreground. Kiểm tra X: biến mất; nếu còn hoặc báo lỗi, đừng kill tiến trình khác/ép tháo ổ. Giữ config/cache nguyên vẹn và xem hướng dẫn đã nghiệm thu.
- Với mount ghi (chỉ sau khi luồng ghi/queue/safe stop được nghiệm thu): ngừng tạo/sửa file, đóng ứng dụng; chờ upload hoàn tất theo bước 6; kiểm tra trực tiếp file trên Drive; gọi cơ chế dừng an toàn đã được phát hành. Chỉ dừng khi hàng chờ và tiến trình đã xác nhận an toàn. Nếu UNKNOWN, lỗi, timeout hoặc còn upload thì không force-stop, không tắt máy hay xóa cache nếu có thể tránh.
- Chỉ chuyển từ X: sang Z: sau bài thử đọc/ghi file tổng hợp, upload, kiểm tra cloud, dừng và mở lại đều thành công bằng release đã nghiệm thu. Xác nhận Z: còn trống, dừng X: trước, giữ đúng remote/folder/config và cache được quản lý riêng. Không mount đồng thời X: và Z: vào cùng cache.
- Khi cài lại Windows, chỉ dữ liệu đã upload và xác minh trên Drive mới có thể lấy lại từ cloud. Lưu bản sao lưu độc lập và config riêng được mã hóa/bảo vệ nếu cần; không chép credential/cache vào ZIP, không xóa cache còn upload. Khôi phục/cài lại chưa được dự án kiểm thử với dữ liệu thật.

## 8. Bằng chứng và trợ giúp

- [WinFsp](https://winfsp.dev/) và [Rclone mount trên Windows](https://rclone.org/commands/rclone_mount/) mô tả driver, mount và VFS cache.
- [Google Drive backend](https://rclone.org/drive/) mô tả OAuth, scope và thư mục.
- Các báo cáo repo: [ENV-07](https://github.com/hvduong2k5/GGDrivePartition/blob/main/reports/env/ENV-07.json), [ENV-08](https://github.com/hvduong2k5/GGDrivePartition/blob/main/reports/env/ENV-08.json), [BUILD-13](https://github.com/hvduong2k5/GGDrivePartition/blob/main/reports/build/BUILD-13.json), [BUILD-15](https://github.com/hvduong2k5/GGDrivePartition/blob/main/reports/build/BUILD-15.json), [BUILD-16](https://github.com/hvduong2k5/GGDrivePartition/blob/main/reports/build/BUILD-16.json), [PKG-01](https://github.com/hvduong2k5/GGDrivePartition/blob/main/reports/pkg/PKG-01.json). Đây là bằng chứng cục bộ/cô lập, không xác nhận mount Drive thực tế.
- Nếu gặp lỗi, báo phiên bản Windows/EXE/WinFsp, bước nào thất bại và mã lỗi đã che tên file riêng, token, config, đường dẫn cá nhân. Không gửi dữ liệu thật. Đừng cập nhật, gỡ cài đặt, thay config hoặc xóa cache để thử khi còn upload.

Đây là tài liệu hướng dẫn và tiền kiểm, không phải cam kết rằng Lite Plus thay được HDD cục bộ hoặc đã nghiệm thu toàn bộ quy trình.
