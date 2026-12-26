import XCTest
@testable import QuayTapHoa

/// Ba trường hợp StoreKit trả kết quả khi tải gói Pro + request chồng nhau.
final class ProLoadFlowTests: XCTestCase {
    func testProductFoundShowsAvailableWithPrice() {
        var flow = ProLoadFlow()
        let generation = flow.beginRequest()
        XCTAssertTrue(flow.isLoading)
        XCTAssertTrue(flow.apply(generation: generation, productCount: 1, displayPrice: "49.000 ₫"))
        XCTAssertEqual(flow.state, .available(displayPrice: "49.000 ₫"))
        XCTAssertFalse(flow.isLoading)
    }

    func testEmptyProductListIsNotFoundNotLoading() {
        var flow = ProLoadFlow()
        let generation = flow.beginRequest()
        XCTAssertTrue(flow.apply(generation: generation, productCount: 0, displayPrice: nil))
        XCTAssertEqual(flow.state, .notFound)
        XCTAssertFalse(flow.isLoading)
    }

    func testRequestFailureIsFailedNotLoading() {
        var flow = ProLoadFlow()
        let generation = flow.beginRequest()
        XCTAssertTrue(flow.applyFailure(generation: generation))
        XCTAssertEqual(flow.state, .failed)
        XCTAssertFalse(flow.isLoading)
    }

    func testStaleRequestDoesNotOverwriteNewerResult() {
        var flow = ProLoadFlow()
        let oldGeneration = flow.beginRequest()
        let newGeneration = flow.beginRequest()
        XCTAssertTrue(flow.apply(generation: newGeneration, productCount: 1, displayPrice: "49.000 ₫"))
        // Request cũ kết thúc muộn với danh sách rỗng: không được ghi đè.
        XCTAssertFalse(flow.apply(generation: oldGeneration, productCount: 0, displayPrice: nil))
        XCTAssertEqual(flow.state, .available(displayPrice: "49.000 ₫"))
        XCTAssertFalse(flow.applyFailure(generation: oldGeneration))
        XCTAssertEqual(flow.state, .available(displayPrice: "49.000 ₫"))
    }

    func testRetryAfterNotFoundCanSucceed() {
        var flow = ProLoadFlow()
        let first = flow.beginRequest()
        flow.apply(generation: first, productCount: 0, displayPrice: nil)
        XCTAssertEqual(flow.state, .notFound)
        let second = flow.beginRequest()
        XCTAssertTrue(flow.isLoading)
        flow.apply(generation: second, productCount: 1, displayPrice: "49.000 ₫")
        XCTAssertEqual(flow.state, .available(displayPrice: "49.000 ₫"))
    }
}
