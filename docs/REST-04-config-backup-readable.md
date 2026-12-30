# REST-04 — Kiểm tra bản backup config đã mã hóa có đọc được

**Bản staging sau khi dependency REST-03 (#173) thực sự CLOSED/completed; REST-04 chưa chạy CI, chưa được nghiệm thu.** Source report REST-03 được pin chính xác (3032 byte, 47 LF, Git blob 5cc702d68fc3247fd6b905d62aafe33f9f1a51d0, SHA-256 4782779ecf0f2f33813e55ef954b271c2d8123a9621b914199c6ba856299eb5d), cùng các file producer/test/docs đã kiểm tra và bằng chứng source/final riêng biệt. Nếu không có phân vùng NTFS cục bộ khác phân vùng Windows đã được xác minh, báo BLOCKED, không tạo/format/mount ổ hoặc sử dụng C: thay thế.

## Cách dùng trong lab cô lập

`Test-ConfigBackupReadable -Path <work/config-backup-UUID.ggdpcfg> -BackupWorkspaceRoot <workspace đã đánh dấu> -BackupLabRoot <lab riêng> -ProtectedRoots <các vùng bảo vệ> -ExpectedCiphertextBytes <độ dài> -ExpectedCiphertextSha256 <SHA256> -Passphrase <SecureString nhập riêng> -ApprovedPrivateRead`

Hàm chỉ được phép mở tên tương đối đúng của file đã tồn tại trong workspace thử nghiệm được xác minh, trên GitHub-hosted Windows x64 đúng task 175. Không chạy trên máy người dùng hay tự tìm config máy Windows. Độ dài và hash phải khớp từ công cụ tạo backup. Kiểm tra ACL current identity/SYSTEM, không reparse/hardlink và phân vùng vật lý cục bộ khác ổ Windows; giữ file handle read-only, so lại hash/ACL sau khi xác minh.

REST-03 dùng định dạng dự án GGDPCFG1, không phải file config Rclone có thể đưa trực tiếp vào Rclone. Header 44 byte được xác thực (magic, số vòng PBKDF2-SHA256 600000, độ dài plaintext 1..1MiB, salt 16 byte, nonce 12 byte), ciphertext AES-256-GCM và authentication tag 16 byte. Mật khẩu SecureString riêng tối thiểu 20 tối đa 256 ký tự, không có passphrase mặc định hoặc lưu sẵn. Giải mã vào bộ nhớ riêng giới hạn, xóa buffer plaintext/khóa/mật khẩu khi xong; không ghi file plaintext. Chỉ trả về tên alias thử nghiệm đã biết `rest03-fixture:` khi plaintext đúng hoàn toàn fixture cục bộ. Không trả plaintext, tên remote lạ, token, mật khẩu, dữ liệu người dùng, log lỗi crypto thô. Sai mật khẩu, header/nonce/tag/ciphertext sửa đổi, sai hash, thêm remote/token hoặc provider khác đều bị từ chối.

## Kiểm thử

- Fixture sử dụng **chính bộ mã hóa REST-03 đã được chấp nhận** tạo ciphertext từ nguồn byte trong RAM, mật khẩu test ngẫu nhiên riêng biệt, đúng và sai có prefix khác nhau. Đây là mật khẩu synthetic do caller test truyền vào, **không phải Hoàng tự nhập mật khẩu**. Không có secret trong mã/chuỗi lệnh/env/disk; SecureString được dispose.
- Positive đúng alias; negative sai key, header/tag/truncation, nội dung đã xác thực nhưng chứa alias lạ, thêm field, provider hoặc NUL. Không ghi plaintext.
- Lab Windows riêng trên phân vùng đủ điều kiện; tạo file ciphertext-only bằng helper REST-03 và ACL riêng, rồi mở file có thật bằng secret đúng/sai. So hash, độ dài, ACL, sentinel và danh sách work trước/sau. Không thay file và không xóa config/cache thật. File synthetic để lại trên hosted runner tạm thời, không upload.
- CI fixture PASS không có nghĩa actual PASS. Báo cáo actual source và final retest đúng cần chứng minh các điều kiện trên. Không claim chạy Rclone, kết nối Drive, mount, restore Windows hay alias đang kết nối.

## Giới hạn

Issue yêu cầu mở backup ở temp secure. Thử nghiệm này dùng **bộ nhớ riêng** thay cho file plaintext tạm; alias được kiểm tra names-only bằng đúng nội dung fixture allowlist. Nếu reviewer yêu cầu file plaintext tạm hay thực thi Rclone listremotes trên file phục hồi, đây là phạm vi khác, cần phê duyệt riêng và actual proof, không ghi PASS dựa trên bài test hiện tại. Không mở backup thực của người dùng.

Upstream Rclone: https://rclone.org/commands/rclone_config/ và pinned docs https://github.com/rclone/rclone/blob/90b51bb9bccc1df9ab0edb9524b30345315ab00b/docs/content/commands/rclone_config.md (blob 4fde385264adf5b52b3a37d40cdbe212f9734934).
