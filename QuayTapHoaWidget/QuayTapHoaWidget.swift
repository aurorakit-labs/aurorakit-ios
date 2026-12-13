import WidgetKit
import SwiftUI

/// Widget doanh thu/số đơn (page Figma 08 — ngoài S23).
/// Home Screen: doanh thu hôm nay + biểu đồ 7 ngày + sản phẩm bán chạy, nền gradient Aqua.
/// Lock Screen: cùng nội dung doanh thu + biểu đồ 7 ngày trong khung accessory iOS cho phép.
/// Deep link mở đúng shop: quaytaphoa://shop/<id>/revenue.
struct WidgetSnapshotData: Codable {
    var shopId: String
    var shopName: String
    var businessDate: String
    var revenueVnd: Int64
    var orderCount: Int64
    var updatedAtUtc: Int64
    var dailyRevenues: [Int64] = []
    var dailyOrderCounts: [Int64] = []
    var topProductName: String? = nil
    var topProductQuantity: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case shopId, shopName, businessDate, revenueVnd, orderCount, updatedAtUtc
        case dailyRevenues, dailyOrderCounts, topProductName, topProductQuantity
    }

    init(shopId: String, shopName: String, businessDate: String, revenueVnd: Int64,
         orderCount: Int64, updatedAtUtc: Int64, dailyRevenues: [Int64] = [],
         dailyOrderCounts: [Int64] = [], topProductName: String? = nil, topProductQuantity: Int64 = 0) {
        self.shopId = shopId
        self.shopName = shopName
        self.businessDate = businessDate
        self.revenueVnd = revenueVnd
        self.orderCount = orderCount
        self.updatedAtUtc = updatedAtUtc
        self.dailyRevenues = dailyRevenues
        self.dailyOrderCounts = dailyOrderCounts
        self.topProductName = topProductName
        self.topProductQuantity = topProductQuantity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shopId = try container.decode(String.self, forKey: .shopId)
        shopName = try container.decode(String.self, forKey: .shopName)
        businessDate = try container.decode(String.self, forKey: .businessDate)
        revenueVnd = try container.decode(Int64.self, forKey: .revenueVnd)
        orderCount = try container.decode(Int64.self, forKey: .orderCount)
        updatedAtUtc = try container.decode(Int64.self, forKey: .updatedAtUtc)
        dailyRevenues = try container.decodeIfPresent([Int64].self, forKey: .dailyRevenues) ?? []
        dailyOrderCounts = try container.decodeIfPresent([Int64].self, forKey: .dailyOrderCounts) ?? []
        topProductName = try container.decodeIfPresent(String.self, forKey: .topProductName)
        topProductQuantity = try container.decodeIfPresent(Int64.self, forKey: .topProductQuantity) ?? 0
    }

    /// Chuỗi 7 ngày để vẽ biểu đồ; snapshot cũ chưa có chuỗi thì dùng hôm nay làm điểm cuối.
    var chartRevenues: [Int64] {
        if dailyRevenues.count == 7 { return dailyRevenues }
        var values = Array(repeating: Int64(0), count: 6)
        values.append(revenueVnd)
        return values
    }

    var chartOrderCounts: [Int64] {
        if dailyOrderCounts.count == 7 { return dailyOrderCounts }
        var values = Array(repeating: Int64(0), count: 6)
        values.append(orderCount)
        return values
    }

    /// Doanh thu hôm nay so với hôm qua (phần trăm), nil khi hôm qua bằng 0.
    var changePercent: Int? {
        let series = chartRevenues
        guard series.count == 7, series[5] > 0 else { return nil }
        return Int((Double(series[6] - series[5]) / Double(series[5])) * 100)
    }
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

/// Rút gọn tiền cho widget nhỏ: 3.100.000 đ → 3,1 tr; 57.500 đ giữ nguyên.
func formatVNDCompact(_ vnd: Int64) -> String {
    if vnd >= 1_000_000 {
        let millions = Double(vnd) / 1_000_000
        let text = millions.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", millions)
            : String(format: "%.1f", millions).replacingOccurrences(of: ".", with: ",")
        return "\(text) tr"
    }
    return formatVND(vnd)
}

enum WidgetPalette {
    static let deepTeal = Color(red: 0.016, green: 0.227, blue: 0.196)   // #063A32
    static let teal = Color(red: 0.027, green: 0.365, blue: 0.337)       // #075D56
    static let mint = Color(red: 0.490, green: 0.859, blue: 0.816)       // #7DDBD0
    static let amber = Color(red: 1.0, green: 0.722, blue: 0.302)        // #FFB84D
    static let softWhite = Color.white.opacity(0.72)

    static var background: LinearGradient {
        LinearGradient(colors: [deepTeal, teal, Color(red: 0.05, green: 0.45, blue: 0.40)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Biểu đồ cột 7 ngày: cột hôm nay màu hổ phách nổi bật, các ngày trước màu bạc hà.
struct RevenueBars: View {
    var values: [Int64]
    var barColor: Color = WidgetPalette.mint
    var todayColor: Color = WidgetPalette.amber
    var showLabels: Bool = false
    var height: CGFloat = 44

    var body: some View {
        let maxValue = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(index == values.count - 1 ? todayColor : barColor.opacity(value > 0 ? 0.85 : 0.30))
                        .frame(height: max(4, height * CGFloat(value) / CGFloat(maxValue)))
                    if showLabels {
                        Text(dayLabel(offsetFromToday: values.count - 1 - index))
                            .font(.system(size: 8, weight: index == values.count - 1 ? .bold : .regular))
                            .foregroundStyle(index == values.count - 1 ? .white : WidgetPalette.softWhite)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: showLabels ? height + 14 : height, alignment: .bottom)
        .accessibilityLabel("Biểu đồ doanh thu 7 ngày, hôm nay \(formatVND(values.last ?? 0))")
    }

    private func dayLabel(offsetFromToday: Int) -> String {
        if offsetFromToday == 0 { return "Nay" }
        let date = Calendar.current.date(byAdding: .day, value: -offsetFromToday, to: Date()) ?? Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "EEEEE"
        return formatter.string(from: date)
    }
}

struct RevenueEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshotData?
}

struct RevenueProvider: TimelineProvider {
    func placeholder(in context: Context) -> RevenueEntry {
        RevenueEntry(date: Date(), snapshot: WidgetSnapshotData(
            shopId: "", shopName: "Quầy Tạp Hóa", businessDate: "",
            revenueVnd: 57500, orderCount: 1, updatedAtUtc: 0,
            dailyRevenues: [32000, 41000, 0, 58000, 47000, 39000, 57500],
            dailyOrderCounts: [1, 2, 0, 3, 2, 2, 1],
            topProductName: "Mì Hảo Hảo", topProductQuantity: 5))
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
                case .accessoryRectangular:
                    lockRectangular(snapshot)
                case .accessoryInline:
                    lockInline(snapshot)
                case .accessoryCircular:
                    lockCircular(snapshot)
                case .systemMedium:
                    mediumView(snapshot)
                default:
                    smallView(snapshot)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Quầy Tạp Hóa").font(.headline).foregroundStyle(.white)
                    Text("Mở app để xem doanh thu hôm nay").font(.caption).foregroundStyle(WidgetPalette.softWhite)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

    // MARK: - Home Screen

    private func smallView(_ snapshot: WidgetSnapshotData) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "storefront.fill").font(.caption2).foregroundStyle(WidgetPalette.mint)
                Text(snapshot.shopName).font(.caption.weight(.semibold)).foregroundStyle(WidgetPalette.softWhite).lineLimit(1)
            }
            Text(formatVNDCompact(snapshot.revenueVnd))
                .font(.title2.bold().monospacedDigit()).foregroundStyle(.white).lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 6) {
                Text("\(snapshot.orderCount) đơn hôm nay").font(.caption2).foregroundStyle(WidgetPalette.softWhite)
                if let change = snapshot.changePercent {
                    Label("\(abs(change))%", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption2.bold())
                        .foregroundStyle(change >= 0 ? WidgetPalette.mint : WidgetPalette.amber)
                }
            }
            Spacer(minLength: 2)
            RevenueBars(values: snapshot.chartRevenues, height: 34)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func mediumView(_ snapshot: WidgetSnapshotData) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: "storefront.fill").font(.caption2).foregroundStyle(WidgetPalette.mint)
                    Text(snapshot.shopName).font(.caption.weight(.semibold)).foregroundStyle(WidgetPalette.softWhite).lineLimit(1)
                }
                Text(formatVND(snapshot.revenueVnd))
                    .font(.title3.bold().monospacedDigit()).foregroundStyle(.white).lineLimit(1)
                    .minimumScaleFactor(0.65)
                HStack(spacing: 6) {
                    Text("\(snapshot.orderCount) đơn hôm nay").font(.caption2).foregroundStyle(WidgetPalette.softWhite)
                    if let change = snapshot.changePercent {
                        Label("\(abs(change))% so với hôm qua", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.caption2.bold())
                            .foregroundStyle(change >= 0 ? WidgetPalette.mint : WidgetPalette.amber)
                    }
                }
                if let top = snapshot.topProductName, snapshot.topProductQuantity > 0 {
                    Label("Bán chạy: \(top) ×\(snapshot.topProductQuantity)", systemImage: "flame.fill")
                        .font(.caption2).foregroundStyle(WidgetPalette.amber).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text("Cập nhật \(updatedText(snapshot.updatedAtUtc))")
                    .font(.caption2).foregroundStyle(WidgetPalette.softWhite.opacity(0.8))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("7 ngày qua").font(.caption2.weight(.semibold)).foregroundStyle(WidgetPalette.softWhite)
                RevenueBars(values: snapshot.chartRevenues, showLabels: true, height: 62)
                Text("Tổng \(formatVNDCompact(snapshot.chartRevenues.reduce(0, +)))")
                    .font(.caption2).foregroundStyle(WidgetPalette.softWhite)
            }
            .frame(width: 132)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Lock Screen (cùng nội dung với widget màn hình chính, trong giới hạn kích thước iOS cho phép)

    private func lockRectangular(_ snapshot: WidgetSnapshotData) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    Image(systemName: "storefront.fill").font(.caption2)
                    Text(snapshot.shopName).font(.caption.weight(.semibold)).lineLimit(1)
                }
                Text(formatVNDCompact(snapshot.revenueVnd))
                    .font(.title3.bold().monospacedDigit()).lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .widgetAccentable()
                HStack(spacing: 5) {
                    Text("\(snapshot.orderCount) đơn").font(.caption2)
                    if let change = snapshot.changePercent {
                        Label("\(abs(change))%", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.caption2.bold())
                    }
                }
            }
            Spacer(minLength: 0)
            RevenueBars(values: snapshot.chartRevenues, barColor: .primary, todayColor: .primary, height: 42)
                .frame(width: 84)
                .widgetAccentable()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func lockInline(_ snapshot: WidgetSnapshotData) -> some View {
        Label("\(snapshot.shopName) · \(formatVNDCompact(snapshot.revenueVnd)) · \(snapshot.orderCount) đơn", systemImage: "storefront.fill")
    }

    private func lockCircular(_ snapshot: WidgetSnapshotData) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text(formatVNDCompact(snapshot.revenueVnd))
                    .font(.headline.bold().monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .widgetAccentable()
                Text("\(snapshot.orderCount) đơn").font(.caption2)
            }
            .padding(4)
        }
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
                .containerBackground(for: .widget) {
                    if entry.snapshot != nil {
                        WidgetPalette.background
                    } else {
                        WidgetPalette.background
                    }
                }
        }
        .configurationDisplayName("Doanh thu hôm nay")
        .description("Doanh thu hôm nay, biểu đồ 7 ngày và sản phẩm bán chạy — cả trên màn hình chính và màn hình khóa.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

@main
struct QuayTapHoaWidgetBundle: WidgetBundle {
    var body: some Widget {
        RevenueWidget()
    }
}
