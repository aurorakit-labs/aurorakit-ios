import Foundation

/// Backup JSON formatVersion=1 (domain-v1 mục 8).
/// Không chứa entitlement, khóa thiết bị, mã mời, thông tin thanh toán store.
public struct BackupFile: Codable, Sendable {
    public var formatVersion: Int
    public var exportedAtUtc: Int64
    public var appPlatform: String
    public var shops: [Shop]
    public var products: [Product]
    public var barcodes: [Barcode]
    public var orders: [Order]
    public var orderLines: [OrderLine]
    public var cancellations: [Cancellation]
    public var printerProfiles: [PrinterProfile]

    public init(formatVersion: Int = 1, exportedAtUtc: Int64 = TimeUtil.nowMs(), appPlatform: String = "ios",
                shops: [Shop], products: [Product], barcodes: [Barcode], orders: [Order],
                orderLines: [OrderLine], cancellations: [Cancellation], printerProfiles: [PrinterProfile]) {
        self.formatVersion = formatVersion
        self.exportedAtUtc = exportedAtUtc
        self.appPlatform = appPlatform
        self.shops = shops
        self.products = products
        self.barcodes = barcodes
        self.orders = orders
        self.orderLines = orderLines
        self.cancellations = cancellations
        self.printerProfiles = printerProfiles
    }

    public static let supportedFormatVersion = 1

    public struct Preview: Equatable, Sendable {
        public var shopCount: Int
        public var productCount: Int
        public var orderCount: Int
        public var exportedAtUtc: Int64
        public var shopNames: [String]
    }

    public func preview() -> Preview {
        Preview(shopCount: shops.count, productCount: products.count, orderCount: orders.count,
                exportedAtUtc: exportedAtUtc, shopNames: shops.map(\.name))
    }

    /// Kiểm tra cấu trúc trước khi restore. Ném `backupInvalid` nếu không đạt.
    public func validate() throws {
        guard formatVersion == Self.supportedFormatVersion else {
            throw DomainError.backupInvalid(reason: "formatVersion \(formatVersion) chưa được hỗ trợ (chỉ hỗ trợ \(Self.supportedFormatVersion)).")
        }
        let shopIds = Set(shops.map(\.id))
        guard shopIds.count == shops.count else {
            throw DomainError.backupInvalid(reason: "Trùng mã cửa hàng trong file.")
        }
        for product in products {
            guard shopIds.contains(product.shopId) else {
                throw DomainError.backupInvalid(reason: "Sản phẩm thuộc cửa hàng không có trong file.")
            }
            guard product.priceVnd >= 0 else {
                throw DomainError.backupInvalid(reason: "Giá sản phẩm âm.")
            }
        }
        var seenBarcodes = Set<String>()
        for barcode in barcodes {
            let key = barcode.shopId + "|" + barcode.code
            guard !seenBarcodes.contains(key) else {
                throw DomainError.backupInvalid(reason: "Trùng mã vạch \(barcode.code) trong cùng cửa hàng.")
            }
            seenBarcodes.insert(key)
        }
        let orderIds = Set(orders.map(\.id))
        for line in orderLines where !orderIds.contains(line.orderId) {
            throw DomainError.backupInvalid(reason: "Dòng đơn không thuộc đơn nào trong file.")
        }
        for order in orders {
            guard order.totalVnd == order.subtotalVnd - order.discountVnd, order.totalVnd >= 0 else {
                throw DomainError.backupInvalid(reason: "Tổng tiền đơn không khớp tạm tính trừ giảm giá.")
            }
        }
    }

    public static func decode(from data: Data) throws -> BackupFile {
        do {
            let file = try JSONDecoder().decode(BackupFile.self, from: data)
            try file.validate()
            return file
        } catch let error as DomainError {
            throw error
        } catch {
            throw DomainError.backupInvalid(reason: "Không đọc được cấu trúc file.")
        }
    }

    public func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// Receipt — dữ liệu phiếu dùng chung cho hiển thị, chia sẻ và in (pipeline Receipt→Template→…).
public struct Receipt: Equatable, Sendable {
    public var shopName: String
    public var shopTimezone: String
    public var order: Order
    public var lines: [OrderLine]
    public var cancellation: Cancellation?

    public init(shopName: String, shopTimezone: String, order: Order, lines: [OrderLine],
                cancellation: Cancellation? = nil) {
        self.shopName = shopName
        self.shopTimezone = shopTimezone
        self.order = order
        self.lines = lines
        self.cancellation = cancellation
    }

    public var receiptTitle: String { "Phiếu #\(order.receiptNumber)" }

    /// Văn bản phiếu để chia sẻ (ShareLink/text).
    public func plainText() -> String {
        var out: [String] = []
        out.append(shopName)
        out.append("Phiếu bán hàng #\(order.receiptNumber)")
        out.append(TimeUtil.displayTime(ms: order.createdAtUtc, timezoneId: shopTimezone))
        out.append("--------------------------------")
        for line in lines {
            out.append("\(line.productNameSnapshot) x\(line.quantity)")
            out.append("  \(Money.format(line.unitPriceVnd))  =  \(Money.format(line.lineTotalVnd))")
        }
        out.append("--------------------------------")
        out.append("Tạm tính: \(Money.format(order.subtotalVnd))")
        if order.discountVnd > 0 {
            out.append("Giảm giá: -\(Money.format(order.discountVnd))")
        }
        out.append("Tổng cộng: \(Money.format(order.totalVnd))")
        switch order.paymentMethod {
        case .cash:
            if let cash = order.cashReceivedVnd { out.append("Khách đưa: \(Money.format(cash))") }
            if let change = order.changeVnd { out.append("Tiền thừa: \(Money.format(change))") }
        case .transfer:
            out.append("Thanh toán: Chuyển khoản")
        }
        if let cancellation {
            out.append("ĐÃ HỦY: \(cancellation.reason)")
        }
        out.append("Cảm ơn quý khách!")
        return out.joined(separator: "\n")
    }
}
