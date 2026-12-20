import SwiftUI

/// Quầy Tạp Hóa — app tính tiền tại quầy, offline-first (iOS/iPadOS 15+; widget + Live Activity từ iOS 16.1).
/// Điều hướng: 4 tab Trang chủ / Sản phẩm / Đơn hàng / Cài đặt (Figma V7).
@main
struct QuayTapHoaApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task { await store.bootstrap() }
                .onOpenURL { url in
                    store.handleDeepLink(url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL {
                        store.handleDeepLink(url)
                    }
                }
        }
    }
}
