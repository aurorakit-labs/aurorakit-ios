import Foundation
import WidgetKit

/// Ghi snapshot cho WidgetKit qua App Group và yêu cầu widget cập nhật sau commit/nhận đơn.
/// Lock Screen mặc định ẩn tiền (widget xử lý ở phía extension).
enum WidgetSnapshotWriter {
    static let appGroupId = "group.com.quaytaphoa.app"
    static let snapshotKey = "widgetSnapshot"

    static func write(_ snapshot: WidgetSnapshot) {
        if let defaults = UserDefaults(suiteName: appGroupId),
           let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func read() -> WidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroupId),
              let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}
