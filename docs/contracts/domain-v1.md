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

## 13. Mô hình bảng chi tiết (bổ sung cho §8)

| Bảng | Trường chính |
|---|---|
| `shop` | id, name, timezone, createdAtUtc, updatedAtUtc, catalogRevision |
| `product` | id, shopId, name, priceVnd (>= 0), productDescription (mô tả ngắn, không bắt buộc; máy/backup bản cũ thiếu trường này vẫn đọc được), isHidden, createdAtUtc, updatedAtUtc, revision |
| `barcode` | id, shopId, productId, code (chuỗi, giữ số 0 đầu), unique theo (shopId, code) với mã đã nhập |
| `cart` | id, shopId, deviceId, updatedAtUtc, checkoutAttemptId (nullable) |
| `cart_line` | id, cartId, productId, productNameSnapshot, unitPriceVndSnapshot, quantity (> 0), addedAtUtc |
| `orders` | id, shopId, deviceId, receiptNumber, status (`paid`/`cancelled`), subtotalVnd, discountVnd, totalVnd, paymentMethod (`cash`/`transfer`), cashReceivedVnd (nullable), changeVnd (nullable), checkoutAttemptId (unique), createdAtUtc, businessDate (yyyy-MM-dd theo timezone shop) |
| `order_line` | id, orderId, productId (nullable), productNameSnapshot, barcodeSnapshot (nullable), unitPriceVnd, quantity, lineTotalVnd |
| `cancellation` | id, orderId (unique), reason, actorDeviceId, actorRole (`owner`/`staff`), createdAtUtc |
| `device` | id, shopId, displayName, role (`owner`/`staff`), publicKeyFingerprint, pairedAtUtc, revokedAtUtc (nullable), lastSeenAtUtc |
| `outbox` | id (eventId), shopId, deviceId, type, payloadJson, createdAtUtc, attemptCount, lastAttemptAtUtc, ackedAtUtc (nullable) |
| `processed_event` | eventId (PK), orderId (nullable), processedAtUtc |
| `entitlement` | id, platform (`ios`/`android`), productId, isPro, source (`store`/`none`), updatedAtUtc |
| `printer_profile` | id, shopId, displayName, paperWidthMm (58/80), transport (`ble`/`spp`/`lan`), modelName, encodingFallback (`bitmap`/`native`) |
| `print_job` | id, orderId, printerProfileId (nullable), status (`queued`/`sending`/`sent`/`failed`/`unknown`), createdAtUtc, updatedAtUtc, errorCode (nullable) |
| `widget_snapshot` | shopId (PK), businessDate, revenueVnd, orderCount, updatedAtUtc |

## 14. Quy tắc bổ sung cho thanh toán, hủy và vai trò

- Giảm giá nằm trong `0 … tạm tính` (fixture `discount-bounds`); ngoài khoảng là lỗi, không lưu đơn.
- Chuyển khoản chỉ lưu đơn khi người bán xác nhận đã nhận đủ; ứng dụng không xác minh giao dịch ngân hàng.
- `checkoutAttemptId` (idempotency key §5) ổn định cho một lần chốt: giữ nguyên khi retry cùng giỏ, sinh mới khi giỏ đã đổi. Replay cùng attempt trả về đơn cũ.
- Chỉ chủ (owner) hủy được đơn đã lưu; nhân viên không hủy đơn đã lưu mà nhờ chủ. Hủy ghi `cancellation` (lý do, thời điểm, người thao tác, vai trò), giữ lịch sử, loại khỏi doanh thu (§7).
- Doanh thu ngày = tổng `totalVnd` của đơn `paid` theo `businessDate` (timezone shop). Doanh thu theo quầy (Pro) gom theo `deviceId`.
- Số lượng trong giỏ là số nguyên > 0; giảm về 0 thì xóa dòng. Giá danh mục đổi không tự áp vào giỏ — hỏi người bán trước (§4).

## 15. Backup/restore chi tiết (bổ sung cho §9)

- File JSON có `formatVersion` (số nguyên, v1 = 1), `exportedAtUtc`, `appPlatform`, dữ liệu shop/product/barcode/orders/order_line/cancellation/printer_profile.
- Không đưa vào backup: entitlement, khóa thiết bị, mã mời ghép quầy, thông tin thanh toán store.
- Restore: kiểm tra cấu trúc + phiên bản → xem trước số bản ghi → xác nhận → tạo bản an toàn (snapshot DB hiện tại) → áp dụng trong transaction. File lỗi hoặc `formatVersion` không hỗ trợ: không thay dữ liệu hiện tại.

## 16. Tem và in phiếu

- Tem: Code 128 và QR cho mã sản phẩm; xuất PNG/PDF. Nội dung tem tối thiểu: tên hàng, giá, mã vạch.
- Pipeline in: `Receipt → Template → PrintService → Driver → Transport`. Lưu đơn trước khi tạo print job.
- Mỗi lần in lại dùng cùng `orderId`, tạo print job mới. Trạng thái: `queued`, `sending`, `sent`, `failed`, `unknown`.
- Chỉ hiển thị "đã in" khi máy in trả tín hiệu xác nhận đáng tin; không rõ kết quả thì hiển thị `unknown` (S11-P) và để người dùng kiểm tra giấy rồi bấm in lại — app không tự gửi lại, không tự đổi máy in. Đã gửi dữ liệu in (S11-S) khác với đã in thành công.
- Khổ giấy 58mm và 80mm; kiểm thử dấu tiếng Việt, fallback bitmap đơn sắc (raster) khi máy in không hỗ trợ tiếng Việt.
- Phiếu bán hàng ghi rõ không phải hóa đơn điện tử thuế.

## 17. Mã lỗi nghiệp vụ chuẩn

| Mã | Ý nghĩa |
|---|---|
| `EMPTY_CART` | Giỏ trống khi thanh toán |
| `DISCOUNT_EXCEEDS_SUBTOTAL` | Giảm giá vượt tạm tính |
| `INSUFFICIENT_CASH` | Tiền khách đưa thiếu |
| `TRANSFER_NOT_CONFIRMED` | Chuyển khoản chưa được xác nhận đã nhận đủ |
| `DUPLICATE_BARCODE` | Mã vạch trùng trong shop |
| `INVALID_PRICE` | Giá âm hoặc tràn số |
| `INVALID_NAME` / `INVALID_QUANTITY` | Tên trống / số lượng không hợp lệ |
| `PRODUCT_NOT_FOUND` | Không tìm thấy mã |
| `PERMISSION_DENIED` | Vai trò không có quyền |
| `PRO_REQUIRED` | Tính năng cần Pro |
| `BACKUP_INVALID` | File backup lỗi/khác phiên bản |
| `PRINT_UNKNOWN` | Không rõ kết quả in |
| `ORDER_ALREADY_CANCELLED` | Đơn đã hủy trước đó |
| `PAYMENT_ACCOUNT_MISSING` | Chưa cấu hình tài khoản nhận VietQR |
| `PAYMENT_ACCOUNT_INVALID` | Tài khoản nhận VietQR sai định dạng |
| `CUSTOMER_INFO_INVALID` | Thông tin khách hàng sai định dạng |

## 18. Fixture bắt buộc

Shop **Tạp hóa Minh Anh**: `000001` Mì Hảo Hảo 4.500đ, `000002` Coca-Cola 10.000đ, `000003` Oreo 15.000đ.
Quét ×5, ×2, ×1 → tổng **57.500đ**; khách đưa 100.000đ → thừa **42.500đ**.
Giảm 2.500đ → tổng **55.000đ**. Tiền mặt 54.999đ ở biến thể giảm giá: **không lưu đơn**.
Chi tiết máy đọc được ở `qa-fixtures-v1.json` (scenario lõi + scenario mở rộng chuyển khoản,
snapshot giá, hủy loại khỏi doanh thu, LAN replay dedupe).

## 19. VietQR offline, mã đơn và nội dung phiếu (bổ sung cho §5, §6, §16)

### 19.1 Phương thức thanh toán

- Ba phương thức: `cash` (tiền mặt), `transfer` (chuyển khoản thủ công), `vietqr` (VietQR).
- `transfer` và `vietqr` cùng quy tắc: người bán xác nhận đã nhận đủ tiền mới được lưu đơn; app không xác minh giao dịch ngân hàng. Thiếu xác nhận → `TRANSFER_NOT_CONFIRMED`.
- Cấu hình tài khoản nhận VietQR theo shop: `bankBin` (6 chữ số), `bankName`, `accountNumber` (4–32 ký tự chữ/số), `accountName` (chuẩn hóa chữ in hoa không dấu, ≤ 50), `enabled`. Chỉ chủ quầy sửa; nhân viên nhận bản đồng bộ chỉ đọc qua LAN (§10 của lan-v1). Đây là thông tin nhận tiền công khai, được đưa vào backup.
- Một shop giữ được nhiều tài khoản nhận tiền (`id` riêng từng tài khoản); đúng một tài khoản `isActive=true` được dùng tạo QR. Tài khoản đầu tiên tự thành đang dùng; xóa tài khoản đang dùng thì tài khoản còn lại mới nhất thành đang dùng. Đồng bộ LAN chỉ gửi tài khoản đang dùng (nhân viên không nhận danh sách dự phòng); backup chứa mọi tài khoản kèm `isActive`. Payload/backup cũ thiếu `id`/`isActive` vẫn giải mã được: tài khoản duy nhất được coi là đang dùng.
- Payload VietQR sinh offline theo EMVCo/NAPAS: tag `00`="01", `01`="12" (động), `38` gồm GUID `A000000727`, template thụ hưởng (BIN + số tài khoản), dịch vụ `QRIBFTTA`; `52`="0000", `53`="704", `54`=số tiền đồng nguyên, `58`="VN", `59`=tên chủ tài khoản, `60`="Vietnam", `62/08`=nội dung (mã đơn, ≤ 25 ký tự), `63`=CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF) trên toàn bộ payload gồm cả `6304`.
- Chưa cấu hình tài khoản hợp lệ mà chọn `vietqr` → `PAYMENT_ACCOUNT_MISSING`; cấu hình sai định dạng → `PAYMENT_ACCOUNT_INVALID`.
- Đơn VietQR lưu snapshot: `paymentReference` (= mã đơn), `vietQrPayload`, `paymentBankName`, `paymentAccountName`, `paymentAccountLast4`. Phiếu cũ không đổi khi cấu hình tài khoản thay đổi.
- Có thể in **phiếu thanh toán QR** trước khi lưu đơn (mã đơn đã giữ + số tiền hiện tại). Phiếu này không ghi lịch sử/doanh thu; đơn chỉ tồn tại sau khi người bán bấm “Đã nhận tiền”.

### 19.2 Mã đơn chống trùng nhiều quầy

- Định dạng: `HD-YYYYMMDD-Q##-####-CC` (23 ký tự, vừa giới hạn 25 ký tự của nội dung VietQR).
- `Q##`: mã quầy do máy chủ cấp — `Q01` chủ quầy, `Q02`… nhân viên theo thứ tự ghép; không tái sử dụng trong cùng shop kể cả sau khi thu hồi thiết bị.
- `####`: số thứ tự trong ngày của riêng quầy, cấp trong cùng transaction lưu đơn từ bộ đếm bền vững theo `(shopId, deviceId, businessDate)`. Hai quầy bán đồng thời khác nhau nhờ `Q##`; cùng quầy được transaction tuần tự hóa.
- `CC`: hai số kiểm tra mod-97 kiểu IBAN: `98 − (số(YYYYMMDD + Q## + #### + "00") mod 97)`.
- Chọn `transfer`/`vietqr`: app giữ mã đơn trước cho giỏ hiện tại (gắn `checkoutAttemptId`). Đổi giảm giá giữ mã, đổi số tiền QR. Đổi nội dung giỏ → giữ mã mới; số đã cấp không tái sử dụng.
- Ràng buộc DB: duy nhất `(shopId, orderCode)` và `(shopId, deviceId, businessDate, dailySequence)`.
- Máy chủ nhận đơn có `orderCode` trùng với `orderId` khác: vẫn lưu đơn, đổi mã thành `orderCode + "-R" + 4 ký tự đầu của orderId` (viết hoa, bỏ dấu gạch) để đối soát, không làm mất đơn.
- Dữ liệu cũ khi migration: gán mã quầy theo thứ tự thiết bị xuất hiện trong shop, số thứ tự theo thời gian tạo đơn trong từng `(shop, device, businessDate)`, rồi sinh mã theo công thức trên.

### 19.3 Thông tin khách hàng và cửa hàng

- Đơn có trường tùy chọn `customerName` (≤ 80), `customerPhone` (8–15 chữ số), `customerNote` (≤ 160), nhập tại màn thanh toán. Sai định dạng SĐT → `CUSTOMER_INFO_INVALID`.
- Shop có `address`/`phone` tùy chọn, in ở đầu phiếu. Chủ quầy sửa trong Cài đặt; đồng bộ sang nhân viên qua LAN.
- Backup/LAN payload cũ thiếu các trường mới vẫn phải giải mã được (mặc định nil/rỗng).

### 19.4 Nội dung và layout phiếu

- Phiếu in nhiệt, PDF và văn bản chia sẻ dùng cùng nội dung: shop (tên/địa chỉ/SĐT), mã đơn, thời gian, quầy bán, trạng thái, khách hàng (hoặc “Khách lẻ”), SĐT/ghi chú nếu có, từng dòng hàng (tên, mã vạch nếu có, đơn giá × số lượng = thành tiền), tạm tính/giảm giá/tổng cộng, khối thanh toán (tiền mặt: khách đưa/thừa; chuyển khoản/VietQR: ngân hàng, chủ tài khoản, tài khoản che `••••` + 4 số cuối, nội dung chuyển khoản, ảnh QR khi có payload), lý do hủy nếu đã hủy, lời cảm ơn và dòng không phải hóa đơn điện tử thuế.
- Ảnh QR VietQR chỉ in trên phiếu thanh toán chưa thanh toán; phiếu của đơn đã thanh toán không in QR mà in watermark chéo ĐÃ THANH TOÁN (đơn hủy: ĐÃ HỦY) trên bản in nhiệt và PDF.
- Layout phải **đo chữ thật và xuống dòng** theo khổ giấy (58mm = 384 chấm, 80mm = 576 chấm) hoặc khổ PDF; cấm cắt số tiền/mã đơn ở mép phải và cấm cắt dòng cuối bằng prefix cố định.
- In QR: chế độ bitmap vẽ QR vào raster; chế độ chữ native dùng lệnh QR ESC/POS `GS ( k`. Transport gồm BLE và LAN TCP (mặc định cổng 9100) cho máy in mạng thật và phần mềm giả lập; hồ sơ giả lập chỉ tồn tại trong dữ liệu thiết bị dev.
- Layout phiếu fit theo khổ giấy của hồ sơ máy in (58mm = 384 điểm, 80mm = 576 điểm) với lề an toàn hai bên; không nội dung nào được cắt ở mép giấy. Khổ giấy suy từ tên máy in khi tạo hồ sơ (model có "80" → 80mm, model 58mm phổ biến như XP-Q200/MTP-2 → 58mm; LAN mặc định 80mm, Bluetooth mặc định 58mm) và người bán đổi được trong cấu hình; phiếu in thử có thước căn mép để kiểm chứng fit. In ưu tiên máy in thành công gần nhất; máy ưu tiên lỗi trước khi gửi dữ liệu thì thử máy tiếp theo, lỗi chưa rõ kết quả thì dừng để không in trùng.

## 20. Nhập sản phẩm theo lô và xuất báo cáo đơn hàng

- Nhập theo lô chỉ theo file mẫu CSV (header ten_san_pham,gia_ban,ma_vach,mo_ta; ma_vach/mo_ta tùy chọn). Dấu phân cách tự nhận diện theo dòng tiêu đề: dấu phẩy hoặc dấu chấm phẩy `;` (Excel vi-VN lưu CSV bằng `;`). Tiêu đề chấp nhận 2–4 cột đầu của mẫu, so khớp không phân biệt hoa/thường/dấu tiếng Việt và khoảng trắng hiểu như `_`; hơn 4 cột bị từ chối, dòng dữ liệu nhiều cột hơn tiêu đề là lỗi theo dòng. Giá là số nguyên VND > 0 (chữ số thuần hoặc nhóm nghìn `4.500`; số thập phân như `4500.5` bị từ chối); mã vạch giữ số 0 đầu, kể cả dạng text Excel `="000001"`, duy nhất trong shop. Trùng mã vạch: mặc định bỏ qua dòng, chỉ cập nhật khi người bán bật tùy chọn cập nhật theo mã vạch (mô tả nhập trống giữ mô tả cũ, sản phẩm đang ẩn được hiện lại). Nhập trong một transaction; báo cáo số thêm mới/cập nhật/bỏ qua kèm lý do theo dòng, gồm cả lỗi phân tích file.
- Xuất báo cáo đơn hàng theo khoảng ngày kinh doanh (businessDate) dạng CSV (UTF-8 BOM, mở bằng Excel) hoặc PDF. Tổng doanh thu chỉ tính đơn paid, đơn cancelled liệt kê riêng trạng thái và không cộng vào doanh thu. Nhân viên chỉ xuất đơn của thiết bị mình. CSV: SĐT toàn chữ số bắt đầu bằng 0 ghi dạng text Excel (`="090..."`) để không mất số 0 đầu; đơn tiền mặt để trống cột Nội dung CK; ô text bắt đầu bằng `=`, `+`, `-`, `@` được tiền tố `'` chống formula injection; cuối file có dòng "Phiếu bán hàng — không phải hóa đơn điện tử thuế." PDF: mọi dòng đo chữ và xuống dòng theo khổ trang, khối đơn không vừa phần trang còn lại thì sang trang mới (khối cao hơn một trang tách theo dòng), kèm giảm giá/SĐT khách/nội dung CK/lý do hủy khi có.
