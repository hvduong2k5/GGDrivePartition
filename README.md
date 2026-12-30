# GGDrivePartition

Bộ công cụ đang phát triển để gắn Google Drive thành ổ **Z:** trên Windows bằng Rclone và WinFsp. Mục tiêu là truy cập theo nhu cầu, không đồng bộ hai chiều giữa thư mục cục bộ và Drive.

**Trạng thái:** chưa có bản phát hành đã kiểm thử. Đừng dùng dữ liệu cá nhân hoặc cấu hình/token thật để chạy các bài thử trong repo.

## Đóng góp

Mỗi task có một mã (ví dụ `ENV-01`), issue, đường dẫn bàn giao và điều kiện nghiệm thu riêng. Mở một PR cho một task, ghi `Refs #<issue>` để liên kết mà không tự đóng. Chỉ đóng issue sau khi thay đổi đã nằm trên nhánh mặc định và có bằng chứng đạt các tiêu chí. Xem [các issue](https://github.com/hvduong2k5/GGDrivePartition/issues).

Các unit test là script PowerShell độc lập trong `tests/unit/<ID>.Tests.ps1`. Chạy bằng `pwsh -NoProfile -File tests/unit/<ID>.Tests.ps1` từ gốc repo; exit code khác 0 hoặc ngoại lệ là lỗi. Kiểm thử mount, khôi phục cache và OAuth cần môi trường lab phù hợp; unit test pass không thay thế các bước đó.
