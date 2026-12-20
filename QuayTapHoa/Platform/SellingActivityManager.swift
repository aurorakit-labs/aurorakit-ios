import Foundation
import ActivityKit
import os

/// Quản lý Live Activity "Đang bán hàng": chủ shop bật/tắt trong app.
/// Cập nhật sau mỗi lần ghi widget snapshot (đơn mới, hủy đơn, nhận đơn LAN).
/// Kết thúc khi tắt tay, đổi shop, hoặc sang ngày kinh doanh mới.
@available(iOS 16.1, *)
@MainActor
enum SellingActivityManager {
    private static let log = Logger(subsystem: "com.tuanid.quaytaphoa.app", category: "SellingActivity")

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
            update(snapshot: snapshot)
            return true
        }
        endAll()
        let attributes = SellingActivityAttributes(shopId: snapshot.shopId, shopName: snapshot.shopName, timezoneId: timezoneId)
        let state = contentState(from: snapshot)
        let staleDate = endOfBusinessDay(timezoneId: timezoneId)
        do {
            // ActivityContent chỉ có từ iOS 16.2; máy 16.1 dùng API contentState gốc.
            if #available(iOS 16.2, *) {
                let content = ActivityContent(state: state, staleDate: staleDate)
                _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
            } else {
                _ = try Activity.request(attributes: attributes, contentState: state, pushType: nil)
            }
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
        // `content` chỉ có từ iOS 16.2; máy 16.1 đọc `contentState`.
        let currentBusinessDate: String
        if #available(iOS 16.2, *) {
            currentBusinessDate = activity.content.state.businessDate
        } else {
            currentBusinessDate = activity.contentState.businessDate
        }
        if currentBusinessDate != snapshot.businessDate {
            endAll()
            return
        }
        let state = contentState(from: snapshot)
        let staleDate = endOfBusinessDay(timezoneId: activity.attributes.timezoneId)
        Task {
            if #available(iOS 16.2, *) {
                await activity.update(ActivityContent(state: state, staleDate: staleDate))
            } else {
                await activity.update(using: state)
            }
        }
    }

    static func endAll() {
        for activity in Activity<SellingActivityAttributes>.activities {
            Task {
                if #available(iOS 16.2, *) {
                    await activity.end(nil, dismissalPolicy: .immediate)
                } else {
                    await activity.end(using: activity.contentState, dismissalPolicy: .immediate)
                }
            }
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
