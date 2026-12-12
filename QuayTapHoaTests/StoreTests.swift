import XCTest
import GRDB
@testable import QuayTapHoa

/// Database integration tests against the fixture (docs/contracts/qa-fixtures-v1.json).
/// Each test gets a fresh in-memory database seeded with the demo shop.
final class StoreTests: XCTestCase {
    private func makeDB() throws -> AppDatabase {
        let db = try AppDatabase()
        try db.seedFixtureIfNeeded()
        return db
    }

    private func seededShopAndCart(_ db: AppDatabase) throws -> (shop: Shop, cart: Cart) {
        let shop = try XCTUnwrap(db.fetchShop())
        let cart = try db.fetchOrCreateCart(shopId: shop.id)
        return (shop, cart)
    }

    private func fillFixtureCart(_ db: AppDatabase, shop: Shop, cart: Cart) throws {
        try db.addToCart(cartId: cart.id, shopId: shop.id, barcode: "000001", quantity: 5)
        try db.addToCart(cartId: cart.id, shopId: shop.id, barcode: "000002", quantity: 2)
        try db.addToCart(cartId: cart.id, shopId: shop.id, barcode: "000003", quantity: 1)
    }

    func testFixtureSeeded() throws {
        let db = try makeDB()
        let shop = try XCTUnwrap(db.fetchShop())
        XCTAssertEqual(shop.name, "Tạp hóa Minh Anh")
        XCTAssertEqual(shop.timezone, "Asia/Ho_Chi_Minh")
        XCTAssertEqual(shop.currency, "VND")
        let products = try db.fetchProducts(shopId: shop.id)
        XCTAssertEqual(products.count, 3)
        let byBarcode = Dictionary(uniqueKeysWithValues: products.compactMap { row in
            row.barcode.map { ($0, row.product) }
        })
        XCTAssertEqual(byBarcode["000001"]?.name, "Mì Hảo Hảo")
        XCTAssertEqual(byBarcode["000001"]?.priceVnd, 4500)
        XCTAssertEqual(byBarcode["000002"]?.priceVnd, 10000)
        XCTAssertEqual(byBarcode["000003"]?.priceVnd, 15000)
        // Seeding twice does not duplicate.
        try db.seedFixtureIfNeeded()
        XCTAssertEqual(try db.fetchProducts(shopId: shop.id).count, 3)
    }

    func testMigrationV1CreatesAllTables() throws {
        let db = try AppDatabase()
        let names = try db.dbQueue.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'")
        }
        for table in ["shop", "product", "barcode", "cart", "cart_line", "orders", "order_line",
                      "cancellation", "device", "outbox", "processed_event", "entitlement",
                      "printer_profile", "print_job", "widget_snapshot"] {
            XCTAssertTrue(names.contains(table), "missing table \(table)")
        }
    }

    func testBarcodeLeadingZeros() throws {
        // barcode-leading-zeros: "000001" is stored as-is and differs from "1".
        let db = try makeDB()
        let (shop, cart) = try seededShopAndCart(db)
        let codes = try db.fetchProducts(shopId: shop.id).compactMap(\.barcode)
        XCTAssertTrue(codes.contains("000001"))
        XCTAssertFalse(codes.contains("1"))
        XCTAssertThrowsError(try db.addToCart(cartId: cart.id, shopId: shop.id, barcode: "1")) { error in
            XCTAssertEqual(error as? StoreError, .barcodeNotFound("1"))
        }
    }

    func testDuplicateBarcodeRejected() throws {
        // duplicate-barcode: adding an existing code in the same shop is rejected.
        let db = try makeDB()
        let shop = try XCTUnwrap(db.fetchShop())
        XCTAssertThrowsError(try db.addProduct(shopId: shop.id, name: "Mì khác", priceVnd: 5000, barcode: "000001")) { error in
            XCTAssertEqual(error as? StoreError, .duplicateBarcode("000001"))
        }
        let product = try db.addProduct(shopId: shop.id, name: "Bánh mới", priceVnd: 7000, barcode: "000004")
        XCTAssertEqual(product.name, "Bánh mới")
        XCTAssertEqual(try db.fetchProducts(shopId: shop.id).count, 4)
    }

    func testCartTotalAndIncrement() throws {
        let db = try makeDB()
        let (shop, cart) = try seededShopAndCart(db)
        try fillFixtureCart(db, shop: shop, cart: cart)
        let lines = try db.fetchCartLines(cartId: cart.id)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.quantity }, 8)
        let subtotal = try Money.subtotal(lines.map { ($0.unitPriceVnd, Int64($0.quantity)) })
        XCTAssertEqual(subtotal, 57500)
        // Adding the same barcode again increments the line instead of duplicating it.
        try db.addToCart(cartId: cart.id, shopId: shop.id, barcode: "000001", quantity: 1)
        let linesAfter = try db.fetchCartLines(cartId: cart.id)
        XCTAssertEqual(linesAfter.count, 3)
        XCTAssertEqual(linesAfter.first(where: { $0.productName == "Mì Hảo Hảo" })?.quantity, 6)
    }

    func testCheckoutCashFlow() throws {
        let db = try makeDB()
        let (shop, cart) = try seededShopAndCart(db)
        try fillFixtureCart(db, shop: shop, cart: cart)
        let order = try db.checkout(cartId: cart.id, shopId: shop.id, discount: 2500, tendered: 100000, paymentMethod: "cash", idempotencyKey: UUID().uuidString)
        XCTAssertEqual(order.subtotalVnd, 57500)
        XCTAssertEqual(order.totalVnd, 55000)
        XCTAssertEqual(order.changeVnd, 45000)
        XCTAssertEqual(order.status, "paid")
        XCTAssertTrue(try db.fetchCartLines(cartId: cart.id).isEmpty)
        let orderLines = try db.fetchOrderLines(orderId: order.id)
        XCTAssertEqual(orderLines.count, 3)
        XCTAssertEqual(orderLines.first(where: { $0.productName == "Mì Hảo Hảo" })?.quantity, 5)
        XCTAssertEqual(try db.orderCount(), 1)
    }

    func testCheckoutInsufficientCashKeepsCart() throws {
        // cash-insufficient-with-discount: 54.999đ < 55.000đ → no order, cart kept.
        let db = try makeDB()
        let (shop, cart) = try seededShopAndCart(db)
        try db.addToCart(cartId: cart.id, shopId: shop.id, barcode: "000001", quantity: 1)
        XCTAssertThrowsError(try db.checkout(cartId: cart.id, shopId: shop.id, discount: 0, tendered: 4000, paymentMethod: "cash", idempotencyKey: UUID().uuidString)) { error in
            XCTAssertEqual(error as? MoneyError, .insufficientCash)
        }
        XCTAssertEqual(try db.fetchCartLines(cartId: cart.id).count, 1)
        XCTAssertEqual(try db.orderCount(), 0)
    }

    func testDoubleConfirmCreatesOneOrder() throws {
        // double-confirm: two confirms with the same idempotency key → 1 order.
        let db = try makeDB()
        let (shop, cart) = try seededShopAndCart(db)
        try fillFixtureCart(db, shop: shop, cart: cart)
        let key = UUID().uuidString
        let first = try db.checkout(cartId: cart.id, shopId: shop.id, discount: 0, tendered: 100000, paymentMethod: "cash", idempotencyKey: key)
        let second = try db.checkout(cartId: cart.id, shopId: shop.id, discount: 0, tendered: 100000, paymentMethod: "cash", idempotencyKey: key)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(try db.orderCount(), 1)
        XCTAssertTrue(try db.fetchCartLines(cartId: cart.id).isEmpty)
    }

    func testCartPersistsAcrossReopen() throws {
        // Cart survives an app restart: reopen the same on-disk database.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qth-test-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let db1 = try AppDatabase(path: url.path)
        try db1.seedFixtureIfNeeded()
        let shop = try XCTUnwrap(db1.fetchShop())
        let cart = try db1.fetchOrCreateCart(shopId: shop.id)
        try db1.addToCart(cartId: cart.id, shopId: shop.id, barcode: "000001", quantity: 5)

        let db2 = try AppDatabase(path: url.path)
        let cart2 = try db2.fetchOrCreateCart(shopId: shop.id)
        XCTAssertEqual(cart2.id, cart.id)
        let lines = try db2.fetchCartLines(cartId: cart2.id)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines.first?.quantity, 5)
        XCTAssertEqual(lines.first?.productName, "Mì Hảo Hảo")
    }

    func testTodayRevenueCountsOnlyPaidToday() throws {
        let db = try makeDB()
        let (shop, cart) = try seededShopAndCart(db)
        try fillFixtureCart(db, shop: shop, cart: cart)
        _ = try db.checkout(cartId: cart.id, shopId: shop.id, discount: 0, tendered: 100000, paymentMethod: "cash", idempotencyKey: UUID().uuidString)
        let result = try db.todayRevenue(shopId: shop.id, timezone: shop.timezone)
        XCTAssertEqual(result.revenue, 57500)
        XCTAssertEqual(result.orderCount, 1)
    }
}
