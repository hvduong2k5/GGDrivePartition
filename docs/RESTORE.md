# GGDrivePartition Lite — khôi phục trên Windows (bản nháp có điều kiện)

> **Chưa phải hướng dẫn cài đặt hay khôi phục đã nghiệm thu.** PKG-06 (#209) đang chờ REST-10 (#185). Chỉ áp dụng quy trình thực tế sau khi có bản phát hành được duyệt, Cổng bảo mật đã được giải quyết và báo cáo khôi phục Windows đầy đủ. Không dùng cho dữ liệu quan trọng ở thời điểm này.

Đây là hướng dẫn chuẩn bị theo profile (Core hoặc Plus), không phải script tự chạy. Mục tiêu là lấy lại quyền truy cập thư mục Drive đã được xác minh trên cloud sau khi thay/cài lại Windows, không phải tạo ổ NTFS thật hoặc tự đồng bộ hai chiều ổ HDD.

## 1. Phân biệt ba việc

| Thời điểm | Làm gì sau khi release và kiểm thử đã đạt |
| --- | --- |
| Cài lần đầu | Kiểm tra chính xác gói và WinFsp; đặt config/cache riêng; người dùng tự đăng nhập OAuth; kiểm tra mount thử chỉ đọc. |
| Dùng hằng ngày | Kiểm tra máy/ổ đĩa và mạng, mở launcher đã được nghiệm thu cho đúng profile, đúng remote/cache. Cuối phiên kiểm tra hàng chờ và dừng an toàn. Không cài lại WinFsp hoặc đăng nhập lại mỗi lần nếu cấu hình còn hợp lệ. |
| Sau khi cài lại Windows | Không cần có cache cũ để đọc dữ liệu đã xác nhận trên cloud; cài driver chính thức nếu cần, khôi phục config từ bản sao bảo vệ, tạo cache mới trống và kiểm tra đọc thật bằng hash trước khi ghi. |

**Không lưu cơ sở dữ liệu SQLite đang mở, dữ liệu ứng dụng Zalo đang hoạt động, file PST đang dùng, máy ảo hoặc dữ liệu giao dịch đang ghi trên ổ ảo.** Có thể lưu bản sao độc lập đã đóng, sau khi upload và đọc lại được kiểm chứng. Tệp nhìn thấy trong Explorer không đồng nghĩa đã upload xong.

## 2. Chuẩn bị trước khi tắt máy hoặc cài lại Windows

1. Ngừng ghi, đóng ứng dụng/handle đang dùng ổ ảo. Dùng cơ chế kiểm tra hàng chờ và dừng an toàn **của release đã được nghiệm thu**: chờ không còn upload đang chờ/đang chạy, không còn file lỗi và file đang mở để ghi; kiểm tra trực tiếp bản sao tổng hợp trên backend. Nếu thiếu chỉ số, lỗi mạng, hết cache hoặc timeout thì trạng thái là **UNKNOWN/BLOCKED**. Không suy đoán là đã upload chỉ vì kích thước cache nhỏ hoặc chờ vài giây.
2. Nếu còn dữ liệu chờ upload hoặc UNKNOWN, **dừng kế hoạch cài lại/gỡ cài đặt/thay config/xóa cache**. Giữ nguyên config, cache, profile và nguồn; dùng quy trình cứu hộ được phép riêng. Không kill tiến trình, không xóa cache, không ép unmount để giải phóng ổ. Cache không phải bản sao lưu đầy đủ; cache có dữ liệu chưa upload có thể là bản duy nhất của thay đổi mới.
3. Sau khi luồng dừng an toàn đã đạt, lưu bản sao riêng cho các file quan trọng, xác nhận đọc lại trên backend. Ghi thông tin không bí mật: profile, tag, SHA-256 artifact từ manifest release, bản Windows/WinFsp, ký tự ổ dự kiến, remote/ thư mục lab (chỉ tên tổng hợp), trạng thái upload, kích thước và SHA-256 của file kiểm tra tổng hợp. Không ghi token, client secret hay config trong báo cáo.
4. Bảo vệ config bằng chức năng backup đã được nghiệm thu (không tự sao nội dung config vào Git/ZIP). Chọn kho backup cục bộ NTFS đã xác minh **khác phân vùng Windows**, ACL hạn chế truy cập; giữ thêm bản sao offline độc lập nếu cần vì hai phân vùng cùng ổ vật lý vẫn có thể hỏng cùng lúc. Dùng khóa/mật khẩu riêng, giữ trong nơi quản lý mật khẩu an toàn hoặc phương tiện tách biệt; không lưu cạnh ciphertext, không đưa vào lệnh, biến môi trường, lịch sử shell, log hay ảnh màn hình. Không sao cache vào gói phát hành. Không ghi đè bản sao bảo vệ cũ.
5. Chỉ coi backup đọc được sau bài kiểm tra với mật khẩu do người dùng nhập riêng, xác thực đúng ciphertext và sai mật khẩu bị từ chối, kiểm tra remote không lộ token. Hiện REST-03 đã kiểm tra mã hóa backup tổng hợp trên Windows; REST-04 chỉ có bằng chứng tổng hợp trong bộ nhớ, chưa có đầy đủ thao tác người dùng/runtime để đóng issue. Không gọi những điều đó là bằng chứng khôi phục thật.

## 3. Chuẩn bị Windows mới

- Cài hệ điều hành và cập nhật bảo mật thông thường; bảo vệ antivirus vẫn phải hoạt động. Chỉ sử dụng gói đúng release chính thức của [dự án](https://github.com/hvduong2k5/GGDrivePartition/releases) sau khi đã được nghiệm thu. Hiện không có gói cài hoàn chỉnh được tuyên bố sẵn sàng. Không dùng tệp CI đã hết hạn hoặc EXE từng bị chặn, không lấy lại từ quarantine, đổi tên/đóng gói lại để tránh cảnh báo, tắt antivirus hay thêm ngoại lệ. Khi còn cảnh báo bất thường thì BLOCKED, chưa khởi chạy.
- Dùng đúng kiến trúc, profile và tag trong manifest. Kiểm tra SHA-256 gói và từng EXE so với chứng cứ đúng phiên bản công bố; nếu phát hành có chữ ký, xác minh chữ ký và nhà phát hành trước khi tin tưởng. Không tuyên bố gói Lite hoặc EXE đã được ký nếu chưa có chứng cứ. Hash đúng chỉ chứng minh nội dung khớp tham chiếu, không chứng minh an toàn tuyệt đối.
- WinFsp là driver hệ thống, tải MSI **riêng** từ [WinFsp](https://winfsp.dev/) hoặc [release chính thức](https://github.com/winfsp/winfsp/releases). Chỉ cài phiên bản được release đã nghiệm thu chỉ định. Xác minh hash, chữ ký Authenticode và nhà phát hành từ nguồn chính thức; nếu sai/thiếu thì dừng. Người dùng tự xác nhận quyền quản trị khi cần; không ép cài driver, không thay driver đang dùng. Cài một lần trên hệ thống Windows sạch (hoặc theo hướng dẫn cập nhật đã duyệt), không cài lại mỗi lần mount.

Ví dụ **chỉ để đọc hash** của một gói phát hành hợp lệ đã tải trong tương lai; thay đường dẫn bằng tệp thật đã duyệt, không chạy hay giải nén bản bị cảnh báo. PowerShell Windows 5.1 hỗ trợ `-LiteralPath` với dấu nháy đơn, kể cả đường dẫn có khoảng trắng:

```powershell
Get-FileHash -LiteralPath 'C:\Duong Dan\goi-release-da-duyet.zip' -Algorithm SHA256
Get-AuthenticodeSignature -LiteralPath 'C:\Duong Dan\winfsp-phien-ban-da-duyet.msi' |
    Select-Object Status, StatusMessage
```

Đối chiếu với tài liệu đúng phiên bản; không sao chép dòng minh họa khi tệp chưa tồn tại. Không gọi trực tiếp EXE, không cần chạy lệnh quản trị ở bước đọc hash. Nếu đường dẫn thiếu/sai, thông báo một lỗi đã che tên thật; không chuyển sang tệp ngẫu nhiên. Repo CI dùng `pwsh` (PowerShell 7); không mặc định Windows PowerShell 5.1 có các tính năng của nó. Launcher cuối cùng phải có hướng dẫn tương thích riêng.

## 4. Khôi phục config/profile và cache mới

Chỉ sau khi tiền kiểm bảo mật và REST-10 đã đạt, dùng chức năng restore được release nghiệm thu và xác nhận đúng profile, remote, thư mục lab, ký tự ổ còn trống. Giữ bản bảo vệ gốc không thay đổi. Mở backup trong môi trường private, với secret do người dùng tự nhập bằng prompt an toàn. Khôi phục vào config mới riêng ngoài package và ngoài ổ ảo, không đè config ứng dụng khác; không đưa plaintext vào log. Nếu mật khẩu sai, backup thiếu, hash/ACL không hợp lệ, config chưa được xác minh hoặc lỗi bất kỳ: BLOCKED, không mount.

- Chọn Core/Plus theo profile đã lưu. Không biến config Plus dùng Union thành Core nếu không có tương thích thực tế đã xác minh. Crypt là tùy chọn: nếu remote bọc Crypt thì giữ riêng khóa/mật khẩu và thông số mã hóa đúng từ khi tạo; mất khóa không thể lấy lại plaintext chỉ bằng tài khoản Drive. Đọc hash ở lớp plaintext được phép, không so hash ciphertext thô với hash file gốc. Không bật Crypt/Union ngầm khi backup không dùng chúng.
- Tạo **cache mới trống** trên ổ vật lý cục bộ đã xác minh đủ dung lượng, không trong gói, ổ mount, thư mục đồng bộ hay cache cũ. Kiểm tra việc khởi tạo cache và không ghi đè; chỉ dùng một mount riêng mỗi cache. Cache cũ có thể chứa upload chưa xong: không xóa/đổi tên hoặc tái sử dụng bừa. Nếu tình trạng upload trước lúc cài lại không rõ, chưa được coi là khôi phục đầy đủ.
- Kiểm tra config riêng và danh sách remote theo chức năng đã duyệt. Alias cục bộ tồn tại không chứng minh Google OAuth còn hiệu lực hoặc dữ liệu đọc được. Nếu token cũ từng bị lộ/nguồn không tin cậy, thu hồi quyền trên thiết bị đáng tin cậy và người dùng tự OAuth lại vào tài khoản thử nghiệm được cho phép. Chọn quyền tối thiểu chỉ đọc cho bài thử, kiểm tra tài khoản/phạm vi/folder tại giao diện Google. Không gửi bất kỳ token, consent URL, nội dung config, mật khẩu, đoạn log OAuth hay transcript lên chat hoặc GitHub. Nếu có dấu hiệu lộ bí mật, dừng và thu hồi grant; không dùng token đó.

## 5. Thử đọc thật, nếu cần dùng Stock Rclone dự phòng

Sau mọi tiền kiểm và chỉ trong lab được phép với dữ liệu tổng hợp: tạo file nhỏ có kích thước và SHA-256 chuẩn độc lập **trước backup**; xác nhận dữ liệu đó đã upload lên thư mục thử nghiệm đúng. Sau restore, cache chưa có dữ liệu. Đọc file qua mount chỉ đọc dùng Lite Plus hoặc profile đã nghiệm thu; đối chiếu toàn bộ nội dung, byte và hash. Kiểm tra thêm bằng Rclone gốc (Stock) đã được xác minh chính thức, config riêng/fresh cache riêng, đọc cùng file tổng hợp qua lớp remote đúng. Không dùng Stock để bỏ qua cảnh báo trên Lite hay chia sẻ cache giữa hai mount.

Stock chính thức lấy ở [Rclone downloads](https://rclone.org/downloads/) đúng tag và kiến trúc tương thích; xác minh SHA-256 và chữ ký danh sách checksum theo [Release signing](https://rclone.org/release_signing/). Bất kỳ cảnh báo bảo mật nào hoặc kiểm tra sai thì dừng. Không cho Stock ghi/xóa/đồng bộ hoặc mount remote thật trong bài kiểm tra đọc. Không xem upstream signed source là chứng cứ executable được xác nhận an toàn tuyệt đối.

Đọc được dữ liệu cũ trên cloud với cache thực sự trống và hash đúng ở cả profile mục tiêu/Stock mới là chứng cứ khôi phục đọc. Nếu chỉ thấy alias, list folder, dữ liệu còn cache, kích thước sai, lỗi quyền hoặc hash khác: FAIL/BLOCKED; không ghi, không chuyển sang ổ Z:, không tự cập nhật hoặc cài lại.

Gợi ý mẫu **kết quả đã che thông tin**, không phải lệnh chạy; chỉ báo TRUE nếu đã có kiểm thử tương ứng thật, FALSE hoặc UNKNOWN nếu chưa:

```text
LocalAliasVerified=TRUE; OAuthReadOnlyVerified=UNKNOWN; CloudFixtureReadVerified=UNKNOWN; CleanCacheVerified=UNKNOWN; LiteHashMatch=UNKNOWN; StockHashMatch=UNKNOWN; PendingUploadState=UNKNOWN
```

Không dán kết quả list tên file riêng, đường dẫn cá nhân, config hoặc transcript. Khi REST-10 đã đạt, báo cáo dự kiến `reports/recovery/restore-report.json` chứa tag/profile, Windows/WinFsp, hash trước/sau, cache trống, trạng thái upload và kết quả từng bước, không chứa bí mật.

## 6. Khi dùng hàng ngày sau nghiệm thu

Dùng đúng profile và launcher đã được nghiệm thu. Kiểm tra cache đủ chỗ, ký tự ổ đúng, trạng thái kết nối và hàng chờ trước khi sử dụng, không mount đồng thời một remote/cache. Chỉ cho phép ghi khi quyền và bài thử ghi riêng đã nghiệm thu. Cuối phiên ngừng ghi, đóng file, xác minh không có upload lỗi/chờ/đang chạy và dữ liệu đã lên cloud trước khi dừng an toàn. Khi không chắc thì giữ nguyên hiện trạng để xử lý, không force-stop, xóa cache hoặc khôi phục bằng cách ghi đè.

## 7. Trạng thái dự án và tài liệu

- [WinFsp](https://winfsp.dev/), [Rclone mount và VFS](https://rclone.org/commands/rclone_mount/), [Rclone Google Drive](https://rclone.org/drive/), [Rclone Crypt](https://rclone.org/crypt/), [Rclone Release signing](https://rclone.org/release_signing/).
- PKG-01 (#192) đã xác minh staging riêng. REST-03 (#173) đã xác minh mã hóa backup tổng hợp. REST-10 (#185) **chưa đạt**; PKG-06 (#209) vẫn BLOCKED. Chưa có bằng chứng khôi phục file thật với cache trống end-to-end trên Windows, Google Drive hay Stock bằng luồng restore đã nghiệm thu. Không chạy EXE hoặc làm thay đổi môi trường người dùng trong lúc soạn tài liệu.
- Xem thêm [hướng dẫn người mới dùng Windows](README-user.md), nhưng trạng thái bảo mật và các cổng chưa nghiệm thu trong tài liệu này luôn cần được giải quyết trước bất kỳ lệnh khởi chạy nào. Nếu gặp lỗi, chỉ chia sẻ thông tin tối thiểu đã che bí mật.
