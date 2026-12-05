# Sổ Hụi – Ứng Dụng Quản Lý Hụi Cá Nhân Trên iPhone (iOS Native)

**Sổ Hụi** là ứng dụng iOS Native viết hoàn toàn bằng **Swift & SwiftUI** (iOS 16+) theo kiến trúc **MVVM**, hoạt động **100% offline** bằng cơ sở dữ liệu **SQLite (GRDB.swift)** ngay trên iPhone, không cần backend/VPS hay tài khoản đăng nhập bắt buộc, đồng thời hỗ trợ sao lưu mã hóa **AES-256-GCM** tự động lên **Google Drive cá nhân** và xuất bảng theo dõi chuẩn **Excel (.xlsx thật)**, **PDF vector**, **ảnh PNG**.

---

## 1. Tính Năng Chính

- **4 Tab tối giản, dễ sử dụng:** `Trang chủ`, `Dây hụi`, `Hụi viên`, `Cài đặt` (không có dashboard tài chính phức tạp hay bảng công nợ không cần thiết).
- **Bảng theo dõi hụi dạng lưới truyền thống:**
  - Cố định đồng bộ **3 hàng tiêu đề** (`Năm` gộp cột → `Số kỳ` → `Ngày khui`) và **2 cột trái** (`Thứ tự` → `Tên`).
  - Hỗ trợ bảng lớn mượt mà (`30×30`, `50×50`, `100×100`), thu/phóng bằng 2 ngón tay, chế độ toàn màn hình, xoay ngang, tìm kiếm & nhảy tới hụi viên/kỳ hiện tại.
  - Chạm vào từng ô để nhập/sửa/xóa dấu ăn hụi (`✓ 850k` / `✓ 850.000 đồng`), lưu số tiền nguyên `Int64` VNĐ, kiểm tra trùng phần/trùng kỳ (có cấu hình ngoại lệ), lưu lịch sử thay đổi & hoàn tác (Undo).
- **Quản lý Hụi viên & Lịch khui chính xác:**
  - Một người có thể tham gia nhiều dây và nhiều phần (mỗi phần có ID độc lập), thêm nhanh từng người / dán nhiều dòng / chọn lại / import từ Excel (`.xlsx`) & CSV, kéo thả sắp xếp thứ tự phần.
  - Sinh lịch khui theo ngày, tuần, nửa tháng, tháng, hoặc chu kỳ tùy chỉnh; xử lý chuẩn tháng 28/29/30/31 ngày và năm nhuận theo múi giờ `Asia/Ho_Chi_Minh`.
- **Xuất báo cáo chuẩn mẫu bảng:**
  - **Excel (`.xlsx` thật – ECMA-376 OOXML):** Font `Times New Roman`, đen trắng, viền ngoài đậm/trong mảnh, merge tiêu đề & dòng Năm, Freeze Panes, lưu giá trị số thật kèm custom number format, in ngang A4/A3, xuất 1/nhiều/tất cả dây, lọc khoảng kỳ, xuất bảng trống.
  - **PDF Vector (`PDFKit` / `UIGraphicsPDFRenderer`):** A4 ngang, A3 ngang, tự động chia trang lặp lại header & 2 cột đầu, xem trước & in AirPrint.
  - **Ảnh PNG:** Render Core Graphics trực tiếp từ dữ liệu gốc (không chụp màn hình), độ phân giải Tiêu chuẩn / HD / Cao / 4K / Tùy chỉnh, 1 ảnh toàn bảng hoặc chia theo năm / mỗi 12 kỳ / khoảng tùy chọn.
- **Bảo mật & Sao lưu Google Drive cá nhân:**
  - Khóa ứng dụng bằng **Face ID / Touch ID** + mã PIN dự phòng + tự động khóa.
  - Tự động tạo snapshot SQLite nhất quán (Online Backup API hỗ trợ WAL), dẫn xuất khóa **PBKDF2-HMAC-SHA256** (200.000 vòng) + mã hóa **AES-256-GCM**, tự động tải lên thư mục `Sổ Hụi/Backup/` trên Google Drive cá nhân khi có mạng (debounce + retry exponential backoff + tùy chọn chỉ Wi-Fi + giữ 7/15/30/90 phiên bản).
  - Hỗ trợ khôi phục khi đổi iPhone mới (Google Drive hoặc tệp `.backup` thủ công) chỉ với mật khẩu khôi phục.
- **Thông báo nhắc khui hụi cục bộ:** Nhắc đúng ngày / trước 1 ngày / trước 3 ngày theo giờ cài đặt (quản lý giới hạn 64 thông báo của iOS).

---

## 2. Kiến Trúc & Thư Viện Sử Dụng

- **Ngôn ngữ & UI:** Swift, SwiftUI, UIKit (`UICollectionView` tùy biến cho Bảng hụi), MVVM, Swift Concurrency (`async/await`).
- **Database:** SQLite via [`GRDB.swift`](https://github.com/groue/GRDB.swift) (`from: 7.0.0`).
- **Xác thực Google:** [`GoogleSignIn-iOS`](https://github.com/google/GoogleSignIn-iOS) (`from: 8.0.0`), scope tối thiểu `https://www.googleapis.com/auth/drive.file`.
- **Xử lý `.xlsx` thật:** [`ZIPFoundation`](https://github.com/weichsel/ZIPFoundation) (`from: 0.9.19`).

---

## 3. Cấu Hình Google Cloud Console (Bắt Buộc Để Bật Sao Lưu Google Drive)

Ứng dụng hoạt động offline ngay lập tức mà **không cần cấu hình Google**. Nếu bạn muốn bật sao lưu tự động lên Gmail cá nhân, hãy làm theo các bước sau:

1. Truy cập [Google Cloud Console](https://console.cloud.google.com/) và tạo một Project mới (ví dụ: `SoHui-Personal`).
2. Vào **APIs & Services → Library**, tìm và bật (**Enable**) **Google Drive API**.
3. Vào **APIs & Services → OAuth consent screen**:
   - Chọn **External** (nếu dùng Gmail cá nhân thường).
   - Điền tên ứng dụng: `Sổ Hụi`, email hỗ trợ là Gmail của bạn.
   - Ở mục **Scopes**, thêm scope: `https://www.googleapis.com/auth/drive.file`.
   - **Lưu ý chế độ Testing vs Production:**
     - Ở trạng thái **Testing**, chỉ các Gmail bạn thêm vào mục **Test users** mới đăng nhập được, và Google tự thu hồi Refresh Token sau **7 ngày** (khi đó app sẽ báo đăng nhập lại Gmail).
     - Để dùng lâu dài không bị hết hạn 7 ngày: chuyển sang **In Production** (với scope `drive.file`, nếu chỉ dùng cho cá nhân vẫn cần lưu ý giới hạn người dùng chưa xác minh hoặc hoàn tất quy trình xác minh ứng dụng của Google nếu phát hành rộng rãi).
4. Vào **APIs & Services → Credentials → Create Credentials → OAuth client ID**:
   - **Application type:** chọn **iOS**.
   - **Bundle ID:** nhập chính xác `com.personal.sohui` (hoặc Bundle ID bạn đổi trong `project.yml`).
5. Copy **Client ID** (dạng `123456789-abcxyz.apps.googleusercontent.com`) và tạo **Reversed Client ID** (đảo ngược các phần: `com.googleusercontent.apps.123456789-abcxyz`).
6. Trong thư mục dự án:
   - Sao chép [GoogleOAuth.xcconfig.example](SoHui/Configuration/GoogleOAuth.xcconfig.example) thành `SoHui/Configuration/GoogleOAuth.xcconfig` (tệp này đã được bỏ qua trong `.gitignore`, không bị lộ lên Git).
   - Điền 2 giá trị vào `SoHui/Configuration/GoogleOAuth.xcconfig`:
     ```text
     GOOGLE_IOS_CLIENT_ID = 123456789-abcxyz.apps.googleusercontent.com
     GOOGLE_REVERSED_CLIENT_ID = com.googleusercontent.apps.123456789-abcxyz
     ```
   - Tuyệt đối **không** nhúng Client Secret hay Service Account Key vào ứng dụng iOS.

---

## 4. Hướng Dẫn Build, Test & Cài Đặt Lên iPhone

> **Lưu ý quan trọng về môi trường:** iOS SDK và `xcodebuild` của Apple chỉ chạy trên **macOS**. Không thể biên dịch ứng dụng iOS Native trực tiếp bằng trình biên dịch Windows mà không có máy Mac hoặc runner macOS.

### Cách A: Phát triển trên Windows & Build/Test tự động bằng GitHub Actions (macOS CI)

Project đã tích hợp sẵn workflow [`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml) gồm 2 job:
1. **`test`:** Chạy `xcodegen generate` và `xcodebuild test` trên máy ảo `macos-15` (iPhone Simulator) cho toàn bộ Unit Tests & UI Tests, lưu báo cáo `TestResults.xcresult`.
2. **`build-ipa`:** Biên dịch bản Release `generic/platform=iOS` (`CODE_SIGNING_ALLOWED=NO`) và đóng gói thành artifact **`SoHui-unsigned.ipa`**.

**Các bước thực hiện:**
1. Chỉnh sửa source code trên Windows và `git push` lên GitHub.
2. Mở tab **Actions** trên GitHub để xem kết quả build, log chi tiết và tải về **`SoHui-unsigned.ipa`** (hoặc `TestResults.xcresult` nếu muốn kiểm tra lỗi test).
3. Nếu bạn có cấu hình Google OAuth riêng và dùng repo private, có thể tạo GitHub Secret hoặc sửa bước fallback trong workflow (không commit secret lên repo public).

### Cách B: Build trực tiếp bằng Xcode trên macOS

1. Cài đặt **Xcode 16+** và (tùy chọn) **XcodeGen** (`brew install xcodegen`).
2. Nếu chưa tạo file OAuth thật:
   ```bash
   cp SoHui/Configuration/GoogleOAuth.xcconfig.example SoHui/Configuration/GoogleOAuth.xcconfig
   ```
3. Mở `SoHui.xcodeproj` bằng Xcode (hoặc chạy `xcodegen generate` trước nếu bạn có thay đổi danh sách file).
4. Đợi Xcode tải 3 gói Swift Package (`GRDB.swift`, `GoogleSignIn-iOS`, `ZIPFoundation`).
5. Chọn thiết bị Simulator (ví dụ `iPhone 16`) và nhấn **`Cmd + U`** để chạy toàn bộ Unit Tests & UI Tests, hoặc **`Cmd + R`** để chạy ứng dụng.

### Cách C: Ký Apple ID cá nhân & Cài lên iPhone thật (AltStore / Sideloadly / Xcode)

1. **Bằng Xcode trên macOS:**
   - Vào **Xcode → Settings → Accounts**, đăng nhập Apple ID cá nhân.
   - Chọn Target `SoHui` → **Signing & Capabilities** → bật **Automatically manage signing**, chọn **Team** là tài khoản cá nhân của bạn (nếu Bundle ID `com.personal.sohui` bị trùng, đổi thành `com.<ten-cua-ban>.sohui` và đồng bộ lại với Google Cloud Console nếu dùng Drive).
   - Cắm iPhone qua cáp USB, chọn iPhone làm đích và nhấn **Run (`Cmd + R`)**.
2. **Từ file `SoHui-unsigned.ipa` (tải từ GitHub Actions) trên Windows bằng AltStore / Sideloadly:**
   - Cài đặt **AltStore** hoặc **Sideloadly** trên Windows cùng iTunes/iCloud bản chính thức từ Apple (không dùng bản Microsoft Store).
   - Chọn file `SoHui-unsigned.ipa`, đăng nhập **Apple ID cá nhân** của bạn để công cụ ký hợp lệ theo quy chuẩn Apple và cài đặt trực tiếp vào iPhone.
   - Trên iPhone vào **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị** để **Tin cậy (Trust)** chứng chỉ nhà phát triển của bạn.
3. **Gia hạn chữ ký:**
   - Với **Apple ID miễn phí**, chứng chỉ cá nhân có hiệu lực **7 ngày**. Trước khi hết hạn, cắm iPhone vào máy tính (hoặc bật Wi-Fi sync với AltServer) để làm mới chữ ký — **dữ liệu SQLite trên iPhone vẫn được giữ nguyên**.
   - Với tài khoản **Apple Developer Program (\$99/năm)**, chứng chỉ có hiệu lực **1 năm** và có thể tạo IPA phân phối lâu dài (Ad-Hoc / Development).

---

## 5. Cập Nhật App & Khôi Phục Trên iPhone Mới

- **Cập nhật phiên bản mới mà không mất dữ liệu:** Khi build/cài bản cập nhật mới, hãy giữ nguyên **Bundle Identifier** và **cùng tài khoản ký**, không xóa app cũ trước khi cài đè. `DatabaseMigrations` tự động nâng cấp schema SQLite an toàn khi mở app. Luôn khuyến nghị sao lưu Google Drive trước khi cập nhật lớn.
- **Khôi phục khi đổi hoặc mất iPhone:**
  1. Cài đặt **Sổ Hụi** trên iPhone mới.
  2. Mở app → **Cài đặt → Google Drive → Kết nối Gmail** (đúng Gmail đã sao lưu trước đó).
  3. Chọn **Khôi phục dữ liệu** → chọn bản sao lưu mới nhất (hoặc bất kỳ phiên bản lịch sử nào) → xem trước số dây/số hụi viên/ngày tạo.
  4. Nhập **mật khẩu mã hóa** bạn đã đặt khi sao lưu → xác nhận khôi phục. Toàn bộ dây hụi, hụi viên và lịch sử ăn hụi sẽ được phục hồi nguyên vẹn.
  5. Nếu không có mạng hoặc không truy cập được Drive, bạn có thể chọn tệp `.backup` đã lưu trước đó trong ứng dụng **Tệp (Files)** để khôi phục ngoại tuyến.
