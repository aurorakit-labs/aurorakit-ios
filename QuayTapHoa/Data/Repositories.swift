import Foundation
import GRDB

/// Repository sở hữu mọi transaction SQLite. Màn hình gọi qua AppStore.
/// Tuân thủ domain-v1: checkout trong một transaction, chống bấm đúp bằng checkoutAttemptId,
/// hủy đơn kèm lý do và loại khỏi doanh thu, LAN dedupe bằng eventId/orderId.
public struct StoreRepository {
    public let db: AppDatabase
    public init(db: AppDatabase) { self.db = db }

    private var queue: DatabaseQueue { db.dbQueue }

    // MARK: - Shop

    public func allShops() throws -> [Shop] {
        try queue.read { try ShopRecord.fetchAll($0).map(\.domain) }
    }

    public func shop(id: String) throws -> Shop? {
        try queue.read { try ShopRecord.fetchOne($0, key: id)?.domain }
    }

    @discardableResult
    public func createShop(name: String, timezone: String = "Asia/Ho_Chi_Minh",
                           address: String? = nil, phone: String? = nil) throws -> Shop {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DomainError.invalidName }
        let shop = Shop(name: trimmed, timezone: timezone,
                        address: CustomerInfoValidator.normalizedNote(address),
                        phone: CustomerInfoValidator.normalizedNote(phone))
        try queue.write { try ShopRecord(shop).insert($0) }
        return shop
    }

    /// Tạo shop local với id của host khi staff ghép quầy (nếu chưa có).
    @discardableResult
    public func ensureShop(id: String, name: String, timezone: String = "Asia/Ho_Chi_Minh") throws -> Shop {
        if let existing = try shop(id: id) { return existing }
        let shop = Shop(id: id, name: name.isEmpty ? "Quầy chung" : name, timezone: timezone)
        try queue.write { try ShopRecord(shop).insert($0) }
        return shop
    }

    public func renameShop(id: String, name: String) throws {
        try updateShopProfile(id: id, name: name, address: nil, phone: nil, keepExistingContact: true)
    }

    public func updateShopProfile(id: String, name: String, address: String?, phone: String?,
                                  keepExistingContact: Bool = false) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DomainError.invalidName }
        try queue.write { db in
            guard var record = try ShopRecord.fetchOne(db, key: id) else { throw DomainError.shopNotFound }
            record.name = trimmed
            if !keepExistingContact {
                record.address = CustomerInfoValidator.normalizedNote(address)
                record.phone = CustomerInfoValidator.normalizedNote(phone)
            }
            record.updatedAtUtc = TimeUtil.nowMs()
            try record.update(db)
        }
    }

    // MARK: - Tài khoản nhận VietQR

    /// Tài khoản đang dùng của shop (dùng tạo QR và đồng bộ LAN); nil khi chưa cấu hình.
    public func paymentAccount(shopId: String) throws -> PaymentAccountConfig? {
        try queue.read { db in
            try PaymentAccountRecord.fetchOne(db, sql: """
                SELECT * FROM payment_account WHERE shopId = ? ORDER BY isActive DESC, updatedAtUtc DESC LIMIT 1
                """, arguments: [shopId])?.domain
        }
    }

    /// Mọi tài khoản nhận tiền của shop: đang dùng trước, rồi mới cập nhật trước.
    public func paymentAccounts(shopId: String) throws -> [PaymentAccountConfig] {
        try queue.read { db in
            try PaymentAccountRecord.fetchAll(db, sql: """
                SELECT * FROM payment_account WHERE shopId = ? ORDER BY isActive DESC, updatedAtUtc DESC
                """, arguments: [shopId]).map(\.domain)
        }
    }

    /// Lưu một tài khoản (thêm mới hoặc sửa theo id). Tài khoản đầu tiên của shop tự thành đang dùng;
    /// lưu với isActive = true sẽ tắt trạng thái đang dùng của các tài khoản còn lại trong cùng transaction.
    public func savePaymentAccount(_ config: PaymentAccountConfig) throws {
        var normalized = config.normalized
        normalized.updatedAtUtc = TimeUtil.nowMs()
        try normalized.validate()
        try queue.write { db in
            let existingCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM payment_account WHERE shopId = ?",
                                                 arguments: [normalized.shopId]) ?? 0
            if existingCount == 0 { normalized.isActive = true }
            if normalized.isActive {
                try db.execute(sql: "UPDATE payment_account SET isActive = 0 WHERE shopId = ? AND id != ?",
                               arguments: [normalized.shopId, normalized.id])
            }
            try PaymentAccountRecord(normalized).save(db)
            // Không bao giờ để shop có tài khoản mà không có tài khoản đang dùng.
            let activeCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM payment_account WHERE shopId = ? AND isActive = 1",
                                               arguments: [normalized.shopId]) ?? 0
            if activeCount == 0 {
                try db.execute(sql: "UPDATE payment_account SET isActive = 1 WHERE id = ?", arguments: [normalized.id])
            }
        }
    }

    /// Chọn tài khoản đang dùng cho shop.
    public func setActivePaymentAccount(id: String, shopId: String) throws {
        try queue.write { db in
            try db.execute(sql: "UPDATE payment_account SET isActive = 0 WHERE shopId = ?", arguments: [shopId])
            try db.execute(sql: "UPDATE payment_account SET isActive = 1, updatedAtUtc = ? WHERE id = ? AND shopId = ?",
                           arguments: [TimeUtil.nowMs(), id, shopId])
        }
    }

    /// Xóa một tài khoản; xóa trúng tài khoản đang dùng thì tài khoản còn lại mới nhất thành đang dùng.
    public func deletePaymentAccount(id: String) throws {
        try queue.write { db in
            guard let record = try PaymentAccountRecord.fetchOne(db, key: id) else { return }
            try record.delete(db)
            if record.isActive {
                try db.execute(sql: """
                    UPDATE payment_account SET isActive = 1 WHERE id = (
                        SELECT id FROM payment_account WHERE shopId = ? ORDER BY updatedAtUtc DESC LIMIT 1)
                    """, arguments: [record.shopId])
            }
        }
    }

    public func deletePaymentAccount(shopId: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM payment_account WHERE shopId = ?", arguments: [shopId])
        }
    }

    /// Nhân viên nhận tài khoản đang dùng từ máy chủ: thay toàn bộ danh sách local bằng bản đồng bộ
    /// (id cố định theo shop để lần đồng bộ sau cập nhật đúng dòng, không nhân bản).
    private func applyPaymentAccount(_ db: Database, shopId: String, config: PaymentAccountConfig?, included: Bool) throws {
        guard included else { return }
        try db.execute(sql: "DELETE FROM payment_account WHERE shopId = ?", arguments: [shopId])
        if let config {
            var normalized = config.normalized
            normalized.id = "lan-\(shopId)"
            normalized.shopId = shopId
            normalized.isActive = true
            try normalized.validate()
            try PaymentAccountRecord(normalized).save(db)
        }
    }

    // MARK: - Sản phẩm

    public func products(shopId: String, includeHidden: Bool = false, search: String = "") throws -> [ProductWithBarcode] {
        try queue.read { db in
            let records = try ProductRecord.fetchAll(db, sql: """
                SELECT * FROM product WHERE shopId = ? AND (? OR isHidden = 0) ORDER BY name COLLATE NOCASE
                """, arguments: [shopId, includeHidden])
            let barcodeRows = try BarcodeRecord.fetchAll(db, sql: "SELECT * FROM barcode WHERE shopId = ?",
                                                         arguments: [shopId])
            var codeByProduct: [String: String] = [:]
            for barcode in barcodeRows where codeByProduct[barcode.productId] == nil {
                codeByProduct[barcode.productId] = barcode.code
            }
            let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
            return records.map { record in
                ProductWithBarcode(product: record.domain, barcode: codeByProduct[record.id])
            }.filter { item in
                guard !query.isEmpty else { return true }
                return item.product.name.localizedCaseInsensitiveContains(query)
                    || (item.barcode?.contains(query) ?? false)
            }
        }
    }

    public func lookupBarcode(shopId: String, code: String) throws -> ProductWithBarcode? {
        try queue.read { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT p.* FROM product p
                JOIN barcode b ON b.productId = p.id
                WHERE b.shopId = ? AND b.code = ?
                """, arguments: [shopId, code])
            guard let row else { return nil }
            let product = try ProductRecord(row: row).domain
            return ProductWithBarcode(product: product, barcode: code)
        }
    }

    public func product(id: String) throws -> ProductWithBarcode? {
        try queue.read { db in
            guard let record = try ProductRecord.fetchOne(db, key: id) else { return nil }
            let code = try String.fetchOne(db, sql: "SELECT code FROM barcode WHERE productId = ? ORDER BY code LIMIT 1",
                                           arguments: [id])
            return ProductWithBarcode(product: record.domain, barcode: code)
        }
    }

    /// Tạo sản phẩm. Barcode (nếu nhập) phải unique trong shop; giữ nguyên số 0 đầu.
    @discardableResult
    public func createProduct(shopId: String, name: String, priceVnd: Int64, barcode: String?,
                              productDescription: String? = nil) throws -> ProductWithBarcode {
        try CheckoutCalculator.validateProduct(name: name, priceVnd: priceVnd)
        let code = barcode?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = productDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
        let product = Product(shopId: shopId, name: name.trimmingCharacters(in: .whitespacesAndNewlines), priceVnd: priceVnd,
                              productDescription: (trimmedDescription?.isEmpty == false) ? trimmedDescription : nil)
        try queue.write { db in
            if let code, !code.isEmpty {
                let exists = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM barcode WHERE shopId = ? AND code = ?",
                                              arguments: [shopId, code]) ?? 0
                if exists > 0 { throw DomainError.duplicateBarcode(code: code) }
            }
            try ProductRecord(product).insert(db)
            if let code, !code.isEmpty {
                try BarcodeRecord(Barcode(shopId: shopId, productId: product.id, code: code)).insert(db)
            }
            try bumpCatalogRevision(db, shopId: shopId)
        }
        return ProductWithBarcode(product: product, barcode: (code?.isEmpty == false) ? code : nil)
    }

    public struct BulkImportOutcome: Sendable {
        public var added = 0
        public var updated = 0
        /// Dòng bị bỏ qua kèm lý do, dạng "Dòng 3: ...".
        public var skipped: [String] = []
    }

    /// Nhập sản phẩm theo lô trong một transaction: trùng mã vạch mặc định bỏ qua,
    /// chỉ cập nhật khi updateExisting = true (domain-v1 §20).
    public func bulkImportProducts(shopId: String, rows: [BulkProductRow],
                                   updateExisting: Bool) throws -> BulkImportOutcome {
        try queue.write { db in
            var outcome = BulkImportOutcome()
            var changed = false
            for row in rows {
                do {
                    try CheckoutCalculator.validateProduct(name: row.name, priceVnd: row.priceVnd)
                } catch {
                    outcome.skipped.append("Dòng \(row.lineNumber): tên hoặc giá không hợp lệ.")
                    continue
                }
                var existingProductId: String?
                if let barcode = row.barcode {
                    existingProductId = try String.fetchOne(
                        db, sql: "SELECT productId FROM barcode WHERE shopId = ? AND code = ?",
                        arguments: [shopId, barcode])
                }
                if let existingProductId {
                    guard updateExisting else {
                        outcome.skipped.append("Dòng \(row.lineNumber): mã vạch \(row.barcode ?? "") đã có trong kho.")
                        continue
                    }
                    guard var record = try ProductRecord.fetchOne(db, key: existingProductId) else {
                        outcome.skipped.append("Dòng \(row.lineNumber): không tìm thấy sản phẩm của mã vạch \(row.barcode ?? "").")
                        continue
                    }
                    record.name = row.name
                    record.priceVnd = row.priceVnd
                    // File nhập để trống mô tả thì giữ mô tả hiện có, không xóa trắng.
                    if let description = row.productDescription, !description.isEmpty {
                        record.productDescription = description
                    }
                    // Người bán nhập lại sản phẩm là để bán: bỏ ẩn nếu đang bị ẩn.
                    record.isHidden = false
                    record.updatedAtUtc = TimeUtil.nowMs()
                    record.revision += 1
                    try record.update(db)
                    outcome.updated += 1
                    changed = true
                } else {
                    let product = Product(shopId: shopId, name: row.name, priceVnd: row.priceVnd,
                                          productDescription: row.productDescription)
                    try ProductRecord(product).insert(db)
                    if let barcode = row.barcode {
                        try BarcodeRecord(Barcode(shopId: shopId, productId: product.id, code: barcode)).insert(db)
                    }
                    outcome.added += 1
                    changed = true
                }
            }
            if changed { try bumpCatalogRevision(db, shopId: shopId) }
            return outcome
        }
    }

    public func updateProduct(id: String, name: String, priceVnd: Int64, barcode: String?, isHidden: Bool,
                              productDescription: String? = nil) throws {
        try CheckoutCalculator.validateProduct(name: name, priceVnd: priceVnd)
        let code = barcode?.trimmingCharacters(in: .whitespacesAndNewlines)
        try queue.write { db in
            guard var record = try ProductRecord.fetchOne(db, key: id) else { throw DomainError.productNotFound(code: id) }
            if let code, !code.isEmpty {
                let clash = try Int.fetchOne(db, sql: """
                    SELECT COUNT(*) FROM barcode WHERE shopId = ? AND code = ? AND productId != ?
                    """, arguments: [record.shopId, code, id]) ?? 0
                if clash > 0 { throw DomainError.duplicateBarcode(code: code) }
            }
            record.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            record.priceVnd = priceVnd
            let trimmedDescription = productDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
            record.productDescription = (trimmedDescription?.isEmpty == false) ? trimmedDescription : nil
            record.isHidden = isHidden
            record.updatedAtUtc = TimeUtil.nowMs()
            record.revision += 1
            try record.update(db)
            try db.execute(sql: "DELETE FROM barcode WHERE productId = ?", arguments: [id])
            if let code, !code.isEmpty {
                try BarcodeRecord(Barcode(shopId: record.shopId, productId: id, code: code)).insert(db)
            }
            try bumpCatalogRevision(db, shopId: record.shopId)
        }
    }

    public func setProductHidden(id: String, hidden: Bool) throws {
        try queue.write { db in
            guard var record = try ProductRecord.fetchOne(db, key: id) else { throw DomainError.productNotFound(code: id) }
            record.isHidden = hidden
            record.updatedAtUtc = TimeUtil.nowMs()
            record.revision += 1
            try record.update(db)
            try bumpCatalogRevision(db, shopId: record.shopId)
        }
    }

    private func bumpCatalogRevision(_ db: Database, shopId: String) throws {
        try db.execute(sql: "UPDATE shop SET catalogRevision = catalogRevision + 1, updatedAtUtc = ? WHERE id = ?",
                       arguments: [TimeUtil.nowMs(), shopId])
    }

    // MARK: - Giỏ hàng (persist theo shop + device)

    public func cart(shopId: String, deviceId: String) throws -> Cart {
        try queue.write { db in
            if let existing = try CartRecord.fetchOne(db, sql: "SELECT * FROM cart WHERE shopId = ? AND deviceId = ?",
                                                      arguments: [shopId, deviceId]) {
                return existing.domain
            }
            let cart = Cart(shopId: shopId, deviceId: deviceId)
            try CartRecord(cart).insert(db)
            return cart
        }
    }

    public func cartLines(cartId: String) throws -> [CartLine] {
        try queue.read {
            try CartLineRecord.fetchAll($0, sql: "SELECT * FROM cart_line WHERE cartId = ? ORDER BY addedAtUtc",
                                        arguments: [cartId]).map(\.domain)
        }
    }

    /// Thêm sản phẩm vào giỏ với snapshot tên/giá. Đã có dòng thì tăng số lượng, giữ snapshot cũ.
    @discardableResult
    public func addToCart(cartId: String, product: Product) throws -> [CartLine] {
        try queue.write { db in
            if var existing = try CartLineRecord.fetchOne(db, sql: "SELECT * FROM cart_line WHERE cartId = ? AND productId = ?",
                                                          arguments: [cartId, product.id]) {
                existing.quantity += 1
                try existing.update(db)
            } else {
                let line = CartLine(cartId: cartId, productId: product.id,
                                    productNameSnapshot: product.name, unitPriceVndSnapshot: product.priceVnd, quantity: 1)
                try CartLineRecord(line).insert(db)
            }
            try touchCart(db, cartId: cartId)
            return try CartLineRecord.fetchAll(db, sql: "SELECT * FROM cart_line WHERE cartId = ? ORDER BY addedAtUtc",
                                               arguments: [cartId]).map(\.domain)
        }
    }

    /// Đặt số lượng; 0 = xóa dòng.
    @discardableResult
    public func setCartLineQuantity(lineId: String, quantity: Int64) throws -> [CartLine] {
        try queue.write { db in
            guard let line = try CartLineRecord.fetchOne(db, key: lineId) else { return [] }
            if quantity <= 0 {
                try line.delete(db)
            } else {
                var updated = line
                updated.quantity = quantity
                try updated.update(db)
            }
            try touchCart(db, cartId: line.cartId)
            return try CartLineRecord.fetchAll(db, sql: "SELECT * FROM cart_line WHERE cartId = ? ORDER BY addedAtUtc",
                                               arguments: [line.cartId]).map(\.domain)
        }
    }

    /// Áp giá mới vào dòng giỏ sau khi người dùng đồng ý (hỏi trước khi áp dụng).
    public func applyNewPriceToCartLine(lineId: String, newPriceVnd: Int64, newName: String) throws {
        try queue.write { db in
            guard var line = try CartLineRecord.fetchOne(db, key: lineId) else { return }
            line.unitPriceVndSnapshot = newPriceVnd
            line.productNameSnapshot = newName
            try line.update(db)
            try touchCart(db, cartId: line.cartId)
        }
    }

    public func clearCart(cartId: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM cart_line WHERE cartId = ?", arguments: [cartId])
            try db.execute(sql: """
                UPDATE cart SET checkoutAttemptId = NULL, reservedOrderCode = NULL,
                    reservedCounterCode = NULL, reservedDailySequence = NULL, reservedBusinessDate = NULL,
                    updatedAtUtc = ? WHERE id = ?
                """, arguments: [TimeUtil.nowMs(), cartId])
        }
    }

    private func touchCart(_ db: Database, cartId: String) throws {
        // Giỏ đổi nội dung thì attempt và mã đơn giữ trước không còn dùng lại được.
        // Số thứ tự đã cấp vẫn nằm trong order_sequence nên không bị tái sử dụng.
        try db.execute(sql: """
            UPDATE cart SET updatedAtUtc = ?, checkoutAttemptId = NULL, reservedOrderCode = NULL,
                reservedCounterCode = NULL, reservedDailySequence = NULL, reservedBusinessDate = NULL
            WHERE id = ?
            """, arguments: [TimeUtil.nowMs(), cartId])
    }

    /// checkoutAttemptId ổn định cho một lần chốt; sinh mới nếu giỏ đã đổi.
    public func checkoutAttemptId(cartId: String) throws -> String {
        try queue.write { db in
            guard var cart = try CartRecord.fetchOne(db, key: cartId) else { throw DomainError.emptyCart }
            if let existing = cart.checkoutAttemptId { return existing }
            let attempt = UUID().uuidString
            cart.checkoutAttemptId = attempt
            try cart.update(db)
            return attempt
        }
    }

    private func allocateOrderReservation(_ db: Database, shop: Shop, deviceId: String,
                                          counterCode: String, businessDate: String) throws -> OrderReservation {
        let counter = OrderCode.normalizedCounterCode(counterCode)
        let current = try Int64.fetchOne(db, sql: """
            SELECT lastSequence FROM order_sequence WHERE shopId = ? AND deviceId = ? AND businessDate = ?
            """, arguments: [shop.id, deviceId, businessDate]) ?? 0
        let next = current + 1
        try db.execute(sql: """
            INSERT INTO order_sequence (shopId, deviceId, businessDate, lastSequence) VALUES (?, ?, ?, ?)
            ON CONFLICT(shopId, deviceId, businessDate) DO UPDATE SET lastSequence = excluded.lastSequence
            """, arguments: [shop.id, deviceId, businessDate, next])
        return OrderReservation(
            orderCode: OrderCode.make(businessDate: businessDate, counterCode: counter, dailySequence: next),
            counterCode: counter, dailySequence: next, businessDate: businessDate
        )
    }

    /// Giữ mã đơn trước khi khách quét VietQR. Mã gắn với giỏ hiện tại; giỏ đổi thì giữ mã mới.
    public func reserveOrderCode(shop: Shop, deviceId: String, cartId: String, counterCode: String) throws -> OrderReservation {
        try queue.write { db in
            guard var cart = try CartRecord.fetchOne(db, key: cartId) else { throw DomainError.emptyCart }
            let lineCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM cart_line WHERE cartId = ?", arguments: [cartId]) ?? 0
            guard lineCount > 0 else { throw DomainError.emptyCart }
            let businessDate = TimeUtil.businessDate(timezoneId: shop.timezone)
            if let existing = cart.domain.reservation,
               existing.businessDate == businessDate,
               existing.counterCode == OrderCode.normalizedCounterCode(counterCode) {
                return existing
            }
            if cart.checkoutAttemptId == nil { cart.checkoutAttemptId = UUID().uuidString }
            let reservation = try allocateOrderReservation(db, shop: shop, deviceId: deviceId,
                                                           counterCode: counterCode, businessDate: businessDate)
            cart.reservedOrderCode = reservation.orderCode
            cart.reservedCounterCode = reservation.counterCode
            cart.reservedDailySequence = reservation.dailySequence
            cart.reservedBusinessDate = reservation.businessDate
            cart.updatedAtUtc = TimeUtil.nowMs()
            try cart.update(db)
            return reservation
        }
    }

    // MARK: - Thanh toán / lưu đơn

    /// Lưu đơn trong một transaction: order + lines + outbox (nếu staff đã ghép) + giải phóng giỏ.
    /// Cùng checkoutAttemptId gọi lại trả về đơn cũ, không tạo đơn mới (chống bấm đúp/replay).
    @discardableResult
    public func checkout(shop: Shop, deviceId: String, cartId: String, discountVnd: Int64,
                         method: PaymentMethod, cashReceivedVnd: Int64?, sellerConfirmed: Bool,
                         enqueueOutbox: Bool, counterCode: String = "Q01",
                         customerName: String? = nil, customerPhone: String? = nil, customerNote: String? = nil,
                         paymentAccount: PaymentAccountConfig? = nil) throws -> OrderDetail {
        let attemptId = try checkoutAttemptId(cartId: cartId)
        return try queue.write { db in
            if let existing = try OrderRecord.fetchOne(db, sql: "SELECT * FROM orders WHERE checkoutAttemptId = ?",
                                                       arguments: [attemptId]) {
                return try orderDetail(db, orderId: existing.id)
            }
            let lines = try CartLineRecord.fetchAll(db, sql: "SELECT * FROM cart_line WHERE cartId = ? ORDER BY addedAtUtc",
                                                    arguments: [cartId]).map(\.domain)
            let totals = try CheckoutCalculator.totals(lines: lines, discountVnd: discountVnd, method: method,
                                                       cashReceivedVnd: cashReceivedVnd, sellerConfirmed: sellerConfirmed)
            let now = TimeUtil.nowMs()
            let businessDate = TimeUtil.businessDate(for: TimeUtil.date(fromMs: now), timezoneId: shop.timezone)
            guard let cart = try CartRecord.fetchOne(db, key: cartId) else { throw DomainError.emptyCart }
            let reservation: OrderReservation
            if let reserved = cart.domain.reservation,
               reserved.businessDate == businessDate,
               reserved.counterCode == OrderCode.normalizedCounterCode(counterCode) {
                reservation = reserved
            } else {
                reservation = try allocateOrderReservation(db, shop: shop, deviceId: deviceId,
                                                           counterCode: counterCode, businessDate: businessDate)
            }

            var vietQrPayload: String?
            var paymentBankName: String?
            var paymentAccountName: String?
            var paymentAccountLast4: String?
            if method == .vietqr {
                guard let paymentAccount, paymentAccount.enabled else { throw DomainError.paymentAccountMissing }
                vietQrPayload = try VietQR.payload(config: paymentAccount, amountVnd: totals.totalVnd,
                                                   content: reservation.orderCode)
                let normalized = paymentAccount.normalized
                paymentBankName = normalized.bankName
                paymentAccountName = normalized.accountName
                paymentAccountLast4 = normalized.accountLast4
            } else if method == .transfer, let paymentAccount, paymentAccount.enabled {
                let normalized = paymentAccount.normalized
                paymentBankName = normalized.bankName
                paymentAccountName = normalized.accountName
                paymentAccountLast4 = normalized.accountLast4
            }

            let order = Order(shopId: shop.id, deviceId: deviceId, receiptNumber: reservation.dailySequence,
                              orderCode: reservation.orderCode, counterCode: reservation.counterCode,
                              dailySequence: reservation.dailySequence,
                              subtotalVnd: totals.subtotalVnd, discountVnd: totals.discountVnd, totalVnd: totals.totalVnd,
                              paymentMethod: method,
                              cashReceivedVnd: method == .cash ? cashReceivedVnd : nil,
                              changeVnd: totals.changeVnd,
                              customerName: CustomerInfoValidator.normalizedName(customerName),
                              customerPhone: try CustomerInfoValidator.normalizedPhone(customerPhone),
                              customerNote: CustomerInfoValidator.normalizedNote(customerNote),
                              paymentReference: method.isBankTransfer ? reservation.orderCode : nil,
                              vietQrPayload: vietQrPayload,
                              paymentBankName: paymentBankName,
                              paymentAccountName: paymentAccountName,
                              paymentAccountLast4: paymentAccountLast4,
                              checkoutAttemptId: attemptId, createdAtUtc: now,
                              businessDate: businessDate)
            try OrderRecord(order).insert(db)
            var orderLines: [OrderLine] = []
            for line in lines {
                let barcode = try String.fetchOne(db, sql: "SELECT code FROM barcode WHERE productId = ? ORDER BY code LIMIT 1",
                                                  arguments: [line.productId])
                let orderLine = OrderLine(orderId: order.id, productId: line.productId,
                                          productNameSnapshot: line.productNameSnapshot, barcodeSnapshot: barcode,
                                          unitPriceVnd: line.unitPriceVndSnapshot, quantity: line.quantity,
                                          lineTotalVnd: line.lineTotalVnd)
                try OrderLineRecord(orderLine).insert(db)
                orderLines.append(orderLine)
            }
            if enqueueOutbox {
                let eventId = UUID().uuidString
                let payload = OrderEventPayload(eventId: eventId, order: order, lines: orderLines)
                let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
                try OutboxRecord(OutboxEvent(id: eventId, shopId: shop.id, deviceId: deviceId,
                                             type: LANMessageType.orderEvent.rawValue, payloadJson: json)).insert(db)
            }
            try db.execute(sql: "DELETE FROM cart_line WHERE cartId = ?", arguments: [cartId])
            // Giữ checkoutAttemptId cho tới khi giỏ thay đổi (touchCart xóa attempt):
            // bấm đúp/replay cùng attempt trả về đơn cũ thay vì tạo đơn mới.
            try db.execute(sql: """
                UPDATE cart SET updatedAtUtc = ?, reservedOrderCode = NULL, reservedCounterCode = NULL,
                    reservedDailySequence = NULL, reservedBusinessDate = NULL WHERE id = ?
                """, arguments: [now, cartId])
            try refreshWidgetSnapshot(db, shop: shop)
            return OrderDetail(order: order, lines: orderLines)
        }
    }

    // MARK: - Đơn hàng, hủy, doanh thu

    public func orderDetail(orderId: String) throws -> OrderDetail {
        try queue.read { try orderDetail($0, orderId: orderId) }
    }

    private func orderDetail(_ db: Database, orderId: String) throws -> OrderDetail {
        guard let order = try OrderRecord.fetchOne(db, key: orderId) else { throw DomainError.orderNotFound }
        let lines = try OrderLineRecord.fetchAll(db, sql: "SELECT * FROM order_line WHERE orderId = ? ORDER BY id",
                                                 arguments: [orderId]).map(\.domain)
        let cancellation = try CancellationRecord.fetchOne(db, sql: "SELECT * FROM cancellation WHERE orderId = ?",
                                                           arguments: [orderId])?.domain
        return OrderDetail(order: order.domain, lines: lines, cancellation: cancellation)
    }

    /// Lịch sử phân trang theo createdAtUtc giảm dần. Staff chỉ xem đơn của thiết bị mình (deviceId != nil).
    public func orderHistory(shopId: String, deviceId: String?, limit: Int, offset: Int) throws -> [Order] {
        try queue.read { db in
            if let deviceId {
                return try OrderRecord.fetchAll(db, sql: """
                    SELECT * FROM orders WHERE shopId = ? AND deviceId = ?
                    ORDER BY createdAtUtc DESC LIMIT ? OFFSET ?
                    """, arguments: [shopId, deviceId, limit, offset]).map(\.domain)
            }
            return try OrderRecord.fetchAll(db, sql: """
                SELECT * FROM orders WHERE shopId = ? ORDER BY createdAtUtc DESC LIMIT ? OFFSET ?
                """, arguments: [shopId, limit, offset]).map(\.domain)
        }
    }

    /// Đơn kèm dòng hàng cho xuất báo cáo, theo khoảng ngày kinh doanh (businessDate, so sánh chuỗi YYYY-MM-DD).
    /// Nhân viên chỉ xuất đơn của thiết bị mình (deviceId != nil), giống phạm vi lịch sử.
    public func ordersForExport(shopId: String, deviceId: String?,
                                fromBusinessDate: String, toBusinessDate: String) throws -> [OrderDetail] {
        try queue.read { db in
            let orders: [Order]
            if let deviceId {
                orders = try OrderRecord.fetchAll(db, sql: """
                    SELECT * FROM orders WHERE shopId = ? AND deviceId = ?
                    AND businessDate >= ? AND businessDate <= ?
                    ORDER BY createdAtUtc ASC
                    """, arguments: [shopId, deviceId, fromBusinessDate, toBusinessDate]).map(\.domain)
            } else {
                orders = try OrderRecord.fetchAll(db, sql: """
                    SELECT * FROM orders WHERE shopId = ?
                    AND businessDate >= ? AND businessDate <= ?
                    ORDER BY createdAtUtc ASC
                    """, arguments: [shopId, fromBusinessDate, toBusinessDate]).map(\.domain)
            }
            return try orders.map { try orderDetail(db, orderId: $0.id) }
        }
    }

    /// Đơn kèm dòng cho dashboard doanh thu: một truy vấn đơn + một truy vấn dòng
    /// (tránh N+1 của ordersForExport khi kỳ Năm quét hai năm dữ liệu).
    /// Chỉ chủ quầy dùng (không lọc theo thiết bị).
    public func ordersForAnalytics(shopId: String, fromBusinessDate: String, toBusinessDate: String) throws -> [OrderDetail] {
        try queue.read { db in
            let orders = try OrderRecord.fetchAll(db, sql: """
                SELECT * FROM orders WHERE shopId = ?
                AND businessDate >= ? AND businessDate <= ?
                ORDER BY createdAtUtc ASC
                """, arguments: [shopId, fromBusinessDate, toBusinessDate]).map(\.domain)
            guard !orders.isEmpty else { return [] }
            let lines = try OrderLineRecord.fetchAll(db, sql: """
                SELECT l.* FROM order_line l JOIN orders o ON o.id = l.orderId
                WHERE o.shopId = ? AND o.businessDate >= ? AND o.businessDate <= ?
                ORDER BY l.id
                """, arguments: [shopId, fromBusinessDate, toBusinessDate]).map(\.domain)
            let linesByOrder = Dictionary(grouping: lines, by: \.orderId)
            return orders.map { OrderDetail(order: $0, lines: linesByOrder[$0.id] ?? []) }
        }
    }

    public func pendingOutboxOrderIds(shopId: String) throws -> Set<String> {
        try queue.read { db in
            let rows = try OutboxRecord.fetchAll(db, sql: "SELECT * FROM outbox WHERE shopId = ? AND ackedAtUtc IS NULL",
                                                 arguments: [shopId])
            var ids = Set<String>()
            for row in rows {
                if let data = row.payloadJson.data(using: .utf8),
                   let payload = try? JSONDecoder().decode(OrderEventPayload.self, from: data) {
                    ids.insert(payload.order.id)
                }
            }
            return ids
        }
    }

    /// Hủy đơn kèm lý do. Chỉ owner được hủy đơn đã lưu (domain-v1 mục 6).
    public func cancelOrder(orderId: String, reason: String, actorDeviceId: String, actorRole: Role) throws {
        guard actorRole == .owner else { throw DomainError.permissionDenied }
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DomainError.invalidName }
        try queue.write { db in
            guard var order = try OrderRecord.fetchOne(db, key: orderId) else { throw DomainError.orderNotFound }
            guard order.status != OrderStatus.cancelled.rawValue else { throw DomainError.orderAlreadyCancelled }
            order.status = OrderStatus.cancelled.rawValue
            try order.update(db)
            let cancellation = Cancellation(orderId: orderId, reason: trimmed,
                                            actorDeviceId: actorDeviceId, actorRole: actorRole)
            try CancellationRecord(cancellation).insert(db)
            if let shop = try ShopRecord.fetchOne(db, key: order.shopId)?.domain {
                try refreshWidgetSnapshot(db, shop: shop)
            }
        }
    }

    public struct DayRevenue: Equatable, Sendable {
        public var revenueVnd: Int64
        public var orderCount: Int64
        public var cancelledCount: Int64
    }

    public func dayRevenue(shopId: String, businessDate: String) throws -> DayRevenue {
        try queue.read { db in
            let revenue = try Int64.fetchOne(db, sql: """
                SELECT COALESCE(SUM(totalVnd), 0) FROM orders
                WHERE shopId = ? AND businessDate = ? AND status = 'paid'
                """, arguments: [shopId, businessDate]) ?? 0
            let count = try Int64.fetchOne(db, sql: """
                SELECT COUNT(*) FROM orders WHERE shopId = ? AND businessDate = ? AND status = 'paid'
                """, arguments: [shopId, businessDate]) ?? 0
            let cancelled = try Int64.fetchOne(db, sql: """
                SELECT COUNT(*) FROM orders WHERE shopId = ? AND businessDate = ? AND status = 'cancelled'
                """, arguments: [shopId, businessDate]) ?? 0
            return DayRevenue(revenueVnd: revenue, orderCount: count, cancelledCount: cancelled)
        }
    }

    /// Doanh thu theo quầy (Pro): gom theo deviceId.
    public func revenueByDevice(shopId: String, businessDate: String) throws -> [(deviceId: String, revenueVnd: Int64, orderCount: Int64)] {
        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT deviceId, COALESCE(SUM(totalVnd), 0) AS revenue, COUNT(*) AS cnt FROM orders
                WHERE shopId = ? AND businessDate = ? AND status = 'paid'
                GROUP BY deviceId ORDER BY revenue DESC
                """, arguments: [shopId, businessDate])
            return rows.map { row in
                let deviceId: String = row["deviceId"]
                let revenue: Int64 = row["revenue"]
                let count: Int64 = row["cnt"]
                return (deviceId: deviceId, revenueVnd: revenue, orderCount: count)
            }
        }
    }

    // MARK: - Widget snapshot

    public func refreshWidgetSnapshot(shop: Shop) throws {
        try queue.write { try refreshWidgetSnapshot($0, shop: shop) }
    }

    private func refreshWidgetSnapshot(_ db: Database, shop: Shop) throws {
        let today = TimeUtil.businessDate(timezoneId: shop.timezone)
        let revenue = try Int64.fetchOne(db, sql: """
            SELECT COALESCE(SUM(totalVnd), 0) FROM orders WHERE shopId = ? AND businessDate = ? AND status = 'paid'
            """, arguments: [shop.id, today]) ?? 0
        let count = try Int64.fetchOne(db, sql: """
            SELECT COUNT(*) FROM orders WHERE shopId = ? AND businessDate = ? AND status = 'paid'
            """, arguments: [shop.id, today]) ?? 0

        // Chuỗi 7 ngày (cũ → mới) cho biểu đồ widget, theo múi giờ của shop.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: shop.timezone) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        var dailyRevenues: [Int64] = []
        var dailyOrderCounts: [Int64] = []
        for offset in stride(from: 6, through: 0, by: -1) {
            let date = calendar.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
            let day = TimeUtil.businessDate(for: date, timezoneId: shop.timezone)
            dailyRevenues.append(try Int64.fetchOne(db, sql: """
                SELECT COALESCE(SUM(totalVnd), 0) FROM orders WHERE shopId = ? AND businessDate = ? AND status = 'paid'
                """, arguments: [shop.id, day]) ?? 0)
            dailyOrderCounts.append(try Int64.fetchOne(db, sql: """
                SELECT COUNT(*) FROM orders WHERE shopId = ? AND businessDate = ? AND status = 'paid'
                """, arguments: [shop.id, day]) ?? 0)
        }

        // Sản phẩm bán chạy nhất hôm nay theo số lượng.
        var topProductName: String?
        var topProductQuantity: Int64 = 0
        if let row = try Row.fetchOne(db, sql: """
            SELECT l.productNameSnapshot AS name, SUM(l.quantity) AS qty
            FROM order_line l JOIN orders o ON o.id = l.orderId
            WHERE o.shopId = ? AND o.businessDate = ? AND o.status = 'paid'
            GROUP BY l.productNameSnapshot ORDER BY qty DESC LIMIT 1
            """, arguments: [shop.id, today]) {
            topProductName = row["name"]
            topProductQuantity = row["qty"]
        }

        // Doanh thu hôm qua tới cùng thời điểm hiện tại: so sánh công bằng cho widget
        // (không so nửa ngày hôm nay với trọn ngày hôm qua).
        let yesterdaySameTimeMs = Int64((calendar.date(byAdding: .day, value: -1, to: Date()) ?? Date())
            .timeIntervalSince1970 * 1000)
        let yesterdaySameTimeRevenue = try Int64.fetchOne(db, sql: """
            SELECT COALESCE(SUM(totalVnd), 0) FROM orders
            WHERE shopId = ? AND status = 'paid' AND createdAtUtc >= ? AND createdAtUtc < ?
            """, arguments: [shop.id,
                             Int64(calendar.startOfDay(for: calendar.date(byAdding: .day, value: -1, to: Date()) ?? Date()).timeIntervalSince1970 * 1000),
                             yesterdaySameTimeMs]) ?? 0

        let snapshot = WidgetSnapshot(shopId: shop.id, shopName: shop.name, businessDate: today,
                                      revenueVnd: revenue, orderCount: count,
                                      dailyRevenues: dailyRevenues, dailyOrderCounts: dailyOrderCounts,
                                      topProductName: topProductName, topProductQuantity: topProductQuantity,
                                      yesterdaySameTimeRevenueVnd: yesterdaySameTimeRevenue)
        try WidgetSnapshotRecord(snapshot).save(db)
    }

    public func widgetSnapshot(shopId: String) throws -> WidgetSnapshot? {
        try queue.read { try WidgetSnapshotRecord.fetchOne($0, key: shopId)?.domain }
    }

    // MARK: - Thiết bị / outbox / LAN host

    public func devices(shopId: String) throws -> [DeviceRecord] {
        try queue.read {
            try DeviceRecordRow.fetchAll($0, sql: "SELECT * FROM device WHERE shopId = ? ORDER BY pairedAtUtc",
                                         arguments: [shopId]).map(\.domain)
        }
    }

    public func upsertDevice(_ device: DeviceRecord) throws {
        try queue.write { try DeviceRecordRow(device).save($0) }
    }

    /// Cấp mã quầy ổn định cho thiết bị nhân viên. Q01 dành cho chủ quầy; mã đã cấp không tái sử dụng.
    @discardableResult
    public func assignCounterCode(shopId: String, deviceId: String) throws -> String {
        try queue.write { db in
            if let existing = try DeviceRecordRow.fetchOne(db, key: deviceId), existing.shopId == shopId,
               let code = existing.counterCode, !code.isEmpty {
                return OrderCode.normalizedCounterCode(code)
            }
            var maxNumber = 1 // Q01 là chủ quầy.
            let deviceCodes = try String.fetchAll(db, sql: "SELECT counterCode FROM device WHERE shopId = ? AND counterCode IS NOT NULL",
                                                  arguments: [shopId])
            for code in deviceCodes { maxNumber = max(maxNumber, OrderCode.counterNumber(code)) }
            let orderCodes = try String.fetchAll(db, sql: "SELECT DISTINCT counterCode FROM orders WHERE shopId = ? AND counterCode IS NOT NULL",
                                                 arguments: [shopId])
            for code in orderCodes { maxNumber = max(maxNumber, OrderCode.counterNumber(code)) }
            let assigned = OrderCode.normalizedCounterCode("Q\(maxNumber + 1)")
            try db.execute(sql: "UPDATE device SET counterCode = ? WHERE id = ? AND shopId = ?",
                           arguments: [assigned, deviceId, shopId])
            return assigned
        }
    }

    public func counterCode(shopId: String, deviceId: String) throws -> String? {
        try queue.read { db in
            try DeviceRecordRow.fetchOne(db, key: deviceId)?.counterCode
        }
    }

    public func revokeDevice(id: String) throws {
        try queue.write { db in
            guard var record = try DeviceRecordRow.fetchOne(db, key: id) else { return }
            record.revokedAtUtc = TimeUtil.nowMs()
            try record.update(db)
        }
    }

    public func device(id: String) throws -> DeviceRecord? {
        try queue.read { try DeviceRecordRow.fetchOne($0, key: id)?.domain }
    }

    public func pendingOutbox(shopId: String) throws -> [OutboxEvent] {
        try queue.read {
            try OutboxRecord.fetchAll($0, sql: "SELECT * FROM outbox WHERE shopId = ? AND ackedAtUtc IS NULL ORDER BY createdAtUtc",
                                      arguments: [shopId]).map(\.domain)
        }
    }

    public func markOutboxAcked(eventId: String) throws {
        try queue.write { db in
            try db.execute(sql: "UPDATE outbox SET ackedAtUtc = ? WHERE id = ?",
                           arguments: [TimeUtil.nowMs(), eventId])
        }
    }

    public func markOutboxAttempt(eventId: String) throws {
        try queue.write { db in
            try db.execute(sql: "UPDATE outbox SET attemptCount = attemptCount + 1, lastAttemptAtUtc = ? WHERE id = ?",
                           arguments: [TimeUtil.nowMs(), eventId])
        }
    }

    public func pendingOutboxCount(shopId: String) throws -> Int {
        try queue.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM outbox WHERE shopId = ? AND ackedAtUtc IS NULL",
                             arguments: [shopId]) ?? 0
        }
    }

    /// Host nhận order_event: dedupe bằng eventId và orderId, chỉ ACK sau commit (lan-v1 mục 5).
    /// Trả về AckPayload cho cả lần gửi trùng (không tạo đơn mới).
    @discardableResult
    public func ingestOrderEvent(_ payload: OrderEventPayload) throws -> AckPayload {
        try queue.write { db in
            if let processed = try ProcessedEventRecord.fetchOne(db, key: payload.eventId) {
                return AckPayload(eventId: payload.eventId, orderId: processed.orderId ?? payload.order.id)
            }
            if try OrderRecord.fetchOne(db, key: payload.order.id) == nil {
                var orderToStore = payload.order
                // Phòng thủ cuối: nếu mã đơn trùng với một đơn khác (thiết bị sao chép/khôi phục sai),
                // máy chủ giữ nguyên đơn và gắn hậu tố đối soát thay vì làm mất đơn.
                let conflicting = try OrderRecord.fetchOne(db, sql: """
                    SELECT * FROM orders WHERE shopId = ? AND orderCode = ? AND id != ?
                    """, arguments: [orderToStore.shopId, orderToStore.displayOrderCode, orderToStore.id])
                if conflicting != nil {
                    let suffix = String(orderToStore.id.replacingOccurrences(of: "-", with: "").prefix(4)).uppercased()
                    orderToStore.orderCode = orderToStore.displayOrderCode + "-R" + suffix
                }
                try OrderRecord(orderToStore).insert(db)
                try db.execute(sql: """
                    INSERT INTO order_sequence (shopId, deviceId, businessDate, lastSequence) VALUES (?, ?, ?, ?)
                    ON CONFLICT(shopId, deviceId, businessDate)
                    DO UPDATE SET lastSequence = MAX(lastSequence, excluded.lastSequence)
                    """, arguments: [orderToStore.shopId, orderToStore.deviceId, orderToStore.businessDate, orderToStore.dailySequence])
                for line in payload.lines {
                    try OrderLineRecord(line).insert(db)
                }
                if let cancellation = payload.cancellation {
                    try CancellationRecord(cancellation).insert(db)
                    try db.execute(sql: "UPDATE orders SET status = 'cancelled' WHERE id = ?",
                                   arguments: [payload.order.id])
                }
            }
            try ProcessedEventRecord(ProcessedEvent(eventId: payload.eventId, orderId: payload.order.id)).insert(db)
            if let shop = try ShopRecord.fetchOne(db, key: payload.order.shopId)?.domain {
                try refreshWidgetSnapshot(db, shop: shop)
            }
            return AckPayload(eventId: payload.eventId, orderId: payload.order.id)
        }
    }

    // MARK: - Đồng bộ danh mục

    public func catalogSnapshot(shopId: String, staffDeviceId: String? = nil) throws -> CatalogSnapshotPayload {
        let assignedCounterCode: String?
        if let staffDeviceId {
            assignedCounterCode = try assignCounterCode(shopId: shopId, deviceId: staffDeviceId)
        } else {
            assignedCounterCode = nil
        }
        return try queue.read { db in
            guard let shop = try ShopRecord.fetchOne(db, key: shopId) else { throw DomainError.shopNotFound }
            let products = try ProductRecord.fetchAll(db, sql: "SELECT * FROM product WHERE shopId = ?",
                                                      arguments: [shopId])
            var dtos: [CatalogProductDTO] = []
            for product in products {
                let codes = try String.fetchAll(db, sql: "SELECT code FROM barcode WHERE productId = ? ORDER BY code",
                                                arguments: [product.id])
                dtos.append(CatalogProductDTO(id: product.id, name: product.name, priceVnd: product.priceVnd,
                                              productDescription: product.productDescription,
                                              barcodes: codes, isHidden: product.isHidden, revision: product.revision))
            }
            // Đồng bộ LAN chỉ gửi tài khoản đang dùng; nhân viên không nhận danh sách dự phòng của chủ quầy.
            let paymentAccount = try PaymentAccountRecord.fetchOne(db, sql: """
                SELECT * FROM payment_account WHERE shopId = ? ORDER BY isActive DESC, updatedAtUtc DESC LIMIT 1
                """, arguments: [shopId])?.domain
            return CatalogSnapshotPayload(revision: shop.catalogRevision, products: dtos,
                                          shopProfile: ShopProfileDTO(shop: shop.domain),
                                          counterCode: assignedCounterCode,
                                          paymentAccount: paymentAccount,
                                          includesPaymentAccount: true)
        }
    }

    /// Staff áp snapshot trong transaction và cập nhật revision chỉ khi thành công toàn bộ.
    public func applyCatalogSnapshot(shopId: String, snapshot: CatalogSnapshotPayload) throws {
        try queue.write { db in
            guard var shop = try ShopRecord.fetchOne(db, key: shopId) else { throw DomainError.shopNotFound }
            try db.execute(sql: "DELETE FROM barcode WHERE shopId = ?", arguments: [shopId])
            try db.execute(sql: "DELETE FROM product WHERE shopId = ?", arguments: [shopId])
            for dto in snapshot.products {
                let product = Product(id: dto.id, shopId: shopId, name: dto.name, priceVnd: dto.priceVnd,
                                      productDescription: dto.productDescription,
                                      isHidden: dto.isHidden, revision: dto.revision)
                try ProductRecord(product).insert(db)
                for code in dto.barcodes {
                    try BarcodeRecord(Barcode(shopId: shopId, productId: dto.id, code: code)).insert(db)
                }
            }
            if let profile = snapshot.shopProfile {
                shop.name = profile.name
                shop.timezone = profile.timezone
                shop.address = profile.address
                shop.phone = profile.phone
            }
            shop.catalogRevision = snapshot.revision
            shop.updatedAtUtc = TimeUtil.nowMs()
            try shop.update(db)
            try applyPaymentAccount(db, shopId: shopId, config: snapshot.paymentAccount,
                                    included: snapshot.includesPaymentAccount ?? false)
        }
    }

    public func applyShopSyncInfo(shopId: String, profile: ShopProfileDTO?, paymentAccount: PaymentAccountConfig?,
                                  includesPaymentAccount: Bool) throws {
        try queue.write { db in
            if let profile, var shop = try ShopRecord.fetchOne(db, key: shopId) {
                shop.name = profile.name
                shop.timezone = profile.timezone
                shop.address = profile.address
                shop.phone = profile.phone
                shop.updatedAtUtc = TimeUtil.nowMs()
                try shop.update(db)
            }
            try applyPaymentAccount(db, shopId: shopId, config: paymentAccount, included: includesPaymentAccount)
        }
    }

    public func applyCatalogDelta(shopId: String, delta: CatalogDeltaPayload) throws {
        try queue.write { db in
            guard var shop = try ShopRecord.fetchOne(db, key: shopId) else { throw DomainError.shopNotFound }
            guard delta.fromRevision == shop.catalogRevision else {
                throw DomainError.backupInvalid(reason: "Thiếu mốc danh mục, cần snapshot đầy đủ.")
            }
            for change in delta.changes {
                if change.deleted {
                    try db.execute(sql: "DELETE FROM barcode WHERE productId = ?", arguments: [change.productId])
                    try db.execute(sql: "DELETE FROM product WHERE id = ?", arguments: [change.productId])
                } else if let dto = change.product {
                    let product = Product(id: dto.id, shopId: shopId, name: dto.name, priceVnd: dto.priceVnd,
                                          productDescription: dto.productDescription,
                                          isHidden: dto.isHidden, revision: dto.revision)
                    try ProductRecord(product).save(db)
                    try db.execute(sql: "DELETE FROM barcode WHERE productId = ?", arguments: [dto.id])
                    for code in dto.barcodes {
                        try BarcodeRecord(Barcode(shopId: shopId, productId: dto.id, code: code)).insert(db)
                    }
                }
            }
            shop.catalogRevision = delta.toRevision
            shop.updatedAtUtc = TimeUtil.nowMs()
            try shop.update(db)
        }
    }

    // MARK: - Entitlement (Pro)

    public func entitlement() throws -> Entitlement? {
        try queue.read { try EntitlementRecord.fetchOne($0, key: "entitlement")?.domain }
    }

    public func saveEntitlement(_ entitlement: Entitlement) throws {
        try queue.write { try EntitlementRecord(entitlement).save($0) }
    }

    // MARK: - Máy in

    public func printerProfiles(shopId: String) throws -> [PrinterProfile] {
        try queue.read {
            try PrinterProfileRecord.fetchAll($0, sql: "SELECT * FROM printer_profile WHERE shopId = ? ORDER BY displayName",
                                              arguments: [shopId]).map(\.domain)
        }
    }

    public func savePrinterProfile(_ profile: PrinterProfile) throws {
        try queue.write { try PrinterProfileRecord(profile).save($0) }
    }

    public func deletePrinterProfile(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM printer_profile WHERE id = ?", arguments: [id])
        }
    }

    public func createPrintJob(orderId: String, printerProfileId: String?) throws -> PrintJob {
        let job = PrintJob(orderId: orderId, printerProfileId: printerProfileId)
        try queue.write { try PrintJobRecord(job).insert($0) }
        return job
    }

    public func updatePrintJob(id: String, status: PrintJobStatus, errorCode: String? = nil) throws {
        try queue.write { db in
            guard var job = try PrintJobRecord.fetchOne(db, key: id) else { return }
            job.status = status.rawValue
            job.errorCode = errorCode
            job.updatedAtUtc = TimeUtil.nowMs()
            try job.update(db)
        }
    }

    public func latestPrintJob(orderId: String) throws -> PrintJob? {
        try queue.read {
            try PrintJobRecord.fetchOne($0, sql: "SELECT * FROM print_job WHERE orderId = ? ORDER BY createdAtUtc DESC LIMIT 1",
                                        arguments: [orderId])?.domain
        }
    }

    // MARK: - Backup / Restore (domain-v1 mục 8)

    public func exportBackup() throws -> BackupFile {
        try queue.read { db in
            BackupFile(
                shops: try ShopRecord.fetchAll(db).map(\.domain),
                products: try ProductRecord.fetchAll(db).map(\.domain),
                barcodes: try BarcodeRecord.fetchAll(db).map(\.domain),
                orders: try OrderRecord.fetchAll(db).map(\.domain),
                orderLines: try OrderLineRecord.fetchAll(db).map(\.domain),
                cancellations: try CancellationRecord.fetchAll(db).map(\.domain),
                printerProfiles: try PrinterProfileRecord.fetchAll(db).map(\.domain),
                paymentAccounts: try PaymentAccountRecord.fetchAll(db).map(\.domain)
            )
        }
    }

    /// Restore trong transaction. Người gọi phải tạo bản an toàn trước (AppStore sao lưu file DB).
    /// Entitlement giữ nguyên; device/outbox bị xóa vì shop bị thay thế (ghép lại quầy sau restore).
    public func restoreBackup(_ file: BackupFile) throws {
        try file.validate()
        try queue.write { db in
            for table in ["cancellation", "order_line", "orders", "cart_line", "cart", "barcode",
                          "product", "printer_profile", "print_job", "outbox", "processed_event",
                          "device", "widget_snapshot", "payment_account", "order_sequence", "shop"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
            for shop in file.shops { try ShopRecord(shop).insert(db) }
            for product in file.products { try ProductRecord(product).insert(db) }
            for barcode in file.barcodes { try BarcodeRecord(barcode).insert(db) }
            for order in file.orders {
                try OrderRecord(order).insert(db)
                try db.execute(sql: """
                    INSERT INTO order_sequence (shopId, deviceId, businessDate, lastSequence) VALUES (?, ?, ?, ?)
                    ON CONFLICT(shopId, deviceId, businessDate)
                    DO UPDATE SET lastSequence = MAX(lastSequence, excluded.lastSequence)
                    """, arguments: [order.shopId, order.deviceId, order.businessDate, order.dailySequence])
            }
            for line in file.orderLines { try OrderLineRecord(line).insert(db) }
            for cancellation in file.cancellations { try CancellationRecord(cancellation).insert(db) }
            for profile in file.printerProfiles { try PrinterProfileRecord(profile).insert(db) }
            for account in file.paymentAccounts { try PaymentAccountRecord(account.normalized).insert(db) }
            // Sau restore mỗi shop phải có đúng một tài khoản đang dùng (backup cũ/mới đều thỏa sau bước này).
            for shop in file.shops {
                let accounts = try PaymentAccountRecord.fetchAll(db, sql: """
                    SELECT * FROM payment_account WHERE shopId = ? ORDER BY isActive DESC, updatedAtUtc DESC
                    """, arguments: [shop.id])
                for (index, var account) in accounts.enumerated() where account.isActive != (index == 0) {
                    account.isActive = index == 0
                    try account.update(db)
                }
            }
            for shop in file.shops { try refreshWidgetSnapshot(db, shop: shop) }
        }
    }
}
