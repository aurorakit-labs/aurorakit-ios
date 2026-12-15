import Foundation
import ActivityKit

/// Live Activity "Đang bán hàng" (Figma node 57-30/57-35): chỉ chạy khi chủ shop
/// chủ động bật trong app, cập nhật sau mỗi đơn, kết thúc khi chủ shop tắt
/// hoặc hết ngày kinh doanh. File này dùng chung cho app và widget extension.
struct SellingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var revenueVnd: Int64
        var orderCount: Int64
        var updatedAtUtc: Int64
        /// Doanh thu 7 ngày (cũ → mới, phần tử cuối là hôm nay).
        var dailyRevenues: [Int64]
        var businessDate: String
    }

    var shopId: String
    var shopName: String
    var timezoneId: String
}

extension SellingActivityAttributes.ContentState {
    /// Chuẩn hóa chuỗi 7 ngày: thiếu thì đệm 0 ở đầu, thừa thì lấy 7 ngày cuối.
    static func normalizedSeries(_ values: [Int64], todayRevenue: Int64) -> [Int64] {
        if values.count == 7 { return values }
        if values.count > 7 { return Array(values.suffix(7)) }
        var padded = Array(repeating: Int64(0), count: 7 - values.count)
        padded.append(contentsOf: values)
        if values.isEmpty { padded[6] = todayRevenue }
        return padded
    }
}
