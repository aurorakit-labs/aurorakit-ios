# Universal Links — Quầy Tạp Hóa

App nhận hai dạng link mở shop tương đương (widget dùng dạng scheme riêng):

- `quaytaphoa://shop/<shopId>` và `quaytaphoa://shop/<shopId>/revenue`
- `https://aurorakit-labs.github.io/app/shop/<shopId>` và `.../revenue` (Universal Link)

## Hạ tầng

- Entitlement `com.apple.developer.associated-domains`: `applinks:aurorakit-labs.github.io`
  (khai trong `QuayTapHoa/Resources/QuayTapHoa.entitlements`).
- File xác thực host tại repo `aurorakit-labs/aurorakit-labs.github.io`:
  `https://aurorakit-labs.github.io/.well-known/apple-app-site-association`
  với `appID` = `599L37744U.com.tuanid.quaytaphoa.app`, paths `["/app/*"]`.
- Trang dự phòng `404.html` trong cùng repo: khi máy chưa cài app, hiện nút
  mở `quaytaphoa://shop/<id>` tương ứng.

## Trạng thái

- Team ID `599L37744U` (team KCI Credit Information Joint Stock Company) đã điền
  vào AASA ngày 20/12/2026. Cùng giá trị này là biến `QTH_DEVELOPMENT_TEAM`
  khi chạy xcodegen (xem docs/signing.md).
- Kiểm chứng còn lại: chạm link https trên iPhone thật có cài bản mới — app phải
  mở đúng shop; nếu iOS đã cache AASA cũ, cài lại app để nạp lại associated domains.
