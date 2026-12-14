import Foundation

/// Tổng hợp doanh thu dùng chung cho Trang chủ, màn Doanh thu và widget.
///
/// Quy tắc tính (thống nhất với dayRevenue hiện có):
/// - Chỉ đơn `paid` tính vào doanh thu/số đơn; đơn `cancelled` đếm riêng, không cộng doanh thu.
/// - App không lưu giá vốn nên không tính lợi nhuận.
/// - Tuần bắt đầu thứ Hai (thói quen bán lẻ Việt Nam), theo múi giờ của shop.
/// - Kỳ đang diễn ra so với cùng phần thời gian đã trôi qua của kỳ trước;
///   kỳ trước bằng 0 thì không hiển thị % (deltaPercent = nil).
/// - Không trộn dữ liệu giữa các shop: summarize tự lọc theo shopId.
public enum RevenuePeriod: String, CaseIterable, Sendable {
    case day
    case week
    case month
    case year

    public var title: String {
        switch self {
        case .day: return "Ngày"
        case .week: return "Tuần"
        case .month: return "Tháng"
        case .year: return "Năm"
        }
    }
}

public struct RevenuePeriodRange: Equatable, Sendable {
    public var period: RevenuePeriod
    /// Đầu kỳ (00:00 theo múi giờ shop) và cuối kỳ (đầu kỳ sau, không bao gồm).
    public var start: Date
    public var end: Date
    public var startBusinessDate: String
    public var endBusinessDate: String
    public var label: String

    public func contains(_ date: Date) -> Bool { date >= start && date < end }
}

public struct RevenueTrendBucket: Equatable, Sendable {
    public var label: String
    public var revenueVnd: Int64
    public var orderCount: Int64
}

public struct RevenueProductRank: Equatable, Sendable {
    public var name: String
    public var quantity: Int64
    public var revenueVnd: Int64
}

public struct RevenueCounterRank: Equatable, Sendable {
    public var counterCode: String
    public var revenueVnd: Int64
    public var orderCount: Int64
}

public struct RevenuePaymentRank: Equatable, Sendable {
    public var method: PaymentMethod
    public var revenueVnd: Int64
    public var orderCount: Int64
}

public struct RevenueSummary: Equatable, Sendable {
    public var range: RevenuePeriodRange
    public var revenueVnd: Int64
    public var paidOrderCount: Int64
    public var cancelledCount: Int64
    public var averageOrderVnd: Int64
    public var previousRevenueVnd: Int64
    public var previousPaidOrderCount: Int64
    public var deltaVnd: Int64
    /// nil khi kỳ trước bằng 0 (không hiển thị % vô hạn).
    public var deltaPercent: Double?
    /// true khi kỳ hiện tại chưa kết thúc và phần so sánh là cùng thời gian đã trôi qua.
    public var isPartialComparison: Bool
    public var trend: [RevenueTrendBucket]
    public var topProducts: [RevenueProductRank]
    public var byCounter: [RevenueCounterRank]
    public var byPaymentMethod: [RevenuePaymentRank]
}

public enum RevenueAnalytics {
    public static func calendar(timezoneId: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timezoneId) ?? TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        calendar.firstWeekday = 2 // Thứ Hai
        calendar.locale = Locale(identifier: "vi_VN")
        return calendar
    }

    public static func range(period: RevenuePeriod, anchor: Date, timezoneId: String) -> RevenuePeriodRange {
        let calendar = calendar(timezoneId: timezoneId)
        let start: Date
        let end: Date
        let label: String
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = Locale(identifier: "vi_VN")

        switch period {
        case .day:
            start = calendar.startOfDay(for: anchor)
            end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            dayFormatter.dateFormat = "EEEE, d/M/yyyy"
            label = dayFormatter.string(from: start).capitalizedFirstLetter
        case .week:
            let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: anchor)
            start = calendar.date(from: components) ?? calendar.startOfDay(for: anchor)
            end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
            dayFormatter.dateFormat = "d/M"
            let lastDay = calendar.date(byAdding: .day, value: -1, to: end) ?? end
            label = "Tuần \(dayFormatter.string(from: start)) – \(dayFormatter.string(from: lastDay))/\(calendar.component(.year, from: lastDay))"
        case .month:
            let components = calendar.dateComponents([.year, .month], from: anchor)
            start = calendar.date(from: components) ?? calendar.startOfDay(for: anchor)
            end = calendar.date(byAdding: .month, value: 1, to: start) ?? start
            dayFormatter.dateFormat = "MMMM yyyy"
            label = dayFormatter.string(from: start).capitalizedFirstLetter
        case .year:
            let components = calendar.dateComponents([.year], from: anchor)
            start = calendar.date(from: components) ?? calendar.startOfDay(for: anchor)
            end = calendar.date(byAdding: .year, value: 1, to: start) ?? start
            label = "Năm \(calendar.component(.year, from: start))"
        }

        let lastIncluded = calendar.date(byAdding: .day, value: -1, to: end) ?? start
        return RevenuePeriodRange(
            period: period, start: start, end: end,
            startBusinessDate: TimeUtil.businessDate(for: start, timezoneId: timezoneId),
            endBusinessDate: TimeUtil.businessDate(for: lastIncluded, timezoneId: timezoneId),
            label: label)
    }

    public static func previousRange(of range: RevenuePeriodRange, timezoneId: String) -> RevenuePeriodRange {
        let calendar = calendar(timezoneId: timezoneId)
        let anchor: Date
        switch range.period {
        case .day: anchor = calendar.date(byAdding: .day, value: -1, to: range.start) ?? range.start
        case .week: anchor = calendar.date(byAdding: .day, value: -7, to: range.start) ?? range.start
        case .month: anchor = calendar.date(byAdding: .month, value: -1, to: range.start) ?? range.start
        case .year: anchor = calendar.date(byAdding: .year, value: -1, to: range.start) ?? range.start
        }
        return self.range(period: range.period, anchor: anchor, timezoneId: timezoneId)
    }

    public static func shiftedRange(_ range: RevenuePeriodRange, by steps: Int, timezoneId: String) -> RevenuePeriodRange {
        let calendar = calendar(timezoneId: timezoneId)
        let anchor: Date
        switch range.period {
        case .day: anchor = calendar.date(byAdding: .day, value: steps, to: range.start) ?? range.start
        case .week: anchor = calendar.date(byAdding: .day, value: steps * 7, to: range.start) ?? range.start
        case .month: anchor = calendar.date(byAdding: .month, value: steps, to: range.start) ?? range.start
        case .year: anchor = calendar.date(byAdding: .year, value: steps, to: range.start) ?? range.start
        }
        return self.range(period: range.period, anchor: anchor, timezoneId: timezoneId)
    }

    /// Khoảng businessDate cần tải để tính cả kỳ hiện tại lẫn kỳ trước.
    public static func fetchBusinessDateRange(period: RevenuePeriod, anchor: Date, timezoneId: String)
        -> (from: String, to: String, range: RevenuePeriodRange) {
        let range = range(period: period, anchor: anchor, timezoneId: timezoneId)
        let previous = previousRange(of: range, timezoneId: timezoneId)
        return (previous.startBusinessDate, range.endBusinessDate, range)
    }

    public static func summarize(orders: [OrderDetail], shopId: String,
                                 period: RevenuePeriod, anchor: Date,
                                 now: Date = Date(), timezoneId: String) -> RevenueSummary {
        let calendar = calendar(timezoneId: timezoneId)
        let range = range(period: period, anchor: anchor, timezoneId: timezoneId)
        let previous = previousRange(of: range, timezoneId: timezoneId)

        let shopOrders = orders.filter { $0.order.shopId == shopId }
        func inRange(_ order: Order, _ r: RevenuePeriodRange) -> Bool {
            order.businessDate >= r.startBusinessDate && order.businessDate <= r.endBusinessDate
        }
        let current = shopOrders.filter { inRange($0.order, range) }
        let currentPaid = current.filter { $0.order.status == .paid }
        let cancelledCount = Int64(current.filter { $0.order.status == .cancelled }.count)

        // Kỳ đang diễn ra: kỳ trước chỉ tính tới cùng thời điểm đã trôi qua.
        let isPartial = range.contains(now)
        let previousCutoff: Date? = isPartial
            ? previous.start.addingTimeInterval(now.timeIntervalSince(range.start))
            : nil
        let previousPaid = shopOrders.filter { detail in
            guard detail.order.status == .paid, inRange(detail.order, previous) else { return false }
            if let previousCutoff {
                return Date(timeIntervalSince1970: TimeInterval(detail.order.createdAtUtc) / 1000) < previousCutoff
            }
            return true
        }

        let revenue = currentPaid.reduce(Int64(0)) { $0 + $1.order.totalVnd }
        let paidCount = Int64(currentPaid.count)
        let previousRevenue = previousPaid.reduce(Int64(0)) { $0 + $1.order.totalVnd }
        let delta = revenue - previousRevenue
        let deltaPercent: Double? = previousRevenue > 0
            ? Double(delta) / Double(previousRevenue) * 100
            : nil
        let average: Int64 = paidCount > 0 ? (revenue + paidCount / 2) / paidCount : 0

        return RevenueSummary(
            range: range,
            revenueVnd: revenue,
            paidOrderCount: paidCount,
            cancelledCount: cancelledCount,
            averageOrderVnd: average,
            previousRevenueVnd: previousRevenue,
            previousPaidOrderCount: Int64(previousPaid.count),
            deltaVnd: delta,
            deltaPercent: deltaPercent,
            isPartialComparison: isPartial,
            trend: trendBuckets(paidOrders: currentPaid, range: range, calendar: calendar),
            topProducts: topProducts(paidOrders: currentPaid),
            byCounter: byCounter(paidOrders: currentPaid),
            byPaymentMethod: byPaymentMethod(paidOrders: currentPaid))
    }

    // MARK: - Xu hướng

    private static func trendBuckets(paidOrders: [OrderDetail], range: RevenuePeriodRange,
                                     calendar: Calendar) -> [RevenueTrendBucket] {
        switch range.period {
        case .day:
            var buckets = (0..<24).map { RevenueTrendBucket(label: "\($0)h", revenueVnd: 0, orderCount: 0) }
            for detail in paidOrders {
                let date = Date(timeIntervalSince1970: TimeInterval(detail.order.createdAtUtc) / 1000)
                let hour = calendar.component(.hour, from: date)
                buckets[hour].revenueVnd += detail.order.totalVnd
                buckets[hour].orderCount += 1
            }
            return buckets
        case .week:
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "vi_VN")
            formatter.dateFormat = "EEEEE"
            var buckets: [RevenueTrendBucket] = []
            var indexByDate: [String: Int] = [:]
            for offset in 0..<7 {
                let day = calendar.date(byAdding: .day, value: offset, to: range.start) ?? range.start
                indexByDate[TimeUtil.businessDate(for: day, timezoneId: calendar.timeZone.identifier)] = offset
                buckets.append(RevenueTrendBucket(label: formatter.string(from: day), revenueVnd: 0, orderCount: 0))
            }
            for detail in paidOrders {
                if let index = indexByDate[detail.order.businessDate] {
                    buckets[index].revenueVnd += detail.order.totalVnd
                    buckets[index].orderCount += 1
                }
            }
            return buckets
        case .month:
            let daysInMonth = calendar.range(of: .day, in: .month, for: range.start)?.count ?? 30
            var buckets = (1...daysInMonth).map { RevenueTrendBucket(label: "\($0)", revenueVnd: 0, orderCount: 0) }
            for detail in paidOrders {
                let date = Date(timeIntervalSince1970: TimeInterval(detail.order.createdAtUtc) / 1000)
                let day = calendar.component(.day, from: date)
                if day >= 1, day <= daysInMonth {
                    buckets[day - 1].revenueVnd += detail.order.totalVnd
                    buckets[day - 1].orderCount += 1
                }
            }
            return buckets
        case .year:
            var buckets = (1...12).map { RevenueTrendBucket(label: "T\($0)", revenueVnd: 0, orderCount: 0) }
            for detail in paidOrders {
                let date = Date(timeIntervalSince1970: TimeInterval(detail.order.createdAtUtc) / 1000)
                let month = calendar.component(.month, from: date)
                if month >= 1, month <= 12 {
                    buckets[month - 1].revenueVnd += detail.order.totalVnd
                    buckets[month - 1].orderCount += 1
                }
            }
            return buckets
        }
    }

    // MARK: - Phân tích

    private static func topProducts(paidOrders: [OrderDetail]) -> [RevenueProductRank] {
        var byKey: [String: RevenueProductRank] = [:]
        for detail in paidOrders {
            for line in detail.lines {
                let key = line.productId ?? line.productNameSnapshot
                var rank = byKey[key] ?? RevenueProductRank(name: line.productNameSnapshot, quantity: 0, revenueVnd: 0)
                rank.quantity += line.quantity
                rank.revenueVnd += line.lineTotalVnd
                byKey[key] = rank
            }
        }
        return byKey.values
            .sorted { ($0.revenueVnd, $0.quantity) > ($1.revenueVnd, $1.quantity) }
            .prefix(5)
            .map { $0 }
    }

    private static func byCounter(paidOrders: [OrderDetail]) -> [RevenueCounterRank] {
        var byCode: [String: RevenueCounterRank] = [:]
        for detail in paidOrders {
            var rank = byCode[detail.order.counterCode]
                ?? RevenueCounterRank(counterCode: detail.order.counterCode, revenueVnd: 0, orderCount: 0)
            rank.revenueVnd += detail.order.totalVnd
            rank.orderCount += 1
            byCode[detail.order.counterCode] = rank
        }
        return byCode.values.sorted { $0.revenueVnd > $1.revenueVnd }
    }

    private static func byPaymentMethod(paidOrders: [OrderDetail]) -> [RevenuePaymentRank] {
        var byMethod: [PaymentMethod: RevenuePaymentRank] = [:]
        for detail in paidOrders {
            var rank = byMethod[detail.order.paymentMethod]
                ?? RevenuePaymentRank(method: detail.order.paymentMethod, revenueVnd: 0, orderCount: 0)
            rank.revenueVnd += detail.order.totalVnd
            rank.orderCount += 1
            byMethod[detail.order.paymentMethod] = rank
        }
        return byMethod.values.sorted { $0.revenueVnd > $1.revenueVnd }
    }
}

extension String {
    var capitalizedFirstLetter: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
