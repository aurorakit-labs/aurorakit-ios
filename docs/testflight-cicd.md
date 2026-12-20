# CI/CD lên TestFlight — Quầy Tạp Hóa iOS

Đường ống: GitHub Actions (`.github/workflows/testflight.yml`) → archive ký tự động
bằng App Store Connect API key → tải lên TestFlight. Chạy tay bằng nút
**Run workflow** trong tab Actions; ổn định rồi mới gắn tự động theo nhánh.

## Trạng thái tài khoản Apple (kiểm tra 20/12/2026)

- Team: **KCI Credit Information Joint Stock Company** (Organization), Team ID `599L37744U`,
  gia hạn 30/07/2027. Account Holder: Xuan Tung Dang.
- Tài khoản của dự án (Tuan Le): vai trò **Developer**, **chưa có** quyền
  "Access to Certificates, Identifiers & Profiles".
- App Store Connect: **chưa có app record** cho QuayTapHoa; chưa kiểm tra được
  Paid Apps agreement + banking/tax (cần Admin/Finance).
- Chưa có App Store Connect API key nào được hiển thị cho vai trò hiện tại.

Hệ quả: app khi phát hành sẽ mang tên nhà phát hành là công ty KCI, và tiền bán
Pro Lifetime (IAP) về tài khoản của công ty theo thỏa thuận Paid Apps.

## Việc Account Holder/Admin cần làm một lần (theo thứ tự)

1. **Cấp quyền cho Tuan Le**: App Store Connect → Users and Access → chọn Tuan Le →
   nâng vai trò **Admin** (đơn giản nhất cho CI/CD), hoặc App Manager + tick
   "Access to Certificates, Identifiers & Profiles". Admin là điều kiện để tạo API key.
2. **Đăng ký định danh** (developer.apple.com → Certificates, Identifiers & Profiles →
   Identifiers): App ID `com.tuanid.quaytaphoa.app` với capabilities **App Groups**,
   **Associated Domains**, **In-App Purchase**; App ID `com.tuanid.quaytaphoa.app.widget`;
   App Group `group.com.tuanid.quaytaphoa.app`.
   (Nếu bỏ qua bước này, lần archive đầu tiên với `-allowProvisioningUpdates` thường tự
   đăng ký được App ID + App Group theo entitlements — vẫn nên kiểm tra lại sau.)
3. **Tạo app record**: App Store Connect → Apps → **+** → New App → iOS,
   tên "Quầy Tạp Hóa", bundle ID `com.tuanid.quaytaphoa.app`, SKU `quaytaphoa`
   (bản ghi đã tạo 20/12/2026, Apple ID 6849853302, ngôn ngữ chính Vietnamese).
   Bước này bắt buộc làm trên giao diện web, API không tạo được.
4. **Tạo API key cho CI**: App Store Connect → Users and Access → Integrations →
   App Store Connect API → Generate API Key, vai trò **Admin**, tải file `.p8` (chỉ tải được một lần).
5. **Kiểm tra thỏa thuận**: Business (Agreements, Tax, and Banking) — Paid Apps agreement
   phải ở trạng thái Active và có thông tin ngân hàng/thuế thì IAP Pro Lifetime mới bán được.
   TestFlight nội bộ không cần mục này, nhưng nên hoàn tất sớm.

## Nạp secrets vào GitHub (sau khi có API key)

Repo `aurorakit-labs/aurorakit-ios` → Settings → Secrets and variables → Actions → New repository secret:

| Secret | Giá trị |
|---|---|
| `ASC_API_KEY_ID` | Key ID (10 ký tự) hiện cạnh tên key |
| `ASC_API_ISSUER_ID` | Issuer ID (UUID ở đầu trang Integrations) |
| `ASC_API_KEY_P8` | Toàn bộ file `.p8` mã hoá base64: `base64 -i AuthKey_XXXX.p8` |

File `.p8` là khóa riêng: không commit vào repo, không gửi qua chat/email thường;
chỉ nạp vào GitHub Secrets rồi xoá bản tải về nếu không cần giữ.

## Luồng nhánh testflight (chốt 20/12/2026)

- Nhánh `testflight` là nhánh kiểm thử riêng: mọi thay đổi cần test trên máy thật đi vào nhánh này; mỗi lần đẩy lên `testflight`, workflow tự build + tải lên TestFlight (nhóm nội bộ "Nội bộ" nhận build tự động).
- `main` giữ nguyên cho tới khi người dùng test xong và báo merge: khi đó mở/cập nhật PR `testflight` → `main`, CI xanh thật + rà soát sạch High/Medium rồi mới merge theo quyền người dùng cấp.
- Sửa lỗi phát hiện lúc test: sửa thẳng trên nhánh `testflight` (đẩy lên là có build mới), không sửa trên main.

## Chạy thử lần đầu

1. Actions → **TestFlight** → Run workflow (để trống phiên bản = theo `project.yml`).
2. Build number tự tăng theo số lần chạy (`github.run_number`) nên không trùng build cũ.
3. Apple xử lý build khoảng 5–15 phút; build hiện trong App Store Connect → QuayTapHoa → TestFlight.
4. Thêm người thử nội bộ: TestFlight → Internal Testing → thêm Tuan Le (đã là người dùng
   App Store Connect) → cài qua ứng dụng TestFlight trên iPhone.
5. Thử nghiệm ngoài (external) cần Beta App Review + URL chính sách riêng tư — làm khi
   muốn mời người ngoài team.

## Khi lỗi thường gặp

- `No signing certificate "iOS Distribution" found`: API key chưa đủ quyền tạo chứng chỉ
  (cần Admin) hoặc team đã chạm giới hạn chứng chỉ — kiểm tra Certificates trên portal.
- `App record not found` khi tải lên: chưa làm bước 3 ở trên.
- `Invalid provisioning profile` liên quan App Groups/Associated Domains: App ID chưa bật
  capability tương ứng — làm bước 2 rồi chạy lại.
- Build bị từ chối vì thiếu biểu tượng/Info.plist: đọc email của App Store Connect gửi về
  Account Holder, sửa theo mã lỗi ITMS.
