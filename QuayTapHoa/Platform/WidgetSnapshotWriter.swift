import Foundation
import WidgetKit

/// Ghi snapshot cho WidgetKit qua App Group và yêu cầu widget cập nhật sau commit/nhận đơn.
/// Lock Screen mặc định ẩn tiền (widget xử lý ở phía extension).
enum WidgetSnapshotWriter {
    static let appGroupId = "group.com.tuanld.quaytaphoa.app"
    static let snapshotKey = "widgetSnapshot"
    static let hideAmountsKey = "widgetHideAmounts"

    /// Chủ shop ẩn số tiền trên widget (Cài đặt → Widget): widget hiện
    /// "Đã ẩn số liệu" thay cho tiền/số đơn. Ghi qua App Group, widget đọc
    /// cùng khóa này; đổi giá trị là yêu cầu widget vẽ lại ngay.
    static var hideAmounts: Bool {
        get { sharedDefaults?.bool(forKey: hideAmountsKey) ?? false }
        set {
            sharedDefaults?.set(newValue, forKey: hideAmountsKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// Chỉ chạm vào App Group khi entitlement thực sự có hiệu lực trong bản build này.
    /// Tránh log CFPrefsPlistSource lặp lại khi ký bằng team chưa cấp App Group.
    private static var sharedDefaults: UserDefaults? {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) != nil else {
            return nil
        }
        return UserDefaults(suiteName: appGroupId)
    }

    static func write(_ snapshot: WidgetSnapshot) {
        if let defaults = sharedDefaults,
           let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
        // Live Activity "Đang bán hàng" (nếu chủ shop đã bật) nhận cùng snapshot này.
        // iOS 15 không có Live Activity: ghi snapshot vẫn vô hại, chỉ bỏ qua cập nhật thẻ.
        if #available(iOS 16.1, *) {
            Task { @MainActor in SellingActivityManager.update(snapshot: snapshot) }
        }
    }

    static func read() -> WidgetSnapshot? {
        guard let defaults = sharedDefaults,
              let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}
