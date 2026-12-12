# VietQR offline và mã đơn đối soát nhiều quầy

Tài liệu này mô tả cách Quầy Tạp Hóa tạo mã VietQR không cần Internet và cách mã đơn được sinh để nhiều quầy bán cùng lúc không trùng nhau. Áp dụng giống nhau cho iOS và Android (xem `docs/contracts/domain-v1.md` mục 5 và 12).

## 1. VietQR offline

- Chủ quầy cấu hình **một tài khoản nhận tiền** cho mỗi cửa hàng tại **Cài đặt → Thanh toán VietQR**: ngân hàng (mã BIN), số tài khoản, tên chủ tài khoản.
- App sinh mã VietQR ngay trên máy theo chuẩn EMVCo/NAPAS (GUID `A000000727`, dịch vụ `QRIBFTTA`, tiền tệ `704`), **không gọi API, không cần Internet**.
- Mỗi đơn thanh toán bằng VietQR có mã động riêng gồm:
  - đúng **số tiền** của đơn;
  - **nội dung chuyển khoản = mã đơn** (ví dụ `HD-20261212-Q02-0007-41`).
- Khách quét bằng app ngân hàng; người bán kiểm tra tiền về rồi bấm **“Đã nhận tiền”** để lưu đơn. App không xác minh giao dịch ngân hàng (giống chuyển khoản thủ công).
- Trước khi lưu đơn, người bán có thể **in phiếu thanh toán QR** hoặc cho khách quét mã trên màn hình. Đơn chỉ được ghi vào lịch sử/doanh thu sau khi bấm “Đã nhận tiền”.
- Đơn đã lưu giữ **snapshot payload VietQR + tên ngân hàng + 4 số cuối tài khoản** tại thời điểm bán, nên phiếu cũ vẫn đúng dù sau này cửa hàng đổi tài khoản nhận.
- Nhân viên nhận cấu hình tài khoản qua đồng bộ quầy chung (LAN) ở chế độ chỉ đọc; chỉ chủ quầy sửa được.
- Lưu ý: tên chủ tài khoản trong mã QR được chuẩn hóa thành chữ in hoa không dấu (chuẩn VietQR), tối đa 50 ký tự.

## 2. Mã đơn: `HD-YYYYMMDD-Q##-####-CC`

Ví dụ: `HD-20261212-Q02-0007-41`

| Phần | Ý nghĩa |
|---|---|
| `HD` | Hóa đơn/phiếu bán hàng |
| `YYYYMMDD` | Ngày kinh doanh theo múi giờ của cửa hàng |
| `Q##` | Mã quầy: `Q01` là chủ quầy, `Q02`, `Q03`… là nhân viên theo thứ tự ghép quầy. Máy chủ cấp và **không tái sử dụng** trong cùng cửa hàng |
| `####` | Số thứ tự trong ngày của **riêng quầy đó**, cấp trong transaction lưu đơn |
| `CC` | Hai số kiểm tra mod-97 (kiểu IBAN) để phát hiện gõ sai khi đối soát sao kê |

Vì số thứ tự chạy riêng theo từng quầy, hai quầy cùng chốt đơn trong một ngày vẫn khác nhau nhờ `Q##`. Trong cùng một quầy, số thứ tự được cấp trong transaction nên bấm đúp/retry không tạo trùng.

Quy tắc vận hành:

- Khi chọn VietQR/chuyển khoản, app **giữ mã đơn trước** để khách quét/nhập nội dung. Đổi giảm giá chỉ đổi số tiền trong QR, mã giữ nguyên. Đổi nội dung giỏ thì cấp mã mới; số đã cấp không tái sử dụng (có thể nhảy số nếu khách bỏ thanh toán — đổi lại không bao giờ trùng nội dung chuyển khoản).
- Tiền mặt cấp mã tại thời điểm lưu đơn.
- Nếu máy chủ nhận một đơn có mã trùng với đơn khác (trường hợp bất thường như sao chép thiết bị), máy chủ vẫn giữ đơn và gắn hậu tố `-Rxxxx` để đối soát thay vì làm mất đơn.
- Đối soát sao kê: lọc giao dịch theo nội dung chuyển khoản chứa mã đơn; kiểm tra nhanh hai số cuối bằng công thức mod-97 (app tự kiểm tra khi hiển thị/lưu).

## 3. Thông tin trên phiếu

Phiếu in, PDF và văn bản chia sẻ dùng chung một layout đo chữ thật và xuống dòng, không cắt số tiền ở mép phải. Phiếu gồm: tên/địa chỉ/SĐT cửa hàng, mã đơn, thời gian, quầy bán, trạng thái, khách hàng/SĐT/ghi chú (nếu nhập), từng dòng hàng kèm mã vạch, tạm tính/giảm giá/tổng cộng, thông tin thanh toán (tiền khách đưa/tiền thừa hoặc ngân hàng + tài khoản đã che + nội dung chuyển khoản + mã VietQR), lý do hủy nếu có, và dòng “Phiếu bán hàng — không phải hóa đơn điện tử thuế”.
