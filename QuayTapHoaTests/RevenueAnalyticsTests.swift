import XCTest
@testable import QuayTapHoa

/// Dashboard doanh thu: đối chiếu bộ đơn mẫu có tổng biết trước,
/// mốc đổi ngày/tuần/tháng/năm, kỳ trống, đơn hủy, nhiều shop, so sánh cùng thời điểm.
final class RevenueAnalyticsTests: XCTestCase {
    private let tz = "Asia/Ho_Chi_Minh"

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 10, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: tz)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private var sequence = 0
    private func order(shopId: String = "shop-a", at: Date, total: Int64,
                       status: OrderStatus = .paid, counter: String = "Q01",
                       method: PaymentMethod = .cash,
                       lines: [(String, Int64, Int64)] = []) -> OrderDetail {
        sequence += 1
        let businessDate = TimeUtil.businessDate(for: at, timezoneId: tz)
        let order = Order(shopId: shopId, deviceId: "dev-\(counter)", receiptNumber: Int64(sequence),
                          counterCode: counter, status: status,
                          subtotalVnd: total, discountVnd: 0, totalVnd: total,
                          paymentMethod: method,
                          checkoutAttemptId: "attempt-\(sequence)",
                          createdAtUtc: Int64(at.timeIntervalSince1970 * 1000),
                          businessDate: businessDate)
        let orderLines = lines.map { name, qty, lineTotal in
            OrderLine(orderId: order.id, productId: "p-\(name)", productNameSnapshot: name,
                      barcodeSnapshot: nil, unitPriceVnd: qty > 0 ? lineTotal / qty : lineTotal,
                      quantity: qty, lineTotalVnd: lineTotal)
        }
        return OrderDetail(order: order, lines: orderLines)
    }

    /// Ngày: tổng biết trước, đơn hủy không tính doanh thu, TB/đơn làm tròn gần nhất.
    func testDaySummaryKnownTotalsAndCancelledExcluded() {
        let orders = [
            order(at: date(2026, 12, 14, 9), total: 57_500),
            order(at: date(2026, 12, 14, 15), total: 42_500),
            order(at: date(2026, 12, 14, 16), total: 999_000, status: .cancelled),
            order(at: date(2026, 12, 13, 23, 59), total: 100_000),
        ]
        let summary = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .day,
                                                 anchor: date(2026, 12, 14), now: date(2026, 12, 20), timezoneId: tz)
        XCTAssertEqual(summary.revenueVnd, 100_000)
        XCTAssertEqual(summary.paidOrderCount, 2)
        XCTAssertEqual(summary.cancelledCount, 1)
        XCTAssertEqual(summary.averageOrderVnd, 50_000)
        XCTAssertEqual(summary.previousRevenueVnd, 100_000)
        XCTAssertEqual(summary.deltaPercent, 0)
        XCTAssertFalse(summary.isPartialComparison)
        XCTAssertEqual(summary.trend.count, 24)
        XCTAssertEqual(summary.trend.reduce(0) { $0 + $1.revenueVnd }, 100_000)
        XCTAssertEqual(summary.trend[9].revenueVnd, 57_500)
        XCTAssertEqual(summary.trend[15].revenueVnd, 42_500)
    }

    /// Mốc đổi ngày: 23:59 thuộc hôm trước, 00:01 thuộc hôm sau (múi giờ shop).
    func testDayBoundary() {
        let orders = [
            order(at: date(2026, 12, 14, 23, 59), total: 10_000),
            order(at: date(2026, 12, 15, 0, 1), total: 20_000),
        ]
        let day14 = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .day,
                                               anchor: date(2026, 12, 14), now: date(2026, 12, 20), timezoneId: tz)
        XCTAssertEqual(day14.revenueVnd, 10_000)
        let day15 = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .day,
                                               anchor: date(2026, 12, 15), now: date(2026, 12, 20), timezoneId: tz)
        XCTAssertEqual(day15.revenueVnd, 20_000)
    }

    /// Tuần bắt đầu thứ Hai: Chủ nhật 13/12 thuộc tuần trước, thứ Hai 14/12 mở tuần mới.
    func testWeekStartsMonday() {
        let range = RevenueAnalytics.range(period: .week, anchor: date(2026, 12, 16), timezoneId: tz)
        XCTAssertEqual(range.startBusinessDate, "2026-12-14")
        XCTAssertEqual(range.endBusinessDate, "2026-12-20")

        let orders = [
            order(at: date(2026, 12, 13, 12), total: 30_000), // Chủ nhật: tuần trước
            order(at: date(2026, 12, 14, 8), total: 40_000),
            order(at: date(2026, 12, 20, 21), total: 50_000),
            order(at: date(2026, 12, 21, 8), total: 60_000), // tuần sau
        ]
        let summary = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .week,
                                                 anchor: date(2026, 12, 16), now: date(2026, 12, 28), timezoneId: tz)
        XCTAssertEqual(summary.revenueVnd, 90_000)
        XCTAssertEqual(summary.previousRevenueVnd, 30_000)
        XCTAssertEqual(summary.deltaPercent ?? 0, 200, accuracy: 0.001)
        XCTAssertEqual(summary.trend.count, 7)
        XCTAssertEqual(summary.trend[0].revenueVnd, 40_000)
        XCTAssertEqual(summary.trend[6].revenueVnd, 50_000)
    }

    /// Mốc đổi tháng/năm và số cột biểu đồ tháng.
    func testMonthAndYearBoundaries() {
        let orders = [
            order(at: date(2026, 12, 31, 23, 30), total: 70_000),
            order(at: date(2027, 1, 1, 0, 30), total: 80_000),
            order(at: date(2026, 2, 28, 12), total: 90_000),
        ]
        let december = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .month,
                                                  anchor: date(2026, 12, 15), now: date(2027, 2, 1), timezoneId: tz)
        XCTAssertEqual(december.revenueVnd, 70_000)
        XCTAssertEqual(december.trend.count, 31)

        let february = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .month,
                                                  anchor: date(2026, 2, 10), now: date(2027, 2, 1), timezoneId: tz)
        XCTAssertEqual(february.revenueVnd, 90_000)
        XCTAssertEqual(february.trend.count, 28)

        let year2026 = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .year,
                                                  anchor: date(2026, 6, 1), now: date(2027, 2, 1), timezoneId: tz)
        XCTAssertEqual(year2026.revenueVnd, 160_000)
        XCTAssertEqual(year2026.trend.count, 12)
        XCTAssertEqual(year2026.trend[11].revenueVnd, 70_000)
        XCTAssertEqual(year2026.trend[1].revenueVnd, 90_000)
    }

    /// Kỳ trống và kỳ trước bằng 0: không % vô hạn.
    func testEmptyPeriodAndZeroPrevious() {
        let empty = RevenueAnalytics.summarize(orders: [], shopId: "shop-a", period: .day,
                                               anchor: date(2026, 12, 14), now: date(2026, 12, 20), timezoneId: tz)
        XCTAssertEqual(empty.revenueVnd, 0)
        XCTAssertEqual(empty.averageOrderVnd, 0)
        XCTAssertNil(empty.deltaPercent)

        let orders = [order(at: date(2026, 12, 14, 9), total: 10_000)]
        let summary = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .day,
                                                 anchor: date(2026, 12, 14), now: date(2026, 12, 20), timezoneId: tz)
        XCTAssertNil(summary.deltaPercent)
        XCTAssertEqual(summary.deltaVnd, 10_000)
    }

    /// Kỳ đang diễn ra: kỳ trước chỉ tính tới cùng thời điểm đã trôi qua.
    func testPartialComparisonUsesSameElapsed() {
        let now = date(2026, 12, 14, 12, 0) // trưa thứ Hai
        let orders = [
            order(at: date(2026, 12, 14, 9), total: 50_000),   // hôm nay sáng
            order(at: date(2026, 12, 13, 9), total: 40_000),   // hôm qua sáng (trong phần so sánh)
            order(at: date(2026, 12, 13, 20), total: 90_000),  // hôm qua tối (ngoài phần so sánh)
        ]
        let summary = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .day,
                                                 anchor: now, now: now, timezoneId: tz)
        XCTAssertTrue(summary.isPartialComparison)
        XCTAssertEqual(summary.previousRevenueVnd, 40_000)
        XCTAssertEqual(summary.deltaPercent ?? 0, 25, accuracy: 0.001)
    }

    /// Không trộn dữ liệu giữa các shop.
    func testMultiShopIsolation() {
        let orders = [
            order(shopId: "shop-a", at: date(2026, 12, 14, 9), total: 10_000),
            order(shopId: "shop-b", at: date(2026, 12, 14, 9), total: 777_000),
        ]
        let summaryA = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .day,
                                                  anchor: date(2026, 12, 14), now: date(2026, 12, 20), timezoneId: tz)
        XCTAssertEqual(summaryA.revenueVnd, 10_000)
        let summaryB = RevenueAnalytics.summarize(orders: orders, shopId: "shop-b", period: .day,
                                                  anchor: date(2026, 12, 14), now: date(2026, 12, 20), timezoneId: tz)
        XCTAssertEqual(summaryB.revenueVnd, 777_000)
    }

    /// Phân tích: sản phẩm bán chạy theo doanh thu, theo quầy, theo phương thức thanh toán.
    func testBreakdowns() {
        let orders = [
            order(at: date(2026, 12, 14, 9), total: 57_500, counter: "Q01", method: .cash,
                  lines: [("Mì Hảo Hảo", 5, 22_500), ("Coca-Cola", 2, 20_000), ("Oreo", 1, 15_000)]),
            order(at: date(2026, 12, 14, 10), total: 42_500, counter: "Q02", method: .vietqr,
                  lines: [("Mì Hảo Hảo", 5, 22_500), ("Coca-Cola", 2, 20_000)]),
            order(at: date(2026, 12, 14, 11), total: 10_000, status: .cancelled, counter: "Q02", method: .vietqr,
                  lines: [("Oreo", 1, 15_000)]),
        ]
        let summary = RevenueAnalytics.summarize(orders: orders, shopId: "shop-a", period: .day,
                                                 anchor: date(2026, 12, 14), now: date(2026, 12, 20), timezoneId: tz)
        XCTAssertEqual(summary.topProducts.first?.name, "Mì Hảo Hảo")
        XCTAssertEqual(summary.topProducts.first?.quantity, 10)
        XCTAssertEqual(summary.topProducts.first?.revenueVnd, 45_000)
        XCTAssertEqual(summary.topProducts.count, 3) // đơn hủy không đóng góp Oreo thêm
        XCTAssertEqual(summary.byCounter.map(\.counterCode), ["Q01", "Q02"])
        XCTAssertEqual(summary.byCounter.first?.revenueVnd, 57_500)
        XCTAssertEqual(summary.byPaymentMethod.map(\.method), [.cash, .vietqr])
        XCTAssertEqual(summary.byPaymentMethod.last?.revenueVnd, 42_500)
    }

    /// Chuyển kỳ trước/sau giữ đúng mốc.
    func testShiftedRange() {
        let december = RevenueAnalytics.range(period: .month, anchor: date(2026, 12, 15), timezoneId: tz)
        let january = RevenueAnalytics.shiftedRange(december, by: 1, timezoneId: tz)
        XCTAssertEqual(january.startBusinessDate, "2027-01-01")
        XCTAssertEqual(january.endBusinessDate, "2027-01-31")
        let november = RevenueAnalytics.shiftedRange(december, by: -1, timezoneId: tz)
        XCTAssertEqual(november.startBusinessDate, "2026-11-01")
        XCTAssertEqual(november.endBusinessDate, "2026-11-30")
    }
}
