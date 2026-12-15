# App Review Notes — Quầy Tạp Hóa

Bản nháp ghi chú gửi App Review (dán vào App Store Connect → App Review
Information → Notes). Viết bằng tiếng Anh cho reviewer; phần kiểm tra nội
bộ ở cuối file.

## Notes for App Review (paste into App Store Connect)

Quay Tap Hoa is an offline-first point-of-sale app for small grocery
shops. All data is stored on the device; there is no account system and
no backend. The app works fully in airplane mode.

How to test the main flow (no account or payment needed):

1. Tap "Tạo cửa hàng" (Create shop), enter any shop name, tap
   "Tạo cửa hàng" again, then "Bắt đầu bán hàng".
2. Go to the "Sản phẩm" (Products) tab, tap "+" to add a product with a
   name and price. A barcode is optional; you can type any digits.
3. On the "Trang chủ" (Home) tab, tap "Quét mã bán hàng" (Scan to sell).
   Camera permission is used only to scan product barcodes. If you deny
   camera access, you can still add products by searching by name.
4. Add the product to the cart, adjust quantity with +/-, tap checkout,
   choose "Tiền mặt" (Cash), enter an amount, and confirm. A receipt is
   shown and can be shared as PDF.
5. VietQR: in "Cài đặt" (Settings) → "Thanh toán VietQR", tap
   "Thêm tài khoản nhận tiền", pick any bank (e.g. MB Bank), enter any
   account number (test data is fine) and account holder name, then
   save. VietQR is a Vietnamese bank-transfer QR standard used to
   receive payment for physical goods sold in the shop; the app only
   generates the QR code on-device and never processes or verifies the
   bank transfer. No real transaction is required or possible in review.
6. Printing: a thermal printer is optional. "Cài đặt" → "Máy in" →
   "Tìm máy in" discovers Bluetooth/LAN ESC/POS printers. Without a
   printer, receipts can be shared as PDF. Test printing is available
   after selecting a printer; a free ESC/POS emulator can be used over
   LAN port 9100 (see docs/printer-emulator.md in the source repo).
7. Revenue: the Home tab shows a revenue dashboard (Day/Week/Month/
   Year). "Xem chi tiết doanh thu" opens the full revenue screen.
8. Pro: "Cài đặt" → "Pro Lifetime" is a one-time non-consumable
   in-app purchase unlocking multiple shops, shared counters, revenue
   by counter, and auto-print. "Khôi phục mua" (Restore) is on the same
   screen. Staff devices joining a shop do not need Pro.

Privacy: shop, product, order, and customer data entered by the user is
stored only on the device (and synced directly between the shop's own
devices over the local Wi-Fi network when the user pairs them). The app
has no analytics or advertising SDKs. The privacy policy is readable
in-app under Settings. The Lock Screen widget shows today's revenue
only if the user adds the widget themselves; widget data never leaves
the device. The optional Live Activity ("Đang bán hàng") starts only
when the shop owner turns it on from the Home tab, updates after each
order, and ends when the owner turns it off or the business day ends;
amounts are marked privacy-sensitive so iOS hides them when the lock
screen requires authentication.

Permissions: Camera (barcode scanning), Bluetooth (thermal printers),
Local Network (LAN printers and pairing staff devices in the same
shop). Each permission is requested only when the related feature is
used, and the app explains the next step if permission is denied.

## Kiểm tra nội bộ trước khi nộp

- Luồng chính reviewer đi được không cần tài khoản/thanh toán thật:
  tạo shop → thêm sản phẩm → bán tiền mặt → xem phiếu → VietQR dữ liệu
  test → dashboard doanh thu.
- Không nút chết: mọi nút có phản hồi; lỗi hiện thông báo kèm bước tiếp
  theo (đã sửa lỗi nút Thêm tài khoản VietQR không mở form).
- VietQR là thanh toán hàng vật lý tại quầy (ngoài phạm vi IAP); tính
  năng số Pro dùng StoreKit non-consumable + khôi phục mua.
- Doanh thu trên màn hình khóa chỉ hiện khi người dùng tự thêm widget.
- Host `docs/privacy-policy.md` và khai URL trong App Store Connect
  trước khi nộp (xem checklist tiền nộp store trong bộ nhớ dự án).
