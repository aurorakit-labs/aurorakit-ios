import XCTest
@testable import QuayTapHoa

final class Code128Tests: XCTestCase {

    func testEncodeHelloChecksum() throws {
        // Start B=104; H=40 E=37 L=44 L=44 O=47; checksum=(104+40+74+132+176+235)%103=40; Stop=106.
        XCTAssertEqual(try Code128.encode("HELLO"), [104, 40, 37, 44, 44, 47, 40, 106])
    }

    func testEncodeNumericUsesCodeC() throws {
        // "000001": Start C=105, 00, 00, 01; checksum=(105+0+0+3)%103=5; Stop=106.
        XCTAssertEqual(try Code128.encode("000001"), [105, 0, 0, 1, 5, 106])
    }

    func testEncodeOddDigits() throws {
        // "12345": Start C, 12, 34, Code B(100), '5'=21; checksum=(105+12+68+300+84)%103=569%103=54.
        XCTAssertEqual(try Code128.encode("12345"), [105, 12, 34, 100, 21, 54, 106])
    }

    func testModulesWidth() throws {
        let modules = try Code128.modules(for: "000001")
        // 5 ký tự × 11 module + stop 13 module = 68.
        XCTAssertEqual(modules.count, 68)
        XCTAssertEqual(modules.first, true)
    }

    func testEmptyAndUnsupportedRejected() {
        XCTAssertThrowsError(try Code128.encode(""))
        XCTAssertThrowsError(try Code128.encode("Mì"))
    }

    func testScanRepeatGuard() {
        var scanGuard = ScanRepeatGuard()
        XCTAssertTrue(scanGuard.accept(code: "000001"))
        XCTAssertFalse(scanGuard.accept(code: "000001")) // còn trong khung: khóa lặp
        scanGuard.codeLeftFrame()
        XCTAssertTrue(scanGuard.accept(code: "000001")) // rời khung rồi quay lại: cho quét
        XCTAssertTrue(scanGuard.accept(code: "000002"))
    }
}
