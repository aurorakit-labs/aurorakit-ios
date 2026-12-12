# Quầy Tạp Hóa V7 — iOS

App tính tiền tại quầy dùng được khi mất Internet. Swift/SwiftUI, iOS 17+, GRDB/SQLite, AVFoundation, StoreKit 2, WidgetKit.

- Handoff: `QuayTapHoa-V7-2027-AI-Coder-Handoff.md` (file bàn giao, lưu ở máy dev)
- Figma: https://www.figma.com/design/m7KFWwIzvTyW3gRuvLOnbi/Quay-Tap-Hoa-V7-Product-Design (S01–S23)
- Hợp đồng dùng chung (giống hệt repo Android — **không tự sửa**, mọi thay đổi mở PR ở cả hai repo): `docs/contracts/` — `domain-v1.md`, `lan-v1.md`, `qa-fixtures-v1.json`
- Màu chủ đạo (đã chốt 12/12/2026): Aqua 2027 — primary `#075D56`, canvas `#F3F8F6` (dark: canvas `#111521`, primary `#7DDBD0`)

## M0 — đã xong

- Khung S03 Tổng quan, S05 Danh mục, S08 Quét mã vạch, S09 Giỏ hàng
- Theme Aqua sáng/tối (token code trong `QuayTapHoa/DesignSystem/Theme.swift`)
- Điều hướng thích ứng: `TabView` + `NavigationStack` (iPhone), `NavigationSplitView` + rail trái (iPad); ở màn rộng giỏ hàng hiện cạnh danh mục
- GRDB migration 1: `shop`, `product`, `barcode`, `cart`, `cart_line`, `orders`, `order_line` + các bảng cho M2–M4 (`cancellation`, `device`, `outbox`, `processed_event`, `entitlement`, `printer_profile`, `print_job`, `widget_snapshot`)
- Fixture demo tự seed lần đầu: shop «Tạp hóa Minh Anh», 000001 Mì Hảo Hảo 4.500đ, 000002 Coca-Cola 10.000đ, 000003 Oreo 15.000đ
- Giỏ hàng lưu trong GRDB, còn nguyên sau khi đóng/mở lại app
- Thanh toán tiền mặt (M0): giảm giá theo số tiền, tính tiền thừa, idempotency key chống bấm đúp tạo 2 đơn
- Danh sách sản phẩm dạng **hàng dọc** (không lưới ô vuông) trên cả iPhone và iPad, theo Figma

## Chạy local

1. Cài XcodeGen: `brew install xcodegen`
2. `xcodegen generate` (file `QuayTapHoa.xcodeproj` được tạo ra, không commit)
3. Mở `QuayTapHoa.xcodeproj` bằng Xcode, chọn simulator iPhone/iPad, Run (⌘R). Không cần signing cho simulator.
4. Test: `xcodebuild test -project QuayTapHoa.xcodeproj -scheme QuayTapHoa -destination 'platform=iOS Simulator,name=iPhone 16'`

## Cấu trúc

```text
QuayTapHoa/
  App/            QuayTapHoaApp (entry), AppStore (@Observable state), RootView (điều hướng thích ứng)
  DesignSystem/   Theme (token Aqua, VND, button/stepper/search), ViewExtensions
  Features/
    Dashboard/    S03 Tổng quan chủ
    Catalog/      S05 Danh mục + thêm sản phẩm (S06, bản M0)
    Scan/         S08 Quét mã vạch (nhập mã tay; camera thật ở M1)
    Cart/         S09 Giỏ hàng + giảm giá + thanh toán tiền mặt
  Data/           Money (toán VND, overflow-checked), Models (GRDB records),
                  AppDatabase (migration v1, fixture, checkout transaction)
  Resources/      Info.plist
QuayTapHoaTests/  MoneyTests, StoreTests (fixture + DB integration)
docs/contracts/   hợp đồng dùng chung với Android (không sửa ở đây)
```

## Fixture kiểm thử (qa-fixtures-v1.json)

- Quét 000001 ×5, 000002 ×2, 000003 ×1 → tạm tính **57.500đ** (8 món, 3 dòng)
- Khách đưa 100.000đ → trả lại **42.500đ**
- Giảm 2.500đ → tổng **55.000đ**, trả lại 45.000đ
- Tiền mặt 54.999đ cho đơn đã giảm còn 55.000đ → **không được lưu đơn**, giỏ giữ nguyên
- Giảm giá phải nằm trong 0 … tạm tính; mã `000001` giữ số 0 đầu (khác mã `1`); mã trùng trong shop bị từ chối; bấm xác nhận 2 lần (cùng idempotency key) → chỉ 1 đơn

## CI

GitHub Actions `.github/workflows/ios.yml`: `xcodegen generate` rồi `xcodebuild test` trên iPhone simulator, dùng Xcode mặc định của runner (`macos-latest`, không pin version).

## Giới hạn M0 (chưa có)

- Camera quét thật (M1), phiếu S11 đầy đủ, lịch sử đơn S12/S13, doanh thu S14 chi tiết, LAN (M3), in (M4), widget, Pro
- Chuyển khoản: có ở M1 (cần xác nhận đã nhận đủ)
- Chưa test trên máy thật — chỉ simulator qua CI

## Mốc tiếp theo

- M1: bán offline một quầy (S01–S03, S05–S06, S08–S13): tạo shop, tạo/sửa hàng, camera quét, lưu đơn, phiếu chia sẻ, lịch sử và hủy có quyền
- M2: công cụ cửa hàng · M3: ghép quầy + Pro · M4: in + widget
