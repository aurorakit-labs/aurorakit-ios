import Foundation

// Domain models — thuần Swift, không phụ thuộc SwiftUI/GRDB.
// Tuân thủ docs/contracts/domain-v1.md. Tiền: Int64 VND. Thời gian: epoch milliseconds UTC.

public enum Role: String, Codable, Sendable {
    case owner
    case staff
}

public enum PaymentMethod: String, Codable, Sendable {
    case cash
    case transfer
    case vietqr

    public var displayName: String {
        switch self {
        case .cash: return "Tiền mặt"
        case .transfer: return "Chuyển khoản"
        case .vietqr: return "VietQR"
        }
    }

    public var isBankTransfer: Bool { self == .transfer || self == .vietqr }
}

public enum OrderStatus: String, Codable, Sendable {
    case paid
    case cancelled
}

public enum PrintJobStatus: String, Codable, Sendable {
    case queued
    case sending
    case sent
    case failed
    case unknown
}

public struct Shop: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var timezone: String
    /// Địa chỉ/số điện thoại hiển thị trên phiếu (không bắt buộc; optional để backup cũ vẫn đọc được).
    public var address: String?
    public var phone: String?
    public var createdAtUtc: Int64
    public var updatedAtUtc: Int64
    public var catalogRevision: Int64

    public init(id: String = UUID().uuidString, name: String, timezone: String = "Asia/Ho_Chi_Minh",
                address: String? = nil, phone: String? = nil,
                createdAtUtc: Int64 = TimeUtil.nowMs(), updatedAtUtc: Int64 = TimeUtil.nowMs(),
                catalogRevision: Int64 = 0) {
        self.id = id
        self.name = name
        self.timezone = timezone
        self.address = address
        self.phone = phone
        self.createdAtUtc = createdAtUtc
        self.updatedAtUtc = updatedAtUtc
        self.catalogRevision = catalogRevision
    }
}

public struct Product: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var shopId: String
    public var name: String
    public var priceVnd: Int64
    /// Mô tả ngắn của sản phẩm (không bắt buộc). Optional để backup/LAN bản cũ vẫn đọc được.
    public var productDescription: String?
    public var isHidden: Bool
    public var createdAtUtc: Int64
    public var updatedAtUtc: Int64
    public var revision: Int64

    public init(id: String = UUID().uuidString, shopId: String, name: String, priceVnd: Int64,
                productDescription: String? = nil,
                isHidden: Bool = false, createdAtUtc: Int64 = TimeUtil.nowMs(),
                updatedAtUtc: Int64 = TimeUtil.nowMs(), revision: Int64 = 0) {
        self.id = id
        self.shopId = shopId
        self.name = name
        self.priceVnd = priceVnd
        self.productDescription = productDescription
        self.isHidden = isHidden
        self.createdAtUtc = createdAtUtc
        self.updatedAtUtc = updatedAtUtc
        self.revision = revision
    }
}

public struct Barcode: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var shopId: String
    public var productId: String
    public var code: String

    public init(id: String = UUID().uuidString, shopId: String, productId: String, code: String) {
        self.id = id
        self.shopId = shopId
        self.productId = productId
        self.code = code
    }
}

/// Sản phẩm kèm mã vạch chính để hiển thị.
public struct ProductWithBarcode: Equatable, Identifiable, Sendable {
    public var product: Product
    public var barcode: String?
    public var id: String { product.id }
    public init(product: Product, barcode: String?) {
        self.product = product
        self.barcode = barcode
    }
}

public struct Cart: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var shopId: String
    public var deviceId: String
    public var updatedAtUtc: Int64
    public var checkoutAttemptId: String?
    /// Mã đơn đã giữ trước để in/hiển thị VietQR. Giỏ đổi nội dung thì mã giữ bị xóa;
    /// số thứ tự đã cấp không tái sử dụng để tránh trùng nội dung chuyển khoản.
    public var reservedOrderCode: String?
    public var reservedCounterCode: String?
    public var reservedDailySequence: Int64?
    public var reservedBusinessDate: String?

    public init(id: String = UUID().uuidString, shopId: String, deviceId: String,
                updatedAtUtc: Int64 = TimeUtil.nowMs(), checkoutAttemptId: String? = nil,
                reservedOrderCode: String? = nil, reservedCounterCode: String? = nil,
                reservedDailySequence: Int64? = nil, reservedBusinessDate: String? = nil) {
        self.id = id
        self.shopId = shopId
        self.deviceId = deviceId
        self.updatedAtUtc = updatedAtUtc
        self.checkoutAttemptId = checkoutAttemptId
        self.reservedOrderCode = reservedOrderCode
        self.reservedCounterCode = reservedCounterCode
        self.reservedDailySequence = reservedDailySequence
        self.reservedBusinessDate = reservedBusinessDate
    }

    public var reservation: OrderReservation? {
        guard let reservedOrderCode, let reservedCounterCode,
              let reservedDailySequence, let reservedBusinessDate else { return nil }
        return OrderReservation(orderCode: reservedOrderCode, counterCode: reservedCounterCode,
                                dailySequence: reservedDailySequence, businessDate: reservedBusinessDate)
    }
}

public struct CartLine: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var cartId: String
    public var productId: String
    public var productNameSnapshot: String
    public var unitPriceVndSnapshot: Int64
    public var quantity: Int64
    public var addedAtUtc: Int64

    public init(id: String = UUID().uuidString, cartId: String, productId: String,
                productNameSnapshot: String, unitPriceVndSnapshot: Int64, quantity: Int64,
                addedAtUtc: Int64 = TimeUtil.nowMs()) {
        self.id = id
        self.cartId = cartId
        self.productId = productId
        self.productNameSnapshot = productNameSnapshot
        self.unitPriceVndSnapshot = unitPriceVndSnapshot
        self.quantity = quantity
        self.addedAtUtc = addedAtUtc
    }

    public var lineTotalVnd: Int64 {
        let r = unitPriceVndSnapshot.multipliedReportingOverflow(by: quantity)
        return r.overflow ? Int64.max : r.partialValue
    }
}

public struct Order: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var shopId: String
    public var deviceId: String
    /// Số thứ tự trong ngày của quầy (giữ tên cũ để tương thích fixture/test).
    public var receiptNumber: Int64
    /// Mã đơn đối soát HD-YYYYMMDD-Q##-####-CC; duy nhất trong shop kể cả nhiều quầy bán đồng thời.
    public var orderCode: String
    public var counterCode: String
    public var dailySequence: Int64
    public var status: OrderStatus
    public var subtotalVnd: Int64
    public var discountVnd: Int64
    public var totalVnd: Int64
    public var paymentMethod: PaymentMethod
    public var cashReceivedVnd: Int64?
    public var changeVnd: Int64?
    public var customerName: String?
    public var customerPhone: String?
    public var customerNote: String?
    /// Nội dung chuyển khoản dùng để đối soát sao kê (thường bằng orderCode).
    public var paymentReference: String?
    /// Snapshot payload VietQR tại thời điểm bán; phiếu cũ vẫn đúng tài khoản dù cấu hình sau này thay đổi.
    public var vietQrPayload: String?
    public var paymentBankName: String?
    public var paymentAccountName: String?
    public var paymentAccountLast4: String?
    public var checkoutAttemptId: String
    public var createdAtUtc: Int64
    public var businessDate: String

    public init(id: String = UUID().uuidString, shopId: String, deviceId: String, receiptNumber: Int64,
                orderCode: String = "", counterCode: String = "Q01", dailySequence: Int64 = 0,
                status: OrderStatus = .paid, subtotalVnd: Int64, discountVnd: Int64, totalVnd: Int64,
                paymentMethod: PaymentMethod, cashReceivedVnd: Int64? = nil, changeVnd: Int64? = nil,
                customerName: String? = nil, customerPhone: String? = nil, customerNote: String? = nil,
                paymentReference: String? = nil, vietQrPayload: String? = nil,
                paymentBankName: String? = nil, paymentAccountName: String? = nil,
                paymentAccountLast4: String? = nil,
                checkoutAttemptId: String, createdAtUtc: Int64 = TimeUtil.nowMs(), businessDate: String) {
        self.id = id
        self.shopId = shopId
        self.deviceId = deviceId
        self.receiptNumber = receiptNumber
        self.dailySequence = dailySequence > 0 ? dailySequence : receiptNumber
        self.counterCode = OrderCode.normalizedCounterCode(counterCode)
        self.orderCode = orderCode.isEmpty
            ? OrderCode.make(businessDate: businessDate, counterCode: self.counterCode, dailySequence: self.dailySequence)
            : orderCode
        self.status = status
        self.subtotalVnd = subtotalVnd
        self.discountVnd = discountVnd
        self.totalVnd = totalVnd
        self.paymentMethod = paymentMethod
        self.cashReceivedVnd = cashReceivedVnd
        self.changeVnd = changeVnd
        self.customerName = customerName
        self.customerPhone = customerPhone
        self.customerNote = customerNote
        self.paymentReference = paymentReference
        self.vietQrPayload = vietQrPayload
        self.paymentBankName = paymentBankName
        self.paymentAccountName = paymentAccountName
        self.paymentAccountLast4 = paymentAccountLast4
        self.checkoutAttemptId = checkoutAttemptId
        self.createdAtUtc = createdAtUtc
        self.businessDate = businessDate
    }

    public var displayOrderCode: String {
        orderCode.isEmpty
            ? OrderCode.make(businessDate: businessDate, counterCode: counterCode, dailySequence: dailySequence)
            : orderCode
    }

    private enum CodingKeys: String, CodingKey {
        case id, shopId, deviceId, receiptNumber, orderCode, counterCode, dailySequence, status
        case subtotalVnd, discountVnd, totalVnd, paymentMethod, cashReceivedVnd, changeVnd
        case customerName, customerPhone, customerNote, paymentReference, vietQrPayload
        case paymentBankName, paymentAccountName, paymentAccountLast4
        case checkoutAttemptId, createdAtUtc, businessDate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        shopId = try container.decode(String.self, forKey: .shopId)
        deviceId = try container.decode(String.self, forKey: .deviceId)
        receiptNumber = try container.decode(Int64.self, forKey: .receiptNumber)
        businessDate = try container.decode(String.self, forKey: .businessDate)
        dailySequence = try container.decodeIfPresent(Int64.self, forKey: .dailySequence) ?? receiptNumber
        counterCode = OrderCode.normalizedCounterCode(
            try container.decodeIfPresent(String.self, forKey: .counterCode) ?? OrderCode.fallbackCounterCode(deviceId: deviceId)
        )
        orderCode = try container.decodeIfPresent(String.self, forKey: .orderCode)
            ?? OrderCode.make(businessDate: businessDate, counterCode: counterCode, dailySequence: dailySequence)
        status = try container.decode(OrderStatus.self, forKey: .status)
        subtotalVnd = try container.decode(Int64.self, forKey: .subtotalVnd)
        discountVnd = try container.decode(Int64.self, forKey: .discountVnd)
        totalVnd = try container.decode(Int64.self, forKey: .totalVnd)
        paymentMethod = try container.decode(PaymentMethod.self, forKey: .paymentMethod)
        cashReceivedVnd = try container.decodeIfPresent(Int64.self, forKey: .cashReceivedVnd)
        changeVnd = try container.decodeIfPresent(Int64.self, forKey: .changeVnd)
        customerName = try container.decodeIfPresent(String.self, forKey: .customerName)
        customerPhone = try container.decodeIfPresent(String.self, forKey: .customerPhone)
        customerNote = try container.decodeIfPresent(String.self, forKey: .customerNote)
        paymentReference = try container.decodeIfPresent(String.self, forKey: .paymentReference)
        vietQrPayload = try container.decodeIfPresent(String.self, forKey: .vietQrPayload)
        paymentBankName = try container.decodeIfPresent(String.self, forKey: .paymentBankName)
        paymentAccountName = try container.decodeIfPresent(String.self, forKey: .paymentAccountName)
        paymentAccountLast4 = try container.decodeIfPresent(String.self, forKey: .paymentAccountLast4)
        checkoutAttemptId = try container.decode(String.self, forKey: .checkoutAttemptId)
        createdAtUtc = try container.decode(Int64.self, forKey: .createdAtUtc)
    }
}

public struct OrderLine: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var orderId: String
    public var productId: String?
    public var productNameSnapshot: String
    public var barcodeSnapshot: String?
    public var unitPriceVnd: Int64
    public var quantity: Int64
    public var lineTotalVnd: Int64

    public init(id: String = UUID().uuidString, orderId: String, productId: String?,
                productNameSnapshot: String, barcodeSnapshot: String?, unitPriceVnd: Int64,
                quantity: Int64, lineTotalVnd: Int64) {
        self.id = id
        self.orderId = orderId
        self.productId = productId
        self.productNameSnapshot = productNameSnapshot
        self.barcodeSnapshot = barcodeSnapshot
        self.unitPriceVnd = unitPriceVnd
        self.quantity = quantity
        self.lineTotalVnd = lineTotalVnd
    }
}

public struct Cancellation: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var orderId: String
    public var reason: String
    public var actorDeviceId: String
    public var actorRole: Role
    public var createdAtUtc: Int64

    public init(id: String = UUID().uuidString, orderId: String, reason: String,
                actorDeviceId: String, actorRole: Role, createdAtUtc: Int64 = TimeUtil.nowMs()) {
        self.id = id
        self.orderId = orderId
        self.reason = reason
        self.actorDeviceId = actorDeviceId
        self.actorRole = actorRole
        self.createdAtUtc = createdAtUtc
    }
}

public struct DeviceRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var shopId: String
    public var displayName: String
    public var role: Role
    /// Mã quầy Q## do máy chủ cấp; là một phần của mã đơn để tránh trùng giữa các quầy.
    public var counterCode: String
    public var publicKeyFingerprint: String
    public var pairedAtUtc: Int64
    public var revokedAtUtc: Int64?
    public var lastSeenAtUtc: Int64

    public init(id: String, shopId: String, displayName: String, role: Role,
                counterCode: String = "Q02",
                publicKeyFingerprint: String, pairedAtUtc: Int64 = TimeUtil.nowMs(),
                revokedAtUtc: Int64? = nil, lastSeenAtUtc: Int64 = TimeUtil.nowMs()) {
        self.id = id
        self.shopId = shopId
        self.displayName = displayName
        self.role = role
        self.counterCode = OrderCode.normalizedCounterCode(counterCode)
        self.publicKeyFingerprint = publicKeyFingerprint
        self.pairedAtUtc = pairedAtUtc
        self.revokedAtUtc = revokedAtUtc
        self.lastSeenAtUtc = lastSeenAtUtc
    }

    private enum CodingKeys: String, CodingKey {
        case id, shopId, displayName, role, counterCode, publicKeyFingerprint, pairedAtUtc, revokedAtUtc, lastSeenAtUtc
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        shopId = try container.decode(String.self, forKey: .shopId)
        displayName = try container.decode(String.self, forKey: .displayName)
        role = try container.decode(Role.self, forKey: .role)
        counterCode = OrderCode.normalizedCounterCode(
            try container.decodeIfPresent(String.self, forKey: .counterCode) ?? OrderCode.fallbackCounterCode(deviceId: id)
        )
        publicKeyFingerprint = try container.decode(String.self, forKey: .publicKeyFingerprint)
        pairedAtUtc = try container.decode(Int64.self, forKey: .pairedAtUtc)
        revokedAtUtc = try container.decodeIfPresent(Int64.self, forKey: .revokedAtUtc)
        lastSeenAtUtc = try container.decode(Int64.self, forKey: .lastSeenAtUtc)
    }
}

public struct OutboxEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: String // eventId
    public var shopId: String
    public var deviceId: String
    public var type: String
    public var payloadJson: String
    public var createdAtUtc: Int64
    public var attemptCount: Int64
    public var lastAttemptAtUtc: Int64?
    public var ackedAtUtc: Int64?

    public init(id: String = UUID().uuidString, shopId: String, deviceId: String, type: String,
                payloadJson: String, createdAtUtc: Int64 = TimeUtil.nowMs(), attemptCount: Int64 = 0,
                lastAttemptAtUtc: Int64? = nil, ackedAtUtc: Int64? = nil) {
        self.id = id
        self.shopId = shopId
        self.deviceId = deviceId
        self.type = type
        self.payloadJson = payloadJson
        self.createdAtUtc = createdAtUtc
        self.attemptCount = attemptCount
        self.lastAttemptAtUtc = lastAttemptAtUtc
        self.ackedAtUtc = ackedAtUtc
    }
}

public struct ProcessedEvent: Codable, Equatable, Sendable {
    public var eventId: String
    public var orderId: String?
    public var processedAtUtc: Int64

    public init(eventId: String, orderId: String?, processedAtUtc: Int64 = TimeUtil.nowMs()) {
        self.eventId = eventId
        self.orderId = orderId
        self.processedAtUtc = processedAtUtc
    }
}

public struct Entitlement: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var platform: String
    public var productId: String
    public var isPro: Bool
    public var source: String
    public var updatedAtUtc: Int64

    public init(id: String = "entitlement", platform: String = "ios", productId: String,
                isPro: Bool, source: String, updatedAtUtc: Int64 = TimeUtil.nowMs()) {
        self.id = id
        self.platform = platform
        self.productId = productId
        self.isPro = isPro
        self.source = source
        self.updatedAtUtc = updatedAtUtc
    }
}

public struct PrinterProfile: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var shopId: String
    public var displayName: String
    public var paperWidthMm: Int64
    /// Vùng in hữu dụng theo dot của đầu in (0 = tự theo khổ giấy: 58mm→384, 80mm→576).
    /// Tách khỏi khổ giấy vì máy K80 có đầu in 576 hoặc 512 dot tùy model.
    public var printableDots: Int64
    public var transport: String // ble / lan
    public var modelName: String
    public var encodingFallback: String // bitmap / native
    public var peripheralIdentifier: String?
    /// Máy in LAN thật hoặc phần mềm giả lập ESC/POS đều dùng TCP 9100.
    public var host: String?
    public var port: Int64
    public var isEmulator: Bool

    public init(id: String = UUID().uuidString, shopId: String, displayName: String,
                paperWidthMm: Int64 = 58, printableDots: Int64 = 0, transport: String = "ble", modelName: String = "",
                encodingFallback: String = "bitmap", peripheralIdentifier: String? = nil,
                host: String? = nil, port: Int64 = 9100, isEmulator: Bool = false) {        self.id = id
        self.shopId = shopId
        self.displayName = displayName
        self.paperWidthMm = paperWidthMm
        self.printableDots = printableDots
        self.transport = transport
        self.modelName = modelName
        self.encodingFallback = encodingFallback
        self.peripheralIdentifier = peripheralIdentifier
        self.host = host
        self.port = port
        self.isEmulator = isEmulator
    }

    public var isLAN: Bool { transport == "lan" }

    /// Vùng in theo dot dùng để dựng phiếu: giá trị đã lưu nếu hợp lệ, không thì theo khổ giấy.
    public var resolvedPrintDots: Int64 {
        if printableDots == 384 || printableDots == 512 || printableDots == 576 { return printableDots }
        return paperWidthMm >= 80 ? 576 : 384
    }

    /// Khớp một máy vừa quét được với hồ sơ đã lưu để giữ nguyên cấu hình (khổ giấy, vùng in…)
    /// thay vì tạo hồ sơ mới theo suy đoán mỗi lần quét.
    public func matchesDiscovered(transport: String, host: String?, port: Int64, peripheralIdentifier: String?) -> Bool {
        guard self.transport == transport else { return false }
        if transport == "lan" {
            guard let host, let savedHost = self.host else { return false }
            return savedHost.caseInsensitiveCompare(host) == .orderedSame && self.port == port
        }
        guard let peripheralIdentifier, let saved = self.peripheralIdentifier else { return false }
        return saved.caseInsensitiveCompare(peripheralIdentifier) == .orderedSame
    }
    public var endpointDescription: String {
        if isLAN { return "\(host ?? ""):\(port)" }
        return "Bluetooth LE"
    }

    /// Suy khổ giấy từ tên máy in để phiếu fit ngay lần đầu: model 80mm thường có "80" trong tên
    /// (XP-Q200 là máy 80mm), model 58mm phổ biến (POS-58, MTP-2, RPP02, PT-210...) liệt kê rõ.
    /// Không rõ thì LAN 80, BLE 58. Đây chỉ là giá trị khởi tạo khi chưa có hồ sơ lưu;
    /// quét lại máy đã lưu phải dùng hồ sơ đã lưu (xem matchesDiscovered).
    public static func inferredPaperWidthMm(name: String, transport: String) -> Int64 {
        let lower = name.lowercased()
        // Kiểm tra 58mm trước và từ khóa 80mm phải cụ thể: "POS-580" là máy 58mm
        // (chứa "58") chứ không phải 80mm dù tên có dãy "80".
        let keywords58 = ["58", "mtp-2", "rpp02", "pt-210", "pos-58", "58mm", "mpt-ii"]
        let keywords80 = ["80c", "80mm", "pos80", "pos-80", "xp-80", "rp80", "q80", "q200", "-80", "80-"]
        if keywords58.contains(where: { lower.contains($0) }) { return 58 }
        if keywords80.contains(where: { lower.contains($0) }) { return 80 }
        return transport == "lan" ? 80 : 58
    }

    private enum CodingKeys: String, CodingKey {
        case id, shopId, displayName, paperWidthMm, printableDots, transport, modelName, encodingFallback
        case peripheralIdentifier, host, port, isEmulator
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        shopId = try container.decode(String.self, forKey: .shopId)
        displayName = try container.decode(String.self, forKey: .displayName)
        paperWidthMm = try container.decode(Int64.self, forKey: .paperWidthMm)
        printableDots = try container.decodeIfPresent(Int64.self, forKey: .printableDots) ?? 0
        transport = try container.decode(String.self, forKey: .transport)
        modelName = try container.decode(String.self, forKey: .modelName)
        encodingFallback = try container.decode(String.self, forKey: .encodingFallback)
        peripheralIdentifier = try container.decodeIfPresent(String.self, forKey: .peripheralIdentifier)
        host = try container.decodeIfPresent(String.self, forKey: .host)
        port = try container.decodeIfPresent(Int64.self, forKey: .port) ?? 9100
        isEmulator = try container.decodeIfPresent(Bool.self, forKey: .isEmulator) ?? false
    }
}

public struct PrintJob: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var orderId: String
    public var printerProfileId: String?
    public var status: PrintJobStatus
    public var createdAtUtc: Int64
    public var updatedAtUtc: Int64
    public var errorCode: String?

    public init(id: String = UUID().uuidString, orderId: String, printerProfileId: String? = nil,
                status: PrintJobStatus = .queued, createdAtUtc: Int64 = TimeUtil.nowMs(),
                updatedAtUtc: Int64 = TimeUtil.nowMs(), errorCode: String? = nil) {
        self.id = id
        self.orderId = orderId
        self.printerProfileId = printerProfileId
        self.status = status
        self.createdAtUtc = createdAtUtc
        self.updatedAtUtc = updatedAtUtc
        self.errorCode = errorCode
    }
}

public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var shopId: String
    public var shopName: String
    public var businessDate: String
    public var revenueVnd: Int64
    public var orderCount: Int64
    public var updatedAtUtc: Int64
    /// Doanh thu 7 ngày gần nhất (cũ → mới, phần tử cuối là hôm nay) cho biểu đồ widget.
    public var dailyRevenues: [Int64]
    /// Số đơn tương ứng từng ngày trong `dailyRevenues`.
    public var dailyOrderCounts: [Int64]
    /// Sản phẩm bán chạy nhất hôm nay (theo số lượng).
    public var topProductName: String?
    public var topProductQuantity: Int64
    /// Doanh thu hôm qua tính tới cùng thời điểm hiện tại (so sánh công bằng cho widget).
    public var yesterdaySameTimeRevenueVnd: Int64

    public init(shopId: String, shopName: String, businessDate: String, revenueVnd: Int64,
                orderCount: Int64, updatedAtUtc: Int64 = TimeUtil.nowMs(),
                dailyRevenues: [Int64] = [], dailyOrderCounts: [Int64] = [],
                topProductName: String? = nil, topProductQuantity: Int64 = 0,
                yesterdaySameTimeRevenueVnd: Int64 = 0) {
        self.shopId = shopId
        self.shopName = shopName
        self.businessDate = businessDate
        self.revenueVnd = revenueVnd
        self.orderCount = orderCount
        self.updatedAtUtc = updatedAtUtc
        self.dailyRevenues = dailyRevenues
        self.dailyOrderCounts = dailyOrderCounts
        self.topProductName = topProductName
        self.topProductQuantity = topProductQuantity
        self.yesterdaySameTimeRevenueVnd = yesterdaySameTimeRevenueVnd
    }

    private enum CodingKeys: String, CodingKey {
        case shopId, shopName, businessDate, revenueVnd, orderCount, updatedAtUtc
        case dailyRevenues, dailyOrderCounts, topProductName, topProductQuantity
        case yesterdaySameTimeRevenueVnd
    }

    /// Snapshot cũ (trước khi có biểu đồ) vẫn giải mã được: trường mới thiếu thì dùng mặc định.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shopId = try container.decode(String.self, forKey: .shopId)
        shopName = try container.decode(String.self, forKey: .shopName)
        businessDate = try container.decode(String.self, forKey: .businessDate)
        revenueVnd = try container.decode(Int64.self, forKey: .revenueVnd)
        orderCount = try container.decode(Int64.self, forKey: .orderCount)
        updatedAtUtc = try container.decode(Int64.self, forKey: .updatedAtUtc)
        dailyRevenues = try container.decodeIfPresent([Int64].self, forKey: .dailyRevenues) ?? []
        dailyOrderCounts = try container.decodeIfPresent([Int64].self, forKey: .dailyOrderCounts) ?? []
        topProductName = try container.decodeIfPresent(String.self, forKey: .topProductName)
        topProductQuantity = try container.decodeIfPresent(Int64.self, forKey: .topProductQuantity) ?? 0
        yesterdaySameTimeRevenueVnd = try container.decodeIfPresent(Int64.self, forKey: .yesterdaySameTimeRevenueVnd) ?? 0
    }
}

/// Đơn kèm dòng và thông tin hủy — dùng cho phiếu, chi tiết đơn, LAN payload.
public struct OrderDetail: Equatable, Sendable {
    public var order: Order
    public var lines: [OrderLine]
    public var cancellation: Cancellation?
    public init(order: Order, lines: [OrderLine], cancellation: Cancellation? = nil) {
        self.order = order
        self.lines = lines
        self.cancellation = cancellation
    }
}

public enum TimeUtil {
    public static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    public static func date(fromMs ms: Int64) -> Date {
        Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    /// Ngày nghiệp vụ yyyy-MM-dd theo múi giờ shop.
    public static func businessDate(for date: Date = Date(), timezoneId: String) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: timezoneId) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    public static func displayTime(ms: Int64, timezoneId: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.timeZone = TimeZone(identifier: timezoneId) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh")
        f.dateFormat = "HH:mm dd/MM/yyyy"
        return f.string(from: date(fromMs: ms))
    }
}
