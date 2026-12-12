import SwiftUI

/// Adaptive root: TabView + NavigationStack on compact (iPhone),
/// NavigationSplitView + left rail on regular (iPad).
public struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var sidebarSelection: AppStore.Tab? = .home

    public init() {}

    public var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                NavigationSplitView {
                    List(selection: $sidebarSelection) {
                        Label("Trang chủ", systemImage: "house.fill").tag(AppStore.Tab.home)
                        Label("Sản phẩm", systemImage: "list.bullet").tag(AppStore.Tab.catalog)
                        Label("Quét mã", systemImage: "barcode.viewfinder").tag(AppStore.Tab.scan)
                        Label("Giỏ hàng", systemImage: "cart.fill").tag(AppStore.Tab.cart)
                    }
                    .listStyle(.sidebar)
                    .navigationTitle("Quầy Tạp Hóa")
                } detail: {
                    NavigationStack {
                        detailView
                    }
                }
                .onChange(of: sidebarSelection) { _, newValue in
                    if let newValue { store.selectedTab = newValue }
                }
                .onChange(of: store.selectedTab) { _, newValue in
                    sidebarSelection = newValue
                }
            } else {
                TabView(selection: Binding(
                    get: { store.selectedTab },
                    set: { store.selectedTab = $0 }
                )) {
                    NavigationStack { DashboardView() }
                        .tabItem { Label("Trang chủ", systemImage: "house.fill") }
                        .tag(AppStore.Tab.home)
                    NavigationStack { CatalogView() }
                        .tabItem { Label("Sản phẩm", systemImage: "list.bullet") }
                        .tag(AppStore.Tab.catalog)
                    NavigationStack { ScanView() }
                        .tabItem { Label("Quét", systemImage: "barcode.viewfinder") }
                        .tag(AppStore.Tab.scan)
                    NavigationStack { CartView() }
                        .tabItem { Label("Giỏ hàng", systemImage: "cart.fill") }
                        .tag(AppStore.Tab.cart)
                        .badge(store.itemCount)
                }
            }
        }
        .alert("Đã xảy ra lỗi", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch store.selectedTab {
        case .home: DashboardView()
        case .catalog: CatalogView()
        case .scan: ScanView()
        case .cart: CartView()
        }
    }
}
