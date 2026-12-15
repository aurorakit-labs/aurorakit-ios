import WidgetKit
import SwiftUI
import AppIntents

/// Widget doanh thu/số đơn (page Figma 08 — ngoài S23).
/// Home Screen: doanh thu hôm nay + biểu đồ 7 ngày + sản phẩm bán chạy, nền gradient Aqua.
/// Lock Screen: doanh thu + số đơn đọc rõ trong khung accessory (biểu đồ chi tiết ở cỡ vừa Home Screen).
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
    /// Doanh thu hôm qua tới cùng thời điểm hiện tại (snapshot mới; cũ thiếu trường này = 0).
    var yesterdaySameTimeRevenueVnd: Int64 = 0
    /// true khi snapshot có trường so sánh cùng thời điểm (kể cả khi giá trị bằng 0 lúc sáng sớm).
    var hasSameTimeBase: Bool = false

    private enum CodingKeys: String, CodingKey {
        case shopId, shopName, businessDate, revenueVnd, orderCount, updatedAtUtc
        case dailyRevenues, dailyOrderCounts, topProductName, topProductQuantity
        case yesterdaySameTimeRevenueVnd
    }

    init(shopId: String, shopName: String, businessDate: String, revenueVnd: Int64,
         orderCount: Int64, updatedAtUtc: Int64, dailyRevenues: [Int64] = [],
         dailyOrderCounts: [Int64] = [], topProductName: String? = nil, topProductQuantity: Int64 = 0,
         yesterdaySameTimeRevenueVnd: Int64 = 0) {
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
        self.yesterdaySameTimeRevenueVnd = yesterdaySameTimeRevenueVnd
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
        let sameTime = try container.decodeIfPresent(Int64.self, forKey: .yesterdaySameTimeRevenueVnd)
        yesterdaySameTimeRevenueVnd = sameTime ?? 0
        hasSameTimeBase = sameTime != nil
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

    /// Mốc so sánh: doanh thu hôm qua tới cùng thời điểm hiện tại (snapshot mới),
    /// snapshot cũ chưa có trường này thì dùng trọn ngày hôm qua trong chuỗi 7 ngày.
    var comparisonBaseVnd: Int64 {
        if hasSameTimeBase { return yesterdaySameTimeRevenueVnd }
        let series = chartRevenues
        return series.count == 7 ? series[5] : 0
    }

    var comparisonIsSameTime: Bool { hasSameTimeBase }

    /// Doanh thu hôm nay so với mốc so sánh (phần trăm), nil khi mốc bằng 0.
    var changePercent: Int? {
        let base = comparisonBaseVnd
        guard base > 0 else { return nil }
        return Int((Double(revenueVnd - base) / Double(base)) * 100)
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

/// Rút gọn tiền cho widget: 7.200.000 đ → "7,2 tr"; 1.250.000.000 đ → "1,3 tỷ";
/// dưới 1 triệu giữ nguyên "57.500 đ". Khớp Money.compact phía app (test ở FixtureTests).
func formatVNDCompact(_ vnd: Int64) -> String {
    let negative = vnd < 0
    let value = negative ? -vnd : vnd
    func scaled(_ divisor: Int64, _ unit: String) -> String {
        // Làm tròn nửa lên (1,25 → 1,3), đồng bộ với Money.compact ở target app.
        let tenths = Int((Double(value) / Double(divisor) * 10).rounded())
        let text = tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10),\(tenths % 10)"
        return "\(text) \(unit)"
    }
    let body: String
    if value >= 1_000_000_000 {
        body = scaled(1_000_000_000, "tỷ")
    } else if value >= 1_000_000 {
        body = scaled(1_000_000, "tr")
    } else {
        return formatVND(vnd)
    }
    return (negative ? "-" : "") + body
}

enum WidgetPalette {
    static let deepTeal = Color(red: 0.016, green: 0.227, blue: 0.196)   // #063A32
    static let teal = Color(red: 0.027, green: 0.365, blue: 0.337)       // #075D56
    static let mint = Color(red: 0.490, green: 0.859, blue: 0.816)       // #7DDBD0
    static let barMuted = Color(red: 0.314, green: 0.557, blue: 0.506)   // #508E81 (Figma)
    static let barToday = Color(red: 0.620, green: 0.933, blue: 0.859)   // #9EEEDB (Figma)
    static let cardBackground = Color(red: 0.071, green: 0.227, blue: 0.220) // #123A38 (Figma)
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
    var barColor: Color = WidgetPalette.barMuted
    var todayColor: Color = WidgetPalette.barToday
    var showLabels: Bool = false
    var height: CGFloat = 44
    var hideAmounts: Bool = false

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
        .accessibilityLabel(hideAmounts ? "Biểu đồ doanh thu 7 ngày, số tiền đã ẩn" : "Biểu đồ doanh thu 7 ngày, hôm nay \(formatVND(values.last ?? 0))")
    }

    private func dayLabel(offsetFromToday: Int) -> String {
        if offsetFromToday == 0 { return "Nay" }
        let date = Calendar.current.date(byAdding: .day, value: -offsetFromToday, to: Date()) ?? Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "dd"
        return formatter.string(from: date)
    }
}

struct RevenueEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshotData?
    var hideAmounts = false
}

/// Cấu hình widget: chủ shop tự ẩn số tiền trên màn hình khóa/màn hình chính
/// (giữ số đơn và tên shop) khi không muốn người xung quanh đọc doanh thu.
struct RevenueWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Doanh thu hôm nay"
    static var description = IntentDescription("Chọn ẩn số tiền nếu không muốn hiện doanh thu trên widget.")

    @Parameter(title: "Ẩn số tiền", default: false)
    var hideAmounts: Bool
}

struct RevenueProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RevenueEntry {
        RevenueEntry(date: Date(), snapshot: WidgetSnapshotData(
            shopId: "", shopName: "Quầy Tạp Hóa", businessDate: "",
            revenueVnd: 57500, orderCount: 1, updatedAtUtc: 0,
            dailyRevenues: [32000, 41000, 0, 58000, 47000, 39000, 57500],
            dailyOrderCounts: [1, 2, 0, 3, 2, 2, 1],
            topProductName: "Mì Hảo Hảo", topProductQuantity: 5))
    }

    func snapshot(for configuration: RevenueWidgetIntent, in context: Context) async -> RevenueEntry {
        RevenueEntry(date: Date(), snapshot: WidgetDataStore.load(), hideAmounts: configuration.hideAmounts)
    }

    func timeline(for configuration: RevenueWidgetIntent, in context: Context) async -> Timeline<RevenueEntry> {
        let entry = RevenueEntry(date: Date(), snapshot: WidgetDataStore.load(), hideAmounts: configuration.hideAmounts)
        // App gọi reloadAllTimelines sau mỗi commit/nhận đơn; refresh nền mỗi 30 phút.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        return Timeline(entries: [entry], policy: .after(next))
    }
}

struct RevenueWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: RevenueEntry

    private var hideAmounts: Bool { entry.hideAmounts }

    /// Số tiền hiển thị theo trạng thái ẩn/hiện (Figma: ẩn thì ghi "Đã ẩn số liệu", không hiện số đơn).
    private func money(_ vnd: Int64) -> String { hideAmounts ? "Đã ẩn số liệu" : formatVNDCompact(vnd) }
    private func moneyFull(_ vnd: Int64) -> String { hideAmounts ? "Đã ẩn số liệu" : formatVND(vnd) }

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
                case .systemLarge:
                    largeView(snapshot)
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
            Text(money(snapshot.revenueVnd))
                .font(.title2.bold().monospacedDigit()).foregroundStyle(.white).lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 6) {
                if !hideAmounts {
                    Text("\(snapshot.orderCount) đơn hôm nay").font(.caption2).foregroundStyle(WidgetPalette.softWhite)
                }
                if !hideAmounts, let change = snapshot.changePercent {
                    Label("\(abs(change))%", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption2.bold())
                        .foregroundStyle(change >= 0 ? WidgetPalette.mint : WidgetPalette.amber)
                }
            }
            Spacer(minLength: 2)
            RevenueBars(values: hideAmounts ? Array(repeating: 0, count: 7) : snapshot.chartRevenues, height: 34, hideAmounts: hideAmounts)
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
                Text(moneyFull(snapshot.revenueVnd))
                    .font(.title3.bold().monospacedDigit()).foregroundStyle(.white).lineLimit(1)
                    .minimumScaleFactor(0.65)
                HStack(spacing: 6) {
                    if !hideAmounts {
                        Text("\(snapshot.orderCount) đơn hôm nay").font(.caption2).foregroundStyle(WidgetPalette.softWhite)
                    }
                    if !hideAmounts, let change = snapshot.changePercent {
                        Label("\(abs(change))% \(snapshot.comparisonIsSameTime ? "so với cùng giờ hôm qua" : "so với hôm qua")", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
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
                RevenueBars(values: hideAmounts ? Array(repeating: 0, count: 7) : snapshot.chartRevenues, showLabels: true, height: 62, hideAmounts: hideAmounts)
                Text(hideAmounts ? "Tổng 7 ngày đã ẩn" : "Tổng \(formatVNDCompact(snapshot.chartRevenues.reduce(0, +)))")
                    .font(.caption2).foregroundStyle(WidgetPalette.softWhite)
            }
            .frame(width: 132)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Thẻ lớn (frame Figma 57-30): doanh thu, số đơn, giờ cập nhật và biểu đồ 7 cột
    /// tô nổi hôm nay, cùng thang đo, ngày trống hiện cột mờ thấp.
    private func largeView(_ snapshot: WidgetSnapshotData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "storefront.fill").font(.caption).foregroundStyle(WidgetPalette.mint)
                Text(snapshot.shopName)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(WidgetPalette.softWhite)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Text("Cập nhật \(updatedText(snapshot.updatedAtUtc))")
                    .font(.caption2).foregroundStyle(WidgetPalette.softWhite.opacity(0.85))
                    .lineLimit(1).fixedSize()
            }
            Text(moneyFull(snapshot.revenueVnd))
                .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
                .widgetAccentable()
            HStack(spacing: 8) {
                if !hideAmounts {
                    Text("\(snapshot.orderCount) đơn hôm nay")
                        .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                }
                if !hideAmounts, let change = snapshot.changePercent {
                    Label("\(abs(change))% \(snapshot.comparisonIsSameTime ? "so với cùng giờ hôm qua" : "so với hôm qua")",
                          systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption.bold())
                        .foregroundStyle(change >= 0 ? WidgetPalette.mint : WidgetPalette.amber)
                        .lineLimit(1)
                }
                if hideAmounts {
                    Label("Đã ẩn số tiền", systemImage: "eye.slash.fill")
                        .font(.caption).foregroundStyle(WidgetPalette.softWhite)
                }
            }
            if let top = snapshot.topProductName, snapshot.topProductQuantity > 0 {
                Label("Bán chạy: \(top) ×\(snapshot.topProductQuantity)", systemImage: "flame.fill")
                    .font(.caption).foregroundStyle(WidgetPalette.amber).lineLimit(1)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Doanh thu 7 ngày").font(.caption.weight(.semibold)).foregroundStyle(WidgetPalette.softWhite)
                    Spacer()
                    if !hideAmounts {
                        Text("Hôm nay \(formatVNDCompact(snapshot.revenueVnd))")
                            .font(.caption2.weight(.semibold)).foregroundStyle(WidgetPalette.barToday)
                    }
                }
                RevenueBars(values: hideAmounts ? Array(repeating: 0, count: 7) : snapshot.chartRevenues,
                            showLabels: true, height: 86, hideAmounts: hideAmounts)
                HStack {
                    Text(hideAmounts ? "Tổng 7 ngày đã ẩn" : "Tổng 7 ngày \(formatVNDCompact(snapshot.chartRevenues.reduce(0, +)))")
                        .font(.caption2).foregroundStyle(WidgetPalette.softWhite)
                    Spacer()
                    Text("Chạm để mở doanh thu").font(.caption2).foregroundStyle(WidgetPalette.softWhite.opacity(0.8))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Lock Screen (ưu tiên số liệu đọc được; biểu đồ 7 ngày chi tiết ở widget Màn hình chính cỡ vừa)

    /// Khung accessoryRectangular hẹp (~172×76pt): bỏ biểu đồ để doanh thu và số đơn
    /// dùng trọn chiều ngang/chiều cao iOS cấp, không bị cắt thành "7,…".
    /// Tên shop dài bị cắt trước; doanh thu và số đơn luôn giữ đủ nhờ định dạng gọn + co chữ.
    private func lockRectangular(_ snapshot: WidgetSnapshotData) -> some View {
        if hideAmounts {
            // Figma trạng thái riêng tư: không hiện số tiền/số đơn, chỉ mời mở app.
            return AnyView(VStack(alignment: .leading, spacing: 0) {
                Text("Doanh thu hôm nay").font(.caption.weight(.semibold)).lineLimit(1)
                Text("Đã ẩn số liệu")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                    .widgetAccentable()
                Text("Mở Quầy Tạp Hóa").font(.caption2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading))
        }
        return AnyView(VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "storefront.fill").font(.caption2)
                Text(snapshot.shopName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if let change = snapshot.changePercent {
                    Label("\(abs(change))%", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption2.bold())
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            Text(formatVNDCompact(snapshot.revenueVnd))
                .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .layoutPriority(1)
                .widgetAccentable()
            HStack(spacing: 5) {
                Text("\(snapshot.orderCount) đơn hôm nay")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(updatedText(snapshot.updatedAtUtc))
                    .font(.caption2)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading))
    }

    private func lockInline(_ snapshot: WidgetSnapshotData) -> some View {
        // Số liệu đứng trước tên shop để phần bị iOS cắt là tên shop, không phải doanh thu.
        Label(hideAmounts ? "Đã ẩn số liệu · \(snapshot.shopName)" : "\(formatVNDCompact(snapshot.revenueVnd)) · \(snapshot.orderCount) đơn · \(snapshot.shopName)", systemImage: "storefront.fill")
    }

    private func lockCircular(_ snapshot: WidgetSnapshotData) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text(money(snapshot.revenueVnd))
                    .font(.headline.bold().monospacedDigit())
                    .minimumScaleFactor(0.45)
                    .lineLimit(1)
                    .widgetAccentable()
                if !hideAmounts {
                    Text("\(snapshot.orderCount) đơn").font(.caption2).lineLimit(1)
                }
            }
            .padding(4)
        }
    }

    private func updatedText(_ ms: Int64) -> String {
        guard ms > 0 else { return "—" }
        let updated = Date(timeIntervalSince1970: Double(ms) / 1000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "HH:mm"
        let time = formatter.string(from: updated)
        // Dữ liệu cũ hơn 2 giờ: ghi rõ để chủ shop không đọc nhầm số cũ là số hiện tại.
        return Date().timeIntervalSince(updated) > 2 * 3600 ? "\(time) · cũ" : time
    }
}

struct RevenueWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "QuayTapHoaRevenueWidget", intent: RevenueWidgetIntent.self, provider: RevenueProvider()) { entry in
            RevenueWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetPalette.background
                }
        }
        .configurationDisplayName("Doanh thu hôm nay")
        .description("Doanh thu hôm nay, biểu đồ 7 ngày và sản phẩm bán chạy trên màn hình chính; doanh thu và số đơn trên màn hình khóa. Nhấn giữ widget để ẩn số tiền.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

@main
struct QuayTapHoaWidgetBundle: WidgetBundle {
    var body: some Widget {
        RevenueWidget()
        SellingActivityWidget()
    }
}

/// Live Activity "Đang bán hàng" theo Figma 57-35: thẻ màn hình khóa nền #123A38,
/// viền mint mờ, doanh thu lớn, hàng meta số đơn/giờ cập nhật, biểu đồ 7 cột
/// (cột hôm nay mint sáng), dòng cuối "Xem doanh thu".
struct SellingActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SellingActivityAttributes.self) { context in
            SellingActivityLockView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(WidgetPalette.cardBackground)
                .activitySystemActionForegroundColor(WidgetPalette.barToday)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Đang bán hàng").font(.caption2.weight(.semibold)).foregroundStyle(WidgetPalette.barToday)
                        Text(context.attributes.shopName).font(.caption).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(formatVNDCompact(context.state.revenueVnd))
                        .font(.headline.bold().monospacedDigit())
                        .privacySensitive()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text("\(context.state.orderCount) đơn đã thanh toán").font(.caption)
                        Spacer()
                        Text("Cập nhật \(updatedClock(context.state.updatedAtUtc))").font(.caption2)
                    }
                }
            } compactLeading: {
                Image(systemName: "storefront.fill").foregroundStyle(WidgetPalette.barToday)
            } compactTrailing: {
                Text(formatVNDCompact(context.state.revenueVnd))
                    .font(.caption.bold().monospacedDigit())
                    .privacySensitive()
            } minimal: {
                Image(systemName: "storefront.fill").foregroundStyle(WidgetPalette.barToday)
            }
            .widgetURL(URL(string: "quaytaphoa://shop/\(context.attributes.shopId)/revenue"))
        }
    }
}

struct SellingActivityLockView: View {
    var attributes: SellingActivityAttributes
    var state: SellingActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Đang bán hàng · \(attributes.shopName)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.659, green: 0.914, blue: 0.867)) // #A8E9DD
                .lineLimit(1)
            Text(formatVND(state.revenueVnd))
                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
                .privacySensitive()
            HStack {
                Text("\(state.orderCount) đơn đã thanh toán")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color(red: 0.906, green: 0.965, blue: 0.949)) // #E7F6F2
                Spacer()
                Text("Cập nhật \(updatedClock(state.updatedAtUtc))")
                    .font(.caption)
                    .foregroundStyle(Color(red: 0.702, green: 0.835, blue: 0.808)) // #B3D5CE
            }
            HStack {
                Text("Doanh thu 7 ngày")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.906, green: 0.965, blue: 0.949))
                Spacer()
                Text("Hôm nay \(formatVNDCompact(state.revenueVnd))")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WidgetPalette.barToday)
                    .privacySensitive()
            }
            RevenueBars(values: state.dailyRevenues, showLabels: true, height: 42)
            Text("Xem doanh thu")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.553, green: 0.878, blue: 0.824)) // #8DE0D2
        }
        .padding(14)
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(WidgetPalette.mint.opacity(0.32), lineWidth: 1)
        )
        .widgetURL(URL(string: "quaytaphoa://shop/\(attributes.shopId)/revenue"))
    }
}

private func updatedClock(_ ms: Int64) -> String {
    guard ms > 0 else { return "—" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "vi_VN")
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
}

// MARK: - Preview Lock Screen (tên shop dài, doanh thu lớn, chưa có đơn)

#Preview("Lock Screen — tên dài, doanh thu lớn", as: .accessoryRectangular) {
    RevenueWidget()
} timeline: {
    RevenueEntry(date: .now, snapshot: WidgetSnapshotData(
        shopId: "s1", shopName: "Tạp hóa Minh Anh — Chi nhánh Nguyễn Trãi", businessDate: "2026-12-14",
        revenueVnd: 7_200_000, orderCount: 24, updatedAtUtc: 1_765_570_000_000,
        dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
        dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
        topProductName: "Mì Hảo Hảo", topProductQuantity: 40))
}

#Preview("Lock Screen — chưa có đơn", as: .accessoryRectangular) {
    RevenueWidget()
} timeline: {
    RevenueEntry(date: .now, snapshot: WidgetSnapshotData(
        shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-14",
        revenueVnd: 0, orderCount: 0, updatedAtUtc: 1_765_570_000_000))
}

#Preview("Lock Screen — doanh thu tỷ", as: .accessoryRectangular) {
    RevenueWidget()
} timeline: {
    RevenueEntry(date: .now, snapshot: WidgetSnapshotData(
        shopId: "s1", shopName: "Siêu thị mini An Bình", businessDate: "2026-12-14",
        revenueVnd: 1_250_000_000, orderCount: 312, updatedAtUtc: 1_765_570_000_000,
        dailyRevenues: [900_000_000, 1_100_000_000, 850_000_000, 1_000_000_000, 1_050_000_000, 1_180_000_000, 1_250_000_000],
        dailyOrderCounts: [240, 280, 210, 260, 275, 300, 312]))
}

#Preview("Lock Screen — dữ liệu cũ", as: .accessoryRectangular) {
    RevenueWidget()
} timeline: {
    RevenueEntry(date: .now, snapshot: WidgetSnapshotData(
        shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-14",
        revenueVnd: 6_000_000, orderCount: 2,
        updatedAtUtc: Int64(Date().addingTimeInterval(-3 * 3600).timeIntervalSince1970 * 1000),
        dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 5_500_000, 6_000_000],
        dailyOrderCounts: [9, 12, 0, 15, 11, 18, 2],
        yesterdaySameTimeRevenueVnd: 5_000_000))
}

#Preview("Màn hình chính cỡ vừa — biểu đồ 7 ngày", as: .systemMedium) {
    RevenueWidget()
} timeline: {
    RevenueEntry(date: .now, snapshot: WidgetSnapshotData(
        shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-14",
        revenueVnd: 7_200_000, orderCount: 24, updatedAtUtc: 1_765_570_000_000,
        dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
        dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
        topProductName: "Mì Hảo Hảo", topProductQuantity: 40,
        yesterdaySameTimeRevenueVnd: 5_900_000))
}

#Preview("Lock Screen — ẩn số tiền", as: .accessoryRectangular) {
    RevenueWidget()
} timeline: {
    RevenueEntry(date: .now, snapshot: WidgetSnapshotData(
        shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-15",
        revenueVnd: 7_200_000, orderCount: 24, updatedAtUtc: 1_765_570_000_000,
        dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
        dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
        topProductName: "Mì Hảo Hảo", topProductQuantity: 40), hideAmounts: true)
}

#Preview("Thẻ lớn — doanh thu + 7 cột", as: .systemLarge) {
    RevenueWidget()
} timeline: {
    RevenueEntry(date: .now, snapshot: WidgetSnapshotData(
        shopId: "s1", shopName: "Tạp hóa Minh Anh — Chi nhánh Nguyễn Trãi", businessDate: "2026-12-15",
        revenueVnd: 7_200_000, orderCount: 24,
        updatedAtUtc: Int64(Date().timeIntervalSince1970 * 1000),
        dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
        dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
        topProductName: "Mì Hảo Hảo", topProductQuantity: 40,
        yesterdaySameTimeRevenueVnd: 5_900_000))
}

#Preview("Thẻ lớn — chưa có đơn, ẩn tiền", as: .systemLarge) {
    RevenueWidget()
} timeline: {
    RevenueEntry(date: .now, snapshot: WidgetSnapshotData(
        shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-15",
        revenueVnd: 0, orderCount: 0,
        updatedAtUtc: Int64(Date().timeIntervalSince1970 * 1000)), hideAmounts: true)
}
