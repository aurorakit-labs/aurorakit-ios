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

## Cập nhật 15/12/2026 — theo Figma node 57-2 / 57-30

- **Trạng thái ẩn số tiền**: widget cấu hình được (nhấn giữ widget → sửa):
  bật "Ẩn số tiền" thì doanh thu hiện `••••••`, phần trăm thay đổi và
  giá trị biểu đồ bị ẩn (cột về 0, nhãn trợ năng cũng không đọc số tiền),
  vẫn hiện số đơn, tên shop và giờ cập nhật. Áp dụng cho Lock Screen
  (rectangular/inline/circular) và Màn hình chính (nhỏ/vừa/lớn).
- **Thẻ lớn**: triển khai dạng widget Màn hình chính cỡ lớn (systemLarge)
  bám frame Figma 57-30: tên shop + giờ cập nhật, doanh thu lớn, số đơn,
  so sánh cùng giờ hôm qua, sản phẩm bán chạy, biểu đồ 7 cột cùng thang
  đo với cột hôm nay tô nổi (hổ phách), ngày trống là cột mờ thấp, tổng
  7 ngày. Dữ liệu thật theo múi giờ shop từ snapshot dùng chung.
- **Deep link**: chạm widget mở đúng shop của snapshot và vào thẳng màn
  Doanh thu (ngày hiện tại) thay vì chỉ chọn shop.
- **Live Activity**: giữ quyết định không triển khai ở trên — app vẫn
  không có hoạt động bán hàng do người dùng chủ động bắt đầu/kết thúc;
  thêm nút bật/tắt "phiên theo dõi" chỉ để hiện thẻ lớn sẽ là quy trình
  ca trá hình và để lại Activity treo. Phần của khung Figma chưa triển
  khai được: thẻ lớn dạng Live Activity/Dynamic Island và kích thước
  khung Lock Screen lớn hơn khung accessory iOS cấp. Khi app có luồng
  vòng đời thật (ví dụ đơn chờ khách lấy), đánh giá lại.
- Preview bổ sung: Lock Screen ẩn số tiền, thẻ lớn có dữ liệu, thẻ lớn
  chưa có đơn + ẩn tiền. Nghiệm thu máy thật: iPhone cỡ nhỏ, tên shop
  dài, số tiền lớn, chưa có đơn, ẩn tiền, chạm widget mở đúng shop.
