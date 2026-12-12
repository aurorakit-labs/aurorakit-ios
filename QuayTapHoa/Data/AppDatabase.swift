import Foundation
import GRDB

/// Errors raised by the store layer (domain-v1 §3, §5).
public enum StoreError: Error, LocalizedError, Equatable {
    case shopNotFound
    case productNotFound
    case barcodeNotFound(String)
    case duplicateBarcode(String)
    case invalidName
    case invalidPrice

    public var errorDescription: String? {
        switch self {
        case .shopNotFound: return "Chưa có cửa hàng."
        case .productNotFound: return "Không tìm thấy sản phẩm."
        case .barcodeNotFound(let code): return "Mã \(code) chưa có trong danh mục."
        case .duplicateBarcode(let code): return "Mã \(code) đã tồn tại trong cửa hàng."
        case .invalidName: return "Tên sản phẩm không được để trống."
        case .invalidPrice: return "Giá bán không hợp lệ."
        }
    }
}

/// GRDB-backed store. Migration v1 (domain-v1 §8). Checkout is a single
/// DatabaseQueue write transaction (domain-v1 §6): order + order lines are
/// committed together, then the cart is cleared. A failed checkout keeps the cart.
public final class AppDatabase {
    public let dbQueue: DatabaseQueue

    /// In-memory database (used by tests).
    public init() throws {
        dbQueue = try DatabaseQueue()
        try Self.migrator.migrate(dbQueue)
    }

    /// On-disk database.
    public init(path: String) throws {
        let directory = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        dbQueue = try DatabaseQueue(path: path)
        try Self.migrator.migrate(dbQueue)
    }

    // MARK: - Migration v1

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "shop") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("timezone", .text).notNull().defaults(to: "Asia/Ho_Chi_Minh")
                t.column("currency", .text).notNull().defaults(to: "VND")
                t.column("createdAt", .integer).notNull()
            }
            try db.create(table: "product") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("name", .text).notNull()
                t.column("priceVnd", .integer).notNull()
                t.column("isHidden", .integer).notNull().defaults(to: 0)
                t.column("createdAt", .integer).notNull()
            }
            try db.create(table: "barcode") { t in
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("code", .text).notNull()
                t.column("productId", .text).notNull().references("product", onDelete: .cascade)
                t.primaryKey(["shopId", "code"])
            }
            try db.create(index: "idx_barcode_shop_code", on: "barcode", columns: ["shopId", "code"])
            try db.create(table: "cart") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().unique().references("shop", onDelete: .cascade)
                t.column("discountVnd", .integer).notNull().defaults(to: 0)
                t.column("updatedAt", .integer).notNull()
            }
            try db.create(table: "cart_line") { t in
                t.column("id", .text).primaryKey()
                t.column("cartId", .text).notNull().references("cart", onDelete: .cascade)
                t.column("productId", .text).notNull().references("product", onDelete: .cascade)
                t.column("productName", .text).notNull()
                t.column("unitPriceVnd", .integer).notNull()
                t.column("quantity", .integer).notNull()
                t.column("createdAt", .integer).notNull()
                t.uniqueKey(["cartId", "productId"])
            }
            try db.create(table: "orders") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("idempotencyKey", .text).notNull().unique()
                t.column("receiptNumber", .text).notNull()
                t.column("subtotalVnd", .integer).notNull()
                t.column("discountVnd", .integer).notNull()
                t.column("totalVnd", .integer).notNull()
                t.column("tenderedVnd", .integer).notNull()
                t.column("changeVnd", .integer).notNull()
                t.column("paymentMethod", .text).notNull()
                t.column("status", .text).notNull()
                t.column("createdAt", .integer).notNull()
            }
            try db.create(index: "idx_orders_shop_created_status", on: "orders", columns: ["shopId", "createdAt", "status"])
            try db.create(table: "order_line") { t in
                t.column("id", .text).primaryKey()
                t.column("orderId", .text).notNull().references("orders", onDelete: .cascade)
                t.column("productId", .text).notNull()
                t.column("productName", .text).notNull()
                t.column("unitPriceVnd", .integer).notNull()
                t.column("quantity", .integer).notNull()
            }
            try db.create(table: "cancellation") { t in
                t.column("id", .text).primaryKey()
                t.column("orderId", .text).notNull().references("orders", onDelete: .cascade)
                t.column("reason", .text).notNull()
                t.column("actor", .text).notNull()
                t.column("createdAt", .integer).notNull()
            }
            try db.create(table: "device") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("role", .text).notNull()
                t.column("createdAt", .integer).notNull()
            }
            try db.create(table: "outbox") { t in
                t.column("id", .text).primaryKey()
                t.column("eventId", .text).notNull().unique()
                t.column("shopId", .text).notNull()
                t.column("payload", .text).notNull()
                t.column("status", .text).notNull()
                t.column("createdAt", .integer).notNull()
            }
            try db.create(table: "processed_event") { t in
                t.column("eventId", .text).primaryKey()
                t.column("receivedAt", .integer).notNull()
            }
            try db.create(table: "entitlement") { t in
                t.column("id", .text).primaryKey()
                t.column("kind", .text).notNull()
                t.column("expiresAt", .integer)
            }
            try db.create(table: "printer_profile") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("widthMm", .integer).notNull()
                t.column("transport", .text).notNull()
            }
            try db.create(table: "print_job") { t in
                t.column("id", .text).primaryKey()
                t.column("orderId", .text).notNull().references("orders", onDelete: .cascade)
                t.column("printerProfileId", .text)
                t.column("status", .text).notNull()
                t.column("createdAt", .integer).notNull()
            }
            try db.create(table: "widget_snapshot") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("revenueVnd", .integer).notNull()
                t.column("orderCount", .integer).notNull()
                t.column("updatedAt", .integer).notNull()
            }
        }
        return migrator
    }

    // MARK: - Fixture (qa-fixtures-v1.json)

    /// Seeds the demo shop + 3 fixture products on first launch only.
    public func seedFixtureIfNeeded() throws {
        try dbQueue.write { db in
            guard try Shop.fetchCount(db) == 0 else { return }
            let now = Int64(Date().timeIntervalSince1970)
            let shop = Shop(id: UUID().uuidString, name: "Tạp hóa Minh Anh", timezone: "Asia/Ho_Chi_Minh", currency: "VND", createdAt: now)
            try shop.insert(db)
            let items: [(code: String, name: String, price: Int64)] = [
                ("000001", "Mì Hảo Hảo", 4500),
                ("000002", "Coca-Cola", 10000),
                ("000003", "Oreo", 15000),
            ]
            for item in items {
                let product = Product(id: UUID().uuidString, shopId: shop.id, name: item.name, priceVnd: item.price, isHidden: false, createdAt: now)
                try product.insert(db)
                try Barcode(shopId: shop.id, code: item.code, productId: product.id).insert(db)
            }
            try Cart(id: UUID().uuidString, shopId: shop.id, discountVnd: 0, updatedAt: now).insert(db)
        }
    }

    // MARK: - Shop / products

    public func fetchShop() throws -> Shop? {
        try dbQueue.read { db in try Shop.fetchOne(db) }
    }

    public func fetchProducts(shopId: String, query: String? = nil) throws -> [ProductRow] {
        try dbQueue.read { db in
            let products = try Product.filter(Column("shopId") == shopId).order(Column("name")).fetchAll(db)
            let barcodes = try Barcode.filter(Column("shopId") == shopId).fetchAll(db)
            let byProduct = Dictionary(grouping: barcodes, by: \.productId)
            var rows = products.map { ProductRow(product: $0, barcode: byProduct[$0.id]?.first?.code) }
            if let query = query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
                rows = rows.filter {
                    $0.product.name.localizedCaseInsensitiveContains(query)
                        || ($0.barcode?.contains(query) ?? false)
                }
            }
            return rows
        }
    }

    /// Adds a product. Barcode is optional; when given it must be unique in the shop.
    public func addProduct(shopId: String, name: String, priceVnd: Int64, barcode code: String) throws -> Product {
        guard priceVnd >= 0 else { throw StoreError.invalidPrice }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw StoreError.invalidName }
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return try dbQueue.write { db in
            if !trimmedCode.isEmpty,
               try Barcode.filter(Column("shopId") == shopId && Column("code") == trimmedCode).fetchOne(db) != nil {
                throw StoreError.duplicateBarcode(trimmedCode)
            }
            let now = Int64(Date().timeIntervalSince1970)
            let product = Product(id: UUID().uuidString, shopId: shopId, name: trimmedName, priceVnd: priceVnd, isHidden: false, createdAt: now)
            try product.insert(db)
            if !trimmedCode.isEmpty {
                try Barcode(shopId: shopId, code: trimmedCode, productId: product.id).insert(db)
            }
            return product
        }
    }

    // MARK: - Cart

    public func fetchOrCreateCart(shopId: String) throws -> Cart {
        try dbQueue.write { db in
            if let cart = try Cart.filter(Column("shopId") == shopId).fetchOne(db) { return cart }
            let cart = Cart(id: UUID().uuidString, shopId: shopId, discountVnd: 0, updatedAt: Int64(Date().timeIntervalSince1970))
            try cart.insert(db)
            return cart
        }
    }

    public func fetchCart(cartId: String) throws -> Cart? {
        try dbQueue.read { db in try Cart.fetchOne(db, key: cartId) }
    }

    public func fetchCartLines(cartId: String) throws -> [CartLine] {
        try dbQueue.read { db in
            try CartLine.filter(Column("cartId") == cartId).order(Column("createdAt")).fetchAll(db)
        }
    }

    private func insertOrIncrementLine(_ db: Database, cartId: String, product: Product, quantity: Int) throws {
        if let line = try CartLine.filter(Column("cartId") == cartId && Column("productId") == product.id).fetchOne(db) {
            var updated = line
            updated.quantity += quantity
            try updated.update(db)
        } else {
            let line = CartLine(id: UUID().uuidString, cartId: cartId, productId: product.id, productName: product.name, unitPriceVnd: product.priceVnd, quantity: quantity, createdAt: Int64(Date().timeIntervalSince1970))
            try line.insert(db)
        }
    }

    /// Adds a product to the cart by barcode (snapshot name + price at add time).
    public func addToCart(cartId: String, shopId: String, barcode code: String, quantity: Int = 1) throws {
        try dbQueue.write { db in
            guard let barcode = try Barcode.filter(Column("shopId") == shopId && Column("code") == code).fetchOne(db) else {
                throw StoreError.barcodeNotFound(code)
            }
            guard let product = try Product.fetchOne(db, key: barcode.productId) else { throw StoreError.productNotFound }
            try insertOrIncrementLine(db, cartId: cartId, product: product, quantity: quantity)
        }
    }

    /// Adds a product to the cart by product id (used by the catalog tap).
    public func addToCart(cartId: String, productId: String, quantity: Int = 1) throws {
        try dbQueue.write { db in
            guard let product = try Product.fetchOne(db, key: productId) else { throw StoreError.productNotFound }
            try insertOrIncrementLine(db, cartId: cartId, product: product, quantity: quantity)
        }
    }

    public func setCartLineQuantity(lineId: String, quantity: Int) throws {
        _ = try dbQueue.write { db in
            if quantity <= 0 {
                try CartLine.filter(Column("id") == lineId).deleteAll(db)
            } else {
                try CartLine.filter(Column("id") == lineId).updateAll(db, Column("quantity").set(to: quantity))
            }
        }
    }

    public func clearCart(cartId: String) throws {
        _ = try dbQueue.write { db in
            try CartLine.filter(Column("cartId") == cartId).deleteAll(db)
            try Cart.filter(Column("id") == cartId).updateAll(db, Column("discountVnd").set(to: 0))
        }
    }

    public func setCartDiscount(cartId: String, discount: Int64) throws {
        _ = try dbQueue.write { db in
            try Cart.filter(Column("id") == cartId).updateAll(db, Column("discountVnd").set(to: discount))
        }
    }

    // MARK: - Checkout (domain-v1 §5, §6)

    /// Commits order + order lines in one transaction, then clears the cart.
    /// Same idempotency key returns the existing order (no duplicate on double-confirm/replay).
    /// Throws and keeps the cart untouched on any validation failure.
    public func checkout(cartId: String, shopId: String, discount: Int64, tendered: Int64, paymentMethod: String, idempotencyKey: String) throws -> Order {
        try dbQueue.write { db in
            if let existing = try Order.filter(Column("idempotencyKey") == idempotencyKey).fetchOne(db) {
                return existing
            }
            let lines = try CartLine.filter(Column("cartId") == cartId).order(Column("createdAt")).fetchAll(db)
            guard !lines.isEmpty else { throw MoneyError.emptyCart }
            let subtotal = try Money.subtotal(lines.map { (unitPrice: $0.unitPriceVnd, quantity: Int64($0.quantity)) })
            let total = try Money.total(subtotal: subtotal, discount: discount)
            let change = try Money.change(tendered: tendered, total: total)
            let count = try Order.filter(Column("shopId") == shopId).fetchCount(db)
            let now = Int64(Date().timeIntervalSince1970)
            let order = Order(
                id: UUID().uuidString,
                shopId: shopId,
                idempotencyKey: idempotencyKey,
                receiptNumber: String(format: "%04d", count + 1),
                subtotalVnd: subtotal,
                discountVnd: discount,
                totalVnd: total,
                tenderedVnd: tendered,
                changeVnd: change,
                paymentMethod: paymentMethod,
                status: "paid",
                createdAt: now
            )
            try order.insert(db)
            for line in lines {
                try OrderLine(id: UUID().uuidString, orderId: order.id, productId: line.productId, productName: line.productName, unitPriceVnd: line.unitPriceVnd, quantity: line.quantity).insert(db)
            }
            try CartLine.filter(Column("cartId") == cartId).deleteAll(db)
            try Cart.filter(Column("id") == cartId).updateAll(db, Column("discountVnd").set(to: 0), Column("updatedAt").set(to: now))
            return order
        }
    }

    // MARK: - Orders / dashboard

    public func fetchOrderLines(orderId: String) throws -> [OrderLine] {
        try dbQueue.read { db in
            try OrderLine.filter(Column("orderId") == orderId).fetchAll(db)
        }
    }

    public func orderCount() throws -> Int {
        try dbQueue.read { db in try Order.fetchCount(db) }
    }

    /// Today's revenue + order count, day closed in the shop's timezone (domain-v1 §1).
    /// Cancelled orders are excluded (domain-v1 §7).
    public func todayRevenue(shopId: String, timezone: String) throws -> (revenue: Int64, orderCount: Int) {
        let orders = try dbQueue.read { db in
            try Order.filter(Column("shopId") == shopId && Column("status") == "paid").fetchAll(db)
        }
        let timeZone = TimeZone(identifier: timezone) ?? TimeZone.current
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        let todayStart = calendar.startOfDay(for: Date())
        var revenue: Int64 = 0
        var count = 0
        for order in orders {
            let date = Date(timeIntervalSince1970: TimeInterval(order.createdAt))
            if calendar.startOfDay(for: date) == todayStart {
                revenue += order.totalVnd
                count += 1
            }
        }
        return (revenue, count)
    }
}
