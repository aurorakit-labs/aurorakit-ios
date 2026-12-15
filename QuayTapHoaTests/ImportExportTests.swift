import XCTest
@testable import QuayTapHoa

final class ImportExportTests: XCTestCase {
    // MARK: - Nhập sản phẩm theo lô (ProductCSV)

    func testParseTemplateRows() {
        let result = ProductCSV.parse(ProductCSV.templateText)
        XCTAssertTrue(result.headerValid)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        XCTAssertEqual(result.rows.count, 3)
        XCTAssertEqual(result.rows[0].name, "Mì Hảo Hảo")
        XCTAssertEqual(result.rows[0].priceVnd, 4_500)
        XCTAssertEqual(result.rows[0].barcode, "000001")
        XCTAssertEqual(result.rows[2].barcode, "000003")
    }

    func testParseRejectsWrongHeader() {
        let result = ProductCSV.parse("name,price\nMì,4500\n")
        XCTAssertFalse(result.headerValid)
        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertFalse(result.errors.isEmpty)
    }

    func testParsePriceFormatsAndQuotedFields() {
        let csv = "ten_san_pham,gia_ban,ma_vach,mo_ta\n"
            + "\"Bánh, kẹo\",15.000 đ,8935001,\"Mô tả có \"\"ngoặc kép\"\"\"\n"
            + "Nước suối,5000,,\n"
        let result = ProductCSV.parse(csv)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        XCTAssertEqual(result.rows.count, 2)
        XCTAssertEqual(result.rows[0].name, "Bánh, kẹo")
        XCTAssertEqual(result.rows[0].priceVnd, 15_000)
        XCTAssertEqual(result.rows[0].productDescription, "Mô tả có \"ngoặc kép\"")
        XCTAssertNil(result.rows[1].barcode)
    }

    func testParseSemicolonDelimiterFromExcelViVN() {
        // Excel vi-VN lưu CSV bằng ';' và giá nhóm nghìn bằng '.'.
        let csv = "ten_san_pham;gia_ban;ma_vach;mo_ta\n"
            + "Mì Hảo Hảo;4.500;=\"000001\";Mì gói\n"
            + "Coca-Cola;10000;000002;Nước ngọt\n"
        let result = ProductCSV.parse(csv)
        XCTAssertTrue(result.headerValid)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        XCTAssertEqual(result.rows.count, 2)
        XCTAssertEqual(result.rows[0].priceVnd, 4_500)
        XCTAssertEqual(result.rows[0].barcode, "000001")
        XCTAssertEqual(result.rows[1].barcode, "000002")
    }

    func testParseBarcodeExcelTextWrapper() {
        let csv = "ten_san_pham,gia_ban,ma_vach,mo_ta\n"
            + "Mì,4500,=\"000001\",\n"
            + "Coca,10000,8935001234567,\n"
        let result = ProductCSV.parse(csv)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        XCTAssertEqual(result.rows[0].barcode, "000001")
        XCTAssertEqual(result.rows[1].barcode, "8935001234567")
        // File mẫu dùng dạng bọc ="..." nên Excel giữ số 0 đầu khi mở/sửa/lưu lại.
        XCTAssertTrue(ProductCSV.templateText.contains("=\"000001\""))
    }

    func testParsePriceRejectsDecimalLookingValues() {
        XCTAssertEqual(ProductCSV.parsePrice("4500"), 4_500)
        XCTAssertEqual(ProductCSV.parsePrice("4.500"), 4_500)
        XCTAssertEqual(ProductCSV.parsePrice("4,500"), 4_500)
        XCTAssertEqual(ProductCSV.parsePrice("4.500 đ"), 4_500)
        XCTAssertEqual(ProductCSV.parsePrice("4500₫"), 4_500)
        XCTAssertEqual(ProductCSV.parsePrice("1.000.000"), 1_000_000)
        XCTAssertNil(ProductCSV.parsePrice("4500.5"))
        XCTAssertNil(ProductCSV.parsePrice("4.5"))
        XCTAssertNil(ProductCSV.parsePrice("4500.50"))
        XCTAssertNil(ProductCSV.parsePrice("4..500"))
        XCTAssertNil(ProductCSV.parsePrice("abc"))
        XCTAssertNil(ProductCSV.parsePrice(""))
    }

    func testParseExtraColumnsReportedPerLine() {
        let csv = "ten_san_pham,gia_ban,ma_vach,mo_ta\n"
            + "Mì,4500,000001,Mì gói, thừa cột\n"
            + "Coca,10000,000002,\n"
        let result = ProductCSV.parse(csv)
        XCTAssertEqual(result.rows.count, 1)
        XCTAssertEqual(result.rows[0].name, "Coca")
        XCTAssertTrue(result.errors.contains { $0.contains("Dòng 2") && $0.contains("thừa cột") }, "\(result.errors)")
    }

    func testParseReportsBadRowsAndDuplicateBarcode() {
        let csv = "ten_san_pham,gia_ban,ma_vach,mo_ta\n"
            + "Mì,4500,000001,\n"
            + ",10000,000002,\n"
            + "Oreo,abc,000003,\n"
            + "Coca,10000,000001,\n"
        let result = ProductCSV.parse(csv)
        XCTAssertEqual(result.rows.count, 1)
        XCTAssertEqual(result.errors.count, 3)
        XCTAssertTrue(result.errors.contains { $0.contains("Dòng 3") })
        XCTAssertTrue(result.errors.contains { $0.contains("Dòng 5") && $0.contains("trùng") })
    }

    func testBulkImportUpdateKeepsDescriptionAndUnhides() throws {
        let repo = StoreRepository(db: try AppDatabase(inMemory: true))
        let shop = try repo.createShop(name: "Tạp hóa Test")
        let created = try repo.createProduct(shopId: shop.id, name: "Mì Hảo Hảo", priceVnd: 4_500,
                                             barcode: "000001", productDescription: "Mì gói tôm chua cay")
        try repo.setProductHidden(id: created.product.id, hidden: true)

        // File nhập để trống mô tả: giữ mô tả cũ, cập nhật giá/tên và bỏ ẩn để bán lại.
        let outcome = try repo.bulkImportProducts(
            shopId: shop.id,
            rows: [BulkProductRow(lineNumber: 2, name: "Mì Hảo Hảo (mới)", priceVnd: 5_000,
                                  barcode: "000001", productDescription: nil)],
            updateExisting: true)
        XCTAssertEqual(outcome.updated, 1)
        let updated = try XCTUnwrap(try repo.product(id: created.product.id))
        XCTAssertEqual(updated.product.name, "Mì Hảo Hảo (mới)")
        XCTAssertEqual(updated.product.priceVnd, 5_000)
        XCTAssertEqual(updated.product.productDescription, "Mì gói tôm chua cay")
        XCTAssertFalse(updated.product.isHidden)

        // File nhập có mô tả mới thì ghi đè mô tả cũ.
        _ = try repo.bulkImportProducts(
            shopId: shop.id,
            rows: [BulkProductRow(lineNumber: 2, name: "Mì Hảo Hảo (mới)", priceVnd: 5_000,
                                  barcode: "000001", productDescription: "Mô tả mới")],
            updateExisting: true)
        let overwritten = try XCTUnwrap(try repo.product(id: created.product.id))
        XCTAssertEqual(overwritten.product.productDescription, "Mô tả mới")
    }

    // MARK: - Xuất báo cáo đơn hàng

    private func makeDetail(status: OrderStatus, total: Int64, discount: Int64 = 0,
                            method: PaymentMethod = .cash,
                            customerName: String? = nil, customerPhone: String? = nil) -> OrderDetail {
        let order = Order(shopId: "s1", deviceId: "d1", receiptNumber: 1,
                          orderCode: "HD-20261212-Q01-0001-28", counterCode: "Q01", dailySequence: 1,
                          status: status, subtotalVnd: total + discount, discountVnd: discount,
                          totalVnd: total, paymentMethod: method,
                          customerName: customerName, customerPhone: customerPhone,
                          checkoutAttemptId: "a1", createdAtUtc: 1_766_000_000_000,
                          businessDate: "2026-12-12")
        let line = OrderLine(orderId: order.id, productId: nil, productNameSnapshot: "Mì, Hảo Hảo",
                             barcodeSnapshot: "000001", unitPriceVnd: total, quantity: 1, lineTotalVnd: total)
        return OrderDetail(order: order, lines: [line])
    }

    func testExportSummaryExcludesCancelledFromRevenue() {
        let summary = OrderExport.summary(details: [
            makeDetail(status: .paid, total: 55_000, discount: 2_500, method: .vietqr),
            makeDetail(status: .paid, total: 10_000),
            makeDetail(status: .cancelled, total: 99_000),
        ])
        XCTAssertEqual(summary.paidOrderCount, 2)
        XCTAssertEqual(summary.cancelledOrderCount, 1)
        XCTAssertEqual(summary.revenueVnd, 65_000)
        XCTAssertEqual(summary.cashRevenueVnd, 10_000)
        XCTAssertEqual(summary.transferRevenueVnd, 55_000)
        XCTAssertEqual(summary.discountVnd, 2_500)
    }

    func testExportCSVHeaderTotalsAndEscaping() {
        let csv = OrderExport.csv(details: [makeDetail(status: .paid, total: 55_000)],
                                  shopName: "Tạp hóa Minh Anh", timezoneId: "Asia/Ho_Chi_Minh",
                                  fromBusinessDate: "2026-12-12", toBusinessDate: "2026-12-12")
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}"))
        XCTAssertTrue(csv.contains("Mã đơn,Thời gian,Quầy"))
        XCTAssertTrue(csv.contains("\"Mì, Hảo Hảo x1\""))
        XCTAssertTrue(csv.contains("Doanh thu (đơn đã thanh toán) (đ),55000"))
        XCTAssertTrue(csv.contains("không phải hóa đơn điện tử thuế"))
    }

    func testExportCSVPhoneTextForcingFormulaGuardAndShopTitleEscaping() {
        let csv = OrderExport.csv(
            details: [makeDetail(status: .paid, total: 55_000,
                                 customerName: "=SUM(A1:A2)", customerPhone: "0901234567")],
            shopName: "Tạp hóa, Minh Anh", timezoneId: "Asia/Ho_Chi_Minh",
            fromBusinessDate: "2026-12-12", toBusinessDate: "2026-12-12")
        // SĐT bọc dạng ="090..." (đã escape ngoặc kép CSV) để Excel giữ số 0 đầu.
        XCTAssertTrue(csv.contains("\"=\"\"0901234567\"\"\""), csv)
        // Tên khách bắt đầu bằng '=' được thêm nháy đơn chống formula injection.
        XCTAssertTrue(csv.contains("'=SUM(A1:A2)"), csv)
        // Dòng tiêu đề chứa tên shop có dấu phẩy phải được bọc ngoặc kép.
        XCTAssertTrue(csv.contains("\"Báo cáo đơn hàng — Tạp hóa, Minh Anh\""), csv)
        XCTAssertEqual(OrderExport.csvField("+8490123"), "'+8490123")
        XCTAssertEqual(OrderExport.csvField("-5"), "'-5")
        XCTAssertEqual(OrderExport.csvField("@ten"), "'@ten")
        XCTAssertEqual(OrderExport.csvField("Thường"), "Thường")
        XCTAssertEqual(OrderExport.csvPhoneField(""), "")
        XCTAssertEqual(OrderExport.csvPhoneField("123"), "123")
    }

    // MARK: - Watermark / QR phiếu in

    private func makeReceipt(status: OrderStatus, isPaymentSlip: Bool) -> Receipt {
        let order = Order(shopId: "s1", deviceId: "d1", receiptNumber: 1,
                          orderCode: "HD-20261212-Q01-0001-28", counterCode: "Q01", dailySequence: 1,
                          status: status, subtotalVnd: 55_000, discountVnd: 0, totalVnd: 55_000,
                          paymentMethod: .vietqr, paymentReference: "HD-20261212-Q01-0001-28",
                          vietQrPayload: "PAYLOAD", checkoutAttemptId: "a1",
                          createdAtUtc: 1_766_000_000_000, businessDate: "2026-12-12")
        return Receipt(shopName: "Test", shopTimezone: "Asia/Ho_Chi_Minh",
                       counterName: "Quầy Q01", order: order, lines: [], isPaymentSlip: isPaymentSlip)
    }

    func testPaidReceiptHasWatermarkAndNoQR() {
        let receipt = makeReceipt(status: .paid, isPaymentSlip: false)
        XCTAssertEqual(ReceiptLayout.watermarkText(receipt: receipt), "ĐÃ THANH TOÁN")
        let blocks = ReceiptLayout.blocks(receipt: receipt)
        XCTAssertFalse(blocks.contains { if case .qr = $0 { return true }; return false })
    }

    func testPaymentSlipHasQRAndNoWatermark() {
        let receipt = makeReceipt(status: .paid, isPaymentSlip: true)
        XCTAssertNil(ReceiptLayout.watermarkText(receipt: receipt))
        let blocks = ReceiptLayout.blocks(receipt: receipt)
        XCTAssertTrue(blocks.contains { if case .qr = $0 { return true }; return false })
    }

    func testCancelledReceiptWatermark() {
        let receipt = makeReceipt(status: .cancelled, isPaymentSlip: false)
        XCTAssertEqual(ReceiptLayout.watermarkText(receipt: receipt), "ĐÃ HỦY")
    }

    func testNativeTextLinesCarryPaidAndCancelledStamps() {
        let paid = ReceiptTemplate.textLines(receipt: makeReceipt(status: .paid, isPaymentSlip: false),
                                             printDots: 576)
        XCTAssertTrue(paid.contains { $0.contains("*** ĐÃ THANH TOÁN ***") }, "\(paid)")
        let cancelled = ReceiptTemplate.textLines(receipt: makeReceipt(status: .cancelled, isPaymentSlip: false),
                                                  printDots: 384)
        XCTAssertTrue(cancelled.contains { $0.contains("*** ĐÃ HỦY ***") }, "\(cancelled)")
        // Phiếu thanh toán chưa thanh toán không đóng dấu (nơi đó in QR).
        let slip = ReceiptTemplate.textLines(receipt: makeReceipt(status: .paid, isPaymentSlip: true),
                                             printDots: 576)
        XCTAssertFalse(slip.contains { $0.contains("*** ĐÃ THANH TOÁN ***") })
    }

    func testPrintTestReceiptIsPaidOrderWithStamp() {
        // In thử dựng như đơn đã thanh toán: chế độ chữ gốc phải có dòng đóng dấu,
        // và không còn mã QR kiểm tra của phiếu thanh toán.
        let profile = PrinterProfile(shopId: "s1", displayName: "Test", paperWidthMm: 80,
                                     encodingFallback: "native")
        let text = String(decoding: ESCPOSDriver.testData(shopName: "Test", profile: profile), as: UTF8.self)
        XCTAssertTrue(text.contains("*** ĐÃ THANH TOÁN ***"), text)
        XCTAssertFalse(text.contains("[Mã VietQR in kèm]"), text)
    }

    func testPrinterCandidateOrderingPutsEmulatorsLast() {
        let emulator = PrinterProfile(id: "emu", shopId: "s1", displayName: "Giả lập",
                                      transport: "lan", host: "127.0.0.1", isEmulator: true)
        let real = PrinterProfile(id: "real", shopId: "s1", displayName: "XP-80C", transport: "lan", host: "192.168.1.50")
        let ble = PrinterProfile(id: "ble", shopId: "s1", displayName: "POS-58")
        // Không có máy ưu tiên: máy thật trước, giả lập cuối.
        XCTAssertEqual(AppStore.orderedPrinterCandidates(profiles: [emulator, real, ble], lastUsedId: nil).map(\.id),
                       ["real", "ble", "emu"])
        // Máy ưu tiên (kể cả giả lập khi dev đang test) vẫn đứng đầu.
        XCTAssertEqual(AppStore.orderedPrinterCandidates(profiles: [real, emulator, ble], lastUsedId: "emu").map(\.id),
                       ["emu", "real", "ble"])
        XCTAssertEqual(AppStore.orderedPrinterCandidates(profiles: [emulator, real], lastUsedId: "real").map(\.id),
                       ["real", "emu"])
    }

    func testInferredPaperWidth() {
        // XP-Q200 là máy 80mm (sửa ở đợt 15/12; kỳ vọng cũ 58 khiến CI PR #14 fail).
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "XP-Q200", transport: "lan"), 80)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "XP-80C", transport: "lan"), 80)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "POS-58", transport: "ble"), 58)
        // POS-580 là máy 58mm dù tên chứa dãy "80".
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "POS-580", transport: "ble"), 58)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "POS-580", transport: "lan"), 58)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "POS-80", transport: "lan"), 80)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "Máy in LAN", transport: "lan"), 80)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "Printer", transport: "ble"), 58)
    }

    func testDitherKeepsBlackAndWhiteAndGraysBecomeDots() {
        XCTAssertTrue(ESCPOSDriver.isBlackDot(gray: 0, x: 0, y: 0))
        XCTAssertFalse(ESCPOSDriver.isBlackDot(gray: 255, x: 0, y: 0))
        var blackCount = 0
        for y in 0..<4 {
            for x in 0..<4 where ESCPOSDriver.isBlackDot(gray: 189, x: x, y: y) {
                blackCount += 1
            }
        }
        XCTAssertGreaterThan(blackCount, 0)
        XCTAssertLessThan(blackCount, 16)
    }
}
