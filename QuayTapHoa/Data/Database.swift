import Foundation
import GRDB

/// SQLite qua GRDB, migration tuần tự (handoff mục 1, domain-v1 mục 2).
public struct AppDatabase {
    public let dbQueue: DatabaseQueue

    public init(path: String) throws {
        var config = Configuration()
        config.foreignKeysEnabled = true
        self.dbQueue = try DatabaseQueue(path: path, configuration: config)
        try Self.migrator.migrate(dbQueue)
    }

    /// DB trong bộ nhớ cho test.
    public init(inMemory: Bool) throws {
        var config = Configuration()
        config.foreignKeysEnabled = true
        self.dbQueue = try DatabaseQueue(configuration: config)
        try Self.migrator.migrate(dbQueue)
    }

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "shop") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("timezone", .text).notNull()
                t.column("createdAtUtc", .integer).notNull()
                t.column("updatedAtUtc", .integer).notNull()
                t.column("catalogRevision", .integer).notNull().defaults(to: 0)
            }
            try db.create(table: "product") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("name", .text).notNull()
                t.column("priceVnd", .integer).notNull()
                t.column("isHidden", .boolean).notNull().defaults(to: false)
                t.column("createdAtUtc", .integer).notNull()
                t.column("updatedAtUtc", .integer).notNull()
                t.column("revision", .integer).notNull().defaults(to: 0)
            }
            try db.create(table: "barcode") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("productId", .text).notNull().references("product", onDelete: .cascade)
                t.column("code", .text).notNull()
            }
            try db.create(index: "barcode_shop_code", on: "barcode", columns: ["shopId", "code"], unique: true)
            try db.create(table: "cart") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("deviceId", .text).notNull()
                t.column("updatedAtUtc", .integer).notNull()
                t.column("checkoutAttemptId", .text)
            }
            try db.create(table: "cart_line") { t in
                t.column("id", .text).primaryKey()
                t.column("cartId", .text).notNull().references("cart", onDelete: .cascade)
                t.column("productId", .text).notNull()
                t.column("productNameSnapshot", .text).notNull()
                t.column("unitPriceVndSnapshot", .integer).notNull()
                t.column("quantity", .integer).notNull()
                t.column("addedAtUtc", .integer).notNull()
            }
            try db.create(table: "orders") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("deviceId", .text).notNull()
                t.column("receiptNumber", .integer).notNull()
                t.column("status", .text).notNull()
                t.column("subtotalVnd", .integer).notNull()
                t.column("discountVnd", .integer).notNull()
                t.column("totalVnd", .integer).notNull()
                t.column("paymentMethod", .text).notNull()
                t.column("cashReceivedVnd", .integer)
                t.column("changeVnd", .integer)
                t.column("checkoutAttemptId", .text).notNull().unique()
                t.column("createdAtUtc", .integer).notNull()
                t.column("businessDate", .text).notNull()
            }
            try db.create(index: "orders_shop_date_status", on: "orders",
                          columns: ["shopId", "businessDate", "status"])
            try db.create(table: "order_line") { t in
                t.column("id", .text).primaryKey()
                t.column("orderId", .text).notNull().references("orders", onDelete: .cascade)
                t.column("productId", .text)
                t.column("productNameSnapshot", .text).notNull()
                t.column("barcodeSnapshot", .text)
                t.column("unitPriceVnd", .integer).notNull()
                t.column("quantity", .integer).notNull()
                t.column("lineTotalVnd", .integer).notNull()
            }
            try db.create(table: "cancellation") { t in
                t.column("id", .text).primaryKey()
                t.column("orderId", .text).notNull().unique().references("orders", onDelete: .cascade)
                t.column("reason", .text).notNull()
                t.column("actorDeviceId", .text).notNull()
                t.column("actorRole", .text).notNull()
                t.column("createdAtUtc", .integer).notNull()
            }
            try db.create(table: "device") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("displayName", .text).notNull()
                t.column("role", .text).notNull()
                t.column("publicKeyFingerprint", .text).notNull()
                t.column("pairedAtUtc", .integer).notNull()
                t.column("revokedAtUtc", .integer)
                t.column("lastSeenAtUtc", .integer).notNull()
            }
            try db.create(table: "outbox") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull()
                t.column("deviceId", .text).notNull()
                t.column("type", .text).notNull()
                t.column("payloadJson", .text).notNull()
                t.column("createdAtUtc", .integer).notNull()
                t.column("attemptCount", .integer).notNull().defaults(to: 0)
                t.column("lastAttemptAtUtc", .integer)
                t.column("ackedAtUtc", .integer)
            }
            try db.create(table: "processed_event") { t in
                t.column("eventId", .text).primaryKey()
                t.column("orderId", .text)
                t.column("processedAtUtc", .integer).notNull()
            }
            try db.create(table: "entitlement") { t in
                t.column("id", .text).primaryKey()
                t.column("platform", .text).notNull()
                t.column("productId", .text).notNull()
                t.column("isPro", .boolean).notNull().defaults(to: false)
                t.column("source", .text).notNull()
                t.column("updatedAtUtc", .integer).notNull()
            }
            try db.create(table: "printer_profile") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("displayName", .text).notNull()
                t.column("paperWidthMm", .integer).notNull()
                t.column("transport", .text).notNull()
                t.column("modelName", .text).notNull()
                t.column("encodingFallback", .text).notNull()
                t.column("peripheralIdentifier", .text)
            }
            try db.create(table: "print_job") { t in
                t.column("id", .text).primaryKey()
                t.column("orderId", .text).notNull()
                t.column("printerProfileId", .text)
                t.column("status", .text).notNull()
                t.column("createdAtUtc", .integer).notNull()
                t.column("updatedAtUtc", .integer).notNull()
                t.column("errorCode", .text)
            }
            try db.create(table: "widget_snapshot") { t in
                t.column("shopId", .text).primaryKey()
                t.column("shopName", .text).notNull()
                t.column("businessDate", .text).notNull()
                t.column("revenueVnd", .integer).notNull()
                t.column("orderCount", .integer).notNull()
                t.column("updatedAtUtc", .integer).notNull()
            }
        }
        migrator.registerMigration("v2") { db in
            try db.alter(table: "product") { t in
                t.add(column: "productDescription", .text)
            }
        }
        migrator.registerMigration("v3") { db in
            try db.alter(table: "shop") { t in
                t.add(column: "address", .text)
                t.add(column: "phone", .text)
            }
            try db.alter(table: "cart") { t in
                t.add(column: "reservedOrderCode", .text)
                t.add(column: "reservedCounterCode", .text)
                t.add(column: "reservedDailySequence", .integer)
                t.add(column: "reservedBusinessDate", .text)
            }
            try db.alter(table: "orders") { t in
                t.add(column: "orderCode", .text)
                t.add(column: "counterCode", .text)
                t.add(column: "dailySequence", .integer)
                t.add(column: "customerName", .text)
                t.add(column: "customerPhone", .text)
                t.add(column: "customerNote", .text)
                t.add(column: "paymentReference", .text)
                t.add(column: "vietQrPayload", .text)
                t.add(column: "paymentBankName", .text)
                t.add(column: "paymentAccountName", .text)
                t.add(column: "paymentAccountLast4", .text)
            }
            try db.alter(table: "device") { t in
                t.add(column: "counterCode", .text)
            }
            try db.alter(table: "printer_profile") { t in
                t.add(column: "host", .text)
                t.add(column: "port", .integer).notNull().defaults(to: 9100)
                t.add(column: "isEmulator", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "payment_account") { t in
                t.column("shopId", .text).primaryKey().references("shop", onDelete: .cascade)
                t.column("bankBin", .text).notNull()
                t.column("bankName", .text).notNull()
                t.column("accountNumber", .text).notNull()
                t.column("accountName", .text).notNull()
                t.column("enabled", .boolean).notNull().defaults(to: true)
                t.column("updatedAtUtc", .integer).notNull()
            }
            try db.create(table: "order_sequence") { t in
                t.column("shopId", .text).notNull()
                t.column("deviceId", .text).notNull()
                t.column("businessDate", .text).notNull()
                t.column("lastSequence", .integer).notNull()
                t.primaryKey(["shopId", "deviceId", "businessDate"])
            }

            // Điền mã đơn cho dữ liệu cũ: gán mã quầy theo thứ tự thiết bị xuất hiện trong từng shop,
            // số thứ tự chạy riêng theo shop + thiết bị + ngày để không trùng khi nhiều quầy cùng bán.
            let orderRows = try Row.fetchAll(db, sql: """
                SELECT id, shopId, deviceId, businessDate FROM orders
                ORDER BY shopId, createdAtUtc, id
                """)
            var counterByShopDevice: [String: String] = [:]
            var nextCounterByShop: [String: Int] = [:]
            var sequenceByGroup: [String: Int64] = [:]
            for row in orderRows {
                let orderId: String = row["id"]
                let shopId: String = row["shopId"]
                let deviceId: String = row["deviceId"]
                let businessDate: String = row["businessDate"]
                let deviceKey = shopId + "|" + deviceId
                let counterCode: String
                if let existing = counterByShopDevice[deviceKey] {
                    counterCode = existing
                } else {
                    let next = (nextCounterByShop[shopId] ?? 0) + 1
                    nextCounterByShop[shopId] = next
                    counterCode = OrderCode.normalizedCounterCode("Q\(next)")
                    counterByShopDevice[deviceKey] = counterCode
                    try db.execute(sql: "UPDATE device SET counterCode = ? WHERE id = ? AND shopId = ?",
                                   arguments: [counterCode, deviceId, shopId])
                }
                let groupKey = shopId + "|" + deviceId + "|" + businessDate
                let sequence = (sequenceByGroup[groupKey] ?? 0) + 1
                sequenceByGroup[groupKey] = sequence
                let orderCode = OrderCode.make(businessDate: businessDate, counterCode: counterCode, dailySequence: sequence)
                try db.execute(sql: """
                    UPDATE orders SET orderCode = ?, counterCode = ?, dailySequence = ?, receiptNumber = ?,
                        paymentReference = COALESCE(paymentReference, ?)
                    WHERE id = ?
                    """, arguments: [orderCode, counterCode, sequence, sequence, orderCode, orderId])
            }
            for (groupKey, lastSequence) in sequenceByGroup {
                let parts = groupKey.split(separator: "|", maxSplits: 2).map(String.init)
                guard parts.count == 3 else { continue }
                try db.execute(sql: """
                    INSERT INTO order_sequence (shopId, deviceId, businessDate, lastSequence) VALUES (?, ?, ?, ?)
                    """, arguments: [parts[0], parts[1], parts[2], lastSequence])
            }
            try db.create(index: "orders_shop_order_code", on: "orders",
                          columns: ["shopId", "orderCode"], unique: true)
            try db.create(index: "orders_shop_device_date_seq", on: "orders",
                          columns: ["shopId", "deviceId", "businessDate", "dailySequence"], unique: true)
        }
        migrator.registerMigration("v4") { db in
            // Widget giàu thông tin hơn: chuỗi doanh thu 7 ngày + sản phẩm bán chạy hôm nay.
            try db.alter(table: "widget_snapshot") { t in
                t.add(column: "dailyRevenuesJson", .text)
                t.add(column: "dailyOrderCountsJson", .text)
                t.add(column: "topProductName", .text)
                t.add(column: "topProductQuantity", .integer).notNull().defaults(to: 0)
            }
        }
        migrator.registerMigration("v5") { db in
            // Nhiều tài khoản nhận VietQR cho một shop, đúng một tài khoản đang dùng (isActive).
            // Bảng cũ khóa theo shopId nên phải dựng lại bảng với id riêng; tài khoản cũ thành đang dùng.
            try db.create(table: "payment_account_new") { t in
                t.column("id", .text).primaryKey()
                t.column("shopId", .text).notNull().references("shop", onDelete: .cascade)
                t.column("bankBin", .text).notNull()
                t.column("bankName", .text).notNull()
                t.column("accountNumber", .text).notNull()
                t.column("accountName", .text).notNull()
                t.column("enabled", .boolean).notNull().defaults(to: true)
                t.column("isActive", .boolean).notNull().defaults(to: false)
                t.column("updatedAtUtc", .integer).notNull()
            }
            try db.execute(sql: """
                INSERT INTO payment_account_new (id, shopId, bankBin, bankName, accountNumber, accountName, enabled, isActive, updatedAtUtc)
                SELECT 'pa-' || shopId, shopId, bankBin, bankName, accountNumber, accountName, enabled, 1, updatedAtUtc
                FROM payment_account
                """)
            try db.drop(table: "payment_account")
            try db.rename(table: "payment_account_new", to: "payment_account")
            try db.create(index: "payment_account_shop", on: "payment_account", columns: ["shopId"])
        }
        migrator.registerMigration("v6") { db in
            // Widget so sánh doanh thu hôm nay với cùng thời điểm hôm qua thay vì trọn ngày hôm qua.
            try db.alter(table: "widget_snapshot") { t in
                t.add(column: "yesterdaySameTimeRevenueVnd", .integer).notNull().defaults(to: 0)
            }
        }
        migrator.registerMigration("v7") { db in
            // Vùng in theo dot tách khỏi khổ giấy (K80 có đầu in 576 hoặc 512 dot). 0 = tự theo khổ giấy.
            try db.alter(table: "printer_profile") { t in
                t.add(column: "printableDots", .integer).notNull().defaults(to: 0)
            }
        }
        return migrator
    }
}

// MARK: - GRDB records (ánh xạ 1-1 với bảng, chuyển đổi sang domain model)

struct ShopRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "shop"
    var id: String
    var name: String
    var timezone: String
    var address: String?
    var phone: String?
    var createdAtUtc: Int64
    var updatedAtUtc: Int64
    var catalogRevision: Int64
    init(_ s: Shop) {
        id = s.id; name = s.name; timezone = s.timezone; address = s.address; phone = s.phone
        createdAtUtc = s.createdAtUtc; updatedAtUtc = s.updatedAtUtc; catalogRevision = s.catalogRevision
    }
    var domain: Shop {
        Shop(id: id, name: name, timezone: timezone, address: address, phone: phone,
             createdAtUtc: createdAtUtc, updatedAtUtc: updatedAtUtc, catalogRevision: catalogRevision)
    }
}

struct ProductRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "product"
    var id: String
    var shopId: String
    var name: String
    var priceVnd: Int64
    var productDescription: String?
    var isHidden: Bool
    var createdAtUtc: Int64
    var updatedAtUtc: Int64
    var revision: Int64
    init(_ p: Product) {
        id = p.id; shopId = p.shopId; name = p.name; priceVnd = p.priceVnd; isHidden = p.isHidden
        productDescription = p.productDescription
        createdAtUtc = p.createdAtUtc; updatedAtUtc = p.updatedAtUtc; revision = p.revision
    }
    var domain: Product {
        Product(id: id, shopId: shopId, name: name, priceVnd: priceVnd,
                productDescription: productDescription, isHidden: isHidden,
                createdAtUtc: createdAtUtc, updatedAtUtc: updatedAtUtc, revision: revision)
    }
}

struct BarcodeRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "barcode"
    var id: String
    var shopId: String
    var productId: String
    var code: String
    init(_ b: Barcode) { id = b.id; shopId = b.shopId; productId = b.productId; code = b.code }
    var domain: Barcode { Barcode(id: id, shopId: shopId, productId: productId, code: code) }
}

struct CartRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cart"
    var id: String
    var shopId: String
    var deviceId: String
    var updatedAtUtc: Int64
    var checkoutAttemptId: String?
    var reservedOrderCode: String?
    var reservedCounterCode: String?
    var reservedDailySequence: Int64?
    var reservedBusinessDate: String?
    init(_ c: Cart) {
        id = c.id; shopId = c.shopId; deviceId = c.deviceId
        updatedAtUtc = c.updatedAtUtc; checkoutAttemptId = c.checkoutAttemptId
        reservedOrderCode = c.reservedOrderCode; reservedCounterCode = c.reservedCounterCode
        reservedDailySequence = c.reservedDailySequence; reservedBusinessDate = c.reservedBusinessDate
    }
    var domain: Cart {
        Cart(id: id, shopId: shopId, deviceId: deviceId, updatedAtUtc: updatedAtUtc,
             checkoutAttemptId: checkoutAttemptId, reservedOrderCode: reservedOrderCode,
             reservedCounterCode: reservedCounterCode, reservedDailySequence: reservedDailySequence,
             reservedBusinessDate: reservedBusinessDate)
    }
}

struct CartLineRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cart_line"
    var id: String
    var cartId: String
    var productId: String
    var productNameSnapshot: String
    var unitPriceVndSnapshot: Int64
    var quantity: Int64
    var addedAtUtc: Int64
    init(_ l: CartLine) {
        id = l.id; cartId = l.cartId; productId = l.productId; productNameSnapshot = l.productNameSnapshot
        unitPriceVndSnapshot = l.unitPriceVndSnapshot; quantity = l.quantity; addedAtUtc = l.addedAtUtc
    }
    var domain: CartLine {
        CartLine(id: id, cartId: cartId, productId: productId, productNameSnapshot: productNameSnapshot,
                 unitPriceVndSnapshot: unitPriceVndSnapshot, quantity: quantity, addedAtUtc: addedAtUtc)
    }
}

struct OrderRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "orders"
    var id: String
    var shopId: String
    var deviceId: String
    var receiptNumber: Int64
    var orderCode: String?
    var counterCode: String?
    var dailySequence: Int64?
    var status: String
    var subtotalVnd: Int64
    var discountVnd: Int64
    var totalVnd: Int64
    var paymentMethod: String
    var cashReceivedVnd: Int64?
    var changeVnd: Int64?
    var customerName: String?
    var customerPhone: String?
    var customerNote: String?
    var paymentReference: String?
    var vietQrPayload: String?
    var paymentBankName: String?
    var paymentAccountName: String?
    var paymentAccountLast4: String?
    var checkoutAttemptId: String
    var createdAtUtc: Int64
    var businessDate: String
    init(_ o: Order) {
        id = o.id; shopId = o.shopId; deviceId = o.deviceId; receiptNumber = o.receiptNumber
        orderCode = o.displayOrderCode; counterCode = o.counterCode; dailySequence = o.dailySequence
        status = o.status.rawValue; subtotalVnd = o.subtotalVnd; discountVnd = o.discountVnd
        totalVnd = o.totalVnd; paymentMethod = o.paymentMethod.rawValue
        cashReceivedVnd = o.cashReceivedVnd; changeVnd = o.changeVnd
        customerName = o.customerName; customerPhone = o.customerPhone; customerNote = o.customerNote
        paymentReference = o.paymentReference; vietQrPayload = o.vietQrPayload
        paymentBankName = o.paymentBankName; paymentAccountName = o.paymentAccountName
        paymentAccountLast4 = o.paymentAccountLast4
        checkoutAttemptId = o.checkoutAttemptId; createdAtUtc = o.createdAtUtc; businessDate = o.businessDate
    }
    var domain: Order {
        Order(id: id, shopId: shopId, deviceId: deviceId, receiptNumber: receiptNumber,
              orderCode: orderCode ?? "", counterCode: counterCode ?? OrderCode.fallbackCounterCode(deviceId: deviceId),
              dailySequence: dailySequence ?? receiptNumber,
              status: OrderStatus(rawValue: status) ?? .paid, subtotalVnd: subtotalVnd,
              discountVnd: discountVnd, totalVnd: totalVnd,
              paymentMethod: PaymentMethod(rawValue: paymentMethod) ?? .cash,
              cashReceivedVnd: cashReceivedVnd, changeVnd: changeVnd,
              customerName: customerName, customerPhone: customerPhone, customerNote: customerNote,
              paymentReference: paymentReference, vietQrPayload: vietQrPayload,
              paymentBankName: paymentBankName, paymentAccountName: paymentAccountName,
              paymentAccountLast4: paymentAccountLast4,
              checkoutAttemptId: checkoutAttemptId, createdAtUtc: createdAtUtc, businessDate: businessDate)
    }
}

struct OrderLineRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "order_line"
    var id: String
    var orderId: String
    var productId: String?
    var productNameSnapshot: String
    var barcodeSnapshot: String?
    var unitPriceVnd: Int64
    var quantity: Int64
    var lineTotalVnd: Int64
    init(_ l: OrderLine) {
        id = l.id; orderId = l.orderId; productId = l.productId; productNameSnapshot = l.productNameSnapshot
        barcodeSnapshot = l.barcodeSnapshot; unitPriceVnd = l.unitPriceVnd; quantity = l.quantity
        lineTotalVnd = l.lineTotalVnd
    }
    var domain: OrderLine {
        OrderLine(id: id, orderId: orderId, productId: productId, productNameSnapshot: productNameSnapshot,
                  barcodeSnapshot: barcodeSnapshot, unitPriceVnd: unitPriceVnd, quantity: quantity,
                  lineTotalVnd: lineTotalVnd)
    }
}

struct CancellationRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cancellation"
    var id: String
    var orderId: String
    var reason: String
    var actorDeviceId: String
    var actorRole: String
    var createdAtUtc: Int64
    init(_ c: Cancellation) {
        id = c.id; orderId = c.orderId; reason = c.reason; actorDeviceId = c.actorDeviceId
        actorRole = c.actorRole.rawValue; createdAtUtc = c.createdAtUtc
    }
    var domain: Cancellation {
        Cancellation(id: id, orderId: orderId, reason: reason, actorDeviceId: actorDeviceId,
                     actorRole: Role(rawValue: actorRole) ?? .owner, createdAtUtc: createdAtUtc)
    }
}

struct DeviceRecordRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "device"
    var id: String
    var shopId: String
    var displayName: String
    var role: String
    var counterCode: String?
    var publicKeyFingerprint: String
    var pairedAtUtc: Int64
    var revokedAtUtc: Int64?
    var lastSeenAtUtc: Int64
    init(_ d: DeviceRecord) {
        id = d.id; shopId = d.shopId; displayName = d.displayName; role = d.role.rawValue
        counterCode = d.counterCode
        publicKeyFingerprint = d.publicKeyFingerprint; pairedAtUtc = d.pairedAtUtc
        revokedAtUtc = d.revokedAtUtc; lastSeenAtUtc = d.lastSeenAtUtc
    }
    var domain: DeviceRecord {
        DeviceRecord(id: id, shopId: shopId, displayName: displayName, role: Role(rawValue: role) ?? .staff,
                     counterCode: counterCode ?? OrderCode.fallbackCounterCode(deviceId: id),
                     publicKeyFingerprint: publicKeyFingerprint, pairedAtUtc: pairedAtUtc,
                     revokedAtUtc: revokedAtUtc, lastSeenAtUtc: lastSeenAtUtc)
    }
}

struct OutboxRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "outbox"
    var id: String
    var shopId: String
    var deviceId: String
    var type: String
    var payloadJson: String
    var createdAtUtc: Int64
    var attemptCount: Int64
    var lastAttemptAtUtc: Int64?
    var ackedAtUtc: Int64?
    init(_ o: OutboxEvent) {
        id = o.id; shopId = o.shopId; deviceId = o.deviceId; type = o.type; payloadJson = o.payloadJson
        createdAtUtc = o.createdAtUtc; attemptCount = o.attemptCount
        lastAttemptAtUtc = o.lastAttemptAtUtc; ackedAtUtc = o.ackedAtUtc
    }
    var domain: OutboxEvent {
        OutboxEvent(id: id, shopId: shopId, deviceId: deviceId, type: type, payloadJson: payloadJson,
                    createdAtUtc: createdAtUtc, attemptCount: attemptCount,
                    lastAttemptAtUtc: lastAttemptAtUtc, ackedAtUtc: ackedAtUtc)
    }
}

struct ProcessedEventRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "processed_event"
    var eventId: String
    var orderId: String?
    var processedAtUtc: Int64
    init(_ p: ProcessedEvent) { eventId = p.eventId; orderId = p.orderId; processedAtUtc = p.processedAtUtc }
}

struct EntitlementRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "entitlement"
    var id: String
    var platform: String
    var productId: String
    var isPro: Bool
    var source: String
    var updatedAtUtc: Int64
    init(_ e: Entitlement) {
        id = e.id; platform = e.platform; productId = e.productId; isPro = e.isPro
        source = e.source; updatedAtUtc = e.updatedAtUtc
    }
    var domain: Entitlement {
        Entitlement(id: id, platform: platform, productId: productId, isPro: isPro,
                    source: source, updatedAtUtc: updatedAtUtc)
    }
}

struct PrinterProfileRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "printer_profile"
    var id: String
    var shopId: String
    var displayName: String
    var paperWidthMm: Int64
    var printableDots: Int64
    var transport: String
    var modelName: String
    var encodingFallback: String
    var peripheralIdentifier: String?
    var host: String?
    var port: Int64
    var isEmulator: Bool
    init(_ p: PrinterProfile) {
        id = p.id; shopId = p.shopId; displayName = p.displayName; paperWidthMm = p.paperWidthMm
        printableDots = p.printableDots
        transport = p.transport; modelName = p.modelName; encodingFallback = p.encodingFallback
        peripheralIdentifier = p.peripheralIdentifier; host = p.host; port = p.port; isEmulator = p.isEmulator
    }
    var domain: PrinterProfile {
        PrinterProfile(id: id, shopId: shopId, displayName: displayName, paperWidthMm: paperWidthMm,
                       printableDots: printableDots,
                       transport: transport, modelName: modelName, encodingFallback: encodingFallback,
                       peripheralIdentifier: peripheralIdentifier, host: host, port: port, isEmulator: isEmulator)
    }
}

struct PaymentAccountRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "payment_account"
    var id: String
    var shopId: String
    var bankBin: String
    var bankName: String
    var accountNumber: String
    var accountName: String
    var enabled: Bool
    var isActive: Bool
    var updatedAtUtc: Int64
    init(_ c: PaymentAccountConfig) {
        id = c.id; shopId = c.shopId; bankBin = c.bankBin; bankName = c.bankName
        accountNumber = c.accountNumber; accountName = c.accountName
        enabled = c.enabled; isActive = c.isActive; updatedAtUtc = c.updatedAtUtc
    }
    var domain: PaymentAccountConfig {
        PaymentAccountConfig(id: id, shopId: shopId, bankBin: bankBin, bankName: bankName,
                             accountNumber: accountNumber, accountName: accountName,
                             enabled: enabled, isActive: isActive, updatedAtUtc: updatedAtUtc)
    }
}

struct PrintJobRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "print_job"
    var id: String
    var orderId: String
    var printerProfileId: String?
    var status: String
    var createdAtUtc: Int64
    var updatedAtUtc: Int64
    var errorCode: String?
    init(_ j: PrintJob) {
        id = j.id; orderId = j.orderId; printerProfileId = j.printerProfileId; status = j.status.rawValue
        createdAtUtc = j.createdAtUtc; updatedAtUtc = j.updatedAtUtc; errorCode = j.errorCode
    }
    var domain: PrintJob {
        PrintJob(id: id, orderId: orderId, printerProfileId: printerProfileId,
                 status: PrintJobStatus(rawValue: status) ?? .unknown,
                 createdAtUtc: createdAtUtc, updatedAtUtc: updatedAtUtc, errorCode: errorCode)
    }
}

struct WidgetSnapshotRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "widget_snapshot"
    var shopId: String
    var shopName: String
    var businessDate: String
    var revenueVnd: Int64
    var orderCount: Int64
    var updatedAtUtc: Int64
    var dailyRevenuesJson: String?
    var dailyOrderCountsJson: String?
    var topProductName: String?
    var topProductQuantity: Int64 = 0
    var yesterdaySameTimeRevenueVnd: Int64 = 0
    init(_ s: WidgetSnapshot) {
        shopId = s.shopId; shopName = s.shopName; businessDate = s.businessDate
        revenueVnd = s.revenueVnd; orderCount = s.orderCount; updatedAtUtc = s.updatedAtUtc
        dailyRevenuesJson = Self.encode(s.dailyRevenues)
        dailyOrderCountsJson = Self.encode(s.dailyOrderCounts)
        topProductName = s.topProductName
        topProductQuantity = s.topProductQuantity
        yesterdaySameTimeRevenueVnd = s.yesterdaySameTimeRevenueVnd
    }
    var domain: WidgetSnapshot {
        WidgetSnapshot(shopId: shopId, shopName: shopName, businessDate: businessDate,
                       revenueVnd: revenueVnd, orderCount: orderCount, updatedAtUtc: updatedAtUtc,
                       dailyRevenues: Self.decode(dailyRevenuesJson),
                       dailyOrderCounts: Self.decode(dailyOrderCountsJson),
                       topProductName: topProductName, topProductQuantity: topProductQuantity,
                       yesterdaySameTimeRevenueVnd: yesterdaySameTimeRevenueVnd)
    }

    private static func encode(_ values: [Int64]) -> String? {
        guard let data = try? JSONEncoder().encode(values) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode(_ json: String?) -> [Int64] {
        guard let json, let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([Int64].self, from: data)) ?? []
    }
}
