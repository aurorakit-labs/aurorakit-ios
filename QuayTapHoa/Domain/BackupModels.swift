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
    /// Cấu hình tài khoản nhận VietQR (thông tin nhận tiền, không phải mật khẩu ngân hàng).
    public var paymentAccounts: [PaymentAccountConfig]

    public init(formatVersion: Int = 1, exportedAtUtc: Int64 = TimeUtil.nowMs(), appPlatform: String = "ios",
                shops: [Shop], products: [Product], barcodes: [Barcode], orders: [Order],
                orderLines: [OrderLine], cancellations: [Cancellation], printerProfiles: [PrinterProfile],
                paymentAccounts: [PaymentAccountConfig] = []) {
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
        self.paymentAccounts = paymentAccounts
    }

    private enum CodingKeys: String, CodingKey {
        case formatVersion, exportedAtUtc, appPlatform, shops, products, barcodes, orders
        case orderLines, cancellations, printerProfiles, paymentAccounts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        exportedAtUtc = try container.decode(Int64.self, forKey: .exportedAtUtc)
        appPlatform = try container.decode(String.self, forKey: .appPlatform)
        shops = try container.decode([Shop].self, forKey: .shops)
        products = try container.decode([Product].self, forKey: .products)
        barcodes = try container.decode([Barcode].self, forKey: .barcodes)
        orders = try container.decode([Order].self, forKey: .orders)
        orderLines = try container.decode([OrderLine].self, forKey: .orderLines)
        cancellations = try container.decode([Cancellation].self, forKey: .cancellations)
        printerProfiles = try container.decode([PrinterProfile].self, forKey: .printerProfiles)
        paymentAccounts = try container.decodeIfPresent([PaymentAccountConfig].self, forKey: .paymentAccounts) ?? []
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
        var seenOrderCodes = Set<String>()
        for order in orders {
            guard order.totalVnd == order.subtotalVnd - order.discountVnd, order.totalVnd >= 0 else {
                throw DomainError.backupInvalid(reason: "Tổng tiền đơn không khớp tạm tính trừ giảm giá.")
            }
            let key = order.shopId + "|" + order.displayOrderCode
            guard !seenOrderCodes.contains(key) else {
                throw DomainError.backupInvalid(reason: "Trùng mã đơn \(order.displayOrderCode) trong cùng cửa hàng.")
            }
            seenOrderCodes.insert(key)
        }
        for account in paymentAccounts {
            guard shopIds.contains(account.shopId) else {
                throw DomainError.backupInvalid(reason: "Tài khoản VietQR thuộc cửa hàng không có trong file.")
            }
            do { try account.validate() } catch {
                throw DomainError.backupInvalid(reason: "Tài khoản VietQR trong file không hợp lệ.")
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
    public var shopAddress: String?
    public var shopPhone: String?
    /// Tên quầy/thiết bị bán (ví dụ "Quầy Q02 — iPhone nhân viên"), nếu biết.
    public var counterName: String?
    public var order: Order
    public var lines: [OrderLine]
    public var cancellation: Cancellation?
    /// true khi đây là phiếu thanh toán QR in trước khi lưu đơn.
    public var isPaymentSlip: Bool

    public init(shopName: String, shopTimezone: String, shopAddress: String? = nil, shopPhone: String? = nil,
                counterName: String? = nil, order: Order, lines: [OrderLine],
                cancellation: Cancellation? = nil, isPaymentSlip: Bool = false) {
        self.shopName = shopName
        self.shopTimezone = shopTimezone
        self.shopAddress = shopAddress
        self.shopPhone = shopPhone
        self.counterName = counterName
        self.order = order
        self.lines = lines
        self.cancellation = cancellation
        self.isPaymentSlip = isPaymentSlip
    }

    public var receiptTitle: String { "Phiếu \(order.displayOrderCode)" }
    public var orderCode: String { order.displayOrderCode }
    public var statusText: String {
        if isPaymentSlip { return "Chờ thanh toán" }
        return order.status == .cancelled ? "Đã hủy" : "Đã thanh toán"
    }

    /// Văn bản phiếu để chia sẻ (ShareLink/text). Không cắt nội dung: mỗi trường một dòng.
    public func plainText() -> String {
        var out: [String] = []
        out.append(shopName)
        if let shopAddress, !shopAddress.isEmpty { out.append(shopAddress) }
        if let shopPhone, !shopPhone.isEmpty { out.append("Điện thoại: \(shopPhone)") }
        out.append(isPaymentSlip ? "Phiếu thanh toán VietQR" : "Phiếu bán hàng")
        out.append("Mã đơn: \(order.displayOrderCode)")
        out.append("Thời gian: \(TimeUtil.displayTime(ms: order.createdAtUtc, timezoneId: shopTimezone))")
        out.append("Quầy: \(counterName ?? order.counterCode)")
        out.append("Trạng thái: \(statusText)")
        if let customerName = order.customerName, !customerName.isEmpty {
            out.append("Khách hàng: \(customerName)")
        } else {
            out.append("Khách hàng: Khách lẻ")
        }
        if let customerPhone = order.customerPhone, !customerPhone.isEmpty {
            out.append("SĐT khách: \(customerPhone)")
        }
        if let customerNote = order.customerNote, !customerNote.isEmpty {
            out.append("Ghi chú: \(customerNote)")
        }
        out.append("--------------------------------")
        for line in lines {
            out.append("\(line.productNameSnapshot) x\(line.quantity)")
            if let barcode = line.barcodeSnapshot, !barcode.isEmpty {
                out.append("  Mã: \(barcode)")
            }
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
            out.append("Thanh toán: Tiền mặt")
            if let cash = order.cashReceivedVnd { out.append("Khách đưa: \(Money.format(cash))") }
            if let change = order.changeVnd { out.append("Tiền thừa: \(Money.format(change))") }
        case .transfer, .vietqr:
            out.append("Thanh toán: \(order.paymentMethod.displayName)")
            if let bank = order.paymentBankName, !bank.isEmpty { out.append("Ngân hàng nhận: \(bank)") }
            if let accountName = order.paymentAccountName, !accountName.isEmpty { out.append("Chủ tài khoản: \(accountName)") }
            if let last4 = order.paymentAccountLast4, !last4.isEmpty { out.append("Tài khoản nhận: ••••\(last4)") }
            out.append("Nội dung chuyển khoản: \(order.paymentReference ?? order.displayOrderCode)")
        }
        if let cancellation {
            out.append("ĐÃ HỦY: \(cancellation.reason)")
        }
        out.append("Cảm ơn quý khách!")
        out.append("Phiếu bán hàng — không phải hóa đơn điện tử thuế.")
        return out.joined(separator: "\n")
    }
}
