# Kiểm thử widget "Doanh thu hôm nay" (iOS)

Widget hiển thị tên cửa hàng, doanh thu hôm nay, số đơn và giờ cập nhật trên Home Screen (size nhỏ/vừa). Trên Lock Screen widget chỉ hiện số đơn, ẩn số tiền. Chạm vào widget mở app vào đúng cửa hàng. App ghi dữ liệu cho widget sau mỗi đơn bán/hủy và khi nhận đơn từ quầy khác qua LAN; ngoài ra widget tự làm mới mỗi 30 phút.

## Điều kiện bắt buộc: App Group phải hiệu lực

Widget đọc dữ liệu qua App Group `group.com.tuanid.quaytaphoa.app`. Nếu App Group chưa được ký đúng, widget chỉ hiện "Mở app để xem doanh thu hôm nay" mãi.

1. Kéo nhánh mới nhất về, chạy `xcodegen generate`, mở project trong Xcode.
2. Chọn target **QuayTapHoa** → Signing & Capabilities: chọn đúng Team, mục App Groups có `group.com.tuanid.quaytaphoa.app` và đã tick.
3. Chọn target **QuayTapHoaWidget** → làm y hệt: cùng Team, cùng App Group đã tick.
4. Chạy app (Run) lên iPhone thật một lần. Nếu trước đó đã cài bản ký sai Team/App Group, xóa app rồi cài lại.

## Các bước test

1. **Tạo dữ liệu trước**: mở app, tạo cửa hàng (bật dữ liệu mẫu), bán 1 đơn theo fixture: Mì Hảo Hảo ×5, Coca-Cola ×2, Oreo ×1 → tổng 57.500 đ. Bán xong mới có dữ liệu cho widget.
2. **Thêm widget**: về Home Screen, nhấn giữ khoảng trống → dấu **+** (hoặc Edit → Add Widget) → tìm **Quầy Tạp Hóa** → chọn **Doanh thu hôm nay** → chọn size nhỏ hoặc vừa → Add Widget.
   - Lưu ý: trong thư viện widget, bản xem trước hiện số mẫu 57.500 đ — đó là dữ liệu giả của màn hình chọn widget, không phải dữ liệu thật.
3. **Kiểm tra hiển thị**: widget trên Home Screen phải hiện tên cửa hàng của bạn, **57.500 đ**, "1 đơn hôm nay" và giờ cập nhật gần thời điểm bán.
4. **Kiểm tra cập nhật**: mở app bán thêm 1 đơn (ví dụ Coca-Cola 10.000 đ), về Home Screen — widget phải đổi thành **67.500 đ**, "2 đơn hôm nay" trong vài giây. Hủy đơn đó trong app → widget quay về 57.500 đ / 1 đơn.
5. **Lock Screen**: khóa máy, nhấn giữ màn hình khóa → Customize → chọn vùng widget → thêm **Quầy Tạp Hóa**. Kiểm tra: chỉ hiện tên cửa hàng + số đơn, **không hiện số tiền**.
6. **Chạm widget**: chạm vào widget ở Home Screen → app mở vào đúng cửa hàng, màn doanh thu.

## Nếu widget không cập nhật

- Widget hiện "Mở app để xem doanh thu hôm nay" dù đã bán: App Group chưa hiệu lực → kiểm tra lại mục điều kiện ở trên (cả hai target cùng Team + tick group), xóa app cài lại, bán 1 đơn rồi xem lại.
- Số liệu cũ không đổi: mở app một lần rồi về Home Screen; iOS có thể trì hoãn làm mới widget khi pin yếu/Chế độ nguồn điện thấp — tắt Low Power Mode khi test.
- Muốn debug sâu hơn: trong Xcode chọn scheme **QuayTapHoaWidget** → Run → chọn widget cần xem; đặt breakpoint trong `QuayTapHoaWidget/QuayTapHoaWidget.swift` (`WidgetDataStore.load()` trả nil nghĩa là App Group/dữ liệu chưa tới).
