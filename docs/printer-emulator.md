# Kiểm thử máy in bằng phần mềm giả lập ESC/POS

App in qua **Bluetooth LE** và **mạng LAN (TCP cổng 9100)**. Máy in mạng thật và phần mềm giả lập ESC/POS dùng chung một đường LAN, nên kiểm thử bằng giả lập không ảnh hưởng gì tới bản TestFlight sau này: hồ sơ giả lập chỉ là một cấu hình máy in LAN lưu trong dữ liệu của thiết bị dev, app không tự tạo hồ sơ này ở bản phát hành.

## Cách nhanh nhất (Mac + iPhone thật)

1. Tải **CrossEscPos** (miễn phí, chạy trên macOS/Windows/Linux): https://github.com/danielmeza/CrossEscPosEmulator
   - Bản macOS chưa notarize; nếu bị chặn lần đầu, chạy một lần: `xattr -dr com.apple.quarantine /đường/dẫn/CrossEscPos.app`
   - Mở app, chọn khổ giấy 80mm (hoặc 58mm), bấm Start/Listen ở cổng **9100**.
2. Lấy IP LAN của Mac: mở Terminal, chạy `ipconfig getifaddr en0` (ví dụ `192.168.1.20`). iPhone và Mac phải cùng mạng Wi-Fi.
3. Trong app Quầy Tạp Hóa: **Cài đặt → Máy in của tôi → Thêm giả lập máy in (dev)**, nhập IP của Mac, cổng `9100`, khổ giấy khớp với giả lập, rồi **In thử**.
4. Phiếu in thử sẽ hiện trên màn hình giả lập. Kiểm tra: mã đơn, số tiền không bị cắt, tiếng Việt, mã QR.
5. Bán thử một đơn, bấm **In bill**; ở màn thanh toán VietQR bấm **In mã QR cho khách** để kiểm tra phiếu QR.

## iOS Simulator

Simulator dùng chung mạng với Mac nên nhập host `127.0.0.1`, cổng `9100`. Nút “Thêm giả lập máy in (dev)” trong bản DEBUG chạy trên Simulator đã điền sẵn địa chỉ này.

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

- **Không gửi được dữ liệu in (LAN):** kiểm tra giả lập đang Listen 9100, tường lửa macOS cho phép app nhận kết nối, iPhone và Mac cùng Wi-Fi, IP nhập đúng. Thử `nc -vz <IP-Mac> 9100` từ máy khác trong mạng.
- **Phiếu hiện nhưng thiếu QR:** máy in/giả lập ở chế độ “Chữ gốc máy in” cần hỗ trợ lệnh QR ESC/POS `GS ( k`. Chuyển hồ sơ sang **Bitmap (khuyên dùng)** để QR nằm trong ảnh raster.
- **Chữ bị cắt:** kiểm tra khổ giấy trong app khớp khổ giấy của giả lập/máy in (58mm = 384 chấm, 80mm = 576 chấm).
