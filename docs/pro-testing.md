# Kiểm thử chức năng Pro (StoreKit)

Sản phẩm Pro: `com.tuanid.quaytaphoa.app.pro` (non-consumable, mua một lần).
App Bundle ID: `com.tuanid.quaytaphoa.app`.

## Cách 1 — Test local bằng Xcode (không cần App Store Connect)

Scheme `QuayTapHoa` đã gắn sẵn `QuayTapHoa/Resources/QuayTapHoa.storekit`
(`storeKitConfiguration` trong `project.yml`), nên chỉ cần:

1. Chạy app từ Xcode (Run, scheme QuayTapHoa) trên simulator hoặc iPhone.
2. Mở màn Pro Lifetime (S19) từ Trang chủ/Cài đặt → thấy giá hiển thị
   (499.000đ trong file cấu hình test) → bấm mua → xác nhận trên sheet
   thanh toán local → Pro được mở ngay.
3. Quản lý giao dịch test: Xcode → Debug → StoreKit → Manage Transactions.
   Tại đây xóa được giao dịch (test mất Pro), hoàn tiền, và xem lịch sử.
4. Mô phỏng lỗi: mở file `QuayTapHoa.storekit` trong Xcode để bật
   "Fail Transactions", đổi giá, hoặc bật Ask to Buy.

Lưu ý: cấu hình local chỉ áp dụng khi Run từ Xcode. Bản cài qua
TestFlight/App Store sẽ dùng store thật.

## Cách 2 — Test sandbox thật trên App Store Connect

1. App trên App Store Connect: bản ghi "Quầy Tạp Hóa" (Bundle ID `com.tuanid.quaytaphoa.app`, Apple ID 6849853302) đã tạo 20/12/2026.
2. Tạo In-App Purchase non-consumable với Product ID
   `com.tuanid.quaytaphoa.app.pro`, điền giá và localization vi-VN.
3. Tạo Sandbox Tester (Users and Access → Sandbox Testers).
4. Trên iPhone: Settings → App Store → Sandbox Account → đăng nhập tester.
5. Để dùng sandbox thay vì cấu hình local: Edit Scheme → Run → Options →
   StoreKit Configuration → None, rồi Run lại (hoặc cài bản TestFlight).

## Checklist kiểm thử Pro

- [ ] Mua Pro thành công → màn S19 hiện trạng thái đã sở hữu, nút Khôi phục hoạt động.
- [ ] Tạo được cửa hàng thứ hai (S18) khi có Pro; khi chưa có Pro bị chặn kèm gợi ý nâng cấp.
- [ ] Mở quầy chung/host LAN (S17) khi có Pro; nhân viên tham gia không cần Pro.
- [ ] Doanh thu theo quầy (S14) hiện khi có Pro.
- [ ] Tự động in sau thanh toán khi có Pro và đã cấu hình máy in mặc định.
- [ ] Xóa/hoàn tiền giao dịch trong Manage Transactions → mất Pro nhưng vẫn
      xem/in lại được phiếu và đơn cũ; chỉ tính năng Pro mới bị khóa.
- [ ] Khôi phục mua hàng (Restore) lấy lại Pro sau khi xóa app cài lại.
