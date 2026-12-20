import SwiftUI

/// Khung điều hướng chính.
/// - Chưa có cửa hàng: S01 Chào mừng → S02 Tạo cửa hàng (hoặc tham gia quầy S15/S16).
/// - iPhone (compact): TabView 4 tab Trang chủ / Sản phẩm / Đơn hàng / Cài đặt.
/// - iPad (regular): NavigationSplitView với sidebar native.
/// Luồng bán lõi: Trang chủ → S08 Quét → S09 Giỏ → S10 Thanh toán → S11 Bill → Đơn mới.
struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .home
    @State private var sellingPresented = false
    @State private var sidebarSelection: AppTab? = .home

    enum AppTab: String, CaseIterable, Identifiable {
        case home, products, orders, settings
        var id: String { rawValue }
        var title: String {
            switch self {
            case .home: return "Trang chủ"
            case .products: return "Sản phẩm"
            case .orders: return "Đơn hàng"
            case .settings: return "Cài đặt"
            }
        }
        var systemImage: String {
            switch self {
            case .home: return "house.fill"
            case .products: return "shippingbox.fill"
            case .orders: return "list.bullet.rectangle.fill"
            case .settings: return "gearshape.fill"
            }
        }
    }

    var body: some View {
        Group {
            if !store.isReady {
                ProgressView("Đang mở Quầy Tạp Hóa…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppTheme.palette.appBackground)
            } else if store.shops.isEmpty {
                OnboardingView()
            } else if sizeClass == .regular {
                ipadLayout
            } else {
                iphoneLayout
            }
        }
        .background(AppTheme.palette.appBackground)
        .fullScreenCover(isPresented: $sellingPresented) {
            SellingFlowView(onGoHome: {
                selectedTab = .home
                sidebarSelection = .home
                sellingPresented = false
            })
        }
        .alert("Có lỗi xảy ra", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("Đã hiểu", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .alert("Đã tạo cửa hàng", isPresented: Binding(
            get: { store.shopCreatedNotice != nil },
            set: { if !$0 { store.shopCreatedNotice = nil } }
        )) {
            Button("Bắt đầu bán hàng") { store.shopCreatedNotice = nil }
        } message: {
            Text("Cửa hàng “\(store.shopCreatedNotice ?? "")” đã sẵn sàng. Thêm sản phẩm ở tab Sản phẩm, hoặc bấm Quét mã bán hàng ở Trang chủ để bán ngay.")
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { store.scheduleAutoSync() }
        }
        .onChange(of: store.revenueDeepLinkRequest) { _ in
            // Deep link từ widget: về tab Trang chủ để HomeView đẩy màn Doanh thu.
            selectedTab = .home
            sidebarSelection = .home
        }
    }

    private var iphoneLayout: some View {
        TabView(selection: $selectedTab) {
            CompatNavigationView {
                HomeView(onStartSelling: { sellingPresented = true },
                         onOpenOrders: { selectedTab = .orders },
                         onOpenSettings: { selectedTab = .settings })
            }
            .tabItem { Label(AppTab.home.title, systemImage: AppTab.home.systemImage) }
            .tag(AppTab.home)

            CompatNavigationView {
                ProductListView(onStartSelling: { sellingPresented = true })
            }
            .tabItem { Label(AppTab.products.title, systemImage: AppTab.products.systemImage) }
            .tag(AppTab.products)

            CompatNavigationView {
                OrderListView()
            }
            .tabItem { Label(AppTab.orders.title, systemImage: AppTab.orders.systemImage) }
            .tag(AppTab.orders)

            CompatNavigationView {
                SettingsView()
            }
            .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.systemImage) }
            .tag(AppTab.settings)
        }
        .tint(AppTheme.palette.primaryButton)
    }

    /// iPad: iOS 16+ dùng NavigationSplitView; iOS 15 dùng NavigationView sidebar
    /// (NavigationLink theo tag/selection) với cùng sidebar + detail.
    @ViewBuilder
    private var ipadLayout: some View {
        if #available(iOS 16.0, *) {
            NavigationSplitView {
                sidebarList
            } detail: {
                CompatNavigationView {
                    detailContent(for: sidebarSelection ?? .home)
                }
            }
            .tint(AppTheme.palette.primaryButton)
        } else {
            NavigationView {
                List {
                    Section(store.currentShop?.name ?? "Quầy Tạp Hóa") {
                        ForEach(AppTab.allCases) { tab in
                            NavigationLink(destination: detailContent(for: tab),
                                           tag: tab, selection: $sidebarSelection) {
                                Label(tab.title, systemImage: tab.systemImage)
                            }
                        }
                    }
                    Section {
                        Button {
                            sellingPresented = true
                        } label: {
                            Label("Quét mã bán hàng", systemImage: "barcode.viewfinder")
                        }
                    }
                }
                .listStyle(.sidebar)
                .navigationTitle("Quầy Tạp Hóa")
                // Placeholder để trống: sidebarSelection mặc định .home nên
                // destination của link đã là detail; đặt detailContent ở đây
                // tạo HomeView thứ hai cùng nhận deep link widget → push trùng.
                EmptyView()
            }
            .tint(AppTheme.palette.primaryButton)
        }
    }

    private var sidebarList: some View {
        List(selection: $sidebarSelection) {
            Section(store.currentShop?.name ?? "Quầy Tạp Hóa") {
                ForEach(AppTab.allCases) { tab in
                    Label(tab.title, systemImage: tab.systemImage).tag(tab)
                }
            }
            Section {
                Button {
                    sellingPresented = true
                } label: {
                    Label("Quét mã bán hàng", systemImage: "barcode.viewfinder")
                }
            }
        }
        .navigationTitle("Quầy Tạp Hóa")
    }

    @ViewBuilder
    private func detailContent(for tab: AppTab) -> some View {
        switch tab {
        case .home:
            HomeView(onStartSelling: { sellingPresented = true },
                     onOpenOrders: { sidebarSelection = .orders },
                     onOpenSettings: { sidebarSelection = .settings })
        case .products:
            ProductListView(onStartSelling: { sellingPresented = true })
        case .orders:
            OrderListView()
        case .settings:
            SettingsView()
        }
    }
}
