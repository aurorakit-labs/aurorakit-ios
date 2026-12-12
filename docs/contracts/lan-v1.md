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
