import Foundation
import SwiftUI
import Combine
import Network

/// Trạng thái hiển thị toàn app (@MainActor, ObservableObject để chạy iOS 15). Màn hình gọi AppStore,
/// AppStore gọi repository/dịch vụ nền tảng. Offline-first: mọi luồng bán chạy không cần mạng.
@MainActor
final class AppStore: ObservableObject {
    // Hạ tầng
    let repo: StoreRepository
    let storeKit: StoreKitService
    let hostService: LANHostService
    let clientService: LANClientService
    let printService: PrintService
    let databasePath: String

    // Trạng thái
    @Published var shops: [Shop] = []
    @Published var currentShop: Shop?
    @Published var role: Role = .owner
    @Published var cart: Cart?
    @Published var cartLines: [CartLine] = []
    @Published var products: [ProductWithBarcode] = []
    @Published var pendingOutboxCount: Int = 0
    @Published var todayRevenue: StoreRepository.DayRevenue?
    /// Tài khoản nhận VietQR đang dùng (tạo QR + đồng bộ LAN).
    @Published var paymentAccount: PaymentAccountConfig?
    /// Mọi tài khoản nhận tiền của shop hiện tại, đang dùng đứng đầu.
    @Published var paymentAccounts: [PaymentAccountConfig] = []
    @Published var errorMessage: String?
    /// Tên cửa hàng vừa tạo thành công; RootView hiện popup xác nhận rồi xóa.
    @Published var shopCreatedNotice: String?
    @Published var isReady = false
    /// True khi không mở được DB trên đĩa và app phải chạy tạm bằng DB trong bộ nhớ (dữ liệu không được lưu).
    @Published var databaseFallbackToMemory = false

    // Luồng quét/giỏ
    @Published var unknownCode: String?
    @Published var pricePrompt: PricePrompt?
    @Published var lastReceipt: Receipt?

    struct PricePrompt: Identifiable {
        var id: String { line.id }
        var line: CartLine
        var product: Product
    }

    enum ScanOutcome {
        case added
        case unknownCode(String)
        case needsPriceDecision
    }

    var deviceId: String { DeviceIdentity.deviceId }
    var counterCode: String {
        guard let shop = currentShop else { return "Q01" }
        if let stored = UserDefaults.standard.string(forKey: Self.counterCodeKey(shopId: shop.id)) {
            return OrderCode.normalizedCounterCode(stored)
        }
        if isStaff { return OrderCode.fallbackCounterCode(deviceId: deviceId) }
        return "Q01"
    }
    var isPro: Bool { storeKit.isPro }
    var isStaff: Bool { role == .staff }
    var isPairedStaff: Bool { KeychainStore.get(KeychainStore.pairedShopIdKey) != nil && isStaff }

    var cartSubtotalVnd: Int64 {
        (try? CheckoutCalculator.subtotal(lines: cartLines)) ?? 0
    }
    var cartItemCount: Int64 {
        cartLines.reduce(0) { $0 + $1.quantity }
    }

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let path = support.appendingPathComponent("quaytaphoa.sqlite").path
        self.databasePath = path
        let database: AppDatabase
        do {
            database = try AppDatabase(path: path)
        } catch {
            // Không nuốt lỗi mở DB: chạy tạm trong bộ nhớ nhưng phải báo rõ cho người dùng,
            // vì dữ liệu tạo trong phiên này sẽ không được lưu xuống đĩa.
            #if DEBUG
            print("QuayTapHoa: không mở được DB tại \(path): \(error)")
            #endif
            database = try! AppDatabase(inMemory: true)
            self.databaseFallbackToMemory = true
        }
        let repo = StoreRepository(db: database)
        self.repo = repo
        self.storeKit = StoreKitService(repo: repo)
        self.hostService = LANHostService(repo: repo)
        self.clientService = LANClientService(repo: repo)
        self.printService = PrintService(repo: repo)
        // Cả ba service đều @MainActor nên objectWillChange phát trên main:
        // chuyển tiếp đồng bộ để view nhận thông báo trước khi giá trị đổi
        // (Task hop làm thông báo trễ một nhịp, alert cặp máy hiện chậm).
        storeKit.objectWillChange
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        hostService.objectWillChange
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        clientService.objectWillChange
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.objectWillChange.send() } }
            .store(in: &cancellables)
        if let savedRole = KeychainStore.get(KeychainStore.deviceRoleKey), let role = Role(rawValue: savedRole) {
            self.role = role
        }
    }

    func bootstrap() async {
        storeKit.start()
        reloadShops()
        if let pairedId = KeychainStore.get(KeychainStore.pairedShopIdKey),
           let paired = shops.first(where: { $0.id == pairedId }) {
            selectShop(paired)
        } else if let first = shops.first {
            selectShop(first)
        }
        isReady = true
        if databaseFallbackToMemory {
            errorMessage = "Không mở được dữ liệu đã lưu trên máy nên app đang chạy tạm và sẽ không lưu thay đổi. Hãy chụp màn hình này gửi hỗ trợ, đừng xóa app."
        }
    }

    func reloadShops() {
        do {
            shops = try repo.allShops()
        } catch {
            #if DEBUG
            print("QuayTapHoa: allShops error: \(error)")
            #endif
            errorMessage = "Không đọc được danh sách cửa hàng đã lưu: \(error.localizedDescription)"
        }
    }

    /// Ghi snapshot widget cho shop hiện tại. Gọi khi chọn/đổi shop và khi khởi
    /// động: widget thường tự có dữ liệu ngay khi người dùng thêm từ thư viện
    /// iOS, không cần bán hàng hay bấm Set up trong app trước.
    func writeWidgetSnapshot() {
        guard let shop = currentShop, let snapshot = try? repo.widgetSnapshot(shopId: shop.id) else { return }
        WidgetSnapshotWriter.write(snapshot)
    }

    func selectShop(_ shop: Shop) {
        currentShop = shop
        if let pairedId = KeychainStore.get(KeychainStore.pairedShopIdKey), pairedId == shop.id {
            role = .staff
        } else if KeychainStore.get(KeychainStore.pairedShopIdKey) == nil {
            role = .owner
        }
        if role == .owner {
            UserDefaults.standard.set("Q01", forKey: Self.counterCodeKey(shopId: shop.id))
        }
        reloadPaymentAccounts(shopId: shop.id)
        reloadCart()
        reloadProducts()
        refreshDerived()
        writeWidgetSnapshot()
        scheduleAutoSync()
    }

    static func counterCodeKey(shopId: String) -> String { "counterCode.\(shopId)" }

    func storeCounterCode(_ code: String, shopId: String) {
        UserDefaults.standard.set(OrderCode.normalizedCounterCode(code), forKey: Self.counterCodeKey(shopId: shopId))
    }

    func counterDisplayName(for order: Order) -> String {
        if order.deviceId == deviceId { return "Quầy \(order.counterCode) (máy này)" }
        if let device = try? repo.device(id: order.deviceId) {
            return "Quầy \(order.counterCode) — \(device.displayName)"
        }
        return "Quầy \(order.counterCode)"
    }

    // MARK: - Cửa hàng (S02, S18)

    func createShop(name: String, useDemoData: Bool) throws {
        if !shops.isEmpty && !isPro {
            throw DomainError.proRequired
        }
        let shop = try repo.createShop(name: name)
        storeCounterCode("Q01", shopId: shop.id)
        if useDemoData {
            seedDemoProducts(shopId: shop.id)
        }
        reloadShops()
        selectShop(shop)
        shopCreatedNotice = shop.name
    }

    func updateShopProfile(name: String, address: String?, phone: String?) throws {
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        guard !isStaff else { throw DomainError.permissionDenied }
        try repo.updateShopProfile(id: shop.id, name: name, address: address, phone: phone)
        reloadShops()
        if let updated = shops.first(where: { $0.id == shop.id }) { selectShop(updated) }
    }

    func reloadPaymentAccounts(shopId: String) {
        paymentAccounts = (try? repo.paymentAccounts(shopId: shopId)) ?? []
        paymentAccount = paymentAccounts.first(where: \.isActive) ?? paymentAccounts.first
    }

    func savePaymentAccount(_ config: PaymentAccountConfig) throws {
        guard !isStaff else { throw DomainError.permissionDenied }
        try repo.savePaymentAccount(config)
        reloadPaymentAccounts(shopId: config.shopId)
    }

    func activatePaymentAccount(id: String) throws {
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        guard !isStaff else { throw DomainError.permissionDenied }
        try repo.setActivePaymentAccount(id: id, shopId: shop.id)
        reloadPaymentAccounts(shopId: shop.id)
    }

    func deletePaymentAccount(id: String) throws {
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        guard !isStaff else { throw DomainError.permissionDenied }
        try repo.deletePaymentAccount(id: id)
        reloadPaymentAccounts(shopId: shop.id)
    }

    func deletePaymentAccount() throws {
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        guard !isStaff else { throw DomainError.permissionDenied }
        try repo.deletePaymentAccount(shopId: shop.id)
        paymentAccounts = []
        paymentAccount = nil
    }

    /// Dữ liệu mẫu tách riêng — chỉ seed khi người dùng chọn (fixture chung qa-fixtures-v1).
    func seedDemoProducts(shopId: String) {
        let demo: [(String, String, Int64)] = [
            ("000001", "Mì Hảo Hảo", 4500),
            ("000002", "Coca-Cola", 10000),
            ("000003", "Oreo", 15000),
        ]
        for (code, name, price) in demo {
            _ = try? repo.createProduct(shopId: shopId, name: name, priceVnd: price, barcode: code)
        }
    }

    // MARK: - Sản phẩm (S05, S06)

    func reloadProducts(search: String = "", includeHidden: Bool = false) {
        guard let shop = currentShop else { products = []; return }
        products = (try? repo.products(shopId: shop.id, includeHidden: includeHidden, search: search)) ?? []
    }

    func saveProduct(existingId: String?, name: String, priceVnd: Int64, barcode: String?, isHidden: Bool,
                     productDescription: String? = nil) throws {
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        guard !isStaff else { throw DomainError.permissionDenied }
        if let existingId {
            try repo.updateProduct(id: existingId, name: name, priceVnd: priceVnd, barcode: barcode, isHidden: isHidden,
                                   productDescription: productDescription)
        } else {
            _ = try repo.createProduct(shopId: shop.id, name: name, priceVnd: priceVnd, barcode: barcode,
                                       productDescription: productDescription)
        }
        reloadProducts(includeHidden: true)
    }

    /// Nhập sản phẩm theo lô từ file CSV mẫu (chủ quầy). Trả kết quả để màn hình báo lại.
    func importProducts(rows: [BulkProductRow], updateExisting: Bool) throws -> StoreRepository.BulkImportOutcome {
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        guard !isStaff else { throw DomainError.permissionDenied }
        let outcome = try repo.bulkImportProducts(shopId: shop.id, rows: rows, updateExisting: updateExisting)
        reloadProducts(includeHidden: true)
        return outcome
    }

    // MARK: - Giỏ (S08, S09)

    func reloadCart() {
        guard let shop = currentShop else { cart = nil; cartLines = []; return }
        cart = try? repo.cart(shopId: shop.id, deviceId: deviceId)
        if let cart {
            cartLines = (try? repo.cartLines(cartId: cart.id)) ?? []
        }
    }

    func quantityInCart(productId: String) -> Int64 {
        cartLines.first(where: { $0.productId == productId })?.quantity ?? 0
    }

    @discardableResult
    func addProductToCart(_ item: ProductWithBarcode) -> ScanOutcome {
        guard let cart else { return .unknownCode("") }
        if let line = cartLines.first(where: { $0.productId == item.product.id }),
           needsPricePrompt(cartUnitPriceVnd: line.unitPriceVndSnapshot, catalogPriceVnd: item.product.priceVnd) {
            pricePrompt = PricePrompt(line: line, product: item.product)
            return .needsPriceDecision
        }
        cartLines = (try? repo.addToCart(cartId: cart.id, product: item.product)) ?? cartLines
        return .added
    }

    func resolvePricePrompt(applyNewPrice: Bool) {
        guard let prompt = pricePrompt, let cart else { pricePrompt = nil; return }
        if applyNewPrice {
            try? repo.applyNewPriceToCartLine(lineId: prompt.line.id,
                                              newPriceVnd: prompt.product.priceVnd, newName: prompt.product.name)
        }
        cartLines = (try? repo.addToCart(cartId: cart.id, product: prompt.product)) ?? cartLines
        // addToCart giữ snapshot khi tăng số lượng; nếu chọn giá mới, snapshot đã được cập nhật ở trên.
        pricePrompt = nil
    }

    /// Xử lý mã quét/nhập tay: tìm theo barcode (giữ số 0 đầu), mã lạ → owner thêm nhanh, staff báo cần chủ.
    @discardableResult
    func handleScannedCode(_ rawCode: String) -> ScanOutcome {
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, let shop = currentShop else { return .unknownCode(code) }
        if let found = try? repo.lookupBarcode(shopId: shop.id, code: code) {
            if found.product.isHidden {
                unknownCode = code
                return .unknownCode(code)
            }
            return addProductToCart(found)
        }
        unknownCode = code
        return .unknownCode(code)
    }

    func quickAddUnknownProduct(name: String, priceVnd: Int64, productDescription: String? = nil) throws {
        guard let shop = currentShop, let code = unknownCode else { return }
        guard !isStaff else { throw DomainError.permissionDenied }
        let created = try repo.createProduct(shopId: shop.id, name: name, priceVnd: priceVnd, barcode: code,
                                             productDescription: productDescription)
        unknownCode = nil
        reloadProducts()
        addProductToCart(created)
    }

    func setQuantity(lineId: String, quantity: Int64) {
        cartLines = (try? repo.setCartLineQuantity(lineId: lineId, quantity: quantity)) ?? cartLines
    }

    /// Cộng delta vào số lượng hiện tại của dòng (đọc từ cartLines mới nhất) để bấm nhanh
    /// hoặc quét liên tiếp không ghi đè nhau bằng số lượng cũ chụp từ giao diện.
    /// Kết quả ≤ 0 xóa dòng — giữ quy tắc số lượng tối thiểu hiện có (setCartLineQuantity).
    func adjustQuantity(lineId: String, delta: Int64) {
        guard let line = cartLines.first(where: { $0.id == lineId }) else { return }
        setQuantity(lineId: lineId, quantity: line.quantity + delta)
    }

    func clearCart() {
        guard let cart else { return }
        try? repo.clearCart(cartId: cart.id)
        cartLines = []
    }

    // MARK: - Thanh toán (S10) → Bill (S11)

    func reserveOrderCode() throws -> OrderReservation {
        guard let shop = currentShop, let cart else { throw DomainError.shopNotFound }
        let reservation = try repo.reserveOrderCode(shop: shop, deviceId: deviceId, cartId: cart.id,
                                                    counterCode: counterCode)
        reloadCart()
        return reservation
    }

    /// Phiếu thanh toán QR in trước khi lưu đơn: dùng mã đơn đã giữ, chưa ghi vào lịch sử/doanh thu.
    func paymentSlipReceipt(discountVnd: Int64, customerName: String?, customerPhone: String?,
                            customerNote: String?) throws -> Receipt {
        guard let shop = currentShop, let cart else { throw DomainError.shopNotFound }
        guard let paymentAccount, paymentAccount.enabled else { throw DomainError.paymentAccountMissing }
        let reservation = try reserveOrderCode()
        let totals = try CheckoutCalculator.totals(lines: cartLines, discountVnd: discountVnd, method: .vietqr,
                                                   cashReceivedVnd: nil, sellerConfirmed: true)
        let payload = try VietQR.payload(config: paymentAccount, amountVnd: totals.totalVnd,
                                         content: reservation.orderCode)
        let now = TimeUtil.nowMs()
        let order = Order(id: cart.checkoutAttemptId ?? UUID().uuidString, shopId: shop.id, deviceId: deviceId,
                          receiptNumber: reservation.dailySequence, orderCode: reservation.orderCode,
                          counterCode: reservation.counterCode, dailySequence: reservation.dailySequence,
                          subtotalVnd: totals.subtotalVnd, discountVnd: totals.discountVnd, totalVnd: totals.totalVnd,
                          paymentMethod: .vietqr,
                          customerName: CustomerInfoValidator.normalizedName(customerName),
                          customerPhone: try CustomerInfoValidator.normalizedPhone(customerPhone),
                          customerNote: CustomerInfoValidator.normalizedNote(customerNote),
                          paymentReference: reservation.orderCode, vietQrPayload: payload,
                          paymentBankName: paymentAccount.normalized.bankName,
                          paymentAccountName: paymentAccount.normalized.accountName,
                          paymentAccountLast4: paymentAccount.normalized.accountLast4,
                          checkoutAttemptId: cart.checkoutAttemptId ?? UUID().uuidString,
                          createdAtUtc: now, businessDate: reservation.businessDate)
        let lines = cartLines.map { line in
            OrderLine(orderId: order.id, productId: line.productId,
                      productNameSnapshot: line.productNameSnapshot,
                      barcodeSnapshot: products.first(where: { $0.product.id == line.productId })?.barcode,
                      unitPriceVnd: line.unitPriceVndSnapshot, quantity: line.quantity,
                      lineTotalVnd: line.lineTotalVnd)
        }
        return Receipt(shopName: shop.name, shopTimezone: shop.timezone, shopAddress: shop.address,
                       shopPhone: shop.phone, counterName: "Quầy \(counterCode) (máy này)",
                       order: order, lines: lines, isPaymentSlip: true)
    }

    func checkout(discountVnd: Int64, method: PaymentMethod, cashReceivedVnd: Int64?, sellerConfirmed: Bool,
                  customerName: String? = nil, customerPhone: String? = nil, customerNote: String? = nil) throws -> Receipt {
        guard let shop = currentShop, let cart else { throw DomainError.shopNotFound }
        let detail = try repo.checkout(shop: shop, deviceId: deviceId, cartId: cart.id,
                                       discountVnd: discountVnd, method: method,
                                       cashReceivedVnd: cashReceivedVnd, sellerConfirmed: sellerConfirmed,
                                       enqueueOutbox: isPairedStaff, counterCode: counterCode,
                                       customerName: customerName, customerPhone: customerPhone,
                                       customerNote: customerNote, paymentAccount: paymentAccount)
        cartLines = []
        let receipt = Receipt(shopName: shop.name, shopTimezone: shop.timezone, shopAddress: shop.address,
                              shopPhone: shop.phone, counterName: counterDisplayName(for: detail.order),
                              order: detail.order, lines: detail.lines, cancellation: detail.cancellation)
        lastReceipt = receipt
        refreshDerived()
        if let snapshot = try? repo.widgetSnapshot(shopId: shop.id) {
            WidgetSnapshotWriter.write(snapshot)
        }
        // Quầy nhân viên: bán xong là tự thử gửi đơn về máy chủ ngay.
        scheduleAutoSync()
        return receipt
    }

    func receipt(for orderId: String) throws -> Receipt {
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        let detail = try repo.orderDetail(orderId: orderId)
        return Receipt(shopName: shop.name, shopTimezone: shop.timezone, shopAddress: shop.address,
                       shopPhone: shop.phone, counterName: counterDisplayName(for: detail.order),
                       order: detail.order, lines: detail.lines, cancellation: detail.cancellation)
    }

    // MARK: - Đơn hàng / doanh thu (S12–S14)

    func orderHistory(limit: Int, offset: Int) throws -> [Order] {
        guard let shop = currentShop else { return [] }
        return try repo.orderHistory(shopId: shop.id, deviceId: isStaff ? deviceId : nil, limit: limit, offset: offset)
    }

    func cancelOrder(orderId: String, reason: String) throws {
        try repo.cancelOrder(orderId: orderId, reason: reason, actorDeviceId: deviceId, actorRole: role)
        refreshDerived()
        if let shop = currentShop, let snapshot = try? repo.widgetSnapshot(shopId: shop.id) {
            WidgetSnapshotWriter.write(snapshot)
        }
    }

    func refreshDerived() {
        guard let shop = currentShop else { return }
        let today = TimeUtil.businessDate(timezoneId: shop.timezone)
        todayRevenue = try? repo.dayRevenue(shopId: shop.id, businessDate: today)
        pendingOutboxCount = (try? repo.pendingOutboxCount(shopId: shop.id)) ?? 0
        // Đồng bộ LAN có thể vừa đổi tài khoản nhận tiền đang dùng (nhân viên nhận từ máy chủ).
        reloadPaymentAccounts(shopId: shop.id)
    }

    func pendingOrderIds() -> Set<String> {
        guard let shop = currentShop else { return [] }
        return (try? repo.pendingOutboxOrderIds(shopId: shop.id)) ?? []
    }

    /// Tổng hợp doanh thu cho dashboard Trang chủ / màn Doanh thu (chỉ chủ quầy xem).
    func revenueSummary(period: RevenuePeriod, anchor: Date) -> RevenueSummary? {
        guard let shop = currentShop, !isStaff else { return nil }
        let fetch = RevenueAnalytics.fetchBusinessDateRange(period: period, anchor: anchor, timezoneId: shop.timezone)
        guard let orders = try? repo.ordersForAnalytics(shopId: shop.id,
                                                        fromBusinessDate: fetch.from, toBusinessDate: fetch.to) else {
            return nil
        }
        return RevenueAnalytics.summarize(orders: orders, shopId: shop.id, period: period,
                                          anchor: anchor, timezoneId: shop.timezone)
    }

    // MARK: - Ghép quầy (S15–S17)

    func startHosting() throws {
        guard isPro else { throw DomainError.proRequired }
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        try hostService.startHosting(shop: shop)
    }

    func stopHosting() {
        hostService.stopHosting()
    }

    func pairWithHost(endpoint: NWEndpoint, inviteCode: String) async throws {
        _ = try await clientService.pair(endpoint: endpoint, inviteCode: inviteCode,
                                         deviceName: clientService.deviceDisplayName, shopIdHint: nil)
        // Client đã tạo shop local theo id của host và áp snapshot; chuyển vai trò staff.
        if let hostShopId = clientService.lastCatalogShopId {
            KeychainStore.set(Role.staff.rawValue, forKey: KeychainStore.deviceRoleKey)
            role = .staff
            reloadShops()
            if let shop = shops.first(where: { $0.id == hostShopId }) {
                selectShop(shop)
            }
        }
    }

    func syncNow(endpoint: NWEndpoint) async {
        guard let shop = currentShop else { return }
        await clientService.syncOutbox(endpoint: endpoint, shop: shop)
        refreshDerived()
    }

    private var autoSyncTask: Task<Void, Never>?
    /// Chuyển tiếp objectWillChange của dịch vụ lồng nhau (StoreKit/LAN) để view
    /// quan sát AppStore vẫn cập nhật khi các dịch vụ này đổi trạng thái.
    private var cancellables: Set<AnyCancellable> = []

    /// Quầy nhân viên tự gửi đơn về máy chủ: khi còn đơn chờ, app tự tìm quầy chủ
    /// trong Wi-Fi (tối đa ~5 giây mỗi lượt) rồi đồng bộ; chưa gửi hết thì thử lại
    /// sau 30 giây. Gọi sau khi bán xong, khi mở app/chọn shop và khi app trở lại
    /// foreground. Máy chủ chỉ nhận khi đang mở Quầy chung.
    func scheduleAutoSync() {
        guard isPairedStaff else { return }
        autoSyncTask?.cancel()
        autoSyncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, let shop = self.currentShop else { return }
                self.refreshDerived()
                if self.pendingOutboxCount == 0 { return }
                self.clientService.startBrowsing()
                var host: DiscoveredShop?
                for _ in 0..<50 {
                    if Task.isCancelled { break }
                    host = self.clientService.discovered.first { $0.name == shop.name }
                        ?? self.clientService.discovered.first
                    if host != nil { break }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                self.clientService.stopBrowsing()
                if let host {
                    await self.syncNow(endpoint: host.endpoint)
                }
                if self.pendingOutboxCount == 0 { return }
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    // MARK: - Backup (S20)

    func exportBackup() throws -> Data {
        try repo.exportBackup().encode()
    }

    func previewBackup(data: Data) throws -> BackupFile {
        try BackupFile.decode(from: data)
    }

    /// Restore có bản an toàn: sao lưu file DB hiện tại trước khi thay dữ liệu.
    func restoreBackup(_ file: BackupFile) throws {
        let safetyPath = databasePath + ".safety-\(TimeUtil.nowMs())"
        try? FileManager.default.copyItem(atPath: databasePath, toPath: safetyPath)
        UserDefaults.standard.set(safetyPath, forKey: "lastSafetyBackupPath")
        try repo.restoreBackup(file)
        reloadShops()
        if let first = shops.first { selectShop(first) }
        if let shop = currentShop, let snapshot = try? repo.widgetSnapshot(shopId: shop.id) {
            WidgetSnapshotWriter.write(snapshot)
        }
    }

    // MARK: - In (S11, S21–S23)

    func printReceipt(_ receipt: Receipt, profile: PrinterProfile) async -> PrintJob {
        await printService.print(receipt: receipt, profile: profile)
    }

    /// Kết quả một lượt in phiếu, để giao diện quyết định bước tiếp theo thay vì
    /// im lặng bỏ qua khi chưa có máy in (yêu cầu 19/12: chưa kết nối máy in bill
    /// nào thì hiện popup tìm máy in; không kết nối được thì không in và báo rõ).
    enum PrintAttemptOutcome {
        case printed(PrintJob)
        case unknownResult(PrintJob)
        case noPrinterConfigured
        case allPrintersUnreachable(PrintJob?)
    }

    enum PrintAttemptKind: Equatable {
        case printed, unknownResult, noPrinterConfigured, allPrintersUnreachable
    }

    /// Phân loại kết quả in từ trạng thái các job đã thử (hàm thuần, có test):
    /// đã gửi được ở bất kỳ máy nào → printed; có job chưa rõ kết quả → unknownResult
    /// (dừng để tránh in trùng); chưa có hồ sơ máy in nào → noPrinterConfigured;
    /// còn lại là mọi máy đã lưu đều không kết nối được trước khi gửi dữ liệu.
    nonisolated static func classifyPrintAttempt(hadCandidates: Bool, statuses: [PrintJobStatus]) -> PrintAttemptKind {
        if statuses.contains(.sent) { return .printed }
        if statuses.contains(.unknown) { return .unknownResult }
        if !hadCandidates { return .noPrinterConfigured }
        return .allPrintersUnreachable
    }

    /// In với ưu tiên máy dùng gần nhất: máy ưu tiên lỗi trước khi gửi dữ liệu
    /// (không thấy máy/kết nối thất bại/hết giờ kết nối) thì tự thử máy tiếp theo;
    /// lỗi chưa rõ kết quả (có thể đã in một phần) thì dừng ngay để không in trùng hai máy.
    func attemptPrint(_ receipt: Receipt) async -> PrintAttemptOutcome {
        let candidates = printerCandidates()
        var statuses: [PrintJobStatus] = []
        var lastJob: PrintJob?
        for profile in candidates {
            let job = await printService.print(receipt: receipt, profile: profile)
            lastJob = job
            statuses.append(job.status)
            switch job.status {
            case .sent:
                rememberLastUsedPrinter(profile)
                return .printed(job)
            case .unknown:
                return .unknownResult(job)
            case .failed, .queued, .sending:
                continue
            }
        }
        switch Self.classifyPrintAttempt(hadCandidates: !candidates.isEmpty, statuses: statuses) {
        case .printed, .unknownResult:
            return .allPrintersUnreachable(lastJob) // không tới được: vòng lặp đã trả về ở sent/unknown
        case .noPrinterConfigured:
            return .noPrinterConfigured
        case .allPrintersUnreachable:
            return .allPrintersUnreachable(lastJob)
        }
    }

    func printReceiptWithFallback(_ receipt: Receipt) async -> PrintJob? {
        switch await attemptPrint(receipt) {
        case .printed(let job), .unknownResult(let job):
            return job
        case .allPrintersUnreachable(let job):
            return job
        case .noPrinterConfigured:
            return nil
        }
    }

    func printPaymentSlip(discountVnd: Int64, customerName: String?, customerPhone: String?,
                          customerNote: String?) async throws -> PrintJob? {
        guard defaultPrinterProfile() != nil else { return nil }
        let slip = try paymentSlipReceipt(discountVnd: discountVnd, customerName: customerName,
                                          customerPhone: customerPhone, customerNote: customerNote)
        return await printReceiptWithFallback(slip)
    }

    /// Máy in mặc định: máy in thành công gần nhất của shop, chưa có thì máy đầu danh sách.
    /// Hồ sơ kết nối (Bluetooth/LAN) đã lưu trong DB nên kết nối một lần là dùng mãi.
    func defaultPrinterProfile() -> PrinterProfile? {
        printerCandidates().first
    }

    func printerCandidates() -> [PrinterProfile] {
        guard let shop = currentShop,
              let profiles = try? repo.printerProfiles(shopId: shop.id), !profiles.isEmpty else { return [] }
        let lastUsedId = UserDefaults.standard.string(forKey: "lastUsedPrinter.\(shop.id)")
        return Self.orderedPrinterCandidates(profiles: profiles, lastUsedId: lastUsedId)
    }

    /// Thứ tự thử máy in: máy dùng gần nhất trước, rồi các máy thật, giả lập xuống cuối
    /// để phiếu thật không lặng lẽ rơi vào phần mềm giả lập khi vẫn còn máy in thật.
    nonisolated static func orderedPrinterCandidates(profiles: [PrinterProfile], lastUsedId: String?) -> [PrinterProfile] {
        let preferred = lastUsedId.flatMap { id in profiles.first(where: { $0.id == id }) }
        let rest = profiles.filter { $0.id != preferred?.id }
        let orderedRest = rest.filter { !$0.isEmulator } + rest.filter { $0.isEmulator }
        return (preferred.map { [$0] } ?? []) + orderedRest
    }

    func rememberLastUsedPrinter(_ profile: PrinterProfile) {
        UserDefaults.standard.set(profile.id, forKey: "lastUsedPrinter.\(profile.shopId)")
    }

    func printerName(profileId: String?) -> String? {
        guard let profileId, let shop = currentShop else { return nil }
        return (try? repo.printerProfiles(shopId: shop.id))?.first(where: { $0.id == profileId })?.displayName
    }

    /// Đơn cho xuất báo cáo: chủ quầy xuất mọi quầy, nhân viên chỉ đơn của thiết bị mình.
    func ordersForExport(fromBusinessDate: String, toBusinessDate: String) throws -> [OrderDetail] {
        guard let shop = currentShop else { throw DomainError.shopNotFound }
        return try repo.ordersForExport(shopId: shop.id, deviceId: isStaff ? deviceId : nil,
                                        fromBusinessDate: fromBusinessDate, toBusinessDate: toBusinessDate)
    }

    // MARK: - Live Activity "Đang bán hàng" (chủ shop chủ động bật/tắt)

    /// Live Activity đang chạy cho shop hiện tại hay không (đồng bộ khi mở Trang chủ).
    @Published var sellingActivityActive = false

    func refreshSellingActivityState() {
        // iOS 15 không có Live Activity: thẻ luôn tắt, Trang chủ ẩn thẻ bật/tắt.
        guard #available(iOS 16.1, *) else {
            sellingActivityActive = false
            return
        }
        sellingActivityActive = SellingActivityManager.activeActivity?.attributes.shopId == currentShop?.id
            && SellingActivityManager.isActive
    }

    /// Bật/tắt thẻ "Đang bán hàng" trên màn hình khóa. Chỉ chủ quầy (nhân viên không thấy doanh thu).
    func toggleSellingActivity() {
        guard #available(iOS 16.1, *) else { return }
        guard !isStaff, let shop = currentShop else { return }
        if SellingActivityManager.isActive {
            SellingActivityManager.endAll()
            sellingActivityActive = false
            return
        }
        // Chưa bán đơn nào vẫn bật được: làm mới snapshot từ dữ liệu thật,
        // shop mới chưa có bản ghi snapshot thì hiện 0đ / 0 đơn.
        try? repo.refreshWidgetSnapshot(shop: shop)
        let snapshot = (try? repo.widgetSnapshot(shopId: shop.id)) ?? nil
            ?? WidgetSnapshot(shopId: shop.id, shopName: shop.name,
                              businessDate: TimeUtil.businessDate(timezoneId: shop.timezone),
                              revenueVnd: 0, orderCount: 0,
                              dailyRevenues: Array(repeating: 0, count: 7),
                              dailyOrderCounts: Array(repeating: 0, count: 7))
        if SellingActivityManager.start(snapshot: snapshot, timezoneId: shop.timezone) {
            sellingActivityActive = true
        } else {
            errorMessage = "iPhone chưa cho phép Live Activity. Mở Cài đặt > Quầy Tạp Hóa > Live Activities rồi bật lại."
        }
    }

    // MARK: - Deep link widget

    /// Bộ đếm yêu cầu mở màn Doanh thu từ widget (RootView/HomeView quan sát để điều hướng).
    @Published var revenueDeepLinkRequest = 0

    func handleDeepLink(_ url: URL) {
        // Chỉ nhận link mở shop của widget, hai dạng tương đương:
        // quaytaphoa://shop/<id>[/revenue] (scheme riêng) và
        // https://aurorakit-labs.github.io/app/shop/<id>[/revenue]
        // (Universal Link, xem docs/universal-links.md). Shop phải tồn tại
        // trên máy này; link lạ bị bỏ qua, không thực hiện hành động nào khác.
        let parts: [String]
        if url.scheme == "quaytaphoa", url.host == "shop" {
            parts = url.pathComponents.filter { $0 != "/" }
        } else if url.scheme == "https", url.host == "aurorakit-labs.github.io" {
            let webParts = url.pathComponents.filter { $0 != "/" }
            guard webParts.count >= 2, webParts[0] == "app", webParts[1] == "shop" else { return }
            parts = Array(webParts.dropFirst(2))
        } else {
            return
        }
        guard let shopId = parts.first, parts.count <= 2,
              let shop = shops.first(where: { $0.id == shopId }) else { return }
        selectShop(shop)
        if parts.count == 2, parts[1] == "revenue", !isStaff {
            revenueDeepLinkRequest += 1
        }
    }
}
