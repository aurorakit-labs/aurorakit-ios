import XCTest
@testable import QuayTapHoa

/// Chạy fixture chung docs/contracts/qa-fixtures-v1.json (bản sao trong Resources).
/// Fixture hợp nhất: scenario lõi của M0 (cart-total, cash-*, discount-bounds,
/// barcode-leading-zeros, duplicate-barcode, double-confirm) + scenario mở rộng
/// M1–M4 (transfer, snapshot giá, hủy loại khỏi doanh thu, LAN dedupe).
/// Số lõi: 57.500đ, thừa 42.500đ, giảm còn 55.000đ, 54.999đ bị từ chối.
final class FixtureTests: XCTestCase {

    struct Fixture: Decodable {
        struct ShopInfo: Decodable { var name: String; var timezone: String; var currency: String? }
        struct ProductInfo: Decodable { var barcode: String; var name: String; var priceVnd: Int64 }
        struct CartItem: Decodable { var barcode: String; var quantity: Int64 }
        struct Scan: Decodable { var barcode: String; var times: Int64 }
        struct DiscountCase: Decodable { var discountVnd: Int64; var subtotalVnd: Int64; var valid: Bool }
        struct Payment: Decodable {
            var method: String
            var cashReceivedVnd: Int64?
            var sellerConfirmed: Bool?
        }
        struct Action: Decodable {
            var type: String
            var barcode: String?
            var name: String?
            var priceVnd: Int64?
        }
        struct Expected: Decodable {
            var saved: Bool?
            var canSave: Bool?
            var subtotalVnd: Int64?
            var totalVnd: Int64?
            var changeVnd: Int64?
            var error: String?
            var found: Bool?
            var productName: String?
            var ordersCreated: Int?
            var itemCount: Int?
            var lineCount: Int?
            var storedAs: String?
            var notEqualTo: String?
            var rejected: Bool?
            var cartUnitPriceVnd: Int64?
            var promptBeforeApplyingNewPrice: Bool?
            var revenueContributionVnd: Int64?
            var status: String?
            var orderVisibleInHistory: Bool?
            var acks: Int?
            var ordersOnHost: Int?
            var orderCodeValid: Bool?
            var paymentReferenceEqualsOrderCode: Bool?
            var distinctOrderCodes: Bool?
        }
        struct PriceChange: Decodable { var barcode: String; var newPriceVnd: Int64 }
        struct Cancel: Decodable { var actorRole: String; var reason: String }
        struct Scenario: Decodable {
            var id: String
            var cart: [CartItem]?
            var scans: [Scan]?
            var cases: [DiscountCase]?
            var barcode: String?
            var subtotalVnd: Int64?
            var tenderedVnd: Int64?
            var discountVnd: Int64?
            var payment: Payment?
            var action: Action?
            var thenChangeCatalogPrice: PriceChange?
            var thenCancel: Cancel?
            var expected: Expected?
        }
        var shop: ShopInfo
        var products: [ProductInfo]
        var scenarios: [Scenario]
    }

    private var fixture: Fixture!

    override func setUpWithError() throws {
        let bundle = Bundle(for: FixtureTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "qa-fixtures-v1", withExtension: "json"),
                                "Thiếu qa-fixtures-v1.json trong test bundle")
        fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    private func makeRepo() throws -> (StoreRepository, Shop, [String: ProductWithBarcode]) {
        let db = try AppDatabase(inMemory: true)
        let repo = StoreRepository(db: db)
        let shop = try repo.createShop(name: fixture.shop.name, timezone: fixture.shop.timezone)
        var byBarcode: [String: ProductWithBarcode] = [:]
        for info in fixture.products {
            let created = try repo.createProduct(shopId: shop.id, name: info.name, priceVnd: info.priceVnd, barcode: info.barcode)
            byBarcode[info.barcode] = created
        }
        return (repo, shop, byBarcode)
    }

    private func fillCart(repo: StoreRepository, shop: Shop, items: [Fixture.CartItem],
                          byBarcode: [String: ProductWithBarcode]) throws -> Cart {
        let cart = try repo.cart(shopId: shop.id, deviceId: "test-device")
        for item in items {
            let product = try XCTUnwrap(byBarcode[item.barcode])
            for _ in 0..<item.quantity {
                _ = try repo.addToCart(cartId: cart.id, product: product.product)
            }
        }
        return cart
    }

    func testAllFixtureScenarios() throws {
        for scenario in fixture.scenarios {
            try runScenario(scenario)
        }
    }

    /// Giỏ fixture chuẩn của các scenario lõi: 000001 ×5, 000002 ×2, 000003 ×1.
    private func fillStandardCart(repo: StoreRepository, shop: Shop,
                                  byBarcode: [String: ProductWithBarcode]) throws -> Cart {
        try fillCart(repo: repo, shop: shop,
                     items: [Fixture.CartItem(barcode: "000001", quantity: 5),
                             Fixture.CartItem(barcode: "000002", quantity: 2),
                             Fixture.CartItem(barcode: "000003", quantity: 1)],
                     byBarcode: byBarcode)
    }

    private func runScenario(_ scenario: Fixture.Scenario) throws {
        let (repo, shop, byBarcode) = try makeRepo()
        let expected = scenario.expected

        // Scenario lõi (schema remote): cart-total qua scans.
        if let scans = scenario.scans {
            let items = scans.map { Fixture.CartItem(barcode: $0.barcode, quantity: $0.times) }
            let cart = try fillCart(repo: repo, shop: shop, items: items, byBarcode: byBarcode)
            let lines = try repo.cartLines(cartId: cart.id)
            XCTAssertEqual(try CheckoutCalculator.subtotal(lines: lines), expected?.subtotalVnd, scenario.id)
            XCTAssertEqual(Int(lines.reduce(Int64(0)) { $0 + $1.quantity }), expected?.itemCount, scenario.id)
            XCTAssertEqual(lines.count, expected?.lineCount, scenario.id)
            return
        }

        // Scenario lõi: discount-bounds qua cases.
        if let cases = scenario.cases {
            for testCase in cases {
                let line = CartLine(cartId: "c", productId: "p", productNameSnapshot: "X",
                                    unitPriceVndSnapshot: testCase.subtotalVnd, quantity: 1)
                let valid = (try? CheckoutCalculator.totals(lines: [line], discountVnd: testCase.discountVnd,
                                                            method: .cash, cashReceivedVnd: testCase.subtotalVnd,
                                                            sellerConfirmed: false)) != nil
                XCTAssertEqual(valid, testCase.valid, "\(scenario.id): discount=\(testCase.discountVnd)")
            }
            return
        }

        // Scenario lõi: barcode-leading-zeros / duplicate-barcode qua trường barcode.
        if let barcode = scenario.barcode {
            if let storedAs = expected?.storedAs {
                XCTAssertEqual(storedAs, barcode, scenario.id)
                XCTAssertNotNil(try repo.lookupBarcode(shopId: shop.id, code: storedAs), scenario.id)
                if let notEqualTo = expected?.notEqualTo {
                    XCTAssertNil(try repo.lookupBarcode(shopId: shop.id, code: notEqualTo), scenario.id)
                }
            }
            if expected?.rejected == true {
                XCTAssertThrowsError(try repo.createProduct(shopId: shop.id, name: "Hàng trùng mã",
                                                            priceVnd: 1000, barcode: barcode)) { error in
                    XCTAssertEqual((error as? DomainError)?.code, "DUPLICATE_BARCODE", scenario.id)
                }
            }
            return
        }

        // Scenario lõi tiền mặt (cash-*, double-confirm): tenderedVnd trên giỏ fixture chuẩn.
        if let tendered = scenario.tenderedVnd {
            let cart = try fillStandardCart(repo: repo, shop: shop, byBarcode: byBarcode)
            let discount = scenario.discountVnd ?? 0
            if expected?.canSave == false {
                XCTAssertThrowsError(try repo.checkout(shop: shop, deviceId: "test-device", cartId: cart.id,
                                                       discountVnd: discount, method: .cash,
                                                       cashReceivedVnd: tendered, sellerConfirmed: false,
                                                       enqueueOutbox: false)) { error in
                    XCTAssertEqual((error as? DomainError)?.code, "INSUFFICIENT_CASH", scenario.id)
                }
                XCTAssertTrue(try repo.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0).isEmpty, scenario.id)
                XCTAssertFalse(try repo.cartLines(cartId: cart.id).isEmpty, "\(scenario.id): giỏ phải giữ nguyên")
                return
            }
            let detail = try repo.checkout(shop: shop, deviceId: "test-device", cartId: cart.id,
                                           discountVnd: discount, method: .cash,
                                           cashReceivedVnd: tendered, sellerConfirmed: false,
                                           enqueueOutbox: false)
            XCTAssertEqual(detail.order.totalVnd, expected?.totalVnd, scenario.id)
            XCTAssertEqual(detail.order.changeVnd, expected?.changeVnd, scenario.id)
            if scenario.id == "double-confirm" {
                let replay = try repo.checkout(shop: shop, deviceId: "test-device", cartId: cart.id,
                                               discountVnd: discount, method: .cash,
                                               cashReceivedVnd: tendered, sellerConfirmed: false,
                                               enqueueOutbox: false)
                XCTAssertEqual(replay.order.id, detail.order.id, scenario.id)
                XCTAssertEqual(try repo.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0).count,
                               expected?.ordersCreated, scenario.id)
            }
            return
        }

        if let action = scenario.action {
            switch action.type {
            case "createProduct":
                XCTAssertThrowsError(try repo.createProduct(shopId: shop.id, name: action.name ?? "x",
                                                            priceVnd: action.priceVnd ?? 0, barcode: action.barcode)) { error in
                    XCTAssertEqual((error as? DomainError)?.code, expected?.error, scenario.id)
                }
                return
            case "lookupBarcode":
                let found = try repo.lookupBarcode(shopId: shop.id, code: action.barcode ?? "")
                XCTAssertEqual(found != nil, expected?.found, scenario.id)
                XCTAssertEqual(found?.product.name, expected?.productName, scenario.id)
                // "1" không được tìm thấy mã 000001 (giữ số 0 đầu, không ép kiểu số).
                XCTAssertNil(try repo.lookupBarcode(shopId: shop.id, code: "1"), scenario.id)
                return
            default:
                XCTFail("Action chưa hỗ trợ: \(action.type)")
                return
            }
        }

        if scenario.id == "lan-replay-dedupe" {
            // Host nhận cùng order_event hai lần: 1 đơn, ACK cả hai lần.
            let cart = try fillCart(repo: repo, shop: shop,
                                    items: [Fixture.CartItem(barcode: "000003", quantity: 1)], byBarcode: byBarcode)
            let detail = try repo.checkout(shop: shop, deviceId: "staff-device", cartId: cart.id, discountVnd: 0,
                                           method: .cash, cashReceivedVnd: 20000, sellerConfirmed: false,
                                           enqueueOutbox: false)
            let payload = OrderEventPayload(eventId: "event-1", order: detail.order, lines: detail.lines)
            let hostDb = try AppDatabase(inMemory: true)
            let host = StoreRepository(db: hostDb)
            _ = try host.ensureShop(id: shop.id, name: shop.name, timezone: shop.timezone)
            let ack1 = try host.ingestOrderEvent(payload)
            let ack2 = try host.ingestOrderEvent(payload)
            XCTAssertEqual(ack1.orderId, ack2.orderId, scenario.id)
            let hostOrders = try host.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0)
            XCTAssertEqual(hostOrders.count, expected?.ordersOnHost, scenario.id)
            return
        }

        if scenario.id == "double-confirm" {
            // Fixture lõi không kèm cart/tendered: dùng giỏ chuẩn, xác nhận 2 lần
            // cùng checkoutAttemptId → đúng 1 đơn.
            let cart = try fillStandardCart(repo: repo, shop: shop, byBarcode: byBarcode)
            let detail = try repo.checkout(shop: shop, deviceId: "test-device", cartId: cart.id,
                                           discountVnd: 0, method: .cash, cashReceivedVnd: 100000,
                                           sellerConfirmed: false, enqueueOutbox: false)
            let replay = try repo.checkout(shop: shop, deviceId: "test-device", cartId: cart.id,
                                           discountVnd: 0, method: .cash, cashReceivedVnd: 100000,
                                           sellerConfirmed: false, enqueueOutbox: false)
            XCTAssertEqual(replay.order.id, detail.order.id, scenario.id)
            XCTAssertEqual(try repo.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0).count,
                           expected?.ordersCreated, scenario.id)
            return
        }

        if scenario.id == "order-code-multi-counter" {
            // Hai quầy cùng chốt đơn đầu tiên trong ngày: mã khác nhau nhờ mã quầy.
            var codes: [String] = []
            for (deviceId, counter) in [("owner-device", "Q01"), ("staff-device", "Q02")] {
                let cart = try fillCart(repo: repo, shop: shop,
                                        items: [Fixture.CartItem(barcode: "000003", quantity: 1)], byBarcode: byBarcode)
                // fillCart dùng device test-device cho giỏ; checkout theo device của quầy.
                let detail = try repo.checkout(shop: shop, deviceId: deviceId, cartId: cart.id, discountVnd: 0,
                                               method: .cash, cashReceivedVnd: 20000, sellerConfirmed: false,
                                               enqueueOutbox: false, counterCode: counter)
                codes.append(detail.order.displayOrderCode)
                XCTAssertEqual(detail.order.dailySequence, 1, scenario.id)
                XCTAssertEqual(detail.order.counterCode, counter, scenario.id)
            }
            XCTAssertEqual(Set(codes).count, 2, scenario.id)
            XCTAssertTrue(codes.allSatisfy { OrderCode.isValid($0) }, scenario.id)
            XCTAssertEqual(try repo.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0).count,
                           expected?.ordersCreated, scenario.id)
            return
        }

        guard let cartItems = scenario.cart else {
            XCTFail("Scenario \(scenario.id) thiếu cart/action")
            return
        }
        let cart = try fillCart(repo: repo, shop: shop, items: cartItems, byBarcode: byBarcode)
        let discount = scenario.discountVnd ?? 0

        if let priceChange = scenario.thenChangeCatalogPrice {
            // Đổi giá danh mục sau khi thêm vào giỏ: snapshot giữ nguyên, phải hỏi trước khi áp giá mới.
            let item = try XCTUnwrap(byBarcode[priceChange.barcode])
            try repo.updateProduct(id: item.product.id, name: item.product.name, priceVnd: priceChange.newPriceVnd,
                                   barcode: priceChange.barcode, isHidden: false)
            let lines = try repo.cartLines(cartId: cart.id)
            let line = try XCTUnwrap(lines.first(where: { $0.productId == item.product.id }))
            XCTAssertEqual(line.unitPriceVndSnapshot, expected?.cartUnitPriceVnd, scenario.id)
            XCTAssertEqual(needsPricePrompt(cartUnitPriceVnd: line.unitPriceVndSnapshot,
                                            catalogPriceVnd: priceChange.newPriceVnd),
                           expected?.promptBeforeApplyingNewPrice, scenario.id)
            return
        }

        let payment = try XCTUnwrap(scenario.payment)
        let method: PaymentMethod = payment.method == "transfer" ? .transfer : (payment.method == "vietqr" ? .vietqr : .cash)
        let paymentAccount = method == .vietqr
            ? PaymentAccountConfig(shopId: shop.id, bankBin: "970436", bankName: "Vietcombank",
                                   accountNumber: "0123456789", accountName: "NGUYEN VAN A", enabled: true)
            : nil

        if expected?.saved == false {
            XCTAssertThrowsError(try repo.checkout(shop: shop, deviceId: "test-device", cartId: cart.id,
                                                   discountVnd: discount, method: method,
                                                   cashReceivedVnd: payment.cashReceivedVnd,
                                                   sellerConfirmed: payment.sellerConfirmed ?? false,
                                                   enqueueOutbox: false)) { error in
                XCTAssertEqual((error as? DomainError)?.code, expected?.error, scenario.id)
            }
            let history = try repo.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0)
            XCTAssertTrue(history.isEmpty, "\(scenario.id): tiền thiếu không được lưu đơn")
            return
        }

        let detail = try repo.checkout(shop: shop, deviceId: "test-device", cartId: cart.id,
                                       discountVnd: discount, method: method,
                                       cashReceivedVnd: payment.cashReceivedVnd,
                                       sellerConfirmed: payment.sellerConfirmed ?? false,
                                       enqueueOutbox: false, paymentAccount: paymentAccount)
        if expected?.orderCodeValid == true {
            XCTAssertTrue(OrderCode.isValid(detail.order.displayOrderCode), scenario.id)
        }
        if expected?.paymentReferenceEqualsOrderCode == true {
            XCTAssertEqual(detail.order.paymentReference, detail.order.displayOrderCode, scenario.id)
            XCTAssertTrue(detail.order.vietQrPayload?.contains(detail.order.displayOrderCode) == true, scenario.id)
            XCTAssertTrue(detail.order.vietQrPayload?.contains("540555000") == true, scenario.id)
        }
        // Chỉ khẳng định các trường fixture có khai báo (vd cancel-excluded-from-revenue
        // chỉ khai báo doanh thu/trạng thái, không khai báo subtotal/total/change).
        if let subtotal = expected?.subtotalVnd {
            XCTAssertEqual(detail.order.subtotalVnd, subtotal, scenario.id)
        }
        if let total = expected?.totalVnd {
            XCTAssertEqual(detail.order.totalVnd, total, scenario.id)
        }
        if method == .cash {
            if let change = expected?.changeVnd {
                XCTAssertEqual(detail.order.changeVnd, change, scenario.id)
            }
        } else {
            XCTAssertNil(detail.order.changeVnd, scenario.id)
        }

        if scenario.id == "double-tap-checkout" {
            // Xác nhận lần hai với cùng checkoutAttemptId: trả đơn cũ, không tạo thêm.
            let replay = try repo.checkout(shop: shop, deviceId: "test-device", cartId: cart.id,
                                           discountVnd: discount, method: method,
                                           cashReceivedVnd: payment.cashReceivedVnd,
                                           sellerConfirmed: payment.sellerConfirmed ?? false,
                                           enqueueOutbox: false)
            XCTAssertEqual(replay.order.id, detail.order.id, scenario.id)
            let history = try repo.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0)
            XCTAssertEqual(history.count, expected?.ordersCreated, scenario.id)
        }

        if let cancel = scenario.thenCancel {
            try repo.cancelOrder(orderId: detail.order.id, reason: cancel.reason,
                                 actorDeviceId: "owner-device", actorRole: .owner)
            let today = TimeUtil.businessDate(timezoneId: shop.timezone)
            let revenue = try repo.dayRevenue(shopId: shop.id, businessDate: today)
            XCTAssertEqual(revenue.revenueVnd, expected?.revenueContributionVnd, scenario.id)
            let history = try repo.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0)
            XCTAssertEqual(history.contains(where: { $0.id == detail.order.id }), expected?.orderVisibleInHistory, scenario.id)
            XCTAssertEqual(history.first(where: { $0.id == detail.order.id })?.status.rawValue, expected?.status, scenario.id)
        }
    }

    func testCartPersistsAcrossRepositoryInstances() throws {
        // Giỏ persist qua restart: tạo lại repository trên cùng DB vẫn thấy giỏ.
        let db = try AppDatabase(inMemory: true)
        let repo1 = StoreRepository(db: db)
        let shop = try repo1.createShop(name: fixture.shop.name, timezone: fixture.shop.timezone)
        let product = try repo1.createProduct(shopId: shop.id, name: "Mì Hảo Hảo", priceVnd: 4500, barcode: "000001")
        let cart = try repo1.cart(shopId: shop.id, deviceId: "dev")
        _ = try repo1.addToCart(cartId: cart.id, product: product.product)
        let repo2 = StoreRepository(db: db)
        let cart2 = try repo2.cart(shopId: shop.id, deviceId: "dev")
        XCTAssertEqual(cart2.id, cart.id)
        XCTAssertEqual(try repo2.cartLines(cartId: cart2.id).count, 1)
    }

    func testStaffCannotCancelSavedOrder() throws {
        let (repo, shop, byBarcode) = try makeRepo()
        let cart = try fillCart(repo: repo, shop: shop,
                                items: [Fixture.CartItem(barcode: "000003", quantity: 1)], byBarcode: byBarcode)
        let detail = try repo.checkout(shop: shop, deviceId: "staff-device", cartId: cart.id, discountVnd: 0,
                                       method: .cash, cashReceivedVnd: 20000, sellerConfirmed: false, enqueueOutbox: true)
        XCTAssertThrowsError(try repo.cancelOrder(orderId: detail.order.id, reason: "Nhầm",
                                                  actorDeviceId: "staff-device", actorRole: .staff)) { error in
            XCTAssertEqual((error as? DomainError)?.code, "PERMISSION_DENIED")
        }
        // Staff đã ghép: đơn nằm trong outbox chờ gửi.
        XCTAssertEqual(try repo.pendingOutboxCount(shopId: shop.id), 1)
    }

    func testBackupRoundTripAndInvalidRejected() throws {
        let (repo, shop, byBarcode) = try makeRepo()
        let cart = try fillCart(repo: repo, shop: shop,
                                items: [Fixture.CartItem(barcode: "000001", quantity: 5)], byBarcode: byBarcode)
        _ = try repo.checkout(shop: shop, deviceId: "dev", cartId: cart.id, discountVnd: 0,
                              method: .cash, cashReceivedVnd: 50000, sellerConfirmed: false, enqueueOutbox: false)
        let backup = try repo.exportBackup()
        XCTAssertEqual(backup.formatVersion, 1)
        let data = try backup.encode()
        let decoded = try BackupFile.decode(from: data)
        XCTAssertEqual(decoded.orders.count, 1)

        // Restore vào DB trống cho kết quả tương đương.
        let db2 = try AppDatabase(inMemory: true)
        let repo2 = StoreRepository(db: db2)
        try repo2.restoreBackup(decoded)
        XCTAssertEqual(try repo2.allShops().first?.name, fixture.shop.name)
        XCTAssertEqual(try repo2.orderHistory(shopId: shop.id, deviceId: nil, limit: 10, offset: 0).count, 1)

        // File lỗi/khác phiên bản bị từ chối, dữ liệu không đổi.
        var invalid = decoded
        invalid.formatVersion = 99
        XCTAssertThrowsError(try invalid.validate()) { error in
            XCTAssertEqual((error as? DomainError)?.code, "BACKUP_INVALID")
        }
        XCTAssertThrowsError(try BackupFile.decode(from: Data("not json".utf8)))
    }

    func testMoneyFormatting() {
        XCTAssertEqual(Money.format(57500), "57.500 đ")
        XCTAssertEqual(Money.format(0), "0 đ")
        XCTAssertEqual(Money.format(2450000), "2.450.000 đ")
        XCTAssertEqual(Money.parse("57.500"), 57500)
        XCTAssertEqual(Money.parse("100000"), 100000)
        XCTAssertNil(Money.parse("-5"))
        XCTAssertNil(Money.parse("abc"))
    }

    func testMoneyCompactFormatting() {
        XCTAssertEqual(Money.compact(0), "0 đ")
        XCTAssertEqual(Money.compact(57500), "57.500 đ")
        XCTAssertEqual(Money.compact(999_999), "999.999 đ")
        XCTAssertEqual(Money.compact(1_000_000), "1 tr")
        XCTAssertEqual(Money.compact(7_200_000), "7,2 tr")
        XCTAssertEqual(Money.compact(12_500_000), "12,5 tr")
        XCTAssertEqual(Money.compact(1_250_000_000), "1,3 tỷ")
        XCTAssertEqual(Money.compact(-7_200_000), "-7,2 tr")
    }

    func testMoneyGroupedInputWhileTyping() {
        // Định dạng ngay khi gõ: nhóm hàng nghìn, bỏ ký tự lạ và số 0 đầu.
        XCTAssertEqual(Money.groupedInput(""), "")
        XCTAssertEqual(Money.groupedInput("5"), "5")
        XCTAssertEqual(Money.groupedInput("57500"), "57.500")
        XCTAssertEqual(Money.groupedInput("57.500"), "57.500")
        XCTAssertEqual(Money.groupedInput("1000000"), "1.000.000")
        XCTAssertEqual(Money.groupedInput("0004500"), "4.500")
        XCTAssertEqual(Money.groupedInput("0"), "0")
        XCTAssertEqual(Money.groupedInput("abc"), "")
    }

    func testProductDescriptionRoundTripAndLegacyDecode() throws {
        let (repo, shop, _) = try makeRepo()
        let created = try repo.createProduct(shopId: shop.id, name: "Bánh quy", priceVnd: 12000,
                                             barcode: "000010", productDescription: "  Gói 200g, vị sữa  ")
        XCTAssertEqual(created.product.productDescription, "Gói 200g, vị sữa")
        let found = try repo.lookupBarcode(shopId: shop.id, code: "000010")
        XCTAssertEqual(found?.product.productDescription, "Gói 200g, vị sữa")

        try repo.updateProduct(id: created.product.id, name: "Bánh quy", priceVnd: 13000,
                               barcode: "000010", isHidden: false, productDescription: "")
        XCTAssertNil(try repo.lookupBarcode(shopId: shop.id, code: "000010")?.product.productDescription)

        // Backup/LAN bản cũ không có trường mô tả vẫn giải mã được (nil).
        let legacyJSON = """
        {"id":"p1","shopId":"s1","name":"Cũ","priceVnd":1000,"isHidden":false,"createdAtUtc":1,"updatedAtUtc":1,"revision":0}
        """
        let legacy = try JSONDecoder().decode(Product.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacy.productDescription)
    }

    func testOverflowRejected() {
        let line = CartLine(cartId: "c", productId: "p", productNameSnapshot: "X",
                            unitPriceVndSnapshot: Int64.max, quantity: 2)
        XCTAssertThrowsError(try CheckoutCalculator.subtotal(lines: [line])) { error in
            XCTAssertEqual((error as? DomainError)?.code, "INVALID_PRICE")
        }
    }
}

/// Định dạng tiền gọn cho widget/Lock Screen: hàng tỷ và số đơn lớn phải ngắn
/// để không bị cắt trong ô accessoryRectangular.
final class MoneyCompactTests: XCTestCase {
    func testCompactBillionsAndLargeAmounts() {
        XCTAssertEqual(Money.compact(0), "0 đ")
        XCTAssertEqual(Money.compact(57_500), "57.500 đ")
        XCTAssertEqual(Money.compact(6_000_000), "6 tr")
        XCTAssertEqual(Money.compact(1_250_000_000), "1,3 tỷ")
        XCTAssertEqual(Money.compact(12_000_000_000), "12 tỷ")
        XCTAssertLessThanOrEqual(Money.compact(999_999_999_999).count, 12)
    }
}
