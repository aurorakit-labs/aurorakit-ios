import SwiftUI

/// S03 Home chủ / S04 Home nhân viên.
/// Chủ: dashboard doanh thu gọn (Ngày/Tuần/Tháng/Năm) + nút quét nổi bật.
/// Nhân viên: chỉ bán hàng, KHÔNG thấy doanh thu.
struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    var onStartSelling: () -> Void
    var onOpenOrders: () -> Void
    var onOpenSettings: () -> Void
    @State private var dashboardPeriod: RevenuePeriod = .day
    @State private var dashboardSummary: RevenueSummary?
    @State private var revenuePushed = false

    var body: some View {
        ScrollView {
            VStack(spacing: AppTheme.space16) {
                header
                if store.isStaff {
                    staffHome
                } else {
                    ownerHome
                }
            }
            .padding(AppTheme.space16)
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle(store.currentShop?.name ?? "Trang chủ")
        .onAppear { store.refreshDerived() }
        .compatNavigationDestination(isPresented: $revenuePushed) {
            RevenueView(initialPeriod: .day, initialAnchor: Date())
        }
        .onChange(of: store.revenueDeepLinkRequest) { _ in
            if !store.isStaff { revenuePushed = true }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.isStaff ? "Quầy nhân viên" : "Tổng quan chủ")
                    .font(.title3.bold())
                    .foregroundStyle(AppTheme.palette.textPrimary)
                Text(store.currentShop?.name ?? "")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.palette.textSecondary)
            }
            Spacer()
            if store.pendingOutboxCount > 0 {
                StatusBadge(text: "\(store.pendingOutboxCount) đơn chờ gửi",
                            systemImage: "arrow.up.circle.fill",
                            color: AppTheme.palette.accentOrange)
            }
        }
    }

    // S03
    private var ownerHome: some View {
        VStack(spacing: AppTheme.space16) {
            PrimaryButton(title: "Quét mã bán hàng", systemImage: "barcode.viewfinder", action: onStartSelling)

            dashboardCard

            // Live Activity chỉ từ iOS 16.1; iOS 15 không hiện thẻ bật/tắt.
            if #available(iOS 16.1, *) {
                sellingActivityCard
            }

            HStack(spacing: AppTheme.space12) {
                NavigationLink {
                    DevicesView()
                } label: {
                    shortcutLabel(title: "Quầy chung", systemImage: "person.2.fill")
                }
                NavigationLink {
                    PrintersView()
                } label: {
                    shortcutLabel(title: "Máy in", systemImage: "printer.fill")
                }
            }

            if store.pendingOutboxCount > 0 {
                ErrorBanner(message: "Có \(store.pendingOutboxCount) đơn trên thiết bị này đang chờ gửi về quầy chủ.",
                            retryTitle: "Xem đơn", retry: onOpenOrders)
            }

            Button {
                onOpenOrders()
            } label: {
                shortcutLabel(title: "Đơn hàng gần đây", systemImage: "list.bullet.rectangle.fill")
            }
        }
    }

    /// Thẻ Live Activity "Đang bán hàng": chủ shop bật để xem doanh thu + biểu đồ 7 ngày
    /// ngay trên màn hình khóa; tự kết thúc khi tắt hoặc hết ngày kinh doanh.
    private var sellingActivityCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.space8) {
            HStack(spacing: AppTheme.space8) {
                Image(systemName: "lock.rectangle.stack.fill")
                    .foregroundStyle(AppTheme.palette.primaryButton)
                Text("Doanh thu trên màn hình khóa").font(.headline)
                    .foregroundStyle(AppTheme.palette.textPrimary)
                Spacer()
                if store.sellingActivityActive {
                    StatusBadge(text: "Đang bán hàng", systemImage: "circle.fill", color: AppTheme.palette.success)
                }
            }
            Text(store.sellingActivityActive
                 ? "Thẻ Đang bán hàng đang hiện trên màn hình khóa và tự cập nhật sau mỗi đơn. Thẻ tự tắt khi hết ngày; chạm vào thẻ để mở doanh thu."
                 : "Bật để hiện thẻ Đang bán hàng trên màn hình khóa: doanh thu hôm nay, số đơn và biểu đồ 7 ngày, tự cập nhật sau mỗi đơn và tự tắt khi hết ngày.")
                .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            SecondaryButton(title: store.sellingActivityActive ? "Tắt thẻ màn hình khóa" : "Bật thẻ màn hình khóa",
                            systemImage: store.sellingActivityActive ? "stop.circle" : "play.circle") {
                store.toggleSellingActivity()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .onAppear { store.refreshSellingActivityState() }
    }

    /// Dashboard gọn trên Trang chủ: shop đang bán được bao nhiêu, tăng/giảm ra sao.
    private var dashboardCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.space12) {
            HStack {
                Text("Doanh thu").font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
                Spacer()
                if let summary = dashboardSummary {
                    Text(summary.range.label).font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
            }
            Picker("Kỳ doanh thu", selection: $dashboardPeriod) {
                ForEach(RevenuePeriod.allCases, id: \.self) { period in
                    Text(period.title).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: dashboardPeriod) { _ in loadDashboard() }

            if let summary = dashboardSummary {
                MoneyText(vnd: summary.revenueVnd, font: .moneyTotal())
                RevenueDeltaText(summary: summary)
                HStack(spacing: AppTheme.space16) {
                    Label("\(summary.paidOrderCount) đơn đã thanh toán", systemImage: AppSymbol.receipt)
                    Label("TB \(Money.format(summary.averageOrderVnd))/đơn", systemImage: "divide.circle")
                    if summary.cancelledCount > 0 {
                        Label("\(summary.cancelledCount) đơn hủy", systemImage: "xmark.circle")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(AppTheme.palette.textSecondary)

                RevenueTrendChart(buckets: summary.trend, compact: true)
                    .frame(height: 110)

                NavigationLink {
                    RevenueView(initialPeriod: dashboardPeriod, initialAnchor: Date())
                } label: {
                    Label("Xem chi tiết doanh thu", systemImage: "chart.bar.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(minHeight: AppTheme.minTouch)
            } else {
                Text("Chưa có dữ liệu doanh thu cho kỳ này.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .onAppear { loadDashboard() }
        .onChange(of: store.currentShop?.id) { _ in loadDashboard() }
        .onChange(of: store.todayRevenue?.revenueVnd) { _ in loadDashboard() }
        .onChange(of: store.todayRevenue?.orderCount) { _ in loadDashboard() }
    }

    private func loadDashboard() {
        dashboardSummary = store.revenueSummary(period: dashboardPeriod, anchor: Date())
    }

    // S04 — nhân viên chỉ bán hàng, không doanh thu, không cài đặt hệ thống.
    private var staffHome: some View {
        VStack(spacing: AppTheme.space16) {
            VStack(alignment: .leading, spacing: AppTheme.space8) {
                Text("Sẵn sàng bán hàng").font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
                Text("Quét mã hoặc tìm sản phẩm để tạo đơn. Đơn sẽ tự gửi về quầy chủ khi có kết nối.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                if store.pendingOutboxCount > 0 {
                    StatusBadge(text: "\(store.pendingOutboxCount) đơn trên thiết bị này đang chờ gửi",
                                systemImage: "arrow.up.circle.fill", color: AppTheme.palette.accentOrange)
                } else {
                    StatusBadge(text: "Đã gửi hết đơn", systemImage: "checkmark.circle.fill",
                                color: AppTheme.palette.success)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()

            PrimaryButton(title: "Quét mã bán hàng", systemImage: "barcode.viewfinder", action: onStartSelling)

            Button {
                onOpenOrders()
            } label: {
                shortcutLabel(title: "Đơn của tôi", systemImage: "list.bullet.rectangle.fill")
            }
        }
    }

    private func shortcutLabel(title: String, systemImage: String) -> some View {
        HStack(spacing: AppTheme.space8) {
            Image(systemName: systemImage)
            Text(title).font(.headline)
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
        }
        .frame(maxWidth: .infinity, minHeight: AppTheme.minTouch)
        .padding(.horizontal, AppTheme.space12)
        .foregroundStyle(AppTheme.palette.selectedText)
        .background(AppTheme.palette.selectedBackground)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
        .accessibilityLabel(title)
    }
}
