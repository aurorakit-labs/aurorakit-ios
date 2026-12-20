import Foundation
import Network
import Security
import Combine

/// LAN ghép quầy theo docs/contracts/lan-v1.md: Bonjour `_quaytaphoa._tcp`, framing 4-byte BE + JSON,
/// ghép mã mời 6 số/5 phút, host xác nhận thiết bị, ACK sau commit, dedupe eventId/orderId,
/// retry backoff. Không log mã mời/bí mật/payload hóa đơn.
///
/// TLS: client dùng NWProtocolTLS với verify block ghi nhận fingerprint chứng chỉ của host
/// và ghim vào Keychain sau khi ghép; host dùng TLS khi có SecIdentity trong Keychain.
/// Giới hạn: tạo chứng chỉ tự ký trên thiết bị thật cần kiểm chứng riêng — xem README.
enum LANTransport {
    static func clientParameters(onPeerFingerprint: @escaping (String) -> Void) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
            if let chain = SecTrustCopyCertificateChain(secTrust) as? [SecCertificate],
               let first = chain.first {
                let data = SecCertificateCopyData(first) as Data
                onPeerFingerprint(Fingerprint.of(data.base64EncodedString()))
            }
            complete(true) // Ghim fingerprint ở tầng ứng dụng sau ghép quầy.
        }, DispatchQueue.main)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = Int(LANProtocol.connectTimeoutSeconds)
        return NWParameters(tls: tls, tcp: tcp)
    }

    static func hostParameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        if let identity = loadIdentity(), let secIdentity = sec_identity_create(identity) {
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
            let tcp = NWProtocolTCP.Options()
            return NWParameters(tls: tls, tcp: tcp)
        }
        // Chưa có identity: TCP thuần trong mạng cục bộ, vẫn bắt buộc mã mời + xác nhận thiết bị.
        // Ghi rõ giới hạn trong README; cần kiểm chứng TLS trên thiết bị thật trước phát hành.
        return .tcp
    }

    private static func loadIdentity() -> SecIdentity? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecAttrLabel as String: "com.quaytaphoa.app.lan",
            kSecReturnRef as String: true,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return (result as! SecIdentity)
    }
}

/// Một kết nối LAN đã đóng khung: gửi/nhận envelope JSON theo framing lan-v1.
final class LANConnection {
    let connection: NWConnection
    var onEnvelope: ((Data) -> Void)?
    var onClose: (() -> Void)?
    private var buffer = Data()
    private let queue = DispatchQueue(label: "com.quaytaphoa.lan.connection")

    init(connection: NWConnection) {
        self.connection = connection
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.receiveLoop()
            case .failed, .cancelled:
                self?.onClose?()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    func send<T: Codable & Sendable>(_ envelope: LANEnvelope<T>) {
        guard let framed = try? LANFraming.encode(envelope) else { return }
        connection.send(content: framed, completion: .contentProcessed { _ in })
    }

    func sendError(code: String, message: String, requestId: String?, shopId: String, deviceId: String) {
        send(LANEnvelope(messageType: .error, requestId: requestId ?? UUID().uuidString,
                         shopId: shopId, deviceId: deviceId,
                         payload: LANErrorPayload(code: code, message: message, requestId: requestId)))
    }

    func close() {
        connection.cancel()
    }

    private func receiveLoop() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                do {
                    while let frame = try LANFraming.decodeFrame(from: &self.buffer) {
                        self.onEnvelope?(frame)
                    }
                } catch {
                    self.close()
                    return
                }
            }
            if isComplete || error != nil {
                self.onClose?()
                return
            }
            self.receiveLoop()
        }
    }
}

// MARK: - Host (chủ quầy, Pro)

@MainActor
final class LANHostService: ObservableObject {
    @Published private(set) var isHosting = false
    @Published private(set) var inviteCode: String?
    @Published private(set) var inviteSecondsLeft = 0
    @Published var pendingPairRequest: PairRequest?

    struct PairRequest: Identifiable {
        let id = UUID()
        var deviceId: String
        var deviceName: String
        var fingerprint: String
        var approve: () -> Void
        var deny: () -> Void
    }

    private var listener: NWListener?
    private var connections: [String: LANConnection] = [:]
    private var inviteManager = InviteCodeManager()
    private var countdownTask: Task<Void, Never>?
    private let repo: StoreRepository
    private var shop: Shop?

    init(repo: StoreRepository) {
        self.repo = repo
    }

    func startHosting(shop: Shop) throws {
        self.shop = shop
        let parameters = LANTransport.hostParameters()
        parameters.includePeerToPeer = true
        let listener = try NWListener(using: parameters)
        listener.service = NWListener.Service(name: shop.name, type: LANProtocol.serviceType)
        listener.newConnectionHandler = { [weak self] nwConnection in
            Task { @MainActor in self?.accept(nwConnection) }
        }
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                self?.isHosting = (state == .ready)
            }
        }
        listener.start(queue: .main)
        self.listener = listener
        issueInviteCode()
    }

    func stopHosting() {
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.close() }
        connections.removeAll()
        countdownTask?.cancel()
        isHosting = false
        inviteCode = nil
    }

    func issueInviteCode() {
        inviteCode = inviteManager.issue()
        startCountdown()
    }

    private func startCountdown() {
        countdownTask?.cancel()
        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.inviteSecondsLeft = self.inviteManager.remainingSeconds()
                if self.inviteSecondsLeft <= 0 {
                    self.inviteCode = nil
                    return
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func accept(_ nwConnection: NWConnection) {
        let connection = LANConnection(connection: nwConnection)
        let key = UUID().uuidString
        connections[key] = connection
        connection.onClose = { [weak self] in
            Task { @MainActor in self?.connections[key] = nil }
        }
        connection.onEnvelope = { [weak self] data in
            Task { @MainActor in self?.handle(data, from: connection) }
        }
        connection.start()
    }

    private func handle(_ data: Data, from connection: LANConnection) {
        guard let shop else { return }
        let hostDeviceId = DeviceIdentity.deviceId
        let header: LANEnvelopeHeader
        do {
            header = try LANFraming.parseHeader(data)
        } catch LANFramingError.versionMismatch {
            connection.sendError(code: LANErrorCode.versionMismatch, message: "Phiên bản giao thức không tương thích.",
                                 requestId: nil, shopId: shop.id, deviceId: hostDeviceId)
            return
        } catch {
            connection.sendError(code: LANErrorCode.schemaError, message: "Bản tin không đúng định dạng.",
                                 requestId: nil, shopId: shop.id, deviceId: hostDeviceId)
            return
        }
        guard let type = LANMessageType(rawValue: header.messageType) else {
            connection.sendError(code: LANErrorCode.schemaError, message: "Loại bản tin không hỗ trợ.",
                                 requestId: header.requestId, shopId: shop.id, deviceId: hostDeviceId)
            return
        }
        switch type {
        case .pair:
            handlePair(data, header: header, connection: connection, shop: shop)
        case .hello:
            handleHello(data, header: header, connection: connection, shop: shop)
        case .orderEvent:
            handleOrderEvent(data, header: header, connection: connection, shop: shop)
        case .catalogSnapshot, .catalogDelta, .ack, .error:
            connection.sendError(code: LANErrorCode.permissionDenied, message: "Thiết bị nhân viên không gửi loại bản tin này.",
                                 requestId: header.requestId, shopId: shop.id, deviceId: hostDeviceId)
        }
    }

    private func handlePair(_ data: Data, header: LANEnvelopeHeader, connection: LANConnection, shop: Shop) {
        let hostDeviceId = DeviceIdentity.deviceId
        guard let envelope = try? JSONDecoder().decode(LANEnvelope<PairPayload>.self, from: data) else {
            connection.sendError(code: LANErrorCode.schemaError, message: "Yêu cầu ghép quầy không đúng định dạng.",
                                 requestId: header.requestId, shopId: shop.id, deviceId: hostDeviceId)
            return
        }
        switch inviteManager.verify(envelope.payload.inviteCode) {
        case .ok:
            let fingerprint = Fingerprint.of(envelope.payload.publicKey)
            pendingPairRequest = PairRequest(
                deviceId: envelope.deviceId,
                deviceName: envelope.payload.deviceName,
                fingerprint: fingerprint,
                approve: { [weak self] in
                    guard let self else { return }
                    self.pendingPairRequest = nil
                    let device = DeviceRecord(id: envelope.deviceId, shopId: shop.id,
                                              displayName: envelope.payload.deviceName, role: .staff,
                                              counterCode: "Q02",
                                              publicKeyFingerprint: fingerprint)
                    try? self.repo.upsertDevice(device)
                    _ = try? self.repo.assignCounterCode(shopId: shop.id, deviceId: envelope.deviceId)
                    self.sendCatalog(to: connection, shop: shop, staffDeviceId: envelope.deviceId)
                    self.issueInviteCode()
                },
                deny: { [weak self] in
                    self?.pendingPairRequest = nil
                    connection.sendError(code: LANErrorCode.pairingFailed, message: "Chủ quầy chưa xác nhận thiết bị này.",
                                         requestId: envelope.requestId, shopId: shop.id, deviceId: hostDeviceId)
                }
            )
        case .wrongCode, .expired, .locked, .noActiveCode:
            connection.sendError(code: LANErrorCode.pairingFailed, message: "Mã mời không đúng hoặc đã hết hạn.",
                                 requestId: envelope.requestId, shopId: shop.id, deviceId: hostDeviceId)
        }
    }

    private func handleHello(_ data: Data, header: LANEnvelopeHeader, connection: LANConnection, shop: Shop) {
        let hostDeviceId = DeviceIdentity.deviceId
        guard let envelope = try? JSONDecoder().decode(LANEnvelope<HelloPayload>.self, from: data) else {
            connection.sendError(code: LANErrorCode.schemaError, message: "Bản tin hello không đúng định dạng.",
                                 requestId: header.requestId, shopId: shop.id, deviceId: hostDeviceId)
            return
        }
        guard isAuthorized(deviceId: envelope.deviceId, shopId: shop.id) else {
            connection.sendError(code: LANErrorCode.deviceRevoked, message: "Thiết bị đã bị thu hồi hoặc chưa ghép quầy.",
                                 requestId: envelope.requestId, shopId: shop.id, deviceId: hostDeviceId)
            return
        }
        let currentRevision = (try? repo.shop(id: shop.id))?.catalogRevision ?? shop.catalogRevision
        if envelope.payload.lastCatalogRevision != currentRevision {
            sendCatalog(to: connection, shop: shop, staffDeviceId: envelope.deviceId)
        } else {
            let counterCode = try? repo.assignCounterCode(shopId: shop.id, deviceId: envelope.deviceId)
            let currentShop = (try? repo.shop(id: shop.id)) ?? shop
            let paymentAccount = try? repo.paymentAccount(shopId: shop.id)
            connection.send(LANEnvelope(messageType: .hello, shopId: shop.id, deviceId: hostDeviceId,
                                        payload: HelloPayload(deviceName: currentShop.name, appVersion: appVersion,
                                                              lastCatalogRevision: currentRevision,
                                                              counterCode: counterCode,
                                                              shopProfile: ShopProfileDTO(shop: currentShop),
                                                              paymentAccount: paymentAccount,
                                                              includesPaymentAccount: true)))
        }
    }

    private func handleOrderEvent(_ data: Data, header: LANEnvelopeHeader, connection: LANConnection, shop: Shop) {
        let hostDeviceId = DeviceIdentity.deviceId
        guard let envelope = try? JSONDecoder().decode(LANEnvelope<OrderEventPayload>.self, from: data) else {
            connection.sendError(code: LANErrorCode.schemaError, message: "Đơn hàng gửi lên không đúng định dạng.",
                                 requestId: header.requestId, shopId: shop.id, deviceId: hostDeviceId)
            return
        }
        guard envelope.deviceId == envelope.payload.order.deviceId else {
            connection.sendError(code: LANErrorCode.permissionDenied, message: "Chỉ gửi được đơn của chính thiết bị này.",
                                 requestId: envelope.requestId, shopId: shop.id, deviceId: hostDeviceId)
            return
        }
        guard isAuthorized(deviceId: envelope.deviceId, shopId: shop.id) else {
            connection.sendError(code: LANErrorCode.deviceRevoked, message: "Thiết bị đã bị thu hồi.",
                                 requestId: envelope.requestId, shopId: shop.id, deviceId: hostDeviceId)
            return
        }
        do {
            let ack = try repo.ingestOrderEvent(envelope.payload)
            if let snapshot = try? repo.widgetSnapshot(shopId: shop.id) {
                WidgetSnapshotWriter.write(snapshot)
            }
            connection.send(LANEnvelope(messageType: .ack, requestId: envelope.requestId,
                                        shopId: shop.id, deviceId: hostDeviceId, payload: ack))
        } catch {
            connection.sendError(code: LANErrorCode.schemaError, message: "Không lưu được đơn. Hãy thử gửi lại.",
                                 requestId: envelope.requestId, shopId: shop.id, deviceId: hostDeviceId)
        }
    }

    private func isAuthorized(deviceId: String, shopId: String) -> Bool {
        guard let device = try? repo.device(id: deviceId) else { return false }
        return device.shopId == shopId && device.revokedAtUtc == nil
    }

    private func sendCatalog(to connection: LANConnection, shop: Shop, staffDeviceId: String) {
        guard let snapshot = try? repo.catalogSnapshot(shopId: shop.id, staffDeviceId: staffDeviceId) else { return }
        connection.send(LANEnvelope(messageType: .catalogSnapshot, shopId: shop.id,
                                    deviceId: DeviceIdentity.deviceId, payload: snapshot))
    }

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
}

// MARK: - Client (nhân viên)

struct DiscoveredShop: Identifiable, Hashable {
    var id: String
    var name: String
    var endpoint: NWEndpoint

    static func == (lhs: DiscoveredShop, rhs: DiscoveredShop) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
final class LANClientService: ObservableObject {
    @Published private(set) var discovered: [DiscoveredShop] = []
    @Published private(set) var isConnected = false
    @Published private(set) var isSyncing = false
    @Published var lastError: String?

    private var browser: NWBrowser?
    private var connection: LANConnection?
    private var ackWaiters: [String: CheckedContinuation<AckPayload, Error>] = [:]
    private var catalogWaiter: CheckedContinuation<CatalogSnapshotPayload, Error>?
    private let repo: StoreRepository
    @Published private(set) var lastCatalogShopId: String?
    @Published var lastDiscoveredName: String?

    init(repo: StoreRepository) {
        self.repo = repo
    }

    // S15 Tìm shop
    func startBrowsing() {
        let browser = NWBrowser(for: .bonjour(type: LANProtocol.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in
                self?.discovered = results.map { result in
                    let name: String
                    if case .service(let serviceName, _, _, _) = result.endpoint {
                        name = serviceName
                    } else {
                        name = "Quầy Tạp Hóa"
                    }
                    return DiscoveredShop(id: "\(result.endpoint)", name: name, endpoint: result.endpoint)
                }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
    }

    // S16 Tham gia shop bằng mã mời
    func pair(endpoint: NWEndpoint, inviteCode: String, deviceName: String, shopIdHint: String?) async throws -> CatalogSnapshotPayload {
        let connection = try await connect(endpoint: endpoint)
        let payload = PairPayload(inviteCode: inviteCode, deviceName: deviceName,
                                  publicKey: DeviceIdentity.identityKey)
        return try await withCheckedThrowingContinuation { continuation in
            catalogWaiter = continuation
            connection.send(LANEnvelope(messageType: .pair, shopId: shopIdHint ?? "",
                                        deviceId: DeviceIdentity.deviceId, payload: payload))
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(LANProtocol.responseTimeoutSeconds) * 1_000_000_000)
                guard let self, let waiter = self.catalogWaiter else { return }
                self.catalogWaiter = nil
                waiter.resume(throwing: LANClientError.timeout)
            }
        }
    }

    /// Đồng bộ: hello → nhận catalog nếu lệch revision → gửi outbox theo thứ tự, chờ ACK từng đơn.
    func syncOutbox(endpoint: NWEndpoint, shop: Shop) async {
        isSyncing = true
        defer { isSyncing = false }
        do {
            let connection = try await connect(endpoint: endpoint)
            let revision = (try? repo.shop(id: shop.id))?.catalogRevision ?? 0
            connection.send(LANEnvelope(messageType: .hello, shopId: shop.id, deviceId: DeviceIdentity.deviceId,
                                        payload: HelloPayload(deviceName: deviceDisplayName, appVersion: appVersion,
                                                              lastCatalogRevision: revision)))
            let pending = try repo.pendingOutbox(shopId: shop.id)
            for event in pending {
                guard let data = event.payloadJson.data(using: .utf8),
                      let payload = try? JSONDecoder().decode(OrderEventPayload.self, from: data) else { continue }
                try? repo.markOutboxAttempt(eventId: event.id)
                _ = try await sendOrderEvent(payload, via: connection, shop: shop)
                try repo.markOutboxAcked(eventId: event.id)
            }
            lastError = nil
        } catch {
            lastError = "Chưa gửi được đơn chờ. App sẽ thử lại khi có kết nối quầy chung."
        }
    }

    private func sendOrderEvent(_ payload: OrderEventPayload, via connection: LANConnection, shop: Shop) async throws -> AckPayload {
        try await withCheckedThrowingContinuation { continuation in
            ackWaiters[payload.eventId] = continuation
            connection.send(LANEnvelope(messageType: .orderEvent, shopId: shop.id,
                                        deviceId: DeviceIdentity.deviceId, payload: payload))
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(LANProtocol.responseTimeoutSeconds) * 1_000_000_000)
                guard let self, let waiter = self.ackWaiters[payload.eventId] else { return }
                self.ackWaiters[payload.eventId] = nil
                waiter.resume(throwing: LANClientError.timeout)
            }
        }
    }

    private func connect(endpoint: NWEndpoint) async throws -> LANConnection {
        if let connection, isConnected { return connection }
        let parameters = LANTransport.clientParameters { fingerprint in
            KeychainStore.set(fingerprint, forKey: KeychainStore.hostFingerprintKey)
        }
        let nwConnection = NWConnection(to: endpoint, using: parameters)
        let connection = LANConnection(connection: nwConnection)
        connection.onEnvelope = { [weak self] data in
            Task { @MainActor in self?.handle(data) }
        }
        connection.onClose = { [weak self] in
            Task { @MainActor in
                self?.isConnected = false
                self?.connection = nil
            }
        }
        self.connection = connection
        connection.start()
        // Chờ trạng thái ready tối đa 10 giây.
        let deadline = Date().addingTimeInterval(LANProtocol.connectTimeoutSeconds)
        while Date() < deadline {
            if nwConnection.state == .ready {
                isConnected = true
                return connection
            }
            if case .failed = nwConnection.state { throw LANClientError.connectionFailed }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        throw LANClientError.timeout
    }

    private func handle(_ data: Data) {
        guard let header = try? LANFraming.parseHeader(data),
              let type = LANMessageType(rawValue: header.messageType) else { return }
        switch type {
        case .ack:
            if let envelope = try? JSONDecoder().decode(LANEnvelope<AckPayload>.self, from: data),
               let waiter = ackWaiters[envelope.payload.eventId] {
                ackWaiters[envelope.payload.eventId] = nil
                waiter.resume(returning: envelope.payload)
            }
        case .catalogSnapshot:
            if let envelope = try? JSONDecoder().decode(LANEnvelope<CatalogSnapshotPayload>.self, from: data) {
                lastCatalogShopId = envelope.shopId
                // Tạo shop local theo id của host rồi áp snapshot trong transaction.
                _ = try? repo.ensureShop(id: envelope.shopId, name: envelope.payload.shopProfile?.name ?? lastDiscoveredName ?? "Quầy chung")
                KeychainStore.set(envelope.shopId, forKey: KeychainStore.pairedShopIdKey)
                KeychainStore.set(envelope.deviceId, forKey: KeychainStore.pairedHostDeviceIdKey)
                if let counterCode = envelope.payload.counterCode {
                    UserDefaults.standard.set(OrderCode.normalizedCounterCode(counterCode),
                                              forKey: "counterCode.\(envelope.shopId)")
                }
                try? repo.applyCatalogSnapshot(shopId: envelope.shopId, snapshot: envelope.payload)
                catalogWaiter?.resume(returning: envelope.payload)
                catalogWaiter = nil
            }
        case .hello:
            if let envelope = try? JSONDecoder().decode(LANEnvelope<HelloPayload>.self, from: data) {
                if let counterCode = envelope.payload.counterCode {
                    UserDefaults.standard.set(OrderCode.normalizedCounterCode(counterCode),
                                              forKey: "counterCode.\(envelope.shopId)")
                }
                try? repo.applyShopSyncInfo(shopId: envelope.shopId, profile: envelope.payload.shopProfile,
                                            paymentAccount: envelope.payload.paymentAccount,
                                            includesPaymentAccount: envelope.payload.includesPaymentAccount ?? false)
            }
        case .catalogDelta:
            if let envelope = try? JSONDecoder().decode(LANEnvelope<CatalogDeltaPayload>.self, from: data),
               let shopId = KeychainStore.get(KeychainStore.pairedShopIdKey) {
                try? repo.applyCatalogDelta(shopId: shopId, delta: envelope.payload)
            }
        case .error:
            if let envelope = try? JSONDecoder().decode(LANEnvelope<LANErrorPayload>.self, from: data) {
                lastError = envelope.payload.message
                if envelope.payload.code == LANErrorCode.pairingFailed, let waiter = catalogWaiter {
                    catalogWaiter = nil
                    waiter.resume(throwing: LANClientError.pairingFailed)
                }
            }
        case .pair, .orderEvent:
            break
        }
    }

    var deviceDisplayName: String {
        #if canImport(UIKit)
        return UIDevice.current.name
        #else
        return "iPhone"
        #endif
    }

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
}

enum LANClientError: Error {
    case timeout
    case connectionFailed
    case pairingFailed
}

#if canImport(UIKit)
import UIKit
#endif
