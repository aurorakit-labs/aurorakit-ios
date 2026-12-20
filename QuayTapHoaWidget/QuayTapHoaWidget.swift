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

    /// Dữ liệu cũ hơn 2 giờ (cùng ngưỡng với nhãn giờ cập nhật ở thẻ lớn).
    var isStale: Bool {
        updatedAtUtc > 0 && Date().timeIntervalSince1970 - Double(updatedAtUtc) / 1000 > 2 * 3600
    }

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
    static let hideAmountsKey = "widgetHideAmounts"

    /// Chủ shop bật "Ẩn số tiền trên widget" trong Cài đặt của app (ghi qua App Group).
    static func hideAmounts() -> Bool {
        UserDefaults(suiteName: appGroupId)?.bool(forKey: hideAmountsKey) ?? false
    }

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
/// Chiều cao thích nghi theo không gian được cấp (minHeight…maxHeight), không cố định:
/// khi khung chật, biểu đồ tự thấp xuống để nhường chỗ cho doanh thu và số đơn.
struct RevenueBars: View {
    /// Nhãn ngày phóng theo cỡ chữ trợ năng, giữ 8pt ở cỡ mặc định.
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 8
    var values: [Int64]
    var barColor: Color = WidgetPalette.barMuted
    var todayColor: Color = WidgetPalette.barToday
    var showLabels: Bool = false
    var maxHeight: CGFloat = 56
    var hideAmounts: Bool = false

    var body: some View {
        let maxValue = max(values.max() ?? 0, 1)
        GeometryReader { geo in
            let labelSpace: CGFloat = showLabels ? 14 : 0
            let barArea = max(10, geo.size.height - labelSpace)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(index == values.count - 1 ? todayColor : barColor.opacity(value > 0 ? 0.85 : 0.30))
                            .frame(height: max(4, barArea * CGFloat(value) / CGFloat(maxValue)))
                        if showLabels {
                            Text(dayLabel(offsetFromToday: values.count - 1 - index))
                                .font(.system(size: labelSize, weight: index == values.count - 1 ? .bold : .regular))
                                .foregroundStyle(index == values.count - 1 ? .white : WidgetPalette.softWhite)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(minHeight: 22, maxHeight: maxHeight)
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

/// Hai đường cấu hình widget theo phiên bản iOS (extension tối thiểu 16.1):
/// - iOS 17+: AppIntentConfiguration như bản gốc trước PR #19 — nhấn giữ
///   widget, chọn "Ẩn số tiền" cho từng widget; công tắc trong Cài đặt của
///   app (App Group) ẩn thêm cho mọi widget.
/// - iOS 16.1–16.x: StaticConfiguration (AppIntentConfiguration trong app
///   extension chỉ có từ iOS 17) — ẩn số tiền bằng công tắc trong Cài đặt
///   của app, ghi qua App Group (WidgetDataStore.hideAmounts).
/// Không dùng INIntent: codegen intentdefinition qua XcodeGen không sinh
/// được lớp intent trên CI (lỗi PR #19 lượt 4). Hàm makeWidgetConfiguration
/// rẽ nhánh theo #available là mẫu type-erased Apple khuyến nghị cho
/// widget hỗ trợ cả hai thế hệ cấu hình.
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
        completion(RevenueEntry(date: Date(), snapshot: WidgetDataStore.load(), hideAmounts: WidgetDataStore.hideAmounts()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RevenueEntry>) -> Void) {
        let entry = RevenueEntry(date: Date(), snapshot: WidgetDataStore.load(), hideAmounts: WidgetDataStore.hideAmounts())
        // App gọi reloadAllTimelines sau mỗi commit/nhận đơn; refresh nền mỗi 30 phút.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

/// Cấu hình nhấn giữ widget (chỉ iOS 17+): chủ shop tự ẩn số tiền trên màn
/// hình khóa/màn hình chính (hiện "Đã ẩn số liệu") cho từng widget.
@available(iOS 17.0, *)
struct RevenueWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Doanh thu hôm nay"
    static var description = IntentDescription("Chọn ẩn số tiền nếu không muốn hiện doanh thu trên widget. Số tiền chỉ hiện lại khi tắt ở cả nhấn giữ widget và công tắc trong Cài đặt của app.")

    @Parameter(title: "Ẩn số tiền", default: false)
    var hideAmounts: Bool
}

@available(iOS 17.0, *)
struct RevenueAppIntentProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RevenueEntry {
        RevenueProvider().placeholder(in: context)
    }

    func snapshot(for configuration: RevenueWidgetIntent, in context: Context) async -> RevenueEntry {
        RevenueEntry(date: Date(), snapshot: WidgetDataStore.load(),
                     hideAmounts: configuration.hideAmounts || WidgetDataStore.hideAmounts())
    }

    func timeline(for configuration: RevenueWidgetIntent, in context: Context) async -> Timeline<RevenueEntry> {
        let entry = RevenueEntry(date: Date(), snapshot: WidgetDataStore.load(),
                                 hideAmounts: configuration.hideAmounts || WidgetDataStore.hideAmounts())
        // App gọi reloadAllTimelines sau mỗi commit/nhận đơn; refresh nền mỗi 30 phút.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        return Timeline(entries: [entry], policy: .after(next))
    }
}

struct RevenueWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily

    /// Doanh thu lớn phóng theo cỡ chữ trợ năng, giữ 40pt ở cỡ mặc định.
    @ScaledMetric(relativeTo: .largeTitle) private var revenueSize: CGFloat = 40
    var entry: RevenueEntry
    /// Chỉ preview dạng View dùng: `\.widgetFamily` là khóa environment chỉ đọc,
    /// không đặt được qua `.environment`, nên preview truyền family qua tham số này.
    var familyOverride: WidgetFamily? = nil

    private var family: WidgetFamily { familyOverride ?? environmentFamily }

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
            RevenueBars(values: hideAmounts ? Array(repeating: 0, count: 7) : snapshot.chartRevenues, maxHeight: 40, hideAmounts: hideAmounts)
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
                RevenueBars(values: hideAmounts ? Array(repeating: 0, count: 7) : snapshot.chartRevenues, showLabels: true, maxHeight: 72, hideAmounts: hideAmounts)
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
                .font(.system(size: revenueSize, weight: .bold, design: .rounded).monospacedDigit())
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
                            showLabels: true, maxHeight: 96, hideAmounts: hideAmounts)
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
    ///
    /// Bố cục thích nghi theo không gian thực tế bằng ViewThatFits (bài học 19/12):
    /// bản trước xếp 3 dòng font ngữ nghĩa + tiền 30pt ≈ 71pt, sát trần 76pt; khi
    /// cỡ chữ hệ thống lớn hơn, VStack vượt khung và iOS cắt mất mép trên/dưới.
    /// Nay ViewThatFits tự chọn tầng vừa khung: đầy đủ (shop + tiền lớn + đơn),
    /// gọn (shop nhỏ + tiền vừa + đơn), tối thiểu (tiền + đơn một hàng).
    /// Doanh thu và số đơn luôn hiện; chỉ tên shop và cỡ chữ phụ bị rút gọn.
    /// Không chiều cao cố định, không padding âm.
    private func lockRectangular(_ snapshot: WidgetSnapshotData) -> some View {
        if hideAmounts {
            // Figma trạng thái riêng tư: không hiện số tiền/số đơn, chỉ mời mở app.
            return AnyView(ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Doanh thu hôm nay").font(.caption.weight(.semibold)).lineLimit(1)
                    Text("Đã ẩn số liệu")
                        .font(.system(.title3, design: .rounded).bold())
                        .lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                        .widgetAccentable()
                    Text("Mở Quầy Tạp Hóa").font(.caption2).lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Đã ẩn số liệu")
                        .font(.system(.headline, design: .rounded).bold())
                        .lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                        .widgetAccentable()
                    Text("Mở Quầy Tạp Hóa").font(.caption2).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading))
        }
        let ordersText = "\(snapshot.orderCount) đơn hôm nay\(snapshot.isStale ? " · cũ" : "")"
        return AnyView(ViewThatFits(in: .vertical) {
            // Tầng đầy đủ: tên shop, doanh thu lớn, số đơn.
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: "storefront.fill").font(.caption2)
                    Text(snapshot.shopName)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Text(formatVNDCompact(snapshot.revenueVnd))
                    .font(.system(.title, design: .rounded).bold().monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .layoutPriority(2)
                    .widgetAccentable()
                Text(ordersText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
            }
            // Tầng gọn: tên shop nhỏ hơn, doanh thu và số đơn vẫn đủ cỡ đọc.
            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.shopName)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(formatVNDCompact(snapshot.revenueVnd))
                    .font(.system(.title3, design: .rounded).bold().monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .layoutPriority(2)
                    .widgetAccentable()
                Text(ordersText)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
            }
            // Tầng tối thiểu: bỏ tên shop, tiền và số đơn chung một hàng.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(formatVNDCompact(snapshot.revenueVnd))
                    .font(.system(.headline, design: .rounded).bold().monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .layoutPriority(2)
                    .widgetAccentable()
                Text(ordersText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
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
            // Ô tròn rất hẹp: ViewThatFits bỏ dòng số đơn trước khi để tiền bị cắt.
            ViewThatFits(in: .vertical) {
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
                Text(money(snapshot.revenueVnd))
                    .font(.subheadline.bold().monospacedDigit())
                    .minimumScaleFactor(0.45)
                    .lineLimit(1)
                    .widgetAccentable()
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
    /// Rẽ nhánh cấu hình theo phiên bản iOS: 17+ giữ nhấn giữ ẩn số tiền
    /// (AppIntentConfiguration), 16.1–16.x dùng widget tĩnh + công tắc
    /// trong Cài đặt của app. Mẫu type-erased theo tài liệu WidgetKit.
    func makeWidgetConfiguration() -> some WidgetConfiguration {
        if #available(iOS 17.0, *) {
            return AppIntentConfiguration(kind: "QuayTapHoaRevenueWidget", intent: RevenueWidgetIntent.self, provider: RevenueAppIntentProvider()) { entry in
                RevenueWidgetView(entry: entry)
                    .widgetContainerBackground()
            }
        } else {
            return StaticConfiguration(kind: "QuayTapHoaRevenueWidget", provider: RevenueProvider()) { entry in
                RevenueWidgetView(entry: entry)
                    .widgetContainerBackground()
            }
        }
    }

    var body: some WidgetConfiguration {
        makeWidgetConfiguration()
            .configurationDisplayName("Doanh thu hôm nay")
            .description("Doanh thu hôm nay, biểu đồ 7 ngày và sản phẩm bán chạy trên màn hình chính; doanh thu và số đơn trên màn hình khóa. Ẩn số tiền bằng cách nhấn giữ widget (iOS 17+) hoặc trong Cài đặt của app.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

extension View {
    /// containerBackground là iOS 17; iOS 16.1 dùng nền thường cùng gradient.
    @ViewBuilder
    func widgetContainerBackground() -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) {
                WidgetPalette.background
            }
        } else {
            background(WidgetPalette.background)
        }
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

    // Live Activity trên màn hình khóa bị iOS giới hạn chiều cao theo máy;
    // bản trước xếp 6 hàng + biểu đồ cố định 42pt + padding 14 ≈ 210pt nên
    // trên iPhone nhỏ bị cắt mép trên/dưới (báo cáo 19/12). Nay ViewThatFits
    // chọn tầng theo không gian thực tế: đầy đủ (có biểu đồ + nhãn ngày),
    // gọn (biểu đồ thấp, bỏ hàng phụ), tối thiểu (chỉ doanh thu + số đơn).
    // Doanh thu và số đơn luôn hiện đủ; biểu đồ và thông tin phụ rút gọn trước.
    // Không chiều cao cố định cho thẻ, không padding âm.
    /// Qua ngày kinh doanh mà app chưa kịp kết thúc thẻ (iOS 16.1 không có
    /// staleDate): thẻ tự hiện trạng thái đã kết thúc thay cho doanh thu hôm
    /// qua, đúng lời hứa "tự tắt khi hết ngày" ở Trang chủ.
    private var isPastBusinessDay: Bool {
        guard !state.businessDate.isEmpty else { return false }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: attributes.timezoneId) ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date()) > state.businessDate
    }

    var body: some View {
        Group {
            if isPastBusinessDay {
                endedView
            } else {
                ViewThatFits(in: .vertical) {
                    fullView
                    compactView
                    minimalView
                }
            }
        }
        .padding(12)
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(WidgetPalette.mint.opacity(0.32), lineWidth: 1)
        )
        .widgetURL(URL(string: "quaytaphoa://shop/\(attributes.shopId)/revenue"))
    }

    private var endedView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Đã kết thúc · \(attributes.shopName)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.659, green: 0.914, blue: 0.867)) // #A8E9DD
                .lineLimit(1)
                .truncationMode(.tail)
            Text("Ngày bán đã kết thúc")
                .font(.system(.title2, design: .rounded).bold())
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text("Mở app để bắt đầu ngày mới")
                .font(.caption)
                .foregroundStyle(Color(red: 0.702, green: 0.835, blue: 0.808)) // #B3D5CE
                .lineLimit(1)
        }
    }

    private var shopLine: some View {
        Text("Đang bán hàng · \(attributes.shopName)")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(red: 0.659, green: 0.914, blue: 0.867)) // #A8E9DD
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private var metaRow: some View {
        HStack {
            Text("\(state.orderCount) đơn đã thanh toán")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color(red: 0.906, green: 0.965, blue: 0.949)) // #E7F6F2
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer()
            Text("Cập nhật \(updatedClock(state.updatedAtUtc))")
                .font(.caption)
                .foregroundStyle(Color(red: 0.702, green: 0.835, blue: 0.808)) // #B3D5CE
                .lineLimit(1)
        }
    }

    private var fullView: some View {
        VStack(alignment: .leading, spacing: 5) {
            shopLine
            Text(formatVND(state.revenueVnd))
                .font(.system(.largeTitle, design: .rounded).bold().monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
                .privacySensitive()
            metaRow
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
            RevenueBars(values: state.dailyRevenues, showLabels: true, maxHeight: 56)
            Text("Xem doanh thu")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 0.553, green: 0.878, blue: 0.824)) // #8DE0D2
        }
    }

    private var compactView: some View {
        VStack(alignment: .leading, spacing: 4) {
            shopLine
            Text(formatVND(state.revenueVnd))
                .font(.system(.title, design: .rounded).bold().monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
                .privacySensitive()
            metaRow
            RevenueBars(values: state.dailyRevenues, showLabels: false, maxHeight: 34)
        }
    }

    private var minimalView: some View {
        VStack(alignment: .leading, spacing: 4) {
            shopLine
            Text(formatVND(state.revenueVnd))
                .font(.system(.title2, design: .rounded).bold().monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
                .privacySensitive()
            metaRow
        }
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
// Dùng PreviewProvider thay #Preview (macro #Preview cần deployment iOS 17;
// extension giữ mức tối thiểu iOS 16.1). Nội dung preview giữ nguyên dữ liệu cũ.

private func previewEntry(_ snapshot: WidgetSnapshotData, hideAmounts: Bool = false) -> RevenueEntry {
    RevenueEntry(date: .now, snapshot: snapshot, hideAmounts: hideAmounts)
}

struct RevenueWidgetLockLongName_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Tạp hóa Minh Anh — Chi nhánh Nguyễn Trãi", businessDate: "2026-12-14",
            revenueVnd: 7_200_000, orderCount: 24, updatedAtUtc: 1_765_570_000_000,
            dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
            dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
            topProductName: "Mì Hảo Hảo", topProductQuantity: 40)), familyOverride: .accessoryRectangular)
            .previewContext(WidgetPreviewContext(family: .accessoryRectangular))
            .previewDisplayName("Lock Screen — tên dài, doanh thu lớn")
    }
}

struct RevenueWidgetLockEmpty_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-14",
            revenueVnd: 0, orderCount: 0, updatedAtUtc: 1_765_570_000_000)), familyOverride: .accessoryRectangular)
            .previewContext(WidgetPreviewContext(family: .accessoryRectangular))
            .previewDisplayName("Lock Screen — chưa có đơn")
    }
}

struct RevenueWidgetLockTy_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Siêu thị mini An Bình", businessDate: "2026-12-14",
            revenueVnd: 1_250_000_000, orderCount: 312, updatedAtUtc: 1_765_570_000_000,
            dailyRevenues: [900_000_000, 1_100_000_000, 850_000_000, 1_000_000_000, 1_050_000_000, 1_180_000_000, 1_250_000_000],
            dailyOrderCounts: [240, 280, 210, 260, 275, 300, 312])), familyOverride: .accessoryRectangular)
            .previewContext(WidgetPreviewContext(family: .accessoryRectangular))
            .previewDisplayName("Lock Screen — doanh thu tỷ")
    }
}

struct RevenueWidgetLockStale_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-14",
            revenueVnd: 6_000_000, orderCount: 2,
            updatedAtUtc: Int64(Date().addingTimeInterval(-3 * 3600).timeIntervalSince1970 * 1000),
            dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 5_500_000, 6_000_000],
            dailyOrderCounts: [9, 12, 0, 15, 11, 18, 2],
            yesterdaySameTimeRevenueVnd: 5_000_000)), familyOverride: .accessoryRectangular)
            .previewContext(WidgetPreviewContext(family: .accessoryRectangular))
            .previewDisplayName("Lock Screen — dữ liệu cũ")
    }
}

struct RevenueWidgetMedium_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-14",
            revenueVnd: 7_200_000, orderCount: 24, updatedAtUtc: 1_765_570_000_000,
            dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
            dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
            topProductName: "Mì Hảo Hảo", topProductQuantity: 40,
            yesterdaySameTimeRevenueVnd: 5_900_000)), familyOverride: .systemMedium)
            .widgetContainerBackground()
            .previewContext(WidgetPreviewContext(family: .systemMedium))
            .previewDisplayName("Màn hình chính cỡ vừa — biểu đồ 7 ngày")
    }
}

struct RevenueWidgetLockHidden_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-15",
            revenueVnd: 7_200_000, orderCount: 24, updatedAtUtc: 1_765_570_000_000,
            dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
            dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
            topProductName: "Mì Hảo Hảo", topProductQuantity: 40), hideAmounts: true), familyOverride: .accessoryRectangular)
            .previewContext(WidgetPreviewContext(family: .accessoryRectangular))
            .previewDisplayName("Lock Screen — ẩn số tiền")
    }
}

// Preview dạng View (không phải Widget) để đặt được cỡ chữ trợ năng qua
// environment; khung 172×76 chỉ là giàn preview mô phỏng ô accessoryRectangular.
struct RevenueWidgetLockAccessibility_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Tạp hóa Minh Anh — Chi nhánh Nguyễn Trãi", businessDate: "2026-12-19",
            revenueVnd: 1_250_000_000, orderCount: 312,
            updatedAtUtc: Int64(Date().timeIntervalSince1970 * 1000),
            dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
            dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
            topProductName: "Mì Hảo Hảo", topProductQuantity: 40,
            yesterdaySameTimeRevenueVnd: 5_900_000)), familyOverride: .accessoryRectangular)
            .environment(\.dynamicTypeSize, .accessibility3)
            .frame(width: 172, height: 76)
            .previewDisplayName("Lock Screen — cỡ chữ hệ thống lớn (chống cắt nội dung)")
    }
}

struct SellingActivitySmall_Previews: PreviewProvider {
    static var previews: some View {
        SellingActivityLockView(
            attributes: SellingActivityAttributes(shopId: "s1", shopName: "Tạp hóa Minh Anh — Chi nhánh Nguyễn Trãi", timezoneId: "Asia/Ho_Chi_Minh"),
            state: SellingActivityAttributes.ContentState(
                revenueVnd: 1_250_000_000, orderCount: 312,
                updatedAtUtc: Int64(Date().timeIntervalSince1970 * 1000),
                dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
                businessDate: "2026-12-19"))
            .background(WidgetPalette.cardBackground)
            .environment(\.dynamicTypeSize, .accessibility3)
            .frame(height: 150)
            .previewDisplayName("Live Activity — khung máy nhỏ, tên dài, tiền tỷ, chữ trợ năng")
    }
}

struct SellingActivityLarge_Previews: PreviewProvider {
    static var previews: some View {
        SellingActivityLockView(
            attributes: SellingActivityAttributes(shopId: "s1", shopName: "Tạp hóa Minh Anh", timezoneId: "Asia/Ho_Chi_Minh"),
            state: SellingActivityAttributes.ContentState(
                revenueVnd: 7_200_000, orderCount: 24,
                updatedAtUtc: Int64(Date().timeIntervalSince1970 * 1000),
                dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
                businessDate: "2026-12-19"))
            .background(WidgetPalette.cardBackground)
            .frame(height: 220)
            .previewDisplayName("Live Activity — khung máy lớn")
    }
}

struct RevenueWidgetLarge_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Tạp hóa Minh Anh — Chi nhánh Nguyễn Trãi", businessDate: "2026-12-15",
            revenueVnd: 7_200_000, orderCount: 24,
            updatedAtUtc: Int64(Date().timeIntervalSince1970 * 1000),
            dailyRevenues: [3_100_000, 4_200_000, 0, 5_800_000, 4_700_000, 6_100_000, 7_200_000],
            dailyOrderCounts: [9, 12, 0, 15, 11, 18, 24],
            topProductName: "Mì Hảo Hảo", topProductQuantity: 40,
            yesterdaySameTimeRevenueVnd: 5_900_000)), familyOverride: .systemLarge)
            .widgetContainerBackground()
            .previewContext(WidgetPreviewContext(family: .systemLarge))
            .previewDisplayName("Thẻ lớn — doanh thu + 7 cột")
    }
}

struct RevenueWidgetLargeEmptyHidden_Previews: PreviewProvider {
    static var previews: some View {
        RevenueWidgetView(entry: previewEntry(WidgetSnapshotData(
            shopId: "s1", shopName: "Tạp hóa Minh Anh", businessDate: "2026-12-15",
            revenueVnd: 0, orderCount: 0,
            updatedAtUtc: Int64(Date().timeIntervalSince1970 * 1000)), hideAmounts: true), familyOverride: .systemLarge)
            .widgetContainerBackground()
            .previewContext(WidgetPreviewContext(family: .systemLarge))
            .previewDisplayName("Thẻ lớn — chưa có đơn, ẩn tiền")
    }
}
