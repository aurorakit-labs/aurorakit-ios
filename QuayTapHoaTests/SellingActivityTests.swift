import XCTest
@testable import QuayTapHoa

/// Live Activity "Đang bán hàng": chuỗi 7 ngày cho biểu đồ phải luôn đủ 7 cột,
/// cột cuối là hôm nay, ngày trống là 0.
final class SellingActivityTests: XCTestCase {
    func testNormalizedSeries() {
        typealias State = SellingActivityAttributes.ContentState
        XCTAssertEqual(State.normalizedSeries([1, 2, 3, 4, 5, 6, 7], todayRevenue: 7), [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(State.normalizedSeries([], todayRevenue: 57_500), [0, 0, 0, 0, 0, 0, 57_500])
        XCTAssertEqual(State.normalizedSeries([10, 20], todayRevenue: 20), [0, 0, 0, 0, 0, 10, 20])
        XCTAssertEqual(State.normalizedSeries([1, 2, 3, 4, 5, 6, 7, 8, 9], todayRevenue: 9), [3, 4, 5, 6, 7, 8, 9])
    }
}
