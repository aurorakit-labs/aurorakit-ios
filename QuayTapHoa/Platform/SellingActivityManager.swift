import Foundation
import ActivityKit
import os

/// Quản lý Live Activity "Đang bán hàng": chủ shop bật/tắt trong app.
/// Cập nhật sau mỗi lần ghi widget snapshot (đơn mới, hủy đơn, nhận đơn LAN).
/// Kết thúc khi tắt tay, đổi shop, hoặc sang ngày kinh doanh mới.
@MainActor
enum SellingActivityManager {
    private static let log = Logger(subsystem: "com.tuanld.quaytaphoa.app", category: "SellingActivity")

    static var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    static var activeActivity: Activity<SellingActivityAttributes>? {
        Activity<SellingActivityAttributes>.activities.first { $0.activityState == .active }
    }

    static var isActive: Bool { activeActivity != nil }

    /// Bắt đầu hoạt động cho shop hiện tại. Trả false kèm lý do nếu hệ thống chưa cho phép.
    @discardableResult
    static func start(snapshot: WidgetSnapshot, timezoneId: String) -> Bool {
        guard isSupported else {
            log.error("Live Activity chưa được hệ thống cho phép")
            return false
        }
        if let existing = activeActivity, existing.attributes.shopId == snapshot.shopId {
            update(snapshot: snapshot, timezoneId: timezoneId)
            return true
        }
        endAll()
        let attributes = SellingActivityAttributes(shopId: snapshot.shopId, shopName: snapshot.shopName, timezoneId: timezoneId)
        let state = contentState(from: snapshot)
        let content = ActivityContent(state: state, staleDate: endOfBusinessDay(timezoneId: timezoneId))
        do {
            _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
            log.info("Đã bắt đầu Live Activity Đang bán hàng")
            return true
        } catch {
            log.error("Không bắt đầu được Live Activity: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Cập nhật khi có snapshot mới; sang ngày kinh doanh mới thì kết thúc hoạt động cũ.
    static func update(snapshot: WidgetSnapshot) {
        guard let activity = activeActivity else { return }
        guard activity.attributes.shopId == snapshot.shopId else {
            endAll()
            return
        }
        if activity.content.state.businessDate != snapshot.businessDate {
            endAll()
            return
        }
        let content = ActivityContent(state: contentState(from: snapshot),
                                      staleDate: endOfBusinessDay(timezoneId: activity.attributes.timezoneId))
        Task { await activity.update(content) }
    }

    static func endAll() {
        for activity in Activity<SellingActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private static func contentState(from snapshot: WidgetSnapshot) -> SellingActivityAttributes.ContentState {
        SellingActivityAttributes.ContentState(
            revenueVnd: snapshot.revenueVnd,
            orderCount: snapshot.orderCount,
            updatedAtUtc: snapshot.updatedAtUtc,
            dailyRevenues: SellingActivityAttributes.ContentState.normalizedSeries(
                snapshot.dailyRevenues, todayRevenue: snapshot.revenueVnd),
            businessDate: snapshot.businessDate)
    }

    /// Cuối ngày kinh doanh theo múi giờ shop: sau mốc này hệ thống coi dữ liệu là cũ.
    private static func endOfBusinessDay(timezoneId: String) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timezoneId) ?? .current
        let start = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .day, value: 1, to: start) ?? Date().addingTimeInterval(3600)
    }
}
