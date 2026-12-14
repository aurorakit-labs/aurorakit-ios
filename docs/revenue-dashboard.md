# Dashboard doanh thu — chọn chỉ số

Chủ shop cần trả lời nhanh ba câu hỏi: đang bán được bao nhiêu, tăng hay
giảm so với kỳ trước, và sản phẩm/quầy/cách thanh toán nào đóng góp nhiều
nhất. Chỉ số được chọn đối chiếu với dashboard của các POS bán lẻ phổ biến
(Square Dashboard, Shopify POS Analytics, Toast): cả ba đều đặt doanh thu,
số đơn và giá trị trung bình mỗi đơn ở vị trí đầu, kèm biểu đồ xu hướng
theo giờ/ngày và các bảng xếp hạng sản phẩm, phương thức thanh toán.

## Chỉ số triển khai

| Câu hỏi | Chỉ số | Nguồn dữ liệu |
|---|---|---|
| Bán được bao nhiêu? | Doanh thu kỳ, số đơn đã thanh toán, giá trị trung bình mỗi đơn | `orders.totalVnd` của đơn `paid` theo `businessDate` (múi giờ shop) |
| Tăng hay giảm? | Chênh lệch và % so với kỳ trước; kỳ đang diễn ra so với cùng thời gian đã trôi qua của kỳ trước | Cùng nguồn, mốc cắt theo `createdAtUtc` |
| Ai đóng góp nhiều nhất? | Sản phẩm bán chạy (doanh thu + số lượng), doanh thu theo quầy (Pro), phương thức thanh toán, số đơn hủy | `order_line` của đơn `paid`; `counterCode`; `paymentMethod`; đơn `cancelled` đếm riêng |

## Quy tắc tính

- Chỉ đơn `paid` tính vào doanh thu; đơn hủy không cộng doanh thu và
  được liệt kê riêng (thống nhất với quy tắc hủy đơn hiện có).
- App không lưu giá vốn nên **không tính lợi nhuận** — tránh con số không
  giải thích được.
- Tuần bắt đầu thứ Hai. Biểu đồ xu hướng: theo giờ (Ngày), theo ngày
  (Tuần/Tháng), theo tháng (Năm).
- Kỳ trước bằng 0: hiển thị "Kỳ trước chưa có doanh thu" thay vì % vô hạn.
- Không trộn dữ liệu giữa các shop; nhân viên không thấy dashboard.
- Logic tổng hợp nằm ở `RevenueAnalytics` (Domain) dùng chung cho Trang
  chủ, màn Doanh thu; widget dùng cùng quy tắc so sánh cùng thời điểm
  (doanh thu hôm nay so với hôm qua tới cùng giờ).
- Vận hành hoàn toàn offline từ dữ liệu trên máy.
