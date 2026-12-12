import SwiftUI

/// Quầy Tạp Hóa — app tính tiền tại quầy, offline-first (iOS/iPadOS 17+).
/// Điều hướng: 4 tab Trang chủ / Sản phẩm / Đơn hàng / Cài đặt (Figma V7).
@main
struct QuayTapHoaApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .task { await store.bootstrap() }
                .onOpenURL { url in
                    store.handleDeepLink(url)
                }
        }
    }
}
