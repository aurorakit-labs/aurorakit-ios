# Quầy Tạp Hóa — iOS

App tính tiền tại quầy (POS) offline-first cho iPhone/iPad, iOS/iPadOS 17+, giao diện tiếng Việt.
Repo đích: `quay-tap-hoa-ios` (team iOS). Android phát triển song song ở repo `quay-tap-hoa-android`,
dùng chung hợp đồng trong `docs/contracts/` (`domain-v1.md`, `lan-v1.md`, `qa-fixtures-v1.json`).

## Chạy local

Yêu cầu: macOS + Xcode 16 trở lên (CI dùng `macos-latest`, Xcode mặc định của runner).
Project dùng **XcodeGen** như quy ước repo: `QuayTapHoa.xcodeproj` được sinh ra và **không commit**.

```bash
brew install xcodegen
xcodegen generate
open QuayTapHoa.xcodeproj
# hoặc build/test từ dòng lệnh:
xcodebuild test -project QuayTapHoa.xcodeproj -scheme QuayTapHoa \
  -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO
```

- Bundle ID: `com.tuanld.quaytaphoa.app` (widget: `com.tuanld.quaytaphoa.app.widget`, App Group `group.com.tuanld.quaytaphoa.app`).
- Dependency: GRDB.swift qua Swift Package Manager (`from: "7.0.0"` trong `project.yml`).
  Nâng từ 6.24.0 lên 7.0.0 khi hợp nhất với M0: rà soát cho thấy code chỉ dùng API lõi ổn định của GRDB
  (`DatabaseQueue`, `Configuration.foreignKeysEnabled`, `DatabaseMigrator.registerMigration`,
  table builder, `FetchableRecord`/`PersistableRecord` insert/update/save, `fetchAll`/`fetchOne` SQL) —
  không dùng API đã bị loại bỏ ở GRDB 7. GRDB 7 cần toolchain Swift 6 (Xcode 16+).
- StoreKit sandbox: scheme trong `project.yml` gắn `QuayTapHoa/Resources/QuayTapHoa.storekit`
  (Pro `com.tuanld.quaytaphoa.app.pro`, non-consumable) qua `storeKitConfiguration`.
- Kiểm tra tĩnh (chạy được trên Linux): `python3 tools/check_project.py` — kiểm tra `project.yml`,
  nguồn Swift, stub hợp nhất, symbol trùng, fixture.

## Kiến trúc

```
QuayTapHoa/
  App/           QuayTapHoaApp, RootView (4 tab / sidebar iPad), AppStore (@MainActor, Observation)
  DesignSystem/  Theme (token theo vai trò), Components
  Domain/        Models, Money, CheckoutCalculator, Code128, LANEnvelope, BackupModels, Errors — thuần Swift, test được
  Data/          AppDatabase (GRDB migration v1), StoreRepository (mọi transaction)
  Platform/      CameraScanner (AVFoundation), LANService (Bonjour + Network), PrintService (ESC/POS + BLE),
                 StoreKitService, Keychain, LabelRenderer, WidgetSnapshotWriter
  Features/      Onboarding (S01–S02), Home (S03–S04), Products (S05–S07), Selling (S08–S11),
                 Orders (S12–S14), Pairing (S15–S17), Settings (S18–S20), Printing (S21–S23)
QuayTapHoaWidget/ WidgetKit: doanh thu/số đơn, Lock Screen ẩn tiền, deep link quaytaphoa://shop/<id>/revenue
QuayTapHoaTests/  XCTest chạy fixture qa-fixtures-v1.json + Code128 + LAN
docs/contracts/   Hợp đồng dùng chung với Android (không tự đổi — mở PR ở cả hai repo)
docs/vietqr-and-order-code.md  VietQR offline + công thức mã đơn đối soát nhiều quầy
docs/printer-emulator.md       Kiểm thử in bằng giả lập ESC/POS (CrossEscPos / tools/escpos_emulator.py)
docs/pro-testing.md            Kiểm thử Pro bằng StoreKit local + sandbox
```

Điều hướng: 4 tab **Trang chủ / Sản phẩm / Đơn hàng / Cài đặt**; iPad dùng `NavigationSplitView`.
Luồng lõi: Trang chủ → S08 Quét → S09 Giỏ → S10 Thanh toán → S11 Bill → Đơn mới.
Chủ thấy doanh thu + cài đặt; nhân viên (S04) chỉ bán hàng, xem đơn của mình và trạng thái chờ gửi.

## Phạm vi đã triển khai (M0–M4)

- **M0**: project 3 target (app/tests/widget), theme Aqua 2027 sáng/tối, điều hướng
  iPhone/iPad (giỏ cạnh vùng quét khi nội dung ≥ 720pt), GRDB migration v1, dữ liệu mẫu chỉ seed khi chọn.
- **M1**: tạo shop, CRUD sản phẩm (barcode unique trong shop, giữ số 0 đầu, ẩn sản phẩm), quét AVFoundation
  (khóa quét lặp, mã lạ → chủ thêm nhanh, camera bị từ chối → nhập mã tay), tìm debounce, giỏ persist qua
  restart, snapshot giá + hỏi khi giá đổi, giảm giá 0…tạm tính, tiền mặt (thiếu tiền không lưu) + chuyển khoản
  xác nhận, lưu đơn transaction + `checkoutAttemptId` chống bấm đúp, phiếu chia sẻ text/PDF, lịch sử phân
  trang, chi tiết đơn, hủy kèm lý do (chỉ owner) và loại khỏi doanh thu.
- **M2**: tem Code128 (encoder thuần Swift + test) và QR (CIQRCodeGenerator), xuất PNG/PDF; doanh thu ngày
  theo timezone shop (mặc định `Asia/Ho_Chi_Minh`); chọn/đổi shop; backup JSON `formatVersion=1` +
  restore có kiểm tra/xem trước/xác nhận/bản an toàn.
- **M3**: vai trò chủ/nhân viên; host Bonjour `_quaytaphoa._tcp` + NWListener, mã mời 6 số/5 phút/5 lần thử,
  host xác nhận thiết bị; đồng bộ catalog snapshot/delta theo revision; `order_event` + ACK sau commit +
  dedupe `eventId`/`orderId`; outbox + retry backoff; thu hồi thiết bị. StoreKit 2: purchase +
  `Transaction.updates` + restore; mất Pro vẫn đọc được phiếu cũ.
- **M4**: pipeline `Receipt → Template → PrintService → Driver → Transport`, ESC/POS BLE 58/80mm,
  trạng thái `queued/sending/sent/failed/unknown` (S11-S đã gửi, S11-P chưa rõ), in lại cùng `orderId`
  job mới, fallback bitmap tiếng Việt (raster GS v 0); WidgetKit + Lock Screen ẩn tiền + deep link.
  Live Activities/Dynamic Island là P1, chưa làm.

## Màu sắc — Aqua 2027 (đã chốt 12/12/2026)

Màu chủ đạo: **Aqua 2027** — primary `#075D56`, canvas `#F3F8F6` (dark: canvas `#111521`,
primary `#7DDBD0`), khớp token `DesignSystem/Theme.swift` của M0 trên GitHub và Figma "V7 / Semantic".
Quyết định này thay cho bảng xanh dương 2027 của handoff mục 2. Token tổ chức theo vai trò trong
`DesignSystem/Theme.swift` (`ThemePalette.aqua2027` mặc định qua `AppTheme.active`;
`.handoffBlue2027` giữ làm phương án dự phòng, đổi palette chỉ cần đặt lại `AppTheme.active`).

## Hợp nhất với M0 trên GitHub (nhánh `muse/m1-m4`)

Bản này hợp nhất triển khai M1–M4 vào nền M0 đã có trên `main` (head `45aa981`):

- **Giữ quy ước repo**: XcodeGen (`project.yml`, xcodeproj không track), GRDB 7.0.0, CI
  `xcodegen generate` + `xcodebuild test` trên `macos-latest`, theme Aqua 2027,
  `ITSAppUsesNonExemptEncryption=false`, danh sách sản phẩm dạng hàng dọc theo Figma.
- **Giữ điểm hay của M0**: migration v1 gồm đủ bảng M2–M4; fixture demo Tạp hóa Minh Anh
  (000001/000002/000003); giỏ persist qua restart; checkout transaction + idempotency key;
  `Binding(get:set:)` thay `$store` projection (commit `45aa981`) — RootView bản này dùng
  `@State` cho tab nên không còn `$store` projection; `DesignSystem/ViewExtensions.swift`
  (`View.if`) được giữ nguyên từ M0. Khác biệt có chủ đích: dữ liệu mẫu chỉ seed khi người dùng
  chọn ở S01/S02 (M0 tự seed lần đầu) để không xung đột luồng tạo cửa hàng.
- **File M0 bị thay thế**: các file chỉ có ở M0 (`App/AppStore.swift`, `Data/AppDatabase.swift`,
  `Data/Models.swift`, `Data/Money.swift`, `Features/Cart/*`, `Features/Catalog/*`,
  `Features/Dashboard/*`, `Features/Scan/*`, `QuayTapHoaTests/MoneyTests.swift`,
  `QuayTapHoaTests/StoreTests.swift`) được giữ dưới dạng stub comment-only trỏ tới tệp thay thế,
  vì snapshot push không xóa được tệp và để tránh trùng định nghĩa symbol.
- **Contracts**: lấy bản trên GitHub làm nền, bổ sung mô hình bảng chi tiết, backup/restore,
  tem/in, mã lỗi chuẩn (domain-v1 §13–§18) và ghép quầy/envelope/mã lỗi snake_case/đồng bộ
  chi tiết (lan-v1 §7–§9). Fixture giữ nguyên 8 scenario lõi của M0 và thêm 4 scenario mở rộng
  (chuyển khoản, snapshot giá, hủy loại khỏi doanh thu, LAN replay dedupe) trong cùng một file;
  mã lỗi LAN trên dây đổi sang snake_case (`incompatible_version`, `invalid_schema`, …) cho khớp
  contract dùng chung. Thay đổi contract cần mở PR tương ứng ở repo Android.

## Kiểm thử

- `QuayTapHoaTests` chạy toàn bộ scenario trong fixture hợp nhất `qa-fixtures-v1.json`:
  scenario lõi M0 (cart-total 57.500đ/8 món/3 dòng, cash-exact-change thừa 42.500đ,
  cash-with-discount 55.000đ, cash-insufficient 54.999đ không lưu đơn, discount-bounds,
  barcode-leading-zeros, duplicate-barcode, double-confirm 1 đơn) + scenario mở rộng
  (chuyển khoản, snapshot giá, hủy loại khỏi doanh thu, LAN replay dedupe);
  cộng test Code128, framing/backoff/mã mời LAN, backup round-trip, tràn số tiền.
- CI: `.github/workflows/ios.yml` (`macos-latest`, `xcodegen generate` rồi `xcodebuild test`
  trên iPhone simulator khả dụng đầu tiên, Xcode mặc định của runner).
- Kiểm tra tĩnh trên Linux: `python3 tools/check_project.py` (project.yml, nguồn Swift,
  stub, symbol trùng, fixture).

## Cần macOS / thiết bị thật để xác minh

Môi trường soạn code hiện tại là Linux, **chưa chạy được Xcode build/test thật**. Cần xác minh trên
macOS/CI và thiết bị thật:

1. `xcodebuild test` xanh trên CI (lần chạy đầu có thể lộ lỗi biên dịch nhỏ cần sửa).
2. Camera quét mã thật (AVFoundation), quyền camera/LAN/Bluetooth bị từ chối.
3. Ghép quầy LAN chéo iOS ↔ Android: mất Wi-Fi, ACK mất, gửi trùng, mã hết hạn, thu hồi.
4. TLS LAN: client đã ghim fingerprint chứng chỉ host vào Keychain; host chỉ bật TLS khi có `SecIdentity`
   trong Keychain — tạo chứng chỉ tự ký trên thiết bị thật chưa kiểm chứng, hiện host fallback TCP thuần
   trong mạng cục bộ (vẫn bắt buộc mã mời + xác nhận thiết bị). Cần chốt giải pháp identity trước phát hành.
5. In BLE với ít nhất một máy 58mm và một máy 80mm thật: dấu tiếng Việt, hết giấy, mất kết nối giữa chừng.
6. StoreKit sandbox: mua/khôi phục Pro, mất quyền Pro vẫn đọc phiếu.
7. Widget trên Home Screen/Lock Screen và deep link mở đúng shop (cần App Group ký thật).
8. Hiệu năng theo ngân sách handoff mục 5 (cold start, quét → giỏ, lưu đơn) trên máy thật.

Không log mã mời, bí mật ghép quầy hay payload hóa đơn. Vùng chạm ≥ 44pt, hỗ trợ Dynamic Type và
VoiceOver labels cơ bản; mỗi màn một nút chính rõ; sau lỗi luôn có đường tiếp tục (nhập mã tay khi
camera bị từ chối, bán offline khi ghép quầy lỗi).
