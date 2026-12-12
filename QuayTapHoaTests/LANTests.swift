import XCTest
@testable import QuayTapHoa

final class LANTests: XCTestCase {

    func testFramingRoundTrip() throws {
        let envelope = LANEnvelope(messageType: .hello, shopId: "shop-1", deviceId: "dev-1",
                                   payload: HelloPayload(deviceName: "iPhone", appVersion: "1.0", lastCatalogRevision: 3))
        var buffer = try LANFraming.encode(envelope)
        let frame = try XCTUnwrap(try LANFraming.decodeFrame(from: &buffer))
        XCTAssertTrue(buffer.isEmpty)
        let decoded = try JSONDecoder().decode(LANEnvelope<HelloPayload>.self, from: frame)
        XCTAssertEqual(decoded.payload.lastCatalogRevision, 3)
        XCTAssertEqual(decoded.protocolVersion, 1)
    }

    func testFramingPartialAndTooLarge() throws {
        var buffer = Data([0, 0, 0, 10, 65, 66]) // khai 10 byte, mới có 2
        XCTAssertNil(try LANFraming.decodeFrame(from: &buffer))
        var huge = Data([0xFF, 0xFF, 0xFF, 0xFF])
        XCTAssertThrowsError(try LANFraming.decodeFrame(from: &huge)) { error in
            XCTAssertEqual(error as? LANFramingError, .messageTooLarge)
        }
    }

    func testVersionMismatchRejected() throws {
        let json = Data(#"{"protocolVersion":99,"messageType":"hello"}"#.utf8)
        XCTAssertThrowsError(try LANFraming.parseHeader(json)) { error in
            XCTAssertEqual(error as? LANFramingError, .versionMismatch)
        }
        XCTAssertThrowsError(try LANFraming.parseHeader(Data("[]".utf8))) { error in
            XCTAssertEqual(error as? LANFramingError, .schemaError)
        }
    }

    func testBackoffSchedule() {
        XCTAssertEqual(LANProtocol.backoffSeconds(attempt: 1), 2)
        XCTAssertEqual(LANProtocol.backoffSeconds(attempt: 2), 5)
        XCTAssertEqual(LANProtocol.backoffSeconds(attempt: 3), 10)
        XCTAssertEqual(LANProtocol.backoffSeconds(attempt: 4), 30)
        XCTAssertEqual(LANProtocol.backoffSeconds(attempt: 9), 60)
    }

    func testInviteCodeLifecycle() {
        var manager = InviteCodeManager()
        let code = manager.issue(nowMs: 1_000_000, randomDigits: { "123456" })
        XCTAssertEqual(code, "123456")
        XCTAssertEqual(manager.verify("000000", nowMs: 1_001_000), .wrongCode)
        XCTAssertEqual(manager.verify("123456", nowMs: 1_002_000), .ok)
        XCTAssertEqual(manager.verify("123456", nowMs: 1_003_000), .noActiveCode)
    }

    func testInviteCodeExpiryAndLockout() {
        var manager = InviteCodeManager()
        _ = manager.issue(nowMs: 0, randomDigits: { "654321" })
        XCTAssertEqual(manager.verify("654321", nowMs: InviteCodeManager.validityMs + 1), .expired)

        var locking = InviteCodeManager()
        _ = locking.issue(nowMs: 0, randomDigits: { "111111" })
        for _ in 0..<4 {
            XCTAssertEqual(locking.verify("222222", nowMs: 1000), .wrongCode)
        }
        XCTAssertEqual(locking.verify("222222", nowMs: 1000), .locked)
        XCTAssertEqual(locking.verify("111111", nowMs: 2000), .noActiveCode)
    }

    func testCatalogSnapshotApplyAndDeltaRevisionGuard() throws {
        let db = try AppDatabase(inMemory: true)
        let repo = StoreRepository(db: db)
        let shop = try repo.createShop(name: "Tạp hóa Minh Anh")
        let snapshot = CatalogSnapshotPayload(revision: 7, products: [
            CatalogProductDTO(id: "p1", name: "Mì Hảo Hảo", priceVnd: 4500, barcodes: ["000001"], isHidden: false, revision: 1),
        ])
        try repo.applyCatalogSnapshot(shopId: shop.id, snapshot: snapshot)
        XCTAssertEqual(try repo.lookupBarcode(shopId: shop.id, code: "000001")?.product.name, "Mì Hảo Hảo")
        XCTAssertEqual(try repo.shop(id: shop.id)?.catalogRevision, 7)

        // Delta thiếu mốc nền (fromRevision != revision hiện tại) phải bị từ chối để xin snapshot.
        let badDelta = CatalogDeltaPayload(fromRevision: 3, toRevision: 8, changes: [])
        XCTAssertThrowsError(try repo.applyCatalogDelta(shopId: shop.id, delta: badDelta))

        let delta = CatalogDeltaPayload(fromRevision: 7, toRevision: 8, changes: [
            CatalogChangeDTO(productId: "p1", deleted: false,
                             product: CatalogProductDTO(id: "p1", name: "Mì Hảo Hảo", priceVnd: 5000,
                                                        barcodes: ["000001"], isHidden: false, revision: 2)),
        ])
        try repo.applyCatalogDelta(shopId: shop.id, delta: delta)
        XCTAssertEqual(try repo.lookupBarcode(shopId: shop.id, code: "000001")?.product.priceVnd, 5000)
        XCTAssertEqual(try repo.shop(id: shop.id)?.catalogRevision, 8)
    }

    func testRevokedDeviceDataKept() throws {
        let db = try AppDatabase(inMemory: true)
        let repo = StoreRepository(db: db)
        let shop = try repo.createShop(name: "Tạp hóa Minh Anh")
        let device = DeviceRecord(id: "staff-1", shopId: shop.id, displayName: "iPhone nhân viên",
                                  role: .staff, publicKeyFingerprint: "ABCD-1234")
        try repo.upsertDevice(device)
        try repo.revokeDevice(id: "staff-1")
        let revoked = try XCTUnwrap(try repo.device(id: "staff-1"))
        XCTAssertNotNil(revoked.revokedAtUtc)
    }
}
