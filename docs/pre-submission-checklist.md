# Checklist trước khi nộp store — Quầy Tạp Hóa iOS

Cập nhật 20/12/2026. Mục nào xong thì đánh dấu kèm bằng chứng (PR/CI/máy thật).

## Compliance guard (App Store / Google Play) — 3 mục HIGH/MEDIUM

- [x] **APPLE-ACCESSIBILITY-DYNAMICTYPE** (MEDIUM): 7 chỗ cỡ chữ cứng đã chuyển sang
  `@ScaledMetric` (icon màn trống 44, logo onboarding 64, icon camera 40, mã mời 44,
  vương miện Pro 52, nhãn ngày widget 8, doanh thu widget 40) — giữ nguyên kích thước
  ở cỡ chữ mặc định, phóng theo cỡ chữ trợ năng. Kiểm chứng máy thật ở cỡ chữ lớn còn chờ.
- [~] **BOTH-UNSAFE-DEEPLINK** (HIGH): Universal Links đã dựng phía app (entitlement
  `applinks:aurorakit-labs.github.io`, handler nhận cả dạng https) và phía host
  (repo `aurorakit-labs.github.io`, AASA với Team ID `599L37744U` + trang dự phòng).
  Còn thiếu: test chạm link https trên máy thật có cài bản mới. Chi tiết:
  `docs/universal-links.md`.
- [~] **APPLE-2.3-AGE-RATING-2026** (MEDIUM): đáp án bảng hỏi đã soạn sẵn ở mục dưới;
  việc còn lại là điền trong App Store Connect lúc nộp bản đầu tiên (không làm trong code được).

## Đáp án bảng hỏi xếp hạng tuổi 2026 (App Store Connect)

App POS bán hàng tại quầy, offline-first: không tài khoản, không nội dung người dùng,
không mạng xã hội, không trình duyệt web, không quảng cáo.

| Câu hỏi | Đáp án | Ghi chú |
|---|---|---|
| Bạo lực (hoạt hình/thật), kinh dị | Không | |
| Nội dung tình dục, khỏa thân | Không | |
| Ngôn ngữ thô tục | Không | |
| Chất kích thích (rượu/thuốc lá/ma túy) | Không | App bán hàng tạp hóa nói chung; không quảng bá chất kích thích |
| Cờ bạc (mô phỏng/thật) | Không | Có tính tiền/VietQR nhưng không phải cờ bạc |
| Nội dung do người dùng tạo / tương tác người dùng | Không | Dữ liệu chỉ trên máy + LAN nội bộ quầy |
| Truy cập web không giới hạn | Không | Không có trình duyệt trong app |
| Vị trí / chia sẻ vị trí | Không | Không dùng GPS |
| Mua hàng trong app | Có | Pro Lifetime non-consumable qua StoreKit |
| Quảng cáo | Không | |

Kỳ vọng xếp hạng: **4+** (mọi lứa tuổi). Google Play (IARC): trả lời tương tự, kỳ vọng Everyone.
Điền lại nếu Apple/Play đổi câu hỏi trong năm 2026; giữ đáp án khớp hành vi thật của bản nộp.

## Mục tiền-nộp-store còn lại (ngoài 3 mục trên)

- [ ] Host `docs/privacy-policy.md` và khai URL thật trong App Store Connect + Play Console
  (Android `PRIVACY_POLICY_URL` hiện trỏ GitHub Pages chưa host).
- [x] Team ID `599L37744U` đã xác định và điền vào AASA; build ký thật dùng
  `QTH_DEVELOPMENT_TEAM=599L37744U` (xem `docs/signing.md`, `docs/testflight-cicd.md`).
- [ ] TestFlight: chờ Account Holder cấp quyền + tạo app record + API key
  (xem `docs/testflight-cicd.md`); workflow `.github/workflows/testflight.yml` đã sẵn.
- [ ] Android: edge-to-edge, trang 16KB, quy tắc 12 tester của Play.
- [ ] iOS LAN TLS (`SecIdentity`) — chốt phương án trước bản nộp.
- [ ] Nghiệm thu máy thật toàn bộ checklist 116 mục + các gói PR #16/#17/#19.
