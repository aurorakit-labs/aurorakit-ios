# Hợp đồng nghiệp vụ dùng chung — domain v1

- Version: `1.0.0` · Ngày: 2026-12-12 · Áp dụng: `quay-tap-hoa-ios` + `quay-tap-hoa-android`
- File này là source of truth cho nghiệp vụ. Mọi thay đổi mở PR ở CẢ HAI repo,
  có người từ cả hai team review, kèm fixture tương thích (xem `qa-fixtures-v1.json`).
- Ngôn ngữ mặc định của app: Tiếng Việt. Tiền tệ duy nhất: VND.

## 1. ID và thời gian

- Mọi ID (`shop`, `product`, `order`, `device`, `event`, `job`, …) là UUID sinh tại nguồn.
- Thời điểm lưu dạng UTC. Ngày doanh thu chốt theo múi giờ đã lưu của shop,
  mặc định `Asia/Ho_Chi_Minh`.
- Số phiếu hiển thị cho khách KHÔNG dùng làm khóa đồng bộ.

## 2. Tiền

- Tiền dùng số nguyên VND: Swift `Int64`, Kotlin `Long`. Không âm.
- Kiểm tra tràn số khi nhân (`qty × unitPrice`) và cộng. Tràn = lỗi, không lưu đơn.
- Hiển thị VND dạng `57.500 đ` (nhóm 3 chữ số, dấu `.`), số có độ rộng chữ số đều.

## 3. Sản phẩm và mã vạch

- Tên và giá là bắt buộc. Giá bán là giá tại thời điểm thêm vào giỏ (snapshot).
- Barcode là CHUỖI, giữ số 0 đầu (ví dụ `000001`). Unique trong shop đối với mã đã nhập.
- Mã trùng trong cùng shop: từ chối, báo rõ mã đã tồn tại.
- Sản phẩm bị ẩn vẫn giữ được tham chiếu lịch sử (đơn cũ vẫn hiển thị tên/giá đã snapshot).

## 4. Quét và giỏ

- Tạm khóa quét lặp từ cùng một mã còn trong khung hình; cho phép quét lại có chủ đích.
- Mã lạ: chủ cửa hàng được thêm tên/giá ngay; nhân viên chỉ theo quyền được cấp.
- Giỏ persist theo shop/quầy qua restart (đóng app, khởi động lại vẫn còn giỏ).
- Giá đã thêm vào giỏ là snapshot. Nếu giá danh mục đổi sau đó, hỏi người bán
  trước khi áp dụng giá mới vào giỏ (không tự đổi ngầm).

## 5. Thanh toán và giảm giá

- MVP chỉ có giảm giá theo SỐ TIỀN VND, nằm trong khoảng `0 … tạm tính`.
- `total = sum(qty × unitPrice) − discount`.
- Tiền mặt: yêu cầu khách đưa đủ (`tendered >= total`), tính tiền thừa
  (`change = tendered − total`). Thiếu tiền: KHÔNG được lưu đơn.
- Chuyển khoản: cần người bán xác nhận đã nhận đủ tiền.
- Một lần bấm xác nhận = một ID lần chốt ổn định (idempotency key) để retry an toàn.

## 6. Lưu đơn (transaction)

- Trong CÙNG MỘT transaction ghi: order, order lines, khoản giảm, trạng thái
  thanh toán, event/outbox cần thiết — rồi mới giải phóng giỏ.
- Giá/tên/số lượng/phương thức thanh toán được snapshot vào order line.
- Chỉ hiện phiếu sau khi commit thành công. Khi lưu lỗi: giữ nguyên giỏ, cho thử lại.
- Bấm đúp nút xác nhận, app bị đóng, hoặc replay: KHÔNG tạo thêm đơn
  (dedupe bằng idempotency key + order ID).

## 7. Hủy đơn và doanh thu

- Hủy đơn ghi lại: lý do, thời điểm, người thao tác. Đơn hủy vẫn giữ trong lịch sử.
- Đơn hủy LOẠI KHỎI doanh thu, theo cùng một quy tắc trên cả hai app.
- Chủ cửa hàng tổng hợp đơn local + đơn đã nhận từ quầy. Nhân viên xem đơn của
  mình và trạng thái chờ gửi / đã nhận.

## 8. Mô hình dữ liệu tối thiểu

Bảng: `shop`, `product`, `barcode`, `cart`, `cart_line`, `orders`, `order_line`,
`cancellation`, `device`, `outbox`, `processed_event`, `entitlement`,
`printer_profile`, `print_job`, `widget_snapshot`.

- Foreign key đầy đủ. Index theo `shop/barcode` và `shop/ngày/trạng thái`.
- Lịch sử đơn phân trang (không load toàn bộ).
- Migration tuần tự, có số version; đọc lại phiếu sau migration phải đúng.

## 9. Backup và restore

- File backup có `formatVersion`. Tách entitlement và khóa thiết bị ra khỏi bản sao.
- Restore: kiểm tra cấu trúc → xem trước → người dùng xác nhận → áp dụng trong
  transaction, có bản an toàn (safety copy) trước khi thay dữ liệu.

## 10. Widget

- Widget hiển thị snapshot kèm thời điểm cập nhật, doanh thu/số đơn hợp lệ,
  shortcut mở đúng shop/app.
- Lock Screen iOS mặc định ẨN tiền. Android Lock Screen là R&D theo thiết bị.

## 11. Free và Pro

- Free: 1 shop; số sản phẩm và đơn không giới hạn theo gói; bán hàng; xem
  phiếu/lịch sử/doanh thu ngày; backup; widget cơ bản; in phiếu cơ bản; tham gia quầy.
- Pro bổ sung: nhiều shop, mở quầy chung, doanh thu theo quầy, tự động in.
- Nhân viên không cần mua Pro.
- Giá hiển thị lấy từ store; quyền mua phục hồi theo tài khoản store từng nền tảng.
- Khi mất quyền Pro, người dùng vẫn mở được các đơn và phiếu đã lưu.

## 12. Ngoài phạm vi đợt đầu

Không đưa vào kho, giá vốn, công nợ, phân ca, backend riêng.
