import Foundation
import StoreKit
import Combine

/// StoreKit 2: Pro mua một lần (non-consumable). Giá hiển thị lấy từ store.
/// Mất Pro vẫn đọc được phiếu/đơn đã lưu (domain-v1 mục 7) — chỉ khóa tính năng Pro mới.
@MainActor
final class StoreKitService: ObservableObject {
    static let proProductId = "com.tuanid.quaytaphoa.app.pro"

    // StoreKit.Product, không phải model Product của app (trùng tên).
    @Published private(set) var product: StoreKit.Product?
    @Published private(set) var isPro: Bool = false
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private var updatesTask: Task<Void, Never>?
    private let repo: StoreRepository

    init(repo: StoreRepository) {
        self.repo = repo
        if let saved = try? repo.entitlement() {
            isPro = saved.isPro
        }
    }

    func start() {
        updatesTask = Task { [weak self] in
            for await update in StoreKit.Transaction.updates {
                await self?.handle(update)
            }
        }
        Task { await refresh() }
    }

    func stop() {
        updatesTask?.cancel()
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let products = try await StoreKit.Product.products(for: [Self.proProductId])
            product = products.first
            if product == nil {
                errorMessage = "Gói Pro chưa sẵn sàng trên App Store (sản phẩm mua trong app chưa được tạo hoặc chưa được duyệt). Bạn vẫn dùng đầy đủ tính năng miễn phí; thử lại sau."
            } else {
                errorMessage = nil
            }
        } catch {
            errorMessage = "Không tải được thông tin gói Pro. Hãy kiểm tra kết nối rồi thử lại."
        }
        await refreshEntitlement()
    }

    func refreshEntitlement() async {
        var entitled = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.proProductId,
               transaction.revocationDate == nil {
                entitled = true
            }
        }
        isPro = entitled
        try? repo.saveEntitlement(Entitlement(productId: Self.proProductId, isPro: entitled,
                                              source: entitled ? "store" : "none"))
    }

    func purchase() async {
        guard let product else {
            errorMessage = "Chưa tải được gói Pro từ App Store."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                await handle(verification)
            case .userCancelled:
                break
            case .pending:
                errorMessage = "Giao dịch đang chờ phê duyệt."
            @unknown default:
                break
            }
        } catch {
            errorMessage = "Mua hàng không thành công. Hãy thử lại sau."
        }
    }

    func restore() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await StoreKit.AppStore.sync()
            await refreshEntitlement()
            if !isPro {
                errorMessage = "Không tìm thấy giao dịch Pro nào cho tài khoản này."
            }
        } catch {
            errorMessage = "Khôi phục mua hàng không thành công. Hãy thử lại sau."
        }
    }

    private func handle(_ verification: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = verification else { return }
        await refreshEntitlement()
        await transaction.finish()
    }
}
