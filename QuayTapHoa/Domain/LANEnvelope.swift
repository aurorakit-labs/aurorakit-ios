import Foundation

/// Envelope và framing LAN theo docs/contracts/lan-v1.md.
/// Thuần Swift để test được không cần mạng thật.
public enum LANProtocol {
    public static let version = 1
    public static let serviceType = "_quaytaphoa._tcp"
    public static let maxMessageBytes = 1_048_576
    public static let connectTimeoutSeconds: TimeInterval = 10
    public static let responseTimeoutSeconds: TimeInterval = 15
    public static let heartbeatSeconds: TimeInterval = 30

    /// Backoff retry: 2s, 5s, 10s, 30s, tối đa 60s (lan-v1 mục 5). Jitter cộng ở tầng gọi.
    public static func backoffSeconds(attempt: Int) -> TimeInterval {
        let schedule: [TimeInterval] = [2, 5, 10, 30, 60]
        guard attempt > 0 else { return schedule[0] }
        return schedule[min(attempt - 1, schedule.count - 1)]
    }
}

public enum LANMessageType: String, Codable, Sendable {
    case hello
    case pair
    case catalogSnapshot = "catalog_snapshot"
    case catalogDelta = "catalog_delta"
    case orderEvent = "order_event"
    case ack
    case error
}

public struct LANEnvelope<Payload: Codable & Sendable>: Codable, Sendable {
    public var protocolVersion: Int
    public var messageType: String
    public var requestId: String
    public var shopId: String
    public var deviceId: String
    public var sentAtUtc: Int64
    public var payload: Payload

    public init(messageType: LANMessageType, requestId: String = UUID().uuidString,
                shopId: String, deviceId: String, sentAtUtc: Int64 = TimeUtil.nowMs(), payload: Payload) {
        self.protocolVersion = LANProtocol.version
        self.messageType = messageType.rawValue
        self.requestId = requestId
        self.shopId = shopId
        self.deviceId = deviceId
        self.sentAtUtc = sentAtUtc
        self.payload = payload
    }
}

/// Phần đầu envelope để kiểm tra version/schema trước khi giải mã payload.
public struct LANEnvelopeHeader: Codable, Sendable {
    public var protocolVersion: Int
    public var messageType: String
    public var requestId: String?
    public var shopId: String?
    public var deviceId: String?
}

public enum LANFramingError: Error, Equatable, Sendable {
    case messageTooLarge
    case incompleteHeader
    case schemaError
    case versionMismatch
}

/// Framing: 4 byte big-endian độ dài + JSON UTF-8 (lan-v1 mục 3).
public enum LANFraming {
    public static func encode(_ json: Data) throws -> Data {
        guard json.count <= LANProtocol.maxMessageBytes else { throw LANFramingError.messageTooLarge }
        var out = Data()
        let len = UInt32(json.count)
        out.append(UInt8((len >> 24) & 0xFF))
        out.append(UInt8((len >> 16) & 0xFF))
        out.append(UInt8((len >> 8) & 0xFF))
        out.append(UInt8(len & 0xFF))
        out.append(json)
        return out
    }

    public static func encode<T: Codable & Sendable>(_ envelope: LANEnvelope<T>) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encode(encoder.encode(envelope))
    }

    /// Đọc một khung từ buffer. Trả nil nếu chưa đủ dữ liệu; ném lỗi nếu vượt giới hạn.
    public static func decodeFrame(from buffer: inout Data) throws -> Data? {
        guard buffer.count >= 4 else { return nil }
        let bytes = [UInt8](buffer.prefix(4))
        let length = (Int(bytes[0]) << 24) | (Int(bytes[1]) << 16) | (Int(bytes[2]) << 8) | Int(bytes[3])
        guard length <= LANProtocol.maxMessageBytes else { throw LANFramingError.messageTooLarge }
        guard buffer.count >= 4 + length else { return nil }
        let payload = buffer.subdata(in: 4..<(4 + length))
        buffer.removeSubrange(0..<(4 + length))
        return payload
    }

    public static func parseHeader(_ json: Data) throws -> LANEnvelopeHeader {
        let header: LANEnvelopeHeader
        do {
            header = try JSONDecoder().decode(LANEnvelopeHeader.self, from: json)
        } catch {
            throw LANFramingError.schemaError
        }
        guard header.protocolVersion == LANProtocol.version else { throw LANFramingError.versionMismatch }
        return header
    }
}

// MARK: - Payloads

public struct ShopProfileDTO: Codable, Equatable, Sendable {
    public var name: String
    public var timezone: String
    public var address: String?
    public var phone: String?

    public init(name: String, timezone: String, address: String? = nil, phone: String? = nil) {
        self.name = name
        self.timezone = timezone
        self.address = address
        self.phone = phone
    }

    public init(shop: Shop) {
        self.init(name: shop.name, timezone: shop.timezone, address: shop.address, phone: shop.phone)
    }
}

public struct HelloPayload: Codable, Sendable {
    public var deviceName: String
    public var appVersion: String
    public var platform: String
    public var lastCatalogRevision: Int64
    /// Máy chủ trả về mã quầy đã cấp cho thiết bị nhân viên (optional để tương thích bản cũ).
    public var counterCode: String?
    public var shopProfile: ShopProfileDTO?
    public var paymentAccount: PaymentAccountConfig?
    public var includesPaymentAccount: Bool?

    public init(deviceName: String, appVersion: String, platform: String = "ios", lastCatalogRevision: Int64,
                counterCode: String? = nil, shopProfile: ShopProfileDTO? = nil,
                paymentAccount: PaymentAccountConfig? = nil, includesPaymentAccount: Bool? = nil) {
        self.deviceName = deviceName
        self.appVersion = appVersion
        self.platform = platform
        self.lastCatalogRevision = lastCatalogRevision
        self.counterCode = counterCode
        self.shopProfile = shopProfile
        self.paymentAccount = paymentAccount
        self.includesPaymentAccount = includesPaymentAccount
    }
}

public struct PairPayload: Codable, Sendable {
    public var inviteCode: String
    public var deviceName: String
    public var publicKey: String
    public init(inviteCode: String, deviceName: String, publicKey: String) {
        self.inviteCode = inviteCode
        self.deviceName = deviceName
        self.publicKey = publicKey
    }
}

public struct CatalogProductDTO: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var priceVnd: Int64
    /// Optional để máy bản cũ (chưa có trường này) vẫn giải mã được.
    public var productDescription: String?
    public var barcodes: [String]
    public var isHidden: Bool
    public var revision: Int64
    public init(id: String, name: String, priceVnd: Int64, productDescription: String? = nil,
                barcodes: [String], isHidden: Bool, revision: Int64) {
        self.id = id
        self.name = name
        self.priceVnd = priceVnd
        self.productDescription = productDescription
        self.barcodes = barcodes
        self.isHidden = isHidden
        self.revision = revision
    }
}

public struct CatalogSnapshotPayload: Codable, Sendable {
    public var revision: Int64
    public var products: [CatalogProductDTO]
    public var shopProfile: ShopProfileDTO?
    /// Mã quầy máy chủ cấp riêng cho thiết bị nhận snapshot này.
    public var counterCode: String?
    public var paymentAccount: PaymentAccountConfig?
    /// true nghĩa là paymentAccount nil là chủ quầy đã tắt/xóa cấu hình, không phải máy chủ bản cũ.
    public var includesPaymentAccount: Bool?

    public init(revision: Int64, products: [CatalogProductDTO], shopProfile: ShopProfileDTO? = nil,
                counterCode: String? = nil, paymentAccount: PaymentAccountConfig? = nil,
                includesPaymentAccount: Bool? = nil) {
        self.revision = revision
        self.products = products
        self.shopProfile = shopProfile
        self.counterCode = counterCode
        self.paymentAccount = paymentAccount
        self.includesPaymentAccount = includesPaymentAccount
    }
}

public struct CatalogChangeDTO: Codable, Equatable, Sendable {
    public var productId: String
    public var deleted: Bool
    public var product: CatalogProductDTO?
    public init(productId: String, deleted: Bool, product: CatalogProductDTO?) {
        self.productId = productId
        self.deleted = deleted
        self.product = product
    }
}

public struct CatalogDeltaPayload: Codable, Sendable {
    public var fromRevision: Int64
    public var toRevision: Int64
    public var changes: [CatalogChangeDTO]
    public init(fromRevision: Int64, toRevision: Int64, changes: [CatalogChangeDTO]) {
        self.fromRevision = fromRevision
        self.toRevision = toRevision
        self.changes = changes
    }
}

public struct OrderEventPayload: Codable, Sendable {
    public var eventId: String
    public var order: Order
    public var lines: [OrderLine]
    public var cancellation: Cancellation?
    public init(eventId: String, order: Order, lines: [OrderLine], cancellation: Cancellation? = nil) {
        self.eventId = eventId
        self.order = order
        self.lines = lines
        self.cancellation = cancellation
    }
}

public struct AckPayload: Codable, Sendable {
    public var eventId: String
    public var orderId: String
    public var acceptedAtUtc: Int64
    public init(eventId: String, orderId: String, acceptedAtUtc: Int64 = TimeUtil.nowMs()) {
        self.eventId = eventId
        self.orderId = orderId
        self.acceptedAtUtc = acceptedAtUtc
    }
}

public struct LANErrorPayload: Codable, Sendable {
    public var code: String
    public var message: String
    public var requestId: String?
    public init(code: String, message: String, requestId: String? = nil) {
        self.code = code
        self.message = message
        self.requestId = requestId
    }
}

/// Mã lỗi trên dây theo lan-v1 mục 3–5 (snake_case, dùng chung với Android).
public enum LANErrorCode {
    public static let versionMismatch = "incompatible_version"
    public static let schemaError = "invalid_schema"
    public static let messageTooLarge = "message_too_large"
    public static let deviceRevoked = "revoked"
    public static let pairingFailed = "pairing_failed"
    public static let permissionDenied = "unauthorized"
    public static let timeout = "timeout"
}

/// Mã mời ghép quầy: 6 số, hiệu lực 5 phút, tối đa 5 lần thử, khóa 60 giây khi sai quá (lan-v1 mục 2, 7).
/// Không bao giờ log mã mời.
public struct InviteCodeManager: Sendable {
    public private(set) var code: String?
    public private(set) var expiresAtMs: Int64 = 0
    public private(set) var attempts: Int = 0
    public private(set) var lockedUntilMs: Int64 = 0

    public static let validityMs: Int64 = 5 * 60 * 1000
    public static let maxAttempts = 5
    public static let lockoutMs: Int64 = 60 * 1000

    public init() {}

    public mutating func issue(nowMs: Int64 = TimeUtil.nowMs(),
                               randomDigits: () -> String = { String(format: "%06d", Int.random(in: 0...999_999)) }) -> String {
        let issued = randomDigits()
        code = issued
        expiresAtMs = nowMs + Self.validityMs
        attempts = 0
        return issued
    }

    public enum VerifyResult: Equatable, Sendable {
        case ok
        case wrongCode
        case expired
        case locked
        case noActiveCode
    }

    public mutating func verify(_ candidate: String, nowMs: Int64 = TimeUtil.nowMs()) -> VerifyResult {
        guard let active = code else { return .noActiveCode }
        if nowMs < lockedUntilMs { return .locked }
        if nowMs > expiresAtMs {
            code = nil
            return .expired
        }
        if candidate == active {
            code = nil
            attempts = 0
            return .ok
        }
        attempts += 1
        if attempts >= Self.maxAttempts {
            lockedUntilMs = nowMs + Self.lockoutMs
            code = nil
            return .locked
        }
        return .wrongCode
    }

    public func remainingSeconds(nowMs: Int64 = TimeUtil.nowMs()) -> Int {
        max(0, Int((expiresAtMs - nowMs) / 1000))
    }
}
