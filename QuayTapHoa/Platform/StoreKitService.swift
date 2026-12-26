import Foundation
import StoreKit
import Combine
import os

/// Trạng thái tải sản phẩm Pro. "Đang tải" chỉ khi request thật sự đang chạy;
/// StoreKit trả danh sách rỗng (không ném lỗi) là `notFound`, không phải loading.
enum ProProductState: Equatable {
    case idle
    case loading
    case available(displayPrice: String)
    case notFound
    case failed
}

/// Máy trạng thái thuần cho luồng tải Pro — test được không cần StoreKit thật.
/// Request chồng nhau: chỉ kết quả của request mới nhất (generation lớn nhất)
/// được áp dụng, request cũ kết thúc muộn không ghi đè kết quả mới.
struct ProLoadFlow: Equatable {
    private(set) var state: ProProductState = .idle
    private(set) var generation = 0

    var isLoading: Bool { state == .loading }

    mutating func beginRequest() -> Int {
        generation += 1
        state = .loading
        return generation
    }

    /// Trả về true nếu kết quả được áp dụng (đúng generation mới nhất).
    @discardableResult
    mutating func apply(generation requestGeneration: Int,
                        productCount: Int,
                        displayPrice: String?) -> Bool {
        guard requestGeneration == generation else { return false }
        if productCount > 0, let displayPrice {
            state = .available(displayPrice: displayPrice)
        } else {
            state = .notFound
        }
        return true
    }

    @discardableResult
    mutating func applyFailure(generation requestGeneration: Int) -> Bool {
        guard requestGeneration == generation else { return false }
        state = .failed
        return true
    }
}

/// StoreKit 2: Pro mua một lần (non-consumable). Giá hiển thị lấy từ store.
/// Mất Pro vẫn đọc được phiếu/đơn đã lưu (domain-v1 mục 7) — chỉ khóa tính năng Pro mới.
@MainActor
final class StoreKitService: ObservableObject {
    static let proProductId = "com.tuanid.quaytaphoa.app.pro"

    // StoreKit.Product, không phải model Product của app (trùng tên).
    @Published private(set) var product: StoreKit.Product?
    @Published private(set) var isPro: Bool = false
    @Published private(set) var loadFlow = ProLoadFlow()
    @Published private(set) var isPurchasing = false
    @Published var errorMessage: String?

    var isLoading: Bool { loadFlow.isLoading || isPurchasing }

    private var updatesTask: Task<Void, Never>?
    private let repo: StoreRepository
    private let logger = Logger(subsystem: "com.tuanid.quaytaphoa.app", category: "StoreKit")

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

    private var appVersionBuild: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    func refresh() async {
        let generation = loadFlow.beginRequest()
        do {
            let products = try await StoreKit.Product.products(for: [Self.proProductId])
            let found = products.first { $0.id == Self.proProductId }
            guard loadFlow.apply(generation: generation,
                                 productCount: found == nil ? 0 : products.count,
                                 displayPrice: found?.displayPrice) else { return }
            product = found
            if let found {
                errorMessage = nil
                logger.info("product_found version=\(self.appVersionBuild, privacy: .public) productId=\(Self.proProductId, privacy: .public) count=\(products.count, privacy: .public) price=\(found.displayPrice, privacy: .public)")
            } else {
                errorMessage = "Chưa tải được gói Pro. Gói có thể chưa sẵn sàng trên App Store; bạn vẫn dùng đầy đủ tính năng miễn phí, hãy thử lại sau."
                logger.error("product_not_found version=\(self.appVersionBuild, privacy: .public) productId=\(Self.proProductId, privacy: .public) count=\(products.count, privacy: .public)")
            }
        } catch {
            guard loadFlow.applyFailure(generation: generation) else { return }
            let nsError = error as NSError
            errorMessage = "Không tải được thông tin gói Pro. Hãy kiểm tra kết nối rồi thử lại."
            logger.error("request_failed version=\(self.appVersionBuild, privacy: .public) productId=\(Self.proProductId, privacy: .public) errorDomain=\(nsError.domain, privacy: .public) errorCode=\(nsError.code, privacy: .public)")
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
        errorMessage = nil
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified = verification {
                    await handle(verification)
                    errorMessage = nil
                } else {
                    errorMessage = "Giao dịch chưa được xác minh nên Pro chưa được mở. Hãy thử khôi phục mua hàng."
                    logger.error("purchase_unverified version=\(self.appVersionBuild, privacy: .public) productId=\(Self.proProductId, privacy: .public)")
                }
            case .userCancelled:
                errorMessage = nil
            case .pending:
                errorMessage = "Giao dịch đang chờ phê duyệt. Pro sẽ tự mở khi được duyệt."
            @unknown default:
                errorMessage = "Mua hàng chưa hoàn tất. Hãy thử lại sau."
            }
        } catch {
            let nsError = error as NSError
            errorMessage = "Mua hàng không thành công. Hãy thử lại sau."
            logger.error("purchase_failed version=\(self.appVersionBuild, privacy: .public) productId=\(Self.proProductId, privacy: .public) errorDomain=\(nsError.domain, privacy: .public) errorCode=\(nsError.code, privacy: .public)")
        }
    }

    func restore() async {
        errorMessage = nil
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            try await StoreKit.AppStore.sync()
            await refreshEntitlement()
            errorMessage = isPro ? nil : "Không tìm thấy giao dịch Pro nào cho tài khoản này."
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
