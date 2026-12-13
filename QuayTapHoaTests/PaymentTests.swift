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
        for width in [Int64(58), Int64(80)] {
            let lines = ReceiptTemplate.textLines(receipt: receipt, paperWidthMm: width)
            let limit = width >= 80 ? 42 : 32
            XCTAssertTrue(lines.allSatisfy { $0.count <= limit }, "Có dòng vượt khổ giấy \(width)mm: \(lines.filter { $0.count > limit })")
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
        XCTAssertEqual(ReceiptTemplate.bitmap(receipt: receipt, paperWidthMm: 80).cgImage?.width, 576)
        XCTAssertEqual(ReceiptTemplate.bitmap(receipt: receipt, paperWidthMm: 58).cgImage?.width, 384)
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
