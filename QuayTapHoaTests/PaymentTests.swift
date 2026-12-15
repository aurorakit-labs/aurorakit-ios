import XCTest
@testable import QuayTapHoa

final class PaymentTests: XCTestCase {
    private func makeConfig() -> PaymentAccountConfig {
        PaymentAccountConfig(shopId: "shop-1", bankBin: "970436", bankName: "Vietcombank",
                             accountNumber: "0123456789", accountName: "Nguyễn Văn A", enabled: true)
    }

    func testVietQRPayloadVector() throws {
        let payload = try VietQR.payload(config: makeConfig(), amountVnd: 50_000, content: "HD1024")
        XCTAssertEqual(payload, "00020101021238540010A00000072701240006970436011001234567890208QRIBFTTA5204000053037045405500005802VN5912NGUYEN VAN A6007Vietnam62100806HD1024630459CD")
    }

    func testVietQRPayloadCarriesAmountAndOrderCode() throws {
        let code = OrderCode.make(businessDate: "2026-12-12", counterCode: "Q02", dailySequence: 7)
        let payload = try VietQR.payload(config: makeConfig(), amountVnd: 55_000, content: code)
        XCTAssertTrue(payload.contains("540555000"))
        XCTAssertTrue(payload.contains(code))
        XCTAssertTrue(payload.hasPrefix("000201010212"))
        XCTAssertLessThanOrEqual(code.count, 25)
    }

    func testVietQRStaticPayloadHasNoAmount() throws {
        let payload = try VietQR.staticPayload(config: makeConfig())
        XCTAssertTrue(payload.hasPrefix("000201010211"))
        XCTAssertFalse(payload.contains("5405"))
    }

    func testAccountNameNormalizationRemovesDiacritics() {
        XCTAssertEqual(VietQR.normalizedAccountName("Nguyễn Văn Đức"), "NGUYEN VAN DUC")
        XCTAssertEqual(VietQR.normalizedAccountName("Đỗ Thị Hồng"), "DO THI HONG")
    }

    func testPaymentAccountValidation() {
        XCTAssertThrowsError(try PaymentAccountConfig(shopId: "s", bankBin: "123", bankName: "Bank",
                                                      accountNumber: "0123456789", accountName: "A").validate())
        XCTAssertThrowsError(try PaymentAccountConfig(shopId: "s", bankBin: "970436", bankName: "Bank",
                                                      accountNumber: "12", accountName: "A").validate())
        XCTAssertNoThrow(try makeConfig().validate())
    }

    func testOrderCodeFormatAndCheckDigits() {
        let first = OrderCode.make(businessDate: "2026-12-12", counterCode: "Q01", dailySequence: 1)
        XCTAssertEqual(first, "HD-20261212-Q01-0001-28")
        XCTAssertTrue(OrderCode.isValid(first))
        XCTAssertFalse(OrderCode.isValid("HD-20261212-Q01-0001-99"))
        XCTAssertFalse(OrderCode.isValid("HD-20261212-Q01-0001"))
    }

    func testDifferentCountersProduceDifferentCodesSameSequence() {
        let owner = OrderCode.make(businessDate: "2026-12-12", counterCode: "Q01", dailySequence: 1)
        let staff = OrderCode.make(businessDate: "2026-12-12", counterCode: "Q02", dailySequence: 1)
        XCTAssertNotEqual(owner, staff)
        XCTAssertTrue(OrderCode.isValid(owner))
        XCTAssertTrue(OrderCode.isValid(staff))
    }

    func testCheckoutVietQRRequiresSellerConfirmation() throws {
        let line = CartLine(cartId: "c1", productId: "p1", productNameSnapshot: "Mì Hảo Hảo",
                            unitPriceVndSnapshot: 4_500, quantity: 1)
        XCTAssertThrowsError(try CheckoutCalculator.totals(lines: [line], discountVnd: 0, method: .vietqr,
                                                           cashReceivedVnd: nil, sellerConfirmed: false))
        let totals = try CheckoutCalculator.totals(lines: [line], discountVnd: 0, method: .vietqr,
                                                   cashReceivedVnd: nil, sellerConfirmed: true)
        XCTAssertEqual(totals.totalVnd, 4_500)
        XCTAssertNil(totals.changeVnd)
    }

    func testLegacyOrderDecodesWithoutNewFields() throws {
        let json = """
        {"id":"o1","shopId":"s1","deviceId":"d1","receiptNumber":2,"status":"paid",
         "subtotalVnd":10000,"discountVnd":0,"totalVnd":10000,"paymentMethod":"transfer",
         "cashReceivedVnd":null,"changeVnd":null,"checkoutAttemptId":"a1",
         "createdAtUtc":1765570000000,"businessDate":"2026-12-12"}
        """
        let order = try JSONDecoder().decode(Order.self, from: Data(json.utf8))
        XCTAssertEqual(order.dailySequence, 2)
        XCTAssertTrue(OrderCode.isValid(order.displayOrderCode))
        XCTAssertNil(order.customerName)
    }

    func testReceiptPlainTextContainsOrderCodeAndCustomer() {
        let code = OrderCode.make(businessDate: "2026-12-12", counterCode: "Q01", dailySequence: 3)
        let order = Order(shopId: "s1", deviceId: "d1", receiptNumber: 3, orderCode: code,
                          counterCode: "Q01", dailySequence: 3, subtotalVnd: 57_500,
                          discountVnd: 2_500, totalVnd: 55_000, paymentMethod: .vietqr,
                          customerName: "Chị Lan", customerPhone: "0901234567",
                          paymentReference: code, vietQrPayload: "000201",
                          paymentBankName: "Vietcombank", paymentAccountName: "NGUYEN VAN A",
                          paymentAccountLast4: "6789", checkoutAttemptId: "a1",
                          createdAtUtc: 1_765_570_000_000, businessDate: "2026-12-12")
        let receipt = Receipt(shopName: "Tạp hóa Minh Anh", shopTimezone: "Asia/Ho_Chi_Minh",
                              shopAddress: "12 Lê Lợi", shopPhone: "0909000000",
                              counterName: "Quầy Q01 (máy này)", order: order,
                              lines: [OrderLine(orderId: order.id, productId: "p1",
                                                productNameSnapshot: "Xịt tóc ướt", barcodeSnapshot: "000009",
                                                unitPriceVnd: 1_000_000, quantity: 1, lineTotalVnd: 1_000_000)])
        let text = receipt.plainText()
        XCTAssertTrue(text.contains(code))
        XCTAssertTrue(text.contains("Chị Lan"))
        XCTAssertTrue(text.contains("0901234567"))
        XCTAssertTrue(text.contains("12 Lê Lợi"))
        XCTAssertTrue(text.contains("1.000.000 đ"))
        XCTAssertTrue(text.contains("không phải hóa đơn điện tử thuế"))
    }

    func testReceiptTextLinesDoNotExceedPaperWidth() {
        let code = OrderCode.make(businessDate: "2026-12-12", counterCode: "Q02", dailySequence: 12)
        let order = Order(shopId: "s1", deviceId: "d2", receiptNumber: 12, orderCode: code,
                          counterCode: "Q02", dailySequence: 12, subtotalVnd: 1_000_000,
                          discountVnd: 0, totalVnd: 1_000_000, paymentMethod: .vietqr,
                          customerName: "Khách hàng có tên rất dài để kiểm tra xuống dòng trên phiếu in nhiệt",
                          paymentReference: code, vietQrPayload: "000201010212",
                          checkoutAttemptId: "a2", createdAtUtc: 1_765_570_000_000, businessDate: "2026-12-12")
        let receipt = Receipt(shopName: "Tạp Hoá Tuân Lê", shopTimezone: "Asia/Ho_Chi_Minh",
                              order: order,
                              lines: [OrderLine(orderId: order.id, productId: "p1",
                                                productNameSnapshot: "Xịt tóc ướt loại đặc biệt dung tích lớn",
                                                barcodeSnapshot: "000009", unitPriceVnd: 1_000_000,
                                                quantity: 1, lineTotalVnd: 1_000_000)])
        for dots in [Int64(384), Int64(512), Int64(576)] {
            let lines = ReceiptTemplate.textLines(receipt: receipt, printDots: dots)
            let limit = ReceiptTemplate.nativeCharWidth(printDots: dots)
            XCTAssertTrue(lines.allSatisfy { $0.count <= limit }, "Có dòng vượt vùng in \(dots) dot: \(lines.filter { $0.count > limit })")
            XCTAssertTrue(lines.contains { $0.contains("1.000.000 đ") })
            XCTAssertTrue(lines.contains { $0.contains(code) })
        }
    }

    /// Ảnh raster in nhiệt phải đúng số điểm của khổ giấy (576 cho 80mm, 384 cho 58mm),
    /// không bị phóng theo tỉ lệ màn hình — nếu không máy in sẽ cắt mất mép phải.
    func testReceiptBitmapMatchesPaperDots() {
        let code = OrderCode.make(businessDate: "2026-12-12", counterCode: "Q01", dailySequence: 1)
        let order = Order(shopId: "s1", deviceId: "d1", receiptNumber: 1, orderCode: code,
                          counterCode: "Q01", dailySequence: 1, subtotalVnd: 57_500,
                          discountVnd: 0, totalVnd: 57_500, paymentMethod: .cash,
                          cashReceivedVnd: 100_000, changeVnd: 42_500,
                          checkoutAttemptId: "a3", createdAtUtc: 1_765_570_000_000, businessDate: "2026-12-12")
        let receipt = Receipt(shopName: "Tạp hóa Minh Anh", shopTimezone: "Asia/Ho_Chi_Minh",
                              order: order,
                              lines: [OrderLine(orderId: order.id, productId: "p1",
                                                productNameSnapshot: "Mì Hảo Hảo", barcodeSnapshot: "000001",
                                                unitPriceVnd: 4_500, quantity: 5, lineTotalVnd: 22_500)])
        XCTAssertEqual(ReceiptTemplate.bitmap(receipt: receipt, printDots: 576).cgImage?.width, 576)
        XCTAssertEqual(ReceiptTemplate.bitmap(receipt: receipt, printDots: 512).cgImage?.width, 512)
        XCTAssertEqual(ReceiptTemplate.bitmap(receipt: receipt, printDots: 384).cgImage?.width, 384)
    }

    /// Ảnh mẫu có vạch cột dọc ở mép nội dung + vạch ngang giữa ảnh để bắt lỗi xé dòng/lệch cột.
    private func rasterPatternImage(width: Int, height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2, height: height))
            ctx.fill(CGRect(x: 20, y: 0, width: 2, height: height))
            ctx.fill(CGRect(x: width - 2, y: 0, width: 2, height: height))
            ctx.fill(CGRect(x: 0, y: height / 2, width: width, height: 3))
        }
    }

    /// Giải mã GS v 0 độc lập theo spec: trả các khối (byte/dòng, số dòng, payload).
    private func decodeRasterBlocks(_ data: Data) -> [(bytesPerRow: Int, rows: Int, payload: [UInt8])] {
        let bytes = [UInt8](data)
        var blocks: [(Int, Int, [UInt8])] = []
        var i = 0
        while i + 8 <= bytes.count {
            if bytes[i] == 0x1D, bytes[i + 1] == 0x76, bytes[i + 2] == 0x30 {
                let bpr = Int(bytes[i + 4]) | (Int(bytes[i + 5]) << 8)
                let rows = Int(bytes[i + 6]) | (Int(bytes[i + 7]) << 8)
                let payload = Array(bytes[(i + 8)..<min(bytes.count, i + 8 + bpr * rows)])
                blocks.append((bpr, rows, payload))
                i += 8 + bpr * rows
            } else {
                i += 1
            }
        }
        return blocks
    }

    /// Encoder GS v 0: header khớp payload, chia khối <= 128 dòng, có GS P/GS L/GS W,
    /// và giải mã ngược ra đúng từng điểm ảnh nguồn (không xé dòng/lệch cột/cắt mép).
    func testRasterEncoderHeaderBandingAndRoundTrip() {
        for (width, expectedBytesPerRow) in [(384, 48), (576, 72)] {
            let height = 600
            let image = rasterPatternImage(width: width, height: height)
            let data = ESCPOSDriver.rasterData(image: image)
            let bytes = [UInt8](data)
            // GS P 203 203, GS L 0 0, GS W <width dot> phải xuất hiện trước khối raster đầu tiên.
            func contains(_ seq: [UInt8]) -> Bool {
                guard bytes.count >= seq.count else { return false }
                return (0...(bytes.count - seq.count)).contains { Array(bytes[$0..<($0 + seq.count)]) == seq }
            }
            XCTAssertTrue(contains([0x1D, 0x50, 203, 203]), "Thiếu GS P ở khổ \(width)")
            XCTAssertTrue(contains([0x1D, 0x4C, 0x00, 0x00]), "Thiếu GS L ở khổ \(width)")
            XCTAssertTrue(contains([0x1D, 0x57, UInt8(width & 0xFF), UInt8((width >> 8) & 0xFF)]), "Thiếu GS W ở khổ \(width)")

            let blocks = decodeRasterBlocks(data)
            XCTAssertEqual(blocks.count, 5, "600 dòng phải chia 5 khối 128 dòng ở khổ \(width)")
            XCTAssertEqual(blocks.reduce(0) { $0 + $1.rows }, height)
            for block in blocks {
                XCTAssertEqual(block.bytesPerRow, expectedBytesPerRow)
                XCTAssertLessThanOrEqual(block.rows, ESCPOSDriver.rasterBandRows)
                XCTAssertEqual(block.payload.count, block.bytesPerRow * block.rows,
                               "Payload khối phải đúng x*y byte")
            }
            // Giải mã ngược: điểm đen phải khớp đúng mẫu (cột x=0,20,width-2 và vạch ngang giữa).
            func isBlack(x: Int, y: Int) -> Bool {
                var row = y
                for block in blocks {
                    if row < block.rows {
                        let byte = block.payload[row * block.bytesPerRow + x / 8]
                        return byte & UInt8(0x80 >> (x % 8)) != 0
                    }
                    row -= block.rows
                }
                return false
            }
            for y in [0, 100, height / 2 + 1, height - 1] {
                XCTAssertTrue(isBlack(x: 0, y: y), "Cột mép trái mất ở y=\(y), khổ \(width)")
                XCTAssertTrue(isBlack(x: 20, y: y), "Cột x=20 lệch ở y=\(y), khổ \(width)")
                XCTAssertTrue(isBlack(x: width - 1, y: y), "Cột mép phải mất ở y=\(y), khổ \(width)")
            }
            for y in [0, 100, height - 1] {
                XCTAssertFalse(isBlack(x: 100, y: y), "Điểm trắng thành đen ở y=\(y), khổ \(width)")
            }
            XCTAssertTrue(isBlack(x: 100, y: height / 2), "Vạch ngang giữa ảnh mất ở khổ \(width)")
            XCTAssertTrue(isBlack(x: 100, y: height / 2 + 2), "Vạch ngang giữa ảnh mất ở khổ \(width)")
            XCTAssertFalse(isBlack(x: 100, y: height / 2 + 10), "Vạch ngang bị xé xuống ở khổ \(width)")
        }
    }

    /// Đơn mẫu tiếng Việt đủ dấu, tên hàng dài, số tiền lớn — dùng cho các test in.
    private func sampleReceipt() -> Receipt {
        let order = Order(shopId: "shop-1", deviceId: "dev-1", receiptNumber: 7,
                          subtotalVnd: 1_234_500, discountVnd: 0, totalVnd: 1_234_500,
                          paymentMethod: .cash, cashReceivedVnd: 1_300_000, changeVnd: 65_500,
                          customerName: "Đặng Văn Đức",
                          checkoutAttemptId: "attempt-7", businessDate: "2026-12-14")
        let lines = [
            OrderLine(orderId: order.id, productId: "p1",
                      productNameSnapshot: "Nước mắm Phú Quốc đặc biệt chai 750ml",
                      barcodeSnapshot: "8934567000011", unitPriceVnd: 85_000, quantity: 2, lineTotalVnd: 170_000),
            OrderLine(orderId: order.id, productId: "p2",
                      productNameSnapshot: "Đường cát trắng Biên Hòa gói 1kg",
                      barcodeSnapshot: "8934567000028", unitPriceVnd: 24_500, quantity: 1, lineTotalVnd: 24_500),
            OrderLine(orderId: order.id, productId: "p3",
                      productNameSnapshot: "Cà phê sữa đá đóng chai",
                      barcodeSnapshot: "8934567000035", unitPriceVnd: 260_000, quantity: 4, lineTotalVnd: 1_040_000),
        ]
        return Receipt(shopName: "Tạp hóa Minh Anh", shopTimezone: "Asia/Ho_Chi_Minh",
                       order: order, lines: lines)
    }

    /// Luồng byte raster phải phân tích nghiêm ngặt được từ đầu tới cuối:
    /// không byte thừa (ký tự rác), không lệnh mở ngăn kéo (ESC p),
    /// mỗi khối GS v 0 <= 128 dòng và payload đúng x*y.
    func testRasterStreamStrictParseAndNoDrawerCommand() {
        for printDots: Int64 in [384, 512, 576] {
            let image = ReceiptTemplate.bitmap(receipt: sampleReceipt(), printDots: printDots)
            let data = ESCPOSDriver.rasterData(image: image)
            let bytes = [UInt8](data)
            for i in 0..<(bytes.count - 1) {
                XCTAssertFalse(bytes[i] == 0x1B && bytes[i + 1] == 0x70,
                               "Stream chứa lệnh mở ngăn kéo ESC p ở vùng in \(printDots) dot")
            }
            var i = 0
            func expect(_ seq: [UInt8], _ what: String) {
                XCTAssertEqual(Array(bytes[i..<min(bytes.count, i + seq.count)]), seq,
                               "Thiếu \(what) tại offset \(i), khổ \(paperWidthMm)mm")
                i += seq.count
            }
            expect([0x1B, 0x40], "ESC @")
            expect([0x1D, 0x50, 203, 203], "GS P")
            expect([0x1D, 0x4C, 0x00, 0x00], "GS L")
            let width = paperWidthMm >= 80 ? 576 : 384
            expect([0x1D, 0x57, UInt8(width & 0xFF), UInt8((width >> 8) & 0xFF)], "GS W")
            var totalRows = 0
            while i + 8 <= bytes.count, bytes[i] == 0x1D, bytes[i + 1] == 0x76, bytes[i + 2] == 0x30 {
                let bpr = Int(bytes[i + 4]) | (Int(bytes[i + 5]) << 8)
                let rows = Int(bytes[i + 6]) | (Int(bytes[i + 7]) << 8)
                XCTAssertEqual(bpr, width / 8)
                XCTAssertLessThanOrEqual(rows, ESCPOSDriver.rasterBandRows)
                XCTAssertGreaterThan(rows, 0)
                totalRows += rows
                i += 8 + bpr * rows
                XCTAssertLessThanOrEqual(i, bytes.count, "Payload khối vượt quá stream")
            }
            XCTAssertEqual(totalRows, Int(image.size.height), "Tổng dòng khối phải bằng chiều cao ảnh")
            expect([0x1B, 0x64, 0x03], "ESC d 3")
            expect([0x1D, 0x56, 0x42, 0x00], "GS V cắt giấy")
            XCTAssertEqual(i, bytes.count, "Còn byte thừa sau lệnh cắt — nguồn ký tự rác cuối phiếu")
        }
    }

    /// Watermark đơn đã thanh toán phải hiện rõ sau dither và không xóa mất chữ đen:
    /// mọi điểm đen của bản không watermark vẫn đen ở bản có watermark,
    /// đồng thời bản có watermark có thêm điểm đen của chữ chìm.
    func testWatermarkVisibleAfterDitherAndTextIntact() {
        let receipt = sampleReceipt()
        let metrics = ReceiptLayoutMetrics(width: 384, padding: 20, titleSize: 23, headingSize: 21,
                                           bodySize: 19, smallSize: 16, qrSize: 220)
        let blocks = ReceiptLayout.blocks(receipt: receipt)
        let height = ReceiptLayout.height(blocks: blocks, metrics: metrics)
        func render(watermark: String?) -> [UInt8] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: 384, height: height), format: format).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 384, height: height))
                ReceiptLayout.draw(blocks: blocks, metrics: metrics, watermark: watermark)
            }
            let data = ESCPOSDriver.rasterData(image: image)
            return decodeRasterBlocks(data).flatMap { $0.payload }
        }
        let plain = render(watermark: nil)
        let marked = render(watermark: ReceiptLayout.watermarkText(receipt: receipt))
        XCTAssertEqual(plain.count, marked.count)
        var plainBlack = 0
        var markedBlack = 0
        var lostTextDots = 0
        for idx in plain.indices {
            plainBlack += plain[idx].nonzeroBitCount
            markedBlack += marked[idx].nonzeroBitCount
            lostTextDots += (plain[idx] & ~marked[idx]).nonzeroBitCount
        }
        XCTAssertEqual(lostTextDots, 0, "Watermark không được xóa điểm đen của chữ/số tiền")
        XCTAssertGreaterThan(markedBlack, plainBlack + 500,
                             "Watermark phải tạo đủ điểm đen nhìn thấy được trên giấy nhiệt")
    }

    /// Tiếng Việt có dấu phải tới được raster: phiếu có dấu khác rõ phiếu bỏ dấu,
    /// và layout vừa vùng in ở cả K58 (384 dot) lẫn K80 (576 dot).
    func testVietnameseDiacriticsReachRasterAndLayoutFitsBothWidths() {
        let receipt = sampleReceipt()
        for printDots: Int64 in [384, 512, 576] {
            let image = ReceiptTemplate.bitmap(receipt: receipt, printDots: printDots)
            XCTAssertEqual(Int(image.size.width), Int(printDots))
            let payload = decodeRasterBlocks(ESCPOSDriver.rasterData(image: image)).flatMap { $0.payload }
            XCTAssertFalse(payload.isEmpty)

            // Cùng phiếu nhưng bỏ dấu toàn bộ tên hàng/khách: raster phải khác nhau rõ rệt.
            var stripped = receipt
            stripped.lines = receipt.lines.map { line in
                var copy = line
                copy.productNameSnapshot = line.productNameSnapshot
                    .folding(options: .diacriticInsensitive, locale: Locale(identifier: "vi_VN"))
                return copy
            }
            let strippedPayload = decodeRasterBlocks(
                ESCPOSDriver.rasterData(image: ReceiptTemplate.bitmap(receipt: stripped, printDots: printDots))
            ).flatMap { $0.payload }
            var differingBytes = 0
            for idx in 0..<min(payload.count, strippedPayload.count) where payload[idx] != strippedPayload[idx] {
                differingBytes += 1
            }
            XCTAssertGreaterThan(differingBytes, 100,
                                 "Raster phiếu có dấu phải khác phiếu bỏ dấu ở vùng in \(printDots) dot")
        }
    }

    /// Lọc thiết bị Bluetooth: máy in hiện mặc định, MacBook/tai nghe/thiết bị không tên bị ẩn.
    func testBLEPrinterFilter() {
        XCTAssertTrue(BLEPrinterTransport.isLikelyPrinter(name: "XP-80C", advertisementData: [:]))
        XCTAssertTrue(BLEPrinterTransport.isLikelyPrinter(name: "Printer_1234", advertisementData: [:]))
        XCTAssertTrue(BLEPrinterTransport.isLikelyPrinter(name: "MTP-2", advertisementData: [:]))
        XCTAssertFalse(BLEPrinterTransport.isLikelyPrinter(name: "MacBook Pro của Tuấn", advertisementData: [:]))
        XCTAssertFalse(BLEPrinterTransport.isLikelyPrinter(name: "AirPods", advertisementData: [:]))
        XCTAssertFalse(BLEPrinterTransport.isLikelyPrinter(name: nil, advertisementData: [:]))
        XCTAssertFalse(BLEPrinterTransport.isLikelyPrinter(name: "", advertisementData: [:]))
    }

    /// Cổng in từ Bonjour: _pdl-datastream dùng cổng đã đăng ký, _ipp/_printer dùng 9100.
    func testLANPrinterPrintPort() {
        XCTAssertEqual(LANPrinterDiscovery.printPort(serviceType: "_pdl-datastream._tcp", resolvedPort: 9100), 9100)
        XCTAssertEqual(LANPrinterDiscovery.printPort(serviceType: "_pdl-datastream._tcp.", resolvedPort: 9101), 9101)
        XCTAssertEqual(LANPrinterDiscovery.printPort(serviceType: "_ipp._tcp", resolvedPort: 631), 9100)
        XCTAssertEqual(LANPrinterDiscovery.printPort(serviceType: "_printer._tcp", resolvedPort: 515), 9100)
        XCTAssertEqual(LANPrinterDiscovery.printPort(serviceType: "_pdl-datastream._tcp", resolvedPort: 0), 9100)
    }

    /// Tìm ngân hàng: tên viết tắt, tên không dấu và BIN đều ra đúng ngân hàng.
    func testBankSearchFindsMBAndTechcombank() {
        XCTAssertEqual(VietQRBanks.search("MB").first?.bin, "970422")
        XCTAssertEqual(VietQRBanks.search("quan doi").first?.bin, "970422")
        XCTAssertEqual(VietQRBanks.search("Techcombank").first?.bin, "970407")
        XCTAssertEqual(VietQRBanks.search("ky thuong").first?.bin, "970407")
        XCTAssertEqual(VietQRBanks.search("970422").first?.shortName, "MB Bank")
        XCTAssertTrue(VietQRBanks.search("ngan hang khong ton tai xyz").isEmpty)
        XCTAssertEqual(VietQRBanks.search("").count, VietQRBanks.common.count)
    }

    /// Payload VietQR mang đúng BIN của ngân hàng đã chọn (MB, Techcombank).
    func testVietQRPayloadCarriesSelectedBankBin() throws {
        let mb = PaymentAccountConfig(shopId: "s", bankBin: "970422", bankName: "MB Bank",
                                      accountNumber: "0123456789", accountName: "NGUYEN VAN A")
        let mbPayload = try VietQR.payload(config: mb, amountVnd: 57_500, content: "HD20261214Q010001")
        XCTAssertTrue(mbPayload.contains("0006970422"))
        XCTAssertTrue(mbPayload.contains("540557500"))

        let tcb = PaymentAccountConfig(shopId: "s", bankBin: "970407", bankName: "Techcombank",
                                       accountNumber: "19036668889999", accountName: "NGUYEN VAN A")
        let tcbPayload = try VietQR.payload(config: tcb, amountVnd: 57_500, content: "HD20261214Q010001")
        XCTAssertTrue(tcbPayload.contains("0006970407"))
        XCTAssertTrue(tcbPayload.contains("19036668889999"))
    }

    /// Backup/LAN bản cũ chưa có id/isActive vẫn giải mã được và được coi là tài khoản đang dùng.
    func testLegacyPaymentAccountDecodesAsActive() throws {
        let json = """
        {"shopId":"shop-9","bankBin":"970422","bankName":"MB Bank","accountNumber":"0123456789","accountName":"NGUYEN VAN A","enabled":true,"updatedAtUtc":123}
        """
        let decoded = try JSONDecoder().decode(PaymentAccountConfig.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.id, "pa-shop-9")
        XCTAssertTrue(decoded.isActive)
        XCTAssertEqual(decoded.bankBin, "970422")
    }

    /// Nhiều tài khoản: tài khoản đầu tự đang dùng, đổi tài khoản đang dùng, xóa tài khoản
    /// đang dùng thì tài khoản còn lại thành đang dùng; QR luôn theo tài khoản đang dùng.
    func testMultiplePaymentAccountsSwitchActive() throws {
        let db = try AppDatabase(inMemory: true)
        let repo = StoreRepository(db: db)
        let shop = try repo.createShop(name: "Tạp hóa Minh Anh")

        let mb = PaymentAccountConfig(shopId: shop.id, bankBin: "970422", bankName: "MB Bank",
                                      accountNumber: "0123456789", accountName: "NGUYEN VAN A")
        try repo.savePaymentAccount(mb)
        XCTAssertEqual(try repo.paymentAccount(shopId: shop.id)?.bankBin, "970422")
        XCTAssertEqual(try repo.paymentAccounts(shopId: shop.id).count, 1)
        XCTAssertTrue(try repo.paymentAccounts(shopId: shop.id)[0].isActive)

        let tcb = PaymentAccountConfig(shopId: shop.id, bankBin: "970407", bankName: "Techcombank",
                                       accountNumber: "19036668889999", accountName: "NGUYEN VAN A")
        try repo.savePaymentAccount(tcb)
        XCTAssertEqual(try repo.paymentAccounts(shopId: shop.id).count, 2)
        // Chưa chọn dùng TCB thì MB vẫn là tài khoản tạo QR.
        XCTAssertEqual(try repo.paymentAccount(shopId: shop.id)?.bankBin, "970422")

        try repo.setActivePaymentAccount(id: tcb.id, shopId: shop.id)
        let active = try repo.paymentAccount(shopId: shop.id)
        XCTAssertEqual(active?.bankBin, "970407")
        let payload = try VietQR.payload(config: try XCTUnwrap(active), amountVnd: 10_000, content: "HD1")
        XCTAssertTrue(payload.contains("0006970407"))

        try repo.deletePaymentAccount(id: tcb.id)
        XCTAssertEqual(try repo.paymentAccounts(shopId: shop.id).count, 1)
        XCTAssertEqual(try repo.paymentAccount(shopId: shop.id)?.bankBin, "970422")
        XCTAssertTrue(try repo.paymentAccounts(shopId: shop.id)[0].isActive)
    }
}
