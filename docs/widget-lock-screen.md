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
- **Live Activity "Đang bán hàng"** (Figma cột 3, node 57-35): triển khai
  vì thiết kế xác định rõ đây là hoạt động do người dùng bật. Chủ shop bật
  ở Trang chủ ("Bật thẻ màn hình khóa"), thẻ cập nhật sau mỗi đơn/hủy
  đơn/nhận đơn LAN, tự kết thúc khi tắt tay, đổi shop hoặc hết ngày kinh
  doanh (staleDate cuối ngày theo múi giờ shop). Không có phân ca hay
  gán nhân viên — chỉ là thẻ theo dõi doanh thu của chính chủ shop.
  Thẻ bám Figma: nền #123A38, viền mint 32%, dòng "Đang bán hàng ·
  <shop>", doanh thu 34pt, "N đơn đã thanh toán" + "Cập nhật HH:mm",
  biểu đồ 7 cột (#508E81, hôm nay #9EEEDB, nhãn ngày + Nay), dòng cuối
  "Xem doanh thu"; chạm thẻ mở đúng shop + màn Doanh thu. Số tiền đánh
  dấu privacySensitive để iOS tự ẩn khi màn hình khóa yêu cầu xác thực.
  Dynamic Island: compact hiện doanh thu gọn, expanded hiện shop + doanh
  thu + số đơn. Phần vẫn chịu giới hạn iOS: kích thước khung Lock Screen
  accessory và tần suất cập nhật do hệ thống quyết định.
- Preview bổ sung: Lock Screen ẩn số tiền, thẻ lớn có dữ liệu, thẻ lớn
  chưa có đơn + ẩn tiền. Nghiệm thu máy thật: iPhone cỡ nhỏ, tên shop
  dài, số tiền lớn, chưa có đơn, ẩn tiền, chạm widget mở đúng shop.


- Snapshot widget được ghi ngay khi mở app/chọn shop (không chờ bán hàng): widget thường tự có dữ liệu khi thêm từ thư viện iOS. Ô Lock Screen nhỏ bỏ chip phần trăm và giờ cập nhật, ưu tiên số tiền + số đơn; dữ liệu cũ hơn 2 giờ ghi "· cũ" sau số đơn.
