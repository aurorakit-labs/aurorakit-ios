# Hợp đồng đồng bộ LAN — lan v1

- Version: `1.0.0` · Ngày: 2026-12-12 · Áp dụng: `quay-tap-hoa-ios` + `quay-tap-hoa-android`
- File này là source of truth cho giao thức LAN. Mọi thay đổi mở PR ở CẢ HAI repo,
  có người từ cả hai team review, kèm test chéo iOS ↔ Android.
- Service DNS-SD chung: `_quaytaphoa._tcp`.

## 1. Vai trò

- CHỦ (host) là nguồn của danh mục, cấu hình shop và quyền.
- Thiết bị NHÂN VIÊN giữ bản local, tạo đơn của chính thiết bị, xếp hàng đợi (outbox).
- Khi không có host: vẫn bán và lưu đơn offline bình thường.
- Giao diện nói rõ có bao nhiêu đơn TRÊN THIẾT BỊ NÀY đang chờ gửi.

## 2. Ghép quầy (pairing)

- Ghép qua mã mời ngắn hạn gắn với danh tính quầy; giới hạn số lần thử sai;
  cần xác nhận trên thiết bị chủ; kết nối xác thực + mã hóa (TCP/TLS).
- Mã mời KHÔNG dùng làm thông tin xác thực lâu dài.
- Khóa/danh tính lưu trong kho bảo mật hệ điều hành (Keychain iOS / Android Keystore).
- KHÔNG log: mã mời, bí mật, thông tin thanh toán, payload hóa đơn.

## 3. Envelope và framing

- Mỗi message là JSON UTF-8, gồm: `protocolVersion`, `messageType`, `requestId`,
  `shopId`, `deviceId` và `payload`.
- `protocolVersion`: `1`. Version không tương thích → trả lỗi rõ (`error` với
  mã `incompatible_version`), không thử parse tiếp.
- Framing trên TCP: 4 byte big-endian = độ dài payload, tiếp theo là JSON UTF-8.
- Kích thước tối đa một message: 1 MB. Vượt quá → đóng kết nối, ghi lỗi.
- Timeout: request thường 10s; `catalog_snapshot` 30s. Hết timeout → lỗi, được retry
  với idempotency (không tạo trùng).

## 4. Loại message tối thiểu

| messageType | Hướng | Nội dung |
|---|---|---|
| `hello` | cả hai | Chào, báo protocolVersion + deviceId + shopId (nếu có) |
| `pair` | nhân viên → chủ | Yêu cầu ghép, kèm mã mời |
| `catalog_snapshot` | chủ → nhân viên | Toàn bộ danh mục + revision hiện tại |
| `catalog_delta` | chủ → nhân viên | Thay đổi danh mục từ revision X |
| `order_event` | nhân viên → chủ | Một đơn (order + lines, đã commit local) kèm event ID |
| `ack` | chủ → nhân viên | Đã nhận + đã commit, kèm requestId/event ID |
| `error` | cả hai | Mã lỗi + mô tả (`incompatible_version`, `unauthorized`, `revoked`, `invalid_schema`, `timeout`, …) |

## 5. Độ tin cậy

- Chủ chỉ gửi `ack` SAU KHI transaction đã commit.
- Dedupe bằng event ID và order ID: nhận trùng → trả `ack` lại, không ghi trùng.
- Nhân viên replay an toàn đến khi có `ack`; retry có backoff.
- Danh mục đồng bộ theo revision tăng dần; thiếu mốc → lấy lại snapshot.
- Cấp phép theo shop/device cho từng thao tác. Thu hồi: chặn yêu cầu tiếp theo
  từ quầy bị thu hồi, giữ nguyên dữ liệu đã lưu trên thiết bị đó.

## 6. Test chéo bắt buộc

- Chủ iOS + nhân viên Android, và chủ Android + nhân viên iOS.
- Mất Wi-Fi giữa chừng; host rời foreground; Wi-Fi cách ly máy khách (client isolation);
  ACK bị mất; gửi trùng đơn; đổi thiết bị; mã mời hết hạn; phiên bản lệch;
  đồng bộ lại nhiều quầy.
- Widget dùng local snapshot; background chỉ được xem là cơ hội đồng bộ.

## 7. Ghép quầy chi tiết (bổ sung cho §2)

- Mã mời: 6 số, hiệu lực 5 phút, tối đa 5 lần thử sai; sai quá giới hạn thì khóa ghép quầy 60 giây.
- Mã mời gắn với danh tính quầy (shopId + deviceId của host). Sau khi nhập đúng mã, host hiển thị
  xác nhận thiết bị (tên thiết bị + fingerprint rút gọn); chỉ khi chủ xác nhận, nhân viên mới được
  cấp thông tin xác thực lâu dài.
- Kết nối TCP/TLS; khóa/danh tính lưu trong Keychain (iOS) / Android Keystore (Android).
  Không log mã mời, bí mật, thông tin thanh toán hay payload hóa đơn.

## 8. Envelope chi tiết và mã lỗi (bổ sung cho §3–§4)

Envelope JSON UTF-8 chung:

```json
{
  "protocolVersion": 1,
  "messageType": "order_event",
  "requestId": "uuid",
  "shopId": "uuid",
  "deviceId": "uuid-nguoi-gui",
  "sentAtUtc": 1765500000000,
  "payload": {}
}
```

- Framing: 4 byte big-endian độ dài payload + JSON UTF-8; tối đa 1.048.576 byte (1 MiB).
  Vượt giới hạn → đóng kết nối, lỗi `message_too_large` nếu còn gửi được.
- Timeout: kết nối 10 giây; chờ phản hồi một request 15 giây (riêng `catalog_snapshot` 30 giây theo §3);
  heartbeat `hello` mỗi 30 giây khi phiên đang mở. Hết timeout → lỗi `timeout`, retry idempotent.
- Mã lỗi trên dây (snake_case, dùng chung hai nền tảng): `incompatible_version`, `invalid_schema`,
  `message_too_large`, `unauthorized`, `revoked`, `pairing_failed`, `timeout`.
  `protocolVersion` không tương thích → `error` mã `incompatible_version`, không xử lý payload.
  Thiếu trường bắt buộc/sai kiểu → `error` mã `invalid_schema`, kèm `requestId` nếu đọc được.
- Payload tối thiểu từng loại: `hello` (deviceName, appVersion, platform, lastCatalogRevision);
  `pair` (inviteCode, deviceName, publicKey); `catalog_snapshot` (revision, products[]);
  `catalog_delta` (fromRevision, toRevision, changes[]); `order_event` (eventId, order + lines);
  `ack` (eventId, orderId, acceptedAtUtc); `error` (code, message, requestId).

## 9. Đồng bộ chi tiết (bổ sung cho §5)

- Retry outbox có backoff: 2s, 5s, 10s, 30s, tối đa 60s, kèm jitter. Đơn chưa ACK giữ trạng thái
  "chờ gửi" trên thiết bị nhân viên; giao diện nói rõ số đơn trên thiết bị này đang chờ gửi.
- Đơn của cùng một thiết bị gửi theo thứ tự tạo; host không yêu cầu thứ tự toàn cục giữa các thiết bị.
- Host gửi `catalog_delta` khi nhân viên chỉ thiếu các mốc liên tục; thiếu mốc nền hoặc revision
  nhân viên lớn hơn host → gửi `catalog_snapshot` đầy đủ. Nhân viên áp dụng delta trong transaction
  và chỉ cập nhật `lastCatalogRevision` khi áp dụng thành công toàn bộ.
- Cấp phép theo shop/device cho từng thao tác: nhân viên chỉ gửi `order_event` của chính deviceId mình;
  chỉ host gửi `catalog_*` và `ack`. Thu hồi: host đặt `revokedAtUtc`; yêu cầu tiếp theo nhận
  `error` mã `revoked`; dữ liệu đã lưu tại host giữ nguyên, nhân viên vẫn xem được dữ liệu local.
- Mã mời hết hạn hoặc sai quá số lần thử → `error` mã `pairing_failed`.
