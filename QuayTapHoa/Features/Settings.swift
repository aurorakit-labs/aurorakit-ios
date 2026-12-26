import SwiftUI
import UniformTypeIdentifiers
#if DEBUG
import os
#endif

/// S20 Cài đặt / Backup: hub cài đặt — shop, Pro, quầy chung, máy in, sao lưu/khôi phục.
struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var hideWidgetAmounts = WidgetSnapshotWriter.hideAmounts

    var body: some View {
        List {
            Section("Cửa hàng") {
                NavigationLink {
                    ShopListView()
                } label: {
                    Label(store.currentShop?.name ?? "Chọn cửa hàng", systemImage: "storefront.fill")
                        .frame(minHeight: AppTheme.minTouch)
                }
                NavigationLink {
                    RevenueView()
                } label: {
                    Label("Doanh thu", systemImage: "chart.bar.fill")
                        .frame(minHeight: AppTheme.minTouch)
                }
                NavigationLink {
                    ShopProfileView()
                } label: {
                    Label("Thông tin cửa hàng", systemImage: "building.2.fill")
                        .frame(minHeight: AppTheme.minTouch)
                }
                NavigationLink {
                    PaymentAccountView()
                } label: {
                    Label("Thanh toán VietQR", systemImage: "qrcode")
                        .frame(minHeight: AppTheme.minTouch)
                }
            }
            Section("Quầy và thiết bị") {
                NavigationLink {
                    DevicesView()
                } label: {
                    Label("Thiết bị / Quầy chung", systemImage: "person.2.fill")
                        .frame(minHeight: AppTheme.minTouch)
                }
                NavigationLink {
                    PrintersView()
                } label: {
                    Label("Máy in của tôi", systemImage: "printer.fill")
                        .frame(minHeight: AppTheme.minTouch)
                }
            }
            Section("Gói Pro") {
                NavigationLink {
                    ProView()
                } label: {
                    HStack {
                        Label(store.isPro ? "Pro đã kích hoạt" : "Pro Lifetime", systemImage: "crown.fill")
                        Spacer()
                        if store.isPro {
                            StatusBadge(text: "Pro", systemImage: "checkmark.circle.fill", color: AppTheme.palette.success)
                        }
                    }
                    .frame(minHeight: AppTheme.minTouch)
                }
            }
            if #available(iOS 16.1, *) {
                Section("Widget") {
                    Toggle("Ẩn số tiền trên widget", isOn: $hideWidgetAmounts)
                        .frame(minHeight: AppTheme.minTouch)
                        .accessibilityIdentifier("hideWidgetAmountsToggle")
                        .onChange(of: hideWidgetAmounts) { newValue in
                            WidgetSnapshotWriter.hideAmounts = newValue
                        }
                    Text("Bật khi không muốn người xung quanh đọc doanh thu trên màn hình khóa/màn hình chính: mọi widget hiện \"Đã ẩn số liệu\" thay cho số tiền và số đơn. Trên iOS 17 trở lên còn ẩn riêng từng widget bằng cách nhấn giữ widget. Số tiền chỉ hiện lại khi tắt ở cả hai chỗ: nhấn giữ widget và công tắc này.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
            }
            Section("Dữ liệu") {
                NavigationLink {
                    BackupView()
                } label: {
                    Label("Sao lưu / Khôi phục", systemImage: "externaldrive.fill")
                        .frame(minHeight: AppTheme.minTouch)
                }
            }
            Section("Thông tin") {
                NavigationLink {
                    PrivacyPolicyView()
                } label: {
                    Label("Chính sách bảo mật (Privacy Policy)", systemImage: "hand.raised.fill")
                }
                HStack {
                    Text("Vai trò thiết bị")
                    Spacer()
                    Text(store.isStaff ? "Nhân viên" : "Chủ quầy")
                        .foregroundStyle(AppTheme.palette.textSecondary)
                }
                HStack {
                    Text("Phiên bản")
                    Spacer()
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                        .foregroundStyle(AppTheme.palette.textSecondary)
                }
                Text("Dữ liệu bán hàng lưu trên máy này. App không cần Internet để bán hàng.")
                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
            }
        }
        .navigationTitle("Cài đặt")
    }
}

/// S18 Danh sách shop: chọn/đổi shop, tạo shop mới (nhiều shop là Pro).
struct ShopListView: View {
    @EnvironmentObject private var store: AppStore
    @State private var activeSheet: ShopListSheet?

    private enum ShopListSheet: Identifiable {
        case create
        case pro
        var id: String { self == .create ? "create" : "pro" }
    }

    var body: some View {
        List {
            ForEach(store.shops) { shop in
                Button {
                    store.selectShop(shop)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shop.name).font(.body.weight(.medium)).foregroundStyle(AppTheme.palette.textPrimary)
                            Text("Múi giờ: \(shop.timezone)").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        Spacer()
                        if shop.id == store.currentShop?.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.palette.success)
                                .accessibilityLabel("Đang dùng")
                        }
                    }
                    .frame(minHeight: AppTheme.minTouch)
                }
            }
            Section {
                if store.isPro || store.shops.isEmpty {
                    Button {
                        activeSheet = .create
                    } label: {
                        Label("Tạo cửa hàng mới", systemImage: "plus.circle.fill")
                    }
                    .frame(minHeight: AppTheme.minTouch)
                } else {
                    Button {
                        activeSheet = .pro
                    } label: {
                        Label("Tạo thêm cửa hàng (Pro)", systemImage: "crown.fill")
                    }
                    .frame(minHeight: AppTheme.minTouch)
                }
            } footer: {
                Text("Gói miễn phí gồm 1 cửa hàng. Pro mở nhiều cửa hàng, quầy chung, doanh thu theo quầy và tự động in.")
            }
        }
        .navigationTitle("Danh sách shop")
        .sheet(item: $activeSheet) { sheet in
            CompatNavigationView {
                switch sheet {
                case .create: CreateShopView()
                case .pro: ProView()
                }
            }
        }
    }
}

/// S19 Pro Lifetime: mua một lần (non-consumable), khôi phục mua. Giá lấy từ App Store.
struct ProView: View {
    @EnvironmentObject private var store: AppStore

    /// Icon vương miện phóng theo cỡ chữ trợ năng (Dynamic Type), giữ 52pt ở cỡ mặc định.
    @ScaledMetric(relativeTo: .largeTitle) private var crownSize: CGFloat = 52

    var body: some View {
        ScrollView {
            VStack(spacing: AppTheme.space16) {
                Image(systemName: "crown.fill")
                    .resizable().scaledToFit()
                    .frame(width: crownSize, height: crownSize)
                    .foregroundStyle(AppTheme.palette.accentOrange)
                Text("Pro Lifetime")
                    .font(.largeTitle.bold()).foregroundStyle(AppTheme.palette.textPrimary)
                Text("Mua một lần, dùng mãi cho tài khoản App Store này. Nhân viên tham gia quầy không cần mua Pro.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: AppTheme.space12) {
                    proFeature("Nhiều cửa hàng trên cùng một máy", systemImage: "storefront.fill")
                    proFeature("Mở quầy chung cho nhân viên ghép máy", systemImage: "person.2.fill")
                    proFeature("Doanh thu tách theo từng quầy", systemImage: "chart.bar.fill")
                    proFeature("Tự động in phiếu sau khi lưu đơn", systemImage: "printer.fill")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()

                VStack(alignment: .leading, spacing: AppTheme.space8) {
                    Text("Miễn phí vẫn gồm: 1 cửa hàng, sản phẩm và đơn không giới hạn, bán hàng, phiếu/lịch sử/doanh thu ngày, sao lưu, widget cơ bản, in phiếu cơ bản và tham gia quầy nhân viên.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                    Text("Khi mất quyền Pro, bạn vẫn mở được mọi đơn và phiếu đã lưu.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()

                if store.isPro {
                    StatusBadge(text: "Pro đã kích hoạt trên thiết bị này", systemImage: "checkmark.circle.fill",
                                color: AppTheme.palette.success)
                } else if let product = store.storeKit.product {
                    PrimaryButton(title: "Mua Pro — \(product.displayPrice)", systemImage: "crown.fill",
                                  isLoading: store.storeKit.isLoading) {
                        Task { await store.storeKit.purchase() }
                    }
                } else if store.storeKit.loadFlow.isLoading {
                    PrimaryButton(title: "Đang tải gói Pro…",
                                  systemImage: "arrow.clockwise",
                                  isLoading: true) {
                    }
                } else {
                    VStack(spacing: AppTheme.space8) {
                        Text("Chưa tải được gói Pro")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.palette.textPrimary)
                        PrimaryButton(title: "Thử lại",
                                      systemImage: "arrow.clockwise",
                                      isLoading: false) {
                            Task { await store.storeKit.refresh() }
                        }
                    }
                }

                SecondaryButton(title: "Khôi phục mua hàng", systemImage: "arrow.counterclockwise") {
                    Task { await store.storeKit.restore() }
                }

                if let error = store.storeKit.errorMessage {
                    ErrorBanner(message: error, retryTitle: "Thử lại") {
                        Task { await store.storeKit.refresh() }
                    }
                }
            }
            .padding(AppTheme.space16)
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle("Pro Lifetime")
        .task { await store.storeKit.refresh() }
    }

    private func proFeature(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.body)
            .foregroundStyle(AppTheme.palette.textPrimary)
    }
}

/// S20 (phần Backup): xuất JSON formatVersion=1; khôi phục có kiểm tra/xem trước/xác nhận/bản an toàn.
struct BackupView: View {
    @EnvironmentObject private var store: AppStore
    @State private var shareFile: ShareableFile?
    @State private var showImporter = false
    @State private var pendingRestore: BackupFile?
    @State private var message: String?
    @State private var errorText: String?

    var body: some View {
        Form {
            Section("Sao lưu") {
                Text("File sao lưu chứa cửa hàng, sản phẩm, đơn hàng và cấu hình máy in. Không chứa quyền Pro hay khóa ghép quầy.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                PrimaryButton(title: "Tạo file sao lưu", systemImage: "square.and.arrow.up") {
                    exportBackup()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section("Khôi phục") {
                Text("App kiểm tra file, cho bạn xem trước số lượng dữ liệu và tạo bản an toàn của dữ liệu hiện tại trước khi khôi phục.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                SecondaryButton(title: "Chọn file khôi phục", systemImage: "square.and.arrow.down") {
                    showImporter = true
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if let message {
                Section {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.palette.success)
                }
            }
            if let errorText {
                Section {
                    ErrorBanner(message: errorText)
                }
            }
        }
        .navigationTitle("Sao lưu / Khôi phục")
        .sheet(item: $shareFile) { file in
            ShareSheetView(url: file.url)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            handleImport(result)
        }
        .alert("Xác nhận khôi phục", isPresented: Binding(
            get: { pendingRestore != nil },
            set: { if !$0 { pendingRestore = nil } }
        )) {
            Button("Hủy bỏ", role: .cancel) { pendingRestore = nil }
            Button("Khôi phục", role: .destructive) {
                if let pendingRestore { performRestore(pendingRestore) }
                pendingRestore = nil
            }
        } message: {
            if let pendingRestore {
                let preview = pendingRestore.preview()
                Text("File gồm \(preview.shopCount) cửa hàng (\(preview.shopNames.joined(separator: ", "))), \(preview.productCount) sản phẩm, \(preview.orderCount) đơn. Dữ liệu hiện tại sẽ được giữ một bản an toàn trước khi thay thế. Sau khôi phục cần ghép lại quầy nhân viên.")
            }
        }
    }

    private func exportBackup() {
        errorText = nil
        do {
            let data = try store.exportBackup()
            let stamp = TimeUtil.businessDate(timezoneId: store.currentShop?.timezone ?? "Asia/Ho_Chi_Minh")
            if let url = ShareFileWriter.write(data, fileName: "quaytaphoa-backup-\(stamp).json") {
                shareFile = ShareableFile(url: url)
            }
        } catch {
            errorText = "Không tạo được file sao lưu. Hãy thử lại."
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        errorText = nil
        message = nil
        guard case .success(let url) = result else {
            errorText = "Chưa chọn được file. Hãy thử lại."
            return
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            pendingRestore = try store.previewBackup(data: data)
        } catch let error as DomainError {
            errorText = error.userMessage + " Dữ liệu hiện tại không thay đổi."
        } catch {
            errorText = "Không đọc được file sao lưu. Dữ liệu hiện tại không thay đổi."
        }
    }

    private func performRestore(_ file: BackupFile) {
        do {
            try store.restoreBackup(file)
            message = "Đã khôi phục dữ liệu. Bản an toàn của dữ liệu trước đó đã được lưu trên máy."
        } catch let error as DomainError {
            errorText = error.userMessage
        } catch {
            errorText = "Khôi phục không thành công. Dữ liệu hiện tại vẫn an toàn."
        }
    }
}

/// Thông tin cửa hàng hiển thị trên phiếu/PDF.
struct ShopProfileView: View {
    @EnvironmentObject private var store: AppStore
    @State private var name = ""
    @State private var address = ""
    @State private var phone = ""
    @State private var message: String?
    @State private var errorText: String?

    var body: some View {
        Form {
            Section("Thông tin in trên phiếu") {
                TextField("Tên cửa hàng", text: $name)
                CompatMultilineTextField(placeholder: "Địa chỉ", text: $address, lineRange: 2...3)
                TextField("Số điện thoại", text: $phone)
                    .keyboardType(.phonePad)
            }
            if store.isStaff {
                Section {
                    Text("Thông tin cửa hàng do chủ quầy quản lý và đồng bộ qua quầy chung. Nhân viên chỉ xem.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
            }
            if let message {
                Section { Text(message).foregroundStyle(AppTheme.palette.success) }
            }
            if let errorText {
                Section { ErrorBanner(message: errorText) }
            }
            Section {
                PrimaryButton(title: "Lưu thông tin cửa hàng", systemImage: "checkmark.circle.fill", isEnabled: !store.isStaff) {
                    save()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle("Thông tin cửa hàng")
        .onAppear {
            name = store.currentShop?.name ?? ""
            address = store.currentShop?.address ?? ""
            phone = store.currentShop?.phone ?? ""
        }
    }

    private func save() {
        errorText = nil
        message = nil
        do {
            try store.updateShopProfile(name: name, address: address, phone: phone)
            message = "Đã lưu. Phiếu và PDF mới sẽ hiện thông tin này."
        } catch let error as DomainError {
            errorText = error.userMessage
        } catch {
            errorText = "Không lưu được thông tin cửa hàng. Hãy thử lại."
        }
    }
}

/// Cấu hình tài khoản nhận VietQR offline. Chỉ chủ quầy sửa; nhân viên nhận bản đồng bộ chỉ đọc.
/// Shop giữ được nhiều tài khoản; tài khoản "Đang dùng" là tài khoản tạo QR và đồng bộ sang nhân viên.
struct PaymentAccountView: View {
    @EnvironmentObject private var store: AppStore
    // Một sheet duy nhất theo enum: hai modifier .sheet trên cùng một view
    // (item + isPresented) khiến sheet thứ hai không trình bày được trên iOS —
    // chạm "Thêm tài khoản nhận tiền" không mở form và không có log.
    @State private var activeSheet: PaymentAccountSheet?
    @State private var message: String?
    @State private var errorText: String?

    private enum PaymentAccountSheet: Identifiable {
        case create
        case edit(PaymentAccountConfig)

        var id: String {
            switch self {
            case .create: return "create"
            case .edit(let account): return "edit-\(account.id)"
            }
        }

        var account: PaymentAccountConfig? {
            if case .edit(let account) = self { return account }
            return nil
        }
    }

    var body: some View {
        Form {
            Section {
                Text("App tạo mã VietQR ngay trên máy, không cần Internet. Mỗi đơn có mã riêng gồm số tiền và mã đơn để đối soát với sao kê ngân hàng.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            }
            Section {
                if store.paymentAccounts.isEmpty {
                    Text(store.isStaff
                         ? "Chủ quầy chưa cấu hình tài khoản nhận VietQR."
                         : "Chưa có tài khoản nhận tiền. Thêm tài khoản để khách quét VietQR khi thanh toán.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
                ForEach(store.paymentAccounts) { account in
                    Button {
                        activeSheet = .edit(account)
                    } label: {
                        HStack(spacing: AppTheme.space12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.bankName).font(.body.weight(.medium))
                                    .foregroundStyle(AppTheme.palette.textPrimary)
                                Text("\(account.maskedAccountNumber) · \(account.accountName)")
                                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                                Text("Mã BIN \(account.bankBin)").font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(AppTheme.palette.textSecondary)
                            }
                            Spacer()
                            if account.isActive {
                                StatusBadge(text: "Đang dùng", systemImage: "checkmark.circle.fill",
                                            color: AppTheme.palette.success)
                            } else if !account.enabled {
                                StatusBadge(text: "Đang tắt", systemImage: "pause.circle",
                                            color: AppTheme.palette.textSecondary)
                            }
                            Image(systemName: "chevron.right").font(.caption)
                                .foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        .frame(minHeight: AppTheme.minTouch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .swipeActions(edge: .trailing) {
                        if !store.isStaff {
                            Button(role: .destructive) {
                                delete(account)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                    }
                    .contextMenu {
                        if !store.isStaff && !account.isActive {
                            Button {
                                activate(account)
                            } label: {
                                Label("Dùng tài khoản này", systemImage: "checkmark.circle")
                            }
                        }
                    }
                }
                if !store.isStaff {
                    Button {
                        #if DEBUG
                        Logger(subsystem: "com.tuanid.quaytaphoa.app", category: "VietQR")
                            .info("Chạm Thêm tài khoản nhận tiền: mở form tạo tài khoản")
                        #endif
                        activeSheet = .create
                    } label: {
                        Label("Thêm tài khoản nhận tiền", systemImage: "plus.circle.fill")
                            .frame(minHeight: AppTheme.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("addPaymentAccountButton")
                }
            } header: {
                Text("Tài khoản nhận tiền")
            } footer: {
                Text(store.isStaff
                     ? "Tài khoản nhận tiền do chủ quầy cấu hình và đồng bộ qua quầy chung. Nhân viên chỉ xem, không sửa được."
                     : "Tài khoản Đang dùng là tài khoản khách sẽ quét khi thanh toán VietQR. Chạm vào một tài khoản để sửa hoặc chuyển sang dùng tài khoản đó; các tài khoản còn lại được giữ nguyên.")
            }
            if let active = store.paymentAccount, active.enabled,
               let payload = try? VietQR.staticPayload(config: active),
               let qr = LabelRenderer.qrImage(code: payload, size: 220) {
                Section("Mã QR tĩnh của tài khoản đang dùng") {
                    Image(uiImage: qr)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(maxWidth: 220, maxHeight: 220)
                        .frame(maxWidth: .infinity)
                    Text("\(active.bankName) · \(active.maskedAccountNumber). Mã này chưa có số tiền/mã đơn; khi thanh toán app tạo mã động riêng cho từng đơn.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
            }
            if let message {
                Section { Text(message).foregroundStyle(AppTheme.palette.success) }
            }
            if let errorText {
                Section { ErrorBanner(message: errorText) }
            }
        }
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle("Thanh toán VietQR")
        .sheet(item: $activeSheet) { sheet in
            CompatNavigationView {
                PaymentAccountEditorView(account: sheet.account) { savedMessage in
                    message = savedMessage
                    errorText = nil
                }
            }
        }
    }

    private func activate(_ account: PaymentAccountConfig) {
        errorText = nil
        do {
            try store.activatePaymentAccount(id: account.id)
            message = "Đã chuyển sang dùng tài khoản \(account.bankName) \(account.maskedAccountNumber)."
        } catch {
            errorText = "Không chuyển được tài khoản đang dùng. Hãy thử lại."
        }
    }

    private func delete(_ account: PaymentAccountConfig) {
        errorText = nil
        do {
            try store.deletePaymentAccount(id: account.id)
            message = "Đã xóa tài khoản \(account.bankName) \(account.maskedAccountNumber)."
        } catch {
            errorText = "Không xóa được tài khoản. Hãy thử lại."
        }
    }
}

/// Thêm/sửa một tài khoản nhận VietQR: chọn ngân hàng (tìm kiếm được), số tài khoản, chủ tài khoản.
struct PaymentAccountEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var account: PaymentAccountConfig?
    var onSaved: (String) -> Void

    @State private var selectedBin = VietQRBanks.common.first?.bin ?? "970436"
    @State private var useCustomBank = false
    @State private var customBankName = ""
    @State private var customBin = ""
    @State private var accountNumber = ""
    @State private var accountName = ""
    @State private var enabled = true
    @State private var makeActive = false
    @State private var errorText: String?
    @State private var showBankPicker = false

    private var effectiveBin: String {
        useCustomBank ? customBin.trimmingCharacters(in: .whitespacesAndNewlines) : selectedBin
    }

    private var effectiveBankName: String {
        useCustomBank ? customBankName.trimmingCharacters(in: .whitespacesAndNewlines)
                      : (VietQRBanks.bank(bin: selectedBin)?.name ?? "")
    }

    private var previewConfig: PaymentAccountConfig? {
        guard let shop = store.currentShop else { return nil }
        let config = PaymentAccountConfig(id: account?.id ?? UUID().uuidString, shopId: shop.id,
                                          bankBin: effectiveBin, bankName: effectiveBankName,
                                          accountNumber: accountNumber, accountName: accountName,
                                          enabled: enabled, isActive: makeActive).normalized
        return (try? config.validate()) != nil ? config : nil
    }

    var body: some View {
        Form {
            Section("Tài khoản nhận tiền") {
                Button {
                    showBankPicker = true
                } label: {
                    HStack(spacing: AppTheme.space12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ngân hàng").font(.body).foregroundStyle(AppTheme.palette.textPrimary)
                            Text(useCustomBank
                                 ? (customBankName.isEmpty ? "Ngân hàng khác (nhập mã BIN)" : customBankName)
                                 : effectiveBankName)
                                .font(.subheadline.weight(.semibold)).foregroundStyle(AppTheme.palette.selectedText)
                            if !effectiveBin.isEmpty {
                                Text("Mã BIN \(effectiveBin)").font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(AppTheme.palette.textSecondary)
                            }
                        }
                        Spacer()
                        Text("Đổi ngân hàng").font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.palette.selectedText)
                        Image(systemName: "chevron.up.chevron.down").font(.caption)
                            .foregroundStyle(AppTheme.palette.textSecondary)
                    }
                    .frame(minHeight: AppTheme.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Chọn ngân hàng nhận tiền, hiện tại \(effectiveBankName)")
                .accessibilityIdentifier("bankPickerButton")
                if useCustomBank {
                    TextField("Tên ngân hàng", text: $customBankName)
                    TextField("Mã BIN (6 chữ số)", text: $customBin)
                        .keyboardType(.numberPad)
                    Text("Mã BIN là mã 6 chữ số định danh ngân hàng trong hệ thống VietQR/NAPAS, app dùng mã này để tạo QR đúng ngân hàng nhận. Chỉ cần nhập khi ngân hàng của bạn không có trong danh sách — tra mã BIN của ngân hàng trên trang NAPAS hoặc hỏi ngân hàng.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
                TextField("Số tài khoản", text: $accountNumber)
                    .accessibilityIdentifier("accountNumberField")
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                TextField("Tên chủ tài khoản", text: $accountName)
                    .accessibilityIdentifier("accountNameField")
                    .textInputAutocapitalization(.characters)
                Toggle("Bật VietQR cho tài khoản này", isOn: $enabled)
                Toggle("Dùng tài khoản này khi thanh toán", isOn: $makeActive)
                    .accessibilityIdentifier("makeActiveToggle")
                    .disabled(account?.isActive == true)
                if account?.isActive == true {
                    Text("Đây là tài khoản đang dùng. Muốn đổi, hãy mở tài khoản khác và bật \"Dùng tài khoản này khi thanh toán\".")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
            }
            if let previewConfig, let payload = try? VietQR.staticPayload(config: previewConfig),
               let qr = LabelRenderer.qrImage(code: payload, size: 220) {
                Section("Mã QR tĩnh xem trước") {
                    Image(uiImage: qr)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(maxWidth: 220, maxHeight: 220)
                        .frame(maxWidth: .infinity)
                    Text("Quét thử bằng app ngân hàng để đối chiếu đúng ngân hàng và số tài khoản trước khi lưu. Mã này chưa có số tiền/mã đơn.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
            }
            if let errorText {
                Section { ErrorBanner(message: errorText) }
            }
            Section {
                PrimaryButton(title: "Lưu tài khoản VietQR", systemImage: "checkmark.circle.fill", isEnabled: !store.isStaff) {
                    save()
                }
                .accessibilityIdentifier("savePaymentAccountButton")
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle(account == nil ? "Thêm tài khoản" : "Sửa tài khoản")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Hủy") { dismiss() }
            }
        }
        .onAppear(perform: load)
        .sheet(isPresented: $showBankPicker) {
            CompatNavigationView {
                BankPickerView(selectedBin: useCustomBank ? nil : selectedBin) { choice in
                    switch choice {
                    case .listed(let bank):
                        useCustomBank = false
                        selectedBin = bank.bin
                    case .custom:
                        useCustomBank = true
                    }
                    showBankPicker = false
                }
            }
        }
    }

    private func load() {
        guard let account else {
            makeActive = store.paymentAccounts.isEmpty
            return
        }
        if let bank = VietQRBanks.bank(bin: account.bankBin) {
            useCustomBank = false
            selectedBin = bank.bin
        } else {
            useCustomBank = true
            customBin = account.bankBin
            customBankName = account.bankName
        }
        accountNumber = account.accountNumber
        accountName = account.accountName
        enabled = account.enabled
        makeActive = account.isActive
    }

    private func save() {
        guard let shop = store.currentShop else { return }
        errorText = nil
        do {
            let config = PaymentAccountConfig(id: account?.id ?? UUID().uuidString, shopId: shop.id,
                                              bankBin: effectiveBin, bankName: effectiveBankName,
                                              accountNumber: accountNumber, accountName: accountName,
                                              enabled: enabled, isActive: makeActive)
            try store.savePaymentAccount(config)
            onSaved(makeActive
                    ? "Đã lưu và đang dùng tài khoản \(effectiveBankName). Màn thanh toán sẽ hiện VietQR theo từng đơn."
                    : "Đã lưu tài khoản \(effectiveBankName). Tài khoản đang dùng không đổi.")
            dismiss()
        } catch let error as DomainError {
            errorText = error.userMessage
        } catch {
            errorText = "Không lưu được tài khoản VietQR. Hãy kiểm tra lại số tài khoản."
        }
    }
}

/// Danh sách chọn ngân hàng nhận VietQR: tìm theo tên, hiện kèm mã BIN để đối chiếu.
struct BankPickerView: View {
    enum Choice {
        case listed(BankInfo)
        case custom
    }

    var selectedBin: String?
    var onSelect: (Choice) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var filteredBanks: [BankInfo] {
        VietQRBanks.search(searchText)
    }

    var body: some View {
        List {
            Section {
                if filteredBanks.isEmpty {
                    Text("Không tìm thấy ngân hàng khớp. Thử tìm theo tên viết tắt (MB, ACB…) hoặc chọn Ngân hàng khác để nhập mã BIN.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
                ForEach(filteredBanks) { bank in
                    Button {
                        onSelect(.listed(bank))
                    } label: {
                        HStack(spacing: AppTheme.space12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bank.shortName).font(.body.weight(.medium))
                                    .foregroundStyle(AppTheme.palette.textPrimary)
                                Text("\(bank.fullName) · BIN \(bank.bin)")
                                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                            }
                            Spacer()
                            if bank.bin == selectedBin {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(AppTheme.palette.primaryButton)
                            }
                        }
                        .frame(minHeight: AppTheme.minTouch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Chọn \(bank.shortName)")
                }
            }
            Section {
                Button {
                    onSelect(.custom)
                } label: {
                    Label("Ngân hàng khác (nhập mã BIN)", systemImage: "building.columns")
                        .frame(minHeight: AppTheme.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            } footer: {
                Text("Mã BIN là mã 6 chữ số định danh ngân hàng trong hệ thống VietQR. Ngân hàng trong danh sách đã có sẵn mã BIN, bạn không cần nhập.")
            }
        }
        .searchable(text: $searchText, prompt: "Tìm ngân hàng")
        .navigationTitle("Chọn ngân hàng")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") { dismiss() }
            }
        }
    }
}

/// Chính sách bảo mật (Privacy Policy) trong app — yêu cầu App Store Guideline 5.1.1:
/// người dùng và reviewer phải đọc được chính sách ngay trong app, không cần tài khoản.
struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.space12) {
                Text("Chính sách bảo mật — Quầy Tạp Hóa")
                    .font(.title3.bold())
                    .foregroundStyle(AppTheme.palette.textPrimary)
                Text("Cập nhật: 13/12/2026")
                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)

                policySection("Dữ liệu lưu ở đâu",
                              "Quầy Tạp Hóa là ứng dụng bán hàng tại quầy hoạt động không cần Internet. Toàn bộ dữ liệu cửa hàng, sản phẩm, đơn hàng và thông tin khách hàng do bạn nhập được lưu ngay trên thiết bị của bạn. Ứng dụng không có máy chủ riêng và không gửi dữ liệu bán hàng của bạn ra ngoài.")
                policySection("Đồng bộ giữa các quầy",
                              "Khi bạn ghép quầy nhân viên với máy chủ qua mạng Wi-Fi nội bộ, dữ liệu đơn hàng và danh mục chỉ truyền trực tiếp giữa các thiết bị trong cùng mạng LAN của cửa hàng, không qua Internet và không qua bên thứ ba.")
                policySection("Thanh toán VietQR",
                              "Mã VietQR được tạo ngay trên thiết bị từ thông tin tài khoản nhận tiền do chủ quán cấu hình. Ứng dụng không xử lý, không lưu và không xác minh giao dịch ngân hàng; việc xác nhận đã nhận tiền do người bán thực hiện.")
                policySection("Quyền truy cập thiết bị",
                              "Camera chỉ dùng để quét mã vạch và mã QR ghép quầy. Bluetooth và mạng nội bộ chỉ dùng để kết nối máy in và ghép quầy. Ứng dụng không truy cập danh bạ, vị trí, ảnh hay micro.")
                policySection("Thu thập và chia sẻ dữ liệu",
                              "Ứng dụng không thu thập dữ liệu cá nhân, không dùng quảng cáo, không theo dõi (tracking) và không chia sẻ dữ liệu với bên thứ ba. Thông tin khách hàng (tên, số điện thoại, ghi chú) chỉ do người bán tự nhập cho từng đơn và nằm trên thiết bị.")
                policySection("Sao lưu và xóa dữ liệu",
                              "Bạn có thể xuất file sao lưu trong Cài đặt → Sao lưu và khôi phục bất cứ lúc nào. Xóa ứng dụng sẽ xóa toàn bộ dữ liệu trên thiết bị; hãy sao lưu trước khi xóa.")
                policySection("Liên hệ",
                              "Mọi thắc mắc về chính sách bảo mật, liên hệ nhà phát triển qua email hỗ trợ ghi trên trang ứng dụng tại App Store.")
            }
            .padding(AppTheme.space16)
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle("Chính sách bảo mật")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func policySection(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.space4) {
            Text(title).font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
            Text(body).font(.body).foregroundStyle(AppTheme.palette.textSecondary)
        }
    }
}
