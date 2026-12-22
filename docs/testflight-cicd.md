# CI/CD lên TestFlight — Quầy Tạp Hóa iOS

Đường ống: GitHub Actions (`.github/workflows/testflight.yml`) → archive **ký thủ
công** bằng chứng chỉ Apple Distribution + 2 provisioning profile App Store cài
trên runner → xuất IPA → tải lên TestFlight bằng Individual API Key
(buildUploads API). Chạy tay bằng nút **Run workflow** trong tab Actions, hoặc
tự chạy khi đẩy lên nhánh `testflight`.

Vì sao ký thủ công: Individual API Key bị Apple chặn khỏi các cổng provisioning
(tạo chứng chỉ/mã định danh/hồ sơ ký), nên ký tự động bằng API key trên CI
không dùng được. Ký thủ công tách hẳn bước ký khỏi API key: chứng chỉ + profile
nằm trong GitHub Secrets, API key chỉ dùng ở bước tải lên.

## Bộ ký cần có (một lần)

Team `599L37744U` (KCI Credit Information Joint Stock Company), app record
"Quầy Tạp Hóa" Apple ID `6849853302`:

1. **App ID** `com.tuanid.quaytaphoa.app` với capabilities **App Groups**,
   **Associated Domains**, **In-App Purchase**.
2. **App ID** `com.tuanid.quaytaphoa.app.widget` với capability **App Groups**.
3. **App Group** `group.com.tuanid.quaytaphoa.app`, gán cho cả hai App ID.
4. **Chứng chỉ Apple Distribution** của team kèm private key, xuất thành `.p12`.
   Chứng chỉ Cloud Managed không xuất được private key nên không dùng cho CI;
   cần chứng chỉ tạo từ CSR (portal hoặc Xcode) mà máy giữ private key.
5. **Hai provisioning profile App Store**: một cho app chính, một cho widget,
   cùng trỏ tới chứng chỉ ở bước 4, còn hạn.
6. **Individual API Key** của tài khoản phát hành (App Store Connect → hồ sơ
   người dùng → Additional Resources → Individual API Key) cho bước tải lên.
   JWT của khóa cá nhân dùng `{"sub": "user"}`, không dùng Issuer ID.

## Nạp secrets vào GitHub

Repo `aurorakit-labs/aurorakit-ios` → Settings → Secrets and variables → Actions:

| Secret | Giá trị |
|---|---|
| `DIST_CERT_P12_B64` | base64 của file `.p12`: `base64 -i dist.p12` |
| `DIST_CERT_PASSWORD` | Mật khẩu của file `.p12` |
| `PROFILE_APP_B64` | base64 của profile App Store cho `com.tuanid.quaytaphoa.app` |
| `PROFILE_WIDGET_B64` | base64 của profile App Store cho `com.tuanid.quaytaphoa.app.widget` |
| `ASC_API_KEY_ID` | Key ID của Individual API Key |
| `ASC_API_KEY_P8` | Toàn bộ file `.p8` (PEM gốc hoặc base64 đều được) |

File ký và `.p8` là khóa riêng: không commit vào repo, không gửi qua chat/email
thường; chỉ nạp vào GitHub Secrets. Workflow kiểm tra bộ ký trước khi ký (đúng
team, đúng Bundle ID, còn hạn, profile khớp chứng chỉ) và dọn keychain tạm +
profile sau khi chạy.

## Cách workflow ký

- `project.yml` giữ ký tự động cho máy phát triển. Trên CI, sau `xcodegen
  generate`, `tools/patch_manual_signing.py` gán ký thủ công cho cấu hình
  **Release** của hai target `QuayTapHoa` / `QuayTapHoaWidget` (Debug giữ
  nguyên để CI simulator không đổi).
- Export IPA dùng `signingStyle: manual`, `signingCertificate: Apple
  Distribution` và ánh xạ `provisioningProfiles` theo Bundle ID → tên profile
  đọc trực tiếp từ file profile đã cài.
- Build number = `github.run_number` (tự tăng, không trùng build đã nhận).
- Tải lên: `tools/upload_testflight.py` dùng buildUploads API với Individual
  API Key; không dùng `-allowProvisioningUpdates` hay cờ xác thực khóa ở bước
  Archive/Export.

## Luồng nhánh testflight (chốt 21/12/2026)

- `main` là nơi code chính thức: mọi thay đổi vào main qua PR (CI xanh thật + rà soát sạch High/Medium, merge theo quyền người dùng cấp).
- Nhánh `testflight` chỉ nhận code từ main: merge `main` → `testflight` để tạo build TestFlight; mỗi lần đẩy lên `testflight`, workflow tự build + tải lên TestFlight (nhóm nội bộ "Nội bộ" nhận build tự động).
- Sửa lỗi phát hiện lúc test: sửa qua PR vào main trước, rồi đồng bộ main → testflight để có build mới.

## Chạy thử lần đầu

1. Actions → **TestFlight** → Run workflow (để trống phiên bản = theo `project.yml`).
2. Apple xử lý build khoảng 5–15 phút; build hiện trong App Store Connect → QuayTapHoa → TestFlight.
3. Người thử nội bộ cài qua ứng dụng TestFlight trên iPhone.
4. Thử nghiệm ngoài (external) cần Beta App Review + URL chính sách riêng tư — làm khi
   muốn mời người ngoài team.

## Khi lỗi thường gặp

- Bước "Kiểm tra bộ ký" báo sai team/Bundle ID/hết hạn/không khớp chứng chỉ:
  nạp lại đúng profile + `.p12` theo mục "Bộ ký cần có" rồi chạy lại.
- `Invalid provisioning profile` liên quan App Groups/Associated Domains: App ID
  chưa bật capability tương ứng — bật trên portal, tạo lại profile, nạp lại secret.
- Chứng chỉ hết hạn (1 năm): tạo chứng chỉ phân phối mới, tạo lại 2 profile,
  nạp lại 3 secret bộ ký.
- `App record not found` khi tải lên: app record chưa có hoặc sai Apple ID.
- Build bị từ chối vì thiếu biểu tượng/Info.plist: đọc email của App Store Connect
  gửi về Account Holder, sửa theo mã lỗi ITMS.
