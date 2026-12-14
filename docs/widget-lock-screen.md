# Widget màn hình khóa — kích thước và quyết định Live Activity

## Kích thước iOS cấp cho widget Lock Screen

Widget `.accessoryRectangular` không tự chọn kích thước: iOS cấp một khung
cố định theo thiết bị (khoảng 172×76pt trên phần lớn iPhone, nhỏ hơn trên
máy cỡ nhỏ). App không thể làm widget cao/rộng hơn khung này — khung đen
lớn hơn trong ảnh mong muốn vượt giới hạn hệ thống ở cả chiều ngang lẫn
chiều dọc. Phần đạt được:

- Dùng trọn khung iOS cấp: doanh thu cỡ 34pt (co chữ tối thiểu 0,4 khi số
  rất dài), số đơn cỡ headline đậm, tên shop cắt trước khi số liệu bị cắt.
- Định dạng gọn: `6 tr`, `7,2 tr`, `1,3 tỷ`, dưới 1 triệu giữ `57.500 đ`.
- Phần trăm thay đổi so với doanh thu hôm qua **tới cùng thời điểm** hiện
  tại (không so nửa ngày hôm nay với trọn ngày hôm qua).
- Dữ liệu cũ hơn 2 giờ hiện kèm chữ "cũ" để không đọc nhầm.
- Biểu đồ 7 ngày chi tiết nằm ở widget Màn hình chính cỡ vừa; Lock Screen
  chỉ giữ số liệu đọc nhanh.

Phần chịu giới hạn iOS: kích thước khung, font hệ thống của accessory
widget, tần suất cập nhật do WidgetKit quyết định (app yêu cầu tải lại sau
mỗi đơn; hệ thống có thể trì hoãn).

## Đánh giá Live Activity

Live Activity (ActivityKit) phù hợp với hoạt động đang diễn ra có điểm
bắt đầu/kết thúc rõ ràng và nhạy thời gian (giao hàng, đếm ngược, tỉ số
trực tiếp). Quầy Tạp Hóa hiện không có hoạt động như vậy: mỗi đơn bán
hàng kết thúc ngay khi thanh toán, và app không có quy trình phân ca/ca
bán hàng để bắt đầu–kết thúc. Tự tạo một "phiên bán hàng" chỉ để hiện
doanh thu sẽ thêm thao tác bắt đầu/kết thúc không thuộc nhu cầu bán hàng,
tốn pin và dễ để lại Activity treo khi người dùng quên kết thúc.

Quyết định: **không triển khai Live Activity**. Nhu cầu xem doanh thu
thường trực được đáp ứng bằng widget Lock Screen dễ đọc + widget Màn hình
chính cỡ vừa có biểu đồ. Xem lại quyết định này nếu sau này app có luồng
có vòng đời rõ ràng (ví dụ đơn chờ khách lấy, máy in đang in hàng loạt).

## Kiểm tra

Preview trong Xcode: tên shop dài + doanh thu lớn, chưa có đơn, doanh thu
tỷ, dữ liệu cũ, và widget Màn hình chính cỡ vừa. Trên iPhone thật: kiểm
tra Lock Screen với tên shop dài, số tiền lớn, chưa có đơn và sau khi tắt
app vài giờ (dấu "cũ").
