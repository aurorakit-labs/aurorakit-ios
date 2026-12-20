import SwiftUI

/// S12 Danh sách đơn: phân trang, trạng thái đang gửi đơn (chờ ACK) cho staff.
struct OrderListView: View {
    @EnvironmentObject private var store: AppStore
    @State private var orders: [Order] = []
    @State private var pendingIds: Set<String> = []
    @State private var isLoading = false
    @State private var hasMore = true
    @State private var showExport = false
    private let pageSize = 30

    var body: some View {
        List {
            if orders.isEmpty && !isLoading {
                EmptyStateView(systemImage: "list.bullet.rectangle",
                               title: "Chưa có đơn hàng",
                               message: "Đơn đã lưu sẽ xuất hiện tại đây, kể cả khi không có Internet.")
                    .listRowBackground(Color.clear)
            }
            ForEach(orders) { order in
                NavigationLink {
                    OrderDetailView(orderId: order.id)
                } label: {
                    HStack(spacing: AppTheme.space12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(order.displayOrderCode)
                                .font(.body.weight(.medium))
                                .foregroundStyle(AppTheme.palette.textPrimary)
                            Text("\(order.customerName ?? "Khách lẻ") · \(order.paymentMethod.displayName) · Quầy \(order.counterCode)")
                                .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                            Text(TimeUtil.displayTime(ms: order.createdAtUtc,
                                                      timezoneId: store.currentShop?.timezone ?? "Asia/Ho_Chi_Minh"))
                                .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        Spacer()
                        if order.status == .cancelled {
                            StatusBadge(text: "Đã hủy", systemImage: "xmark.circle.fill", color: AppTheme.palette.error)
                        } else if pendingIds.contains(order.id) {
                            StatusBadge(text: "Đang gửi đơn", systemImage: "arrow.up.circle.fill", color: AppTheme.palette.accentOrange)
                        }
                        MoneyText(vnd: order.totalVnd, font: .money(.headline))
                    }
                    .padding(.vertical, AppTheme.space4)
                }
                .onAppear {
                    if order.id == orders.last?.id { loadMore() }
                }
            }
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .listStyle(.plain)
        .background(AppTheme.palette.appBackground)
        .navigationTitle(store.isStaff ? "Đơn của tôi" : "Đơn hàng")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showExport = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Xuất báo cáo đơn hàng")
            }
        }
        .sheet(isPresented: $showExport) {
            CompatNavigationView { ExportOrdersView() }
        }
        .refreshable { reload() }
        .onAppear { reload() }
    }

    private func reload() {
        orders = (try? store.orderHistory(limit: pageSize, offset: 0)) ?? []
        pendingIds = store.pendingOrderIds()
        hasMore = orders.count == pageSize
        store.refreshDerived()
    }

    private func loadMore() {
        guard hasMore, !isLoading else { return }
        isLoading = true
        let next = (try? store.orderHistory(limit: pageSize, offset: orders.count)) ?? []
        orders.append(contentsOf: next)
        hasMore = next.count == pageSize
        isLoading = false
    }
}

/// S13 Chi tiết đơn: mở lại phiếu, hủy kèm lý do (chỉ owner), in/chia sẻ từ phiếu.
struct OrderDetailView: View {
    @EnvironmentObject private var store: AppStore
    var orderId: String
    @State private var receipt: Receipt?
    @State private var showCancel = false
    @State private var errorText: String?

    var body: some View {
        Group {
            if let receipt {
                VStack(spacing: 0) {
                    BillView(receipt: receipt)
                    if receipt.order.status == .paid {
                        cancelSection(receipt)
                    }
                    if let errorText {
                        ErrorBanner(message: errorText)
                            .padding(.horizontal, AppTheme.space16)
                            .padding(.bottom, AppTheme.space12)
                    }
                }
            } else {
                ProgressView("Đang tải đơn…")
            }
        }
        .background(AppTheme.palette.appBackground)
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle("Chi tiết đơn")
        .onAppear { load() }
        .sheet(isPresented: $showCancel) {
            if let receipt {
                CancelOrderSheet(receipt: receipt) { reason in
                    cancel(reason: reason)
                }
            }
        }
    }

    /// Hủy đơn là thao tác nhạy cảm: để kín đáo ở cuối màn, không chiếm chỗ như nút chính.
    /// Chỉ chủ quầy hủy được và bắt buộc ghi lý do + xác nhận đã hoàn tiền cho khách.
    @ViewBuilder
    private func cancelSection(_ receipt: Receipt) -> some View {
        VStack(spacing: AppTheme.space8) {
            Divider()
            if store.isStaff {
                Text("Nhân viên không hủy được đơn đã lưu. Hãy nhờ chủ quầy hủy nếu cần.")
                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Button(role: .destructive) {
                    showCancel = true
                } label: {
                    Label("Hủy đơn này", systemImage: "xmark.circle")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: AppTheme.minTouch)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("Đơn đã thanh toán chỉ nên hủy khi đã hoàn tiền cho khách. Đơn hủy vẫn giữ trong lịch sử nhưng không tính vào doanh thu.")
                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, AppTheme.space16)
        .padding(.bottom, AppTheme.space16)
    }

    private func load() {
        receipt = try? store.receipt(for: orderId)
    }

    private func cancel(reason: String) {
        do {
            try store.cancelOrder(orderId: orderId, reason: reason)
            errorText = nil
            load()
        } catch let error as DomainError {
            errorText = error.userMessage
        } catch {
            errorText = "Không hủy được đơn. Hãy thử lại."
        }
    }
}

/// Hộp hủy đơn: chọn lý do, ghi chú thêm và xác nhận đã hoàn tiền trước khi hủy được.
struct CancelOrderSheet: View {
    @Environment(\.dismiss) private var dismiss
    var receipt: Receipt
    var onConfirm: (String) -> Void
    @State private var selectedReason = "Khách đổi ý"
    @State private var note = ""
    @State private var refunded = false

    private let reasons = ["Khách đổi ý", "Nhập sai hàng", "Sai giá", "Khách trả hàng", "Lý do khác"]

    private var fullReason: String {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedNote.isEmpty ? selectedReason : "\(selectedReason) — \(trimmedNote)"
    }

    var body: some View {
        CompatNavigationView {
            Form {
                Section {
                    HStack {
                        Text("Mã đơn").foregroundStyle(AppTheme.palette.textSecondary)
                        Spacer()
                        Text(receipt.order.displayOrderCode).font(.system(.body, design: .monospaced).weight(.semibold))
                    }
                    HStack {
                        Text("Số tiền cần hoàn").foregroundStyle(AppTheme.palette.textSecondary)
                        Spacer()
                        MoneyText(vnd: receipt.order.totalVnd, font: .money(.headline))
                    }
                    HStack {
                        Text("Hình thức đã nhận").foregroundStyle(AppTheme.palette.textSecondary)
                        Spacer()
                        Text(receipt.order.paymentMethod.displayName)
                    }
                } header: {
                    Text("Đơn sắp hủy")
                } footer: {
                    Text("Đơn hủy vẫn giữ trong lịch sử để đối soát nhưng không tính vào doanh thu.")
                }
                Section("Lý do hủy") {
                    Picker("Lý do", selection: $selectedReason) {
                        ForEach(reasons, id: \.self) { reason in
                            Text(reason).tag(reason)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    CompatMultilineTextField(placeholder: "Ghi chú thêm (không bắt buộc)", text: $note, lineRange: 1...3)
                }
                Section {
                    Toggle("Đã hoàn \(Money.format(receipt.order.totalVnd)) cho khách", isOn: $refunded)
                        .frame(minHeight: AppTheme.minTouch)
                } footer: {
                    Text("Chỉ xác nhận hủy sau khi đã trả tiền cho khách bằng tiền mặt hoặc chuyển khoản lại.")
                }
                Section {
                    Button(role: .destructive) {
                        onConfirm(fullReason)
                        dismiss()
                    } label: {
                        Label("Xác nhận hủy đơn", systemImage: "xmark.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: AppTheme.minTouch)
                    }
                    .disabled(!refunded)
                }
            }
            .navigationTitle("Hủy đơn hàng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .compatMediumLargeDetents()
    }
}

/// Dòng so sánh với kỳ trước: % khi kỳ trước > 0, thông tin có nghĩa khi kỳ trước bằng 0.
struct RevenueDeltaText: View {
    var summary: RevenueSummary

    var body: some View {
        let comparison = summary.isPartialComparison ? "cùng thời điểm kỳ trước" : "kỳ trước"
        if let percent = summary.deltaPercent {
            let up = summary.deltaVnd >= 0
            Label("\(up ? "+" : "")\(Self.formatPercent(percent)) so với \(comparison) (\(Money.format(summary.deltaVnd)))",
                  systemImage: up ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(up ? AppTheme.palette.success : AppTheme.palette.error)
        } else if summary.revenueVnd > 0 {
            Label("Kỳ trước chưa có doanh thu — kỳ này \(Money.format(summary.revenueVnd))",
                  systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.palette.success)
        } else {
            Label("Chưa có doanh thu ở cả hai kỳ", systemImage: "minus.circle")
                .font(.subheadline)
                .foregroundStyle(AppTheme.palette.textSecondary)
        }
    }

    static func formatPercent(_ value: Double) -> String {
        let text = String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
        return "\(text)%"
    }
}

/// Biểu đồ xu hướng doanh thu theo cột (giờ/ngày/tháng tùy kỳ), vẽ tay để
/// chạy iOS 15 (Charts là iOS 16): cột theo tỉ lệ doanh thu, trục tiền bên
/// trái (Money.compact), nhãn kỳ thưa dần khi nhiều cột, trạng thái rỗng rõ ràng.
struct RevenueTrendChart: View {
    var buckets: [RevenueTrendBucket]
    var compact: Bool = false

    var body: some View {
        if buckets.isEmpty {
            Text("Chưa có dữ liệu doanh thu cho kỳ này.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.palette.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Biểu đồ xu hướng doanh thu: chưa có dữ liệu")
        } else {
            chartBody
                .accessibilityLabel("Biểu đồ xu hướng doanh thu")
        }
    }

    private var maxRevenue: Int64 {
        max(buckets.map(\.revenueVnd).max() ?? 0, 1)
    }

    /// Mốc tiền trục dọc: gọn 3 mốc (0, giữa, cao nhất), đầy đủ 4 mốc.
    private var yTicks: [Int64] {
        let divisions = compact ? 2 : 3
        return (0...divisions).map { maxRevenue * Int64($0) / Int64(divisions) }
    }

    private var chartBody: some View {
        let labelStep = max(1, buckets.count / (compact ? 6 : 8))
        return VStack(spacing: AppTheme.space4) {
            HStack(alignment: .top, spacing: AppTheme.space8) {
                // Nhãn trục tiền bên trái, cùng chiều cao với vùng cột để thẳng hàng mốc.
                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(yTicks.enumerated()), id: \.offset) { _, tick in
                            let fraction = CGFloat(tick) / CGFloat(maxRevenue)
                            Text(Money.compact(tick))
                                .font(.caption2)
                                .foregroundStyle(AppTheme.palette.textSecondary)
                                .offset(y: (1 - fraction) * (geometry.size.height - 12) - 6)
                        }
                    }
                }
                .frame(width: 44)

                GeometryReader { geometry in
                    ZStack(alignment: .bottom) {
                        // Đường kẻ ngang tại các mốc tiền.
                        ForEach(Array(yTicks.enumerated()), id: \.offset) { _, tick in
                            let fraction = CGFloat(tick) / CGFloat(maxRevenue)
                            Rectangle()
                                .fill(AppTheme.palette.border.opacity(0.5))
                                .frame(height: 1)
                                .offset(y: -fraction * (geometry.size.height - 12))
                        }
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(Array(buckets.enumerated()), id: \.offset) { _, bucket in
                                let fraction = CGFloat(bucket.revenueVnd) / CGFloat(maxRevenue)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(AppTheme.palette.primaryButton)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: bucket.revenueVnd > 0
                                           ? max(3, fraction * (geometry.size.height - 12))
                                           : 2)
                            }
                        }
                    }
                }
            }
            HStack(spacing: 2) {
                ForEach(Array(buckets.enumerated()), id: \.offset) { index, bucket in
                    Text(index % labelStep == 0 ? bucket.label : "")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.leading, 52)
        }
    }
}

/// S14 Doanh thu theo kỳ (Ngày/Tuần/Tháng/Năm) theo múi giờ shop; doanh thu theo quầy là Pro.
/// Nhân viên không vào được màn này từ UI (Home nhân viên không có lối tắt doanh thu).
struct RevenueView: View {
    @EnvironmentObject private var store: AppStore
    @State private var period: RevenuePeriod
    @State private var anchor: Date
    @State private var summary: RevenueSummary?

    init(initialPeriod: RevenuePeriod = .day, initialAnchor: Date = Date()) {
        _period = State(initialValue: initialPeriod)
        _anchor = State(initialValue: initialAnchor)
    }

    private var currentRange: RevenuePeriodRange? { summary?.range }
    private var canGoNext: Bool {
        guard let range = currentRange else { return false }
        return range.end <= Date()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppTheme.space16) {
                periodControls
                if let summary {
                    kpiCard(summary)
                    trendCard(summary)
                    topProductsCard(summary)
                    paymentCard(summary)
                    counterCard(summary)
                    cancelledCard(summary)
                } else {
                    Text("Chưa có dữ liệu doanh thu cho kỳ này.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardStyle()
                }
            }
            .padding(AppTheme.space16)
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle("Doanh thu")
        .onAppear { load() }
        .onChange(of: period) { _ in anchor = Date(); load() }
    }

    private var periodControls: some View {
        VStack(spacing: AppTheme.space12) {
            Picker("Kỳ", selection: $period) {
                ForEach(RevenuePeriod.allCases, id: \.self) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Button {
                    shift(by: -1)
                } label: {
                    Image(systemName: "chevron.left").frame(width: AppTheme.minTouch, height: AppTheme.minTouch)
                }
                .accessibilityLabel("Kỳ trước")
                Spacer()
                Text(currentRange?.label ?? "")
                    .font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
                    .multilineTextAlignment(.center)
                Spacer()
                Button {
                    shift(by: 1)
                } label: {
                    Image(systemName: "chevron.right").frame(width: AppTheme.minTouch, height: AppTheme.minTouch)
                }
                .disabled(!canGoNext)
                .accessibilityLabel("Kỳ sau")
            }
        }
    }

    private func shift(by steps: Int) {
        guard let range = currentRange, let shop = store.currentShop else { return }
        let shifted = RevenueAnalytics.shiftedRange(range, by: steps, timezoneId: shop.timezone)
        anchor = shifted.start
        load()
    }

    private func kpiCard(_ summary: RevenueSummary) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.space8) {
            Text("Doanh thu \(summary.range.label)").font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            MoneyText(vnd: summary.revenueVnd, font: .moneyTotal())
            RevenueDeltaText(summary: summary)
            HStack(spacing: AppTheme.space16) {
                Label("\(summary.paidOrderCount) đơn đã thanh toán", systemImage: "checkmark.circle.fill")
                Label("TB \(Money.format(summary.averageOrderVnd))/đơn", systemImage: "divide.circle")
            }
            .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            Text("Doanh thu chỉ tính đơn đã thanh toán. App không lưu giá vốn nên không tính lợi nhuận.")
                .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func trendCard(_ summary: RevenueSummary) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.space12) {
            Text("Xu hướng").font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
            if summary.paidOrderCount == 0 {
                Text("Chưa có đơn đã thanh toán trong kỳ này.").font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            } else {
                RevenueTrendChart(buckets: summary.trend)
                    .frame(height: 200)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func topProductsCard(_ summary: RevenueSummary) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.space12) {
            Text("Sản phẩm bán chạy").font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
            if summary.topProducts.isEmpty {
                Text("Chưa có sản phẩm nào bán trong kỳ này.").font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            } else {
                ForEach(Array(summary.topProducts.enumerated()), id: \.offset) { _, rank in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rank.name).font(.subheadline.weight(.medium))
                                .foregroundStyle(AppTheme.palette.textPrimary)
                            Text("\(rank.quantity) món").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        Spacer()
                        MoneyText(vnd: rank.revenueVnd, font: .money(.headline))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func paymentCard(_ summary: RevenueSummary) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.space12) {
            Text("Phương thức thanh toán").font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
            if summary.byPaymentMethod.isEmpty {
                Text("Chưa có đơn đã thanh toán trong kỳ này.").font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            } else {
                ForEach(summary.byPaymentMethod, id: \.method) { rank in
                    HStack {
                        Text(rank.method.displayName).font(.subheadline)
                        Spacer()
                        Text("\(rank.orderCount) đơn").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        if summary.revenueVnd > 0 {
                            Text(RevenueDeltaText.formatPercent(Double(rank.revenueVnd) / Double(summary.revenueVnd) * 100))
                                .font(.caption.weight(.semibold)).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        MoneyText(vnd: rank.revenueVnd, font: .money(.headline))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func counterCard(_ summary: RevenueSummary) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.space12) {
            HStack {
                Text("Doanh thu theo quầy").font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
                if !store.isPro {
                    StatusBadge(text: "Pro", systemImage: "crown.fill", color: AppTheme.palette.accentOrange)
                }
            }
            if store.isPro {
                if summary.byCounter.isEmpty {
                    Text("Chưa có đơn nào trong kỳ này.").font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                } else {
                    ForEach(summary.byCounter, id: \.counterCode) { rank in
                        HStack {
                            Text("Quầy \(rank.counterCode)").font(.subheadline)
                            Spacer()
                            Text("\(rank.orderCount) đơn").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                            MoneyText(vnd: rank.revenueVnd, font: .money(.headline))
                        }
                    }
                }
            } else {
                Text("Gói Pro cho phép xem doanh thu tách theo từng quầy. Doanh thu tổng ở trên vẫn dùng miễn phí.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                NavigationLink {
                    ProView()
                } label: {
                    Label("Xem gói Pro", systemImage: "crown.fill").font(.subheadline.weight(.semibold))
                }
                .frame(minHeight: AppTheme.minTouch)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func cancelledCard(_ summary: RevenueSummary) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.space8) {
            Text("Đơn hủy").font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
            Label("\(summary.cancelledCount) đơn hủy trong kỳ (không tính vào doanh thu)", systemImage: "xmark.circle")
                .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func load() {
        summary = store.revenueSummary(period: period, anchor: anchor)
    }
}

/// Xuất báo cáo đơn hàng CSV (Excel) hoặc PDF theo khoảng ngày, phục vụ đối soát/khai thuế (domain-v1 §20).
struct ExportOrdersView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    enum RangePreset: String, CaseIterable {
        case today = "Hôm nay"
        case last7Days = "7 ngày qua"
        case thisMonth = "Tháng này"
        case all = "Tất cả"
        case custom = "Tùy chọn"
    }

    enum ExportFormat: String, CaseIterable {
        case csv = "CSV (Excel)"
        case pdf = "PDF"
    }

    @State private var preset: RangePreset = .thisMonth
    @State private var format: ExportFormat = .csv
    @State private var customFrom = Date()
    @State private var customTo = Date()
    @State private var details: [OrderDetail] = []
    @State private var isExporting = false
    @State private var shareFile: ShareableFile?
    @State private var errorMessage: String?

    private var shopTimezone: String { store.currentShop?.timezone ?? "Asia/Ho_Chi_Minh" }

    private var range: (from: String, to: String) {
        let today = TimeUtil.businessDate(timezoneId: shopTimezone)
        switch preset {
        case .today:
            return (today, today)
        case .last7Days:
            return (businessDate(offsetDays: -6), today)
        case .thisMonth:
            return (monthStart(), today)
        case .all:
            return ("2000-01-01", today)
        case .custom:
            let from = TimeUtil.businessDate(for: customFrom, timezoneId: shopTimezone)
            let to = TimeUtil.businessDate(for: customTo, timezoneId: shopTimezone)
            return from <= to ? (from, to) : (to, from)
        }
    }

    private var summary: OrderExportSummary { OrderExport.summary(details: details) }

    var body: some View {
        Form {
            Section {
                Picker("Khoảng ngày", selection: $preset) {
                    ForEach(RangePreset.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                if preset == .custom {
                    DatePicker("Từ ngày", selection: $customFrom, displayedComponents: .date)
                    DatePicker("Đến ngày", selection: $customTo, displayedComponents: .date)
                }
                Picker("Định dạng", selection: $format) {
                    ForEach(ExportFormat.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                Text(format == .csv
                     ? "File CSV mở bằng Excel/Google Sheets, gồm từng đơn kèm sản phẩm và dòng tổng kết ở cuối."
                     : "File PDF A4 gồm tổng kết doanh thu và bảng đơn hàng, tiện in lưu hồ sơ.")
                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
            } header: {
                Text("Phạm vi báo cáo")
            }

            Section {
                CompatLabeledContent("Đơn đã thanh toán", value: "\(summary.paidOrderCount)")
                CompatLabeledContent("Đơn đã hủy", value: "\(summary.cancelledOrderCount)")
                CompatLabeledContent("Doanh thu") {
                    MoneyText(vnd: summary.revenueVnd, font: .money(.body))
                }
                if details.isEmpty {
                    Text("Không có đơn nào trong khoảng ngày này.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
            } header: {
                Text("Tổng kết \(range.from) → \(range.to)")
            } footer: {
                Text(store.isStaff
                     ? "Bạn đang ở quầy nhân viên: báo cáo chỉ gồm đơn của thiết bị này."
                     : "Doanh thu chỉ tính đơn đã thanh toán; đơn hủy được liệt kê riêng và không cộng vào doanh thu.")
            }

            Section {
                PrimaryButton(title: "Xuất file \(format == .csv ? "CSV" : "PDF")",
                              systemImage: "square.and.arrow.up", isLoading: isExporting) {
                    runExport()
                }
                .disabled(isExporting || details.isEmpty)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle("Xuất báo cáo đơn hàng")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") { dismiss() }
            }
        }
        .onAppear { reload() }
        .onChange(of: preset) { _ in reload() }
        .onChange(of: customFrom) { _ in if preset == .custom { reload() } }
        .onChange(of: customTo) { _ in if preset == .custom { reload() } }
        .sheet(item: $shareFile) { file in
            ShareSheetView(url: file.url, subject: "Báo cáo đơn hàng \(range.from) – \(range.to)")
        }
        .alert("Không xuất được báo cáo", isPresented: Binding(get: { errorMessage != nil },
                                                                set: { if !$0 { errorMessage = nil } })) {
            Button("Đóng", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func businessDate(offsetDays: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: shopTimezone) ?? .current
        let date = calendar.date(byAdding: .day, value: offsetDays, to: Date()) ?? Date()
        return TimeUtil.businessDate(for: date, timezoneId: shopTimezone)
    }

    private func monthStart() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: shopTimezone) ?? .current
        let components = calendar.dateComponents([.year, .month], from: Date())
        let date = calendar.date(from: components) ?? Date()
        return TimeUtil.businessDate(for: date, timezoneId: shopTimezone)
    }

    private func reload() {
        do {
            details = try store.ordersForExport(fromBusinessDate: range.from, toBusinessDate: range.to)
        } catch {
            details = []
            errorMessage = (error as? DomainError)?.userMessage ?? error.localizedDescription
        }
    }

    private func runExport() {
        isExporting = true
        let details = self.details
        let range = self.range
        let format = self.format
        let shopName = store.currentShop?.name ?? "Quầy Tạp Hóa"
        let timezoneId = shopTimezone
        Task {
            // Dựng file ngoài luồng chính để giao diện không khựng với khoảng ngày dài.
            let file = await Task.detached(priority: .userInitiated) { () -> ShareableFile? in
                switch format {
                case .csv:
                    let csv = OrderExport.csv(details: details, shopName: shopName, timezoneId: timezoneId,
                                              fromBusinessDate: range.from, toBusinessDate: range.to)
                    guard let url = ShareFileWriter.write(Data(csv.utf8),
                                                          fileName: "don-hang-\(range.from)-\(range.to).csv") else { return nil }
                    return ShareableFile(url: url)
                case .pdf:
                    let data = OrderExportPDF.data(details: details, shopName: shopName, timezoneId: timezoneId,
                                                   fromBusinessDate: range.from, toBusinessDate: range.to)
                    guard let url = ShareFileWriter.write(data,
                                                          fileName: "bao-cao-don-hang-\(range.from)-\(range.to).pdf") else { return nil }
                    return ShareableFile(url: url)
                }
            }.value
            isExporting = false
            if let file {
                shareFile = file
            } else {
                errorMessage = "Không tạo được file báo cáo. Hãy thử lại."
            }
        }
    }
}
