import SwiftUI

/// S03 Home chủ / S04 Home nhân viên.
/// Chủ: doanh thu hôm nay, số đơn, lối tắt Quầy chung + Máy in, trạng thái đơn chờ gửi.
/// Nhân viên: chỉ bán hàng, KHÔNG thấy doanh thu.
struct HomeView: View {
    @Environment(AppStore.self) private var store
    var onStartSelling: () -> Void
    var onOpenOrders: () -> Void
    var onOpenSettings: () -> Void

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
            VStack(alignment: .leading, spacing: AppTheme.space8) {
                Text("Doanh thu hôm nay").font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                MoneyText(vnd: store.todayRevenue?.revenueVnd ?? 0, font: .moneyTotal())
                HStack(spacing: AppTheme.space16) {
                    Label("\(store.todayRevenue?.orderCount ?? 0) đơn", systemImage: "receipt")
                    if (store.todayRevenue?.cancelledCount ?? 0) > 0 {
                        Label("\(store.todayRevenue?.cancelledCount ?? 0) đơn hủy", systemImage: "xmark.circle")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(AppTheme.palette.textSecondary)
                NavigationLink {
                    RevenueView()
                } label: {
                    Label("Xem doanh thu chi tiết", systemImage: "chart.bar.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(minHeight: AppTheme.minTouch)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()

            PrimaryButton(title: "Quét mã bán hàng", systemImage: "barcode.viewfinder", action: onStartSelling)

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
