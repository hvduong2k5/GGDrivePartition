# Cấu trúc và cách dùng

Chỉ chạy trong thư mục lab riêng, không trong dữ liệu cá nhân. [WinFsp](https://winfsp.dev/) là dependency Windows, không được cài tự động bởi bootstrap. Các facade chỉ dot-source code tin cậy từ checkout; không thực thi mount, test phá hoại, API hay cài đặt khi load. PowerShell 7.2+.

- `config/`: manifest/upstream lock và profile ví dụ, không chứa token hoặc config thật.
- `scripts/components/<area>/<ID>.ps1`: từng hàm độc lập; facades bên dưới load nhóm cùng thứ tự ordinal ổn định; component chỉ định nghĩa hàm.
- `tests/unit/`: script test standalone; `tests/fixtures/`, `tests/integration/cases/`, `tests/recovery/cases/`, `tests/performance/{cases,tuning}/`: fixture/case có entry point riêng.
- `upstream/`, `work/`, `dist/`: checkout/build/output tạm được ignore; `docs/` và `reports/`: tài liệu và bằng chứng được kiểm tra trước commit.

```powershell
. ./scripts/env.ps1
New-Workspace -Root 'C:\DedicatedLab\GGDrivePartition-work'
```

Thư mục cha phải tồn tại, thuộc lab riêng trên máy cục bộ, không junction/reparse point. Tạo thư mục trống hoặc tái dùng thư mục có marker workspace hợp lệ; không xóa/ghi đè file. Chỉ tạo skeleton, không clone hay tạo GitHub repo. Không dùng root ổ đĩa hoặc thư mục dữ liệu thật. Bootstrap kiểm tra ổ Windows loại fixed có partition tương ứng, không phải subst/net mapping; không nhận UNC, ổ mount-only hoặc volume không kiểm chứng được. Kiểm tra bảo thủ có thể từ chối một số cấu hình ổ cục bộ hợp lệ và không chứng minh mọi virtual disk đều local; chỉ chọn parent lab cục bộ riêng được người dùng chấp thuận. Với checkout, facade dùng đường dẫn trong chính checkout chứ không load code từ workspace người dùng. Mỗi thư mục rỗng được tạo lúc bootstrap; Git chỉ lưu các path có file.

## Facade

- `scripts/common.ps1`: COM.
- `scripts/env.ps1`: COM, ENV.
- `scripts/fetch.ps1`: COM, SRC.
- `scripts/prepare.ps1`: COM, MOD, PATCH.
- `scripts/build.ps1`: COM, BUILD.
- `scripts/mount.ps1`: COM, AUTH, MNT.
- `scripts/backup-config.ps1`: COM, REST.
- `scripts/package.ps1`: COM, PKG.
- `scripts/update.ps1`: COM, UPD, AUTO.
- `scripts/install-update.ps1`: COM, INST.
- `tests/fixtures.ps1`: TEST.
- `tests/integration/run.ps1`: FS, AUTO.
- `tests/recovery/run.ps1`: REC.
- `tests/performance/run.ps1`: PERF.
- `tests/performance/tune.ps1`: TUNE.

Các facade script load nhóm COM trước khi cần helper; các dependency chéo khác được dot-source rõ ràng bởi entry point của bài chức năng. Chỉ file tên `<AREA>-<số>.ps1` trong nhóm, không recurse, không chạy case. Không đặt script tùy ý hoặc token vào package. Chạy `pwsh -NoProfile -File tests/unit/ENV-09.Tests.ps1` để kiểm tra bootstrap bằng fixture cục bộ.
