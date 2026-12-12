import WidgetKit
import SwiftUI

/// Widget doanh thu/số đơn (page Figma 08 — ngoài S23).
/// Lock Screen mặc định ẩn tiền. Deep link mở đúng shop: quaytaphoa://shop/<id>/revenue.
/// Live Activities/Dynamic Island là P1, chưa làm trong MVP.
struct WidgetSnapshotData: Codable {
    var shopId: String
    var shopName: String
    var businessDate: String
    var revenueVnd: Int64
    var orderCount: Int64
    var updatedAtUtc: Int64
}

enum WidgetDataStore {
    static let appGroupId = "group.com.tuanld.quaytaphoa.app"
    static let snapshotKey = "widgetSnapshot"

    static func load() -> WidgetSnapshotData? {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) != nil,
              let defaults = UserDefaults(suiteName: appGroupId),
              let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshotData.self, from: data)
    }
}

func formatVND(_ vnd: Int64) -> String {
    var digits = String(vnd < 0 ? -vnd : vnd)
    var grouped = ""
    while digits.count > 3 {
        let idx = digits.index(digits.endIndex, offsetBy: -3)
        grouped = "." + digits[idx...] + grouped
        digits = String(digits[..<idx])
    }
    return (vnd < 0 ? "-" : "") + digits + grouped + " đ"
}

struct RevenueEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshotData?
}

struct RevenueProvider: TimelineProvider {
    func placeholder(in context: Context) -> RevenueEntry {
        RevenueEntry(date: Date(), snapshot: WidgetSnapshotData(
            shopId: "", shopName: "Quầy Tạp Hóa", businessDate: "",
            revenueVnd: 57500, orderCount: 1, updatedAtUtc: 0))
    }

    func getSnapshot(in context: Context, completion: @escaping (RevenueEntry) -> Void) {
        completion(RevenueEntry(date: Date(), snapshot: WidgetDataStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RevenueEntry>) -> Void) {
        let entry = RevenueEntry(date: Date(), snapshot: WidgetDataStore.load())
        // App gọi reloadAllTimelines sau mỗi commit/nhận đơn; refresh nền mỗi 30 phút.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct RevenueWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: RevenueEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .accessoryRectangular, .accessoryInline, .accessoryCircular:
                    lockScreenView(snapshot)
                default:
                    homeScreenView(snapshot)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Quầy Tạp Hóa").font(.headline)
                    Text("Mở app để xem doanh thu hôm nay").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .widgetURL(deepLink)
    }

    private var deepLink: URL? {
        guard let snapshot = entry.snapshot, !snapshot.shopId.isEmpty else {
            return URL(string: "quaytaphoa://home")
        }
        return URL(string: "quaytaphoa://shop/\(snapshot.shopId)/revenue")
    }

    // Lock Screen: ẩn tiền theo mặc định, chỉ hiện số đơn.
    private func lockScreenView(_ snapshot: WidgetSnapshotData) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot.shopName).font(.headline).lineLimit(1)
            Text("\(snapshot.orderCount) đơn hôm nay").font(.caption)
        }
    }

    private func homeScreenView(_ snapshot: WidgetSnapshotData) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(snapshot.shopName).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            Text(formatVND(snapshot.revenueVnd))
                .font(.title3.bold().monospacedDigit())
            Text("\(snapshot.orderCount) đơn hôm nay").font(.caption)
            Text("Cập nhật \(updatedText(snapshot.updatedAtUtc))")
                .font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func updatedText(_ ms: Int64) -> String {
        guard ms > 0 else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }
}

struct RevenueWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuayTapHoaRevenueWidget", provider: RevenueProvider()) { entry in
            RevenueWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Doanh thu hôm nay")
        .description("Doanh thu và số đơn hôm nay của cửa hàng. Màn hình khóa ẩn số tiền.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct QuayTapHoaWidgetBundle: WidgetBundle {
    var body: some Widget {
        RevenueWidget()
    }
}
