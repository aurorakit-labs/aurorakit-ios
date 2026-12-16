# Kiểm thử máy in bằng phần mềm giả lập ESC/POS

App in qua **Bluetooth LE** và **mạng LAN (TCP cổng 9100)**. Máy in mạng thật và phần mềm giả lập ESC/POS dùng chung một đường LAN, nên kiểm thử bằng giả lập không ảnh hưởng gì tới bản TestFlight sau này: hồ sơ giả lập chỉ là một cấu hình máy in LAN lưu trong dữ liệu của thiết bị dev, app không tự tạo hồ sơ này ở bản phát hành.

## Cách nhanh nhất (Mac + iPhone thật)

1. Tải **CrossEscPos** (miễn phí, chạy trên macOS/Windows/Linux): https://github.com/danielmeza/CrossEscPosEmulator
   - Bản macOS chưa notarize; nếu bị chặn lần đầu, chạy một lần: `xattr -dr com.apple.quarantine /đường/dẫn/CrossEscPos.app`
   - Mở app, chọn khổ giấy 80mm (hoặc 58mm), bấm Start/Listen ở cổng **9100**.
2. Lấy IP LAN của Mac: mở Terminal, chạy `ipconfig getifaddr en0` (ví dụ `192.168.1.20`). iPhone và Mac phải cùng mạng Wi-Fi.
3. Trong app Quầy Tạp Hóa: **Cài đặt → Máy in của tôi → Tìm máy in**. Nếu giả lập/máy tính đã đăng ký Bonjour `_pdl-datastream._tcp` (ví dụ `dns-sd -R "XP-Q200 Test" _pdl-datastream._tcp local 9100`), máy sẽ tự hiện trong mục **Máy in mạng LAN** — chạm để chọn, không cần nhập IP. Nếu không hiện, chạm **Nhập IP máy in thủ công**, nhập IP của Mac, cổng `9100`, khổ giấy khớp với giả lập, rồi **In thử**.
4. Phiếu in thử sẽ hiện trên màn hình giả lập. Kiểm tra: mã đơn, số tiền không bị cắt, tiếng Việt, mã QR.
5. Bán thử một đơn, bấm **In bill**; ở màn thanh toán VietQR bấm **In mã QR cho khách** để kiểm tra phiếu QR.

## iOS Simulator

Simulator dùng chung mạng với Mac nên nhập host `127.0.0.1`, cổng `9100` ở mục **Nhập IP máy in thủ công**. App không điền sẵn địa chỉ này nữa để tránh hồ sơ localhost bị mang sang iPhone thật.

## Không cài được CrossEscPos?

Repo có script dự phòng `tools/escpos_emulator.py` (Python 3, không cần thư viện ngoài):

```bash
python3 tools/escpos_emulator.py --port 9100 --out /tmp/escpos-jobs
```

Script nghe TCP 9100, lưu từng job in thành file `.bin` + `.txt` (phần chữ đọc được) và xuất ảnh raster thành `.pbm` để xem bằng trình xem ảnh. Chạy script trên cùng máy với Simulator, hoặc trên Mac trong cùng Wi-Fi khi test bằng iPhone thật (nhập IP của Mac trong app).

## Chuyển sang máy in thật / TestFlight

- Máy in LAN thật: thêm hồ sơ **Máy in LAN** với IP của máy in, cổng 9100. Không cần đổi code.
- Máy in Bluetooth: dùng **Tìm máy in Bluetooth** như cũ.
- Hồ sơ giả lập nằm trong dữ liệu local của máy dev; bản TestFlight cài mới sẽ không có hồ sơ này. Nếu muốn sạch hoàn toàn, xóa hồ sơ “Giả lập ESC/POS…” trong **Máy in của tôi** trước khi đóng gói.
- CI không phụ thuộc giả lập: test tự động kiểm tra layout phiếu (không vượt khổ giấy) và payload VietQR/mã đơn; việc in thật vẫn cần kiểm chứng trên thiết bị.

## Gỡ rối

- **Không thấy máy trong mục Máy in mạng LAN:** kiểm tra giả lập/máy in có đăng ký Bonjour `_pdl-datastream._tcp` không (trên Mac: `dns-sd -B _pdl-datastream._tcp`), iPhone và Mac cùng Wi-Fi, và quyền **Mạng cục bộ** của app (Cài đặt > Quyền riêng tư & Bảo mật > Mạng cục bộ > Quầy Tạp Hóa). App ghi log quét/resolve/kết nối dưới subsystem `com.tuanld.quaytaphoa.app` (category `PrinterDiscovery`/`PrinterLAN`) — xem trong Console.app khi iPhone nối cáp.
- **Không gửi được dữ liệu in (LAN):** kiểm tra giả lập đang Listen 9100, tường lửa macOS cho phép app nhận kết nối, iPhone và Mac cùng Wi-Fi, IP nhập đúng. Thử `nc -vz <IP-Mac> 9100` từ máy khác trong mạng.
- **Phiếu hiện nhưng thiếu QR:** máy in/giả lập ở chế độ “Chữ gốc máy in” cần hỗ trợ lệnh QR ESC/POS `GS ( k`. Chuyển hồ sơ sang **Bitmap (khuyên dùng)** để QR nằm trong ảnh raster.
- **Tiếng Việt vỡ dấu, mất watermark, ký tự rác cuối phiếu:** hồ sơ đang ở chế độ “Chữ gốc máy in” (native) trên máy/giả lập không có bảng mã tiếng Việt — byte UTF-8 bị đọc theo bảng mã khác, watermark ảnh không tồn tại ở đường chữ gốc (chỉ có dòng `*** ĐÃ THANH TOÁN ***`), và byte đa byte có thể bị hiểu thành lệnh. Chuyển hồ sơ sang **Bitmap (khuyên dùng)** rồi in thử lại; màn Cấu hình máy in cảnh báo ngay khi chọn Chữ gốc.
- **Chữ bị cắt:** kiểm tra khổ giấy trong app khớp khổ giấy của giả lập/máy in (58mm = 384 chấm, 80mm = 576 chấm).
- **Phiếu xé dòng, lệch cột, cắt mép trái:** dấu hiệu byte/dòng của stream không khớp chiều rộng decoder giả định — thường do khổ giấy hồ sơ trong app lệch khổ giấy của giả lập/máy in (ví dụ hồ sơ 80mm in sang XP-Q200 58mm), hoặc decoder bỏ qua header GS v 0. Kiểm tra: (1) khổ giấy hồ sơ khớp máy (XP-Q200 = 58mm), in thử và nhìn hai vạch thước căn mép; (2) bản Debug: màn Cấu hình máy in có mục "Debug: ảnh phiếu trước mã hóa" để chia sẻ ảnh nguồn — ảnh nguồn đúng mà bản in vẫn xé thì lỗi ở decoder/khổ giấy phía máy in, không phải layout; log Console.app category `ReceiptDebug` ghi chiều rộng dot, byte/dòng, chiều cao và số khối của từng lần in; (3) đối chiếu bằng trình xem ESC/POS khác: gửi file mẫu `tools/escpos_emulator.py` xuất ra hoặc phiếu mẫu của chính giả lập. Encoder của app gửi GS P 203dpi + GS L lề 0 + GS W đúng chiều rộng ảnh và chia raster thành khối GS v 0 tối đa 128 dòng để mọi decoder đọc đúng từng khối. Đường LAN gửi theo khối 16KB và chờ trước khi đóng kết nối để không mất đuôi phiếu (mất đuôi gây ký tự rác cuối phiếu). App không gửi lệnh mở ngăn kéo (ESC p) trong In thử hay in lại — trạng thái ngăn kéo trên giả lập là trạng thái của chính giả lập.

## Bắt .bin và so byte/hash hai đầu (đợt 15/12/2026)

Bản Debug ghi log `Payload in: <N> byte, SHA-256 <hash>` (category `PrinterLAN`) trước khi gửi.
Phía nhận: chạy `python3 tools/escpos_emulator.py --port 19100 --out /tmp/escpos-jobs`
(cổng phụ để không đụng giả lập đang chạy ở 9100), trỏ hồ sơ máy in trong app tới cổng đó,
in cùng một đơn mẫu rồi so `job-XXXX.bin` với log: số byte và SHA-256 phải khớp.
File `.pbm` của công cụ chỉ lấy khối raster đầu — muốn kiểm tra cả phiếu phải giải mã
toàn bộ `.bin` (mọi khối GS v 0) bằng bộ giải mã độc lập.

Kết quả tái hiện 15/12/2026 (script `escpos-repro/repro3.py` phía phát triển):
K58 384 dot, K80 576 dot và K80 512 dot đều khớp byte/hash hai đầu và giải mã đủ dòng;
TCP chia nhỏ từng byte không ảnh hưởng; cắt đuôi stream ở 80% tái hiện đúng triệu chứng
"đầu phiếu đọc được, phần sau ký tự rác". Nguyên nhân phiếu K80 dựng 384 dot là suy khổ
giấy từ tên máy (XP-Q200 bị xếp nhầm 58mm) cộng quét lại tạo hồ sơ mới — đã sửa trong app:
XP-Q200 suy 80mm, quét lại máy đã lưu mở đúng hồ sơ đã lưu, vùng in dot (384/512/576)
chọn riêng ở màn cấu hình.

## Đợt 16/12: in ra giấy nhưng ký tự rác — truy vết bằng dữ liệu

Tái hiện bằng `escpos-repro/repro4.py` (payload gương đúng encoder Swift, bắt .bin qua TCP cổng 19100, giải mã độc lập):

- Đường LAN: byte hai đầu khớp tuyệt đối ở K58-384 (43.285B, `f04b07ddda54`), K80-512 (57.685B, `505a46c67959`), K80-576 (64.885B, `d89338f1cbf8`); decoder đầy đủ dựng lại đủ phiếu 900 dòng — encoder và transport LAN đúng.
- Decoder tối thiểu kiểu simulator (chỉ biết ESC @, GS v 0, ESC d, GS V): stream cũ chứa GS P/GS L/GS W làm lọt 6 byte tham số (`cb cb 00 00 40 02`) vào luồng dữ liệu. Stream tối thiểu mới (ESC @ + GS v 0 + ESC d + GS V) lọt 0 byte.
- BLE ghi ồ ạt chunk 180 byte không chờ sẵn sàng: ở MTU hiệu dụng 20 byte, máy in chỉ nhận 7.220/64.885 byte — stream vỡ đồng bộ ngay từ khối đầu, in ký tự rác. Đây là nguyên nhân gốc chính cho máy in BLE.

Cách sửa: BLE ghi theo `maximumWriteValueLength` của peripheral, withResponse chờ `didWriteValueFor` từng chunk, withoutResponse chờ `canSendWriteWithoutResponse`/`peripheralIsReady` và chờ xả hàng đợi trước khi ngắt kết nối; hẹn giờ kẹt 20 giây không tiến triển thay cho trần 15 giây của pha kết nối. Stream raster bỏ GS P/GS L/GS W (chỉ lặp lại mặc định máy in; chiều rộng raster đã nằm trong header GS v 0).
