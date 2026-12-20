# Universal Links — Quầy Tạp Hóa

App nhận hai dạng link mở shop tương đương (widget dùng dạng scheme riêng):

- `quaytaphoa://shop/<shopId>` và `quaytaphoa://shop/<shopId>/revenue`
- `https://aurorakit-labs.github.io/app/shop/<shopId>` và `.../revenue` (Universal Link)

## Hạ tầng

- Entitlement `com.apple.developer.associated-domains`: `applinks:aurorakit-labs.github.io`
  (khai trong `QuayTapHoa/Resources/QuayTapHoa.entitlements`).
- File xác thực host tại repo `aurorakit-labs/aurorakit-labs.github.io`:
  `https://aurorakit-labs.github.io/.well-known/apple-app-site-association`
  với `appID` = `<Team ID>.com.tuanld.quaytaphoa.app`, paths `["/app/*"]`.
- Trang dự phòng `404.html` trong cùng repo: khi máy chưa cài app, hiện nút
  mở `quaytaphoa://shop/<id>` tương ứng.

## Còn thiếu để hoạt động thật

- Thay `TEAMID` trong file AASA bằng Team ID thật của tài khoản Apple Developer
  (10 ký tự, xem tại developer.apple.com/account → Membership). Team ID cũng
  là biến `QTH_DEVELOPMENT_TEAM` khi chạy xcodegen (xem docs/signing.md).
- Sau khi đổi AASA, iOS có thể cần cài lại app để nạp lại associated domains.
