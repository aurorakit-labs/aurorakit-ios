import XCTest
@testable import QuayTapHoa

/// Yêu cầu 19/12: in bill (tự động sau thanh toán hoặc bấm In bill) mà chưa kết
/// nối máy in bill nào thì hiện popup tìm máy in; không kết nối được thì không
/// in và báo chưa kết nối được máy in bill nào. Phân loại kết quả in quyết định
/// giao diện mở popup hay báo lỗi, nên khóa bằng test.
final class PrintGateTests: XCTestCase {

    func testNoPrinterConfiguredOpensSearch() {
        XCTAssertEqual(AppStore.classifyPrintAttempt(hadCandidates: false, statuses: []),
                       .noPrinterConfigured,
                       "Chưa có hồ sơ máy in nào: phải mở popup tìm máy in")
    }

    func testAllPrintersUnreachableOpensSearch() {
        XCTAssertEqual(AppStore.classifyPrintAttempt(hadCandidates: true, statuses: [.failed, .failed]),
                       .allPrintersUnreachable,
                       "Mọi máy đã lưu đều lỗi kết nối trước khi gửi: mở popup tìm/kết nối lại")
    }

    func testSentOnFallbackPrinterCountsAsPrinted() {
        XCTAssertEqual(AppStore.classifyPrintAttempt(hadCandidates: true, statuses: [.failed, .sent]),
                       .printed)
    }

    func testUnknownResultDoesNotOpenSearch() {
        XCTAssertEqual(AppStore.classifyPrintAttempt(hadCandidates: true, statuses: [.unknown]),
                       .unknownResult,
                       "Chưa rõ kết quả (có thể đã in một phần): không mở popup in lại để tránh in trùng")
        XCTAssertEqual(AppStore.classifyPrintAttempt(hadCandidates: true, statuses: [.failed, .unknown]),
                       .unknownResult)
    }

    func testSentDominatesEarlierFailures() {
        XCTAssertEqual(AppStore.classifyPrintAttempt(hadCandidates: true, statuses: [.sent]),
                       .printed)
    }
}
