import XCTest
import Network
@testable import QuayTapHoa

/// Hồi quy mục in ấn 15/12: XP-Q200 (máy 80mm) từng bị suy khổ 58mm khiến phiếu K80
/// dựng 384 dot; quét lại máy đã lưu từng tạo hồ sơ mới làm mất cấu hình khổ giấy.
final class PrinterProfileTests: XCTestCase {

    func testInferredPaperWidth() {
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "XP-Q200 Test", transport: "lan"), 80,
                       "XP-Q200 là máy 80mm, không được suy thành 58mm")
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "XP-80C", transport: "lan"), 80)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "POS-58", transport: "ble"), 58)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "MTP-2", transport: "ble"), 58)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "POS-580", transport: "ble"), 58,
                       "POS-580 chứa dãy 80 nhưng là máy 58mm")
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "Máy in lạ", transport: "lan"), 80)
        XCTAssertEqual(PrinterProfile.inferredPaperWidthMm(name: "Máy in lạ", transport: "ble"), 58)
    }

    func testResolvedPrintDots() {
        var profile = PrinterProfile(shopId: "s1", displayName: "XP-Q200 Test", paperWidthMm: 80,
                                     transport: "lan", host: "192.168.1.16", port: 9100)
        XCTAssertEqual(profile.resolvedPrintDots, 576, "K80 mặc định 576 dot")
        profile.printableDots = 512
        XCTAssertEqual(profile.resolvedPrintDots, 512, "K80 đầu in 512 dot giữ nguyên lựa chọn")
        profile.printableDots = 999
        XCTAssertEqual(profile.resolvedPrintDots, 576, "Giá trị lạ rơi về mặc định theo khổ giấy")
        profile.paperWidthMm = 58
        profile.printableDots = 0
        XCTAssertEqual(profile.resolvedPrintDots, 384, "K58 mặc định 384 dot")
    }

    func testRescanMatchesSavedProfileAndKeepsPaperWidth() {
        let saved = PrinterProfile(shopId: "s1", displayName: "XP-Q200 Test", paperWidthMm: 80,
                                   printableDots: 512, transport: "lan", host: "192.168.1.16", port: 9100)
        XCTAssertTrue(saved.matchesDiscovered(transport: "lan", host: "192.168.1.16", port: 9100, peripheralIdentifier: nil))
        XCTAssertFalse(saved.matchesDiscovered(transport: "lan", host: "192.168.1.17", port: 9100, peripheralIdentifier: nil))
        XCTAssertFalse(saved.matchesDiscovered(transport: "ble", host: nil, port: 9100, peripheralIdentifier: "ABC"))
        // Quét lại cùng máy mở hồ sơ đã lưu: khổ giấy/vùng in giữ nguyên, không suy lại.
        XCTAssertEqual(saved.paperWidthMm, 80)
        XCTAssertEqual(saved.resolvedPrintDots, 512)

        let ble = PrinterProfile(shopId: "s1", displayName: "POS-58", paperWidthMm: 58,
                                 transport: "ble", peripheralIdentifier: "ABC-123")
        XCTAssertTrue(ble.matchesDiscovered(transport: "ble", host: nil, port: 9100, peripheralIdentifier: "abc-123"))
        XCTAssertFalse(ble.matchesDiscovered(transport: "ble", host: nil, port: 9100, peripheralIdentifier: "XYZ"))
    }

    /// Transport LAN phải giao đủ byte: bắt bằng NWListener trong test, so byte và hash hai đầu.
    @MainActor
    func testLANTransportDeliversExactBytes() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let received = ManagedBuffer()
        let accepted = expectation(description: "listener nhận kết nối")
        listener.newConnectionHandler = { connection in
            accepted.fulfill()
            connection.start(queue: .main)
            func receive() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, _ in
                    if let data { received.append(data) }
                    if isComplete {
                        received.finish()
                    } else {
                        receive()
                    }
                }
            }
            receive()
        }
        let ready = expectation(description: "listener sẵn sàng")
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.fulfill() }
        }
        listener.start(queue: .main)
        await fulfillment(of: [ready], timeout: 5)
        guard let port = listener.port else {
            XCTFail("NWListener không có cổng")
            return
        }

        // Payload cỡ phiếu K80 thật (hơn 34KB) để đi qua nhiều khối gửi 16KB.
        let payload = Data((0..<70_000).map { UInt8($0 % 251) })
        let transport = LANPrinterTransport()
        let result = await transport.send(data: payload, host: "127.0.0.1", port: Int64(port.rawValue))
        switch result {
        case .success: break
        case .failure(let error): XCTFail("Gửi LAN thất bại: \(error)")
        }
        await fulfillment(of: [accepted], timeout: 5)
        let got = await received.waitForFinish(timeout: 5)
        listener.cancel()
        XCTAssertEqual(got.count, payload.count, "Số byte nhận được phải bằng số byte gửi")
        XCTAssertEqual(got, payload, "Byte nhận được phải khớp từng byte với payload gửi")
    }
}

/// Bộ đệm nhận dữ liệu cho test transport (chạy trên main queue của listener).
@MainActor
final class ManagedBuffer {
    private var data = Data()
    private var finished = false
    private var waiters: [CheckedContinuation<Data, Never>] = []

    func append(_ chunk: Data) { data.append(chunk) }

    func finish() {
        finished = true
        let pending = waiters
        waiters = []
        for waiter in pending { waiter.resume(returning: data) }
    }

    func waitForFinish(timeout: TimeInterval) async -> Data {
        if finished { return data }
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if !self.finished { self.finish() }
            }
        }
    }
}
