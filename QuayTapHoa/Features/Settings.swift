import SwiftUI
import UniformTypeIdentifiers

/// S20 Cài đặt / Backup: hub cài đặt — shop, Pro, quầy chung, máy in, sao lưu/khôi phục.
struct SettingsView: View {
    @Environment(AppStore.self) private var store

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
            Section("Dữ liệu") {
                NavigationLink {
                    BackupView()
                } label: {
                    Label("Sao lưu / Khôi phục", systemImage: "externaldrive.fill")
                        .frame(minHeight: AppTheme.minTouch)
                }
            }
            Section("Thông tin") {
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
    @Environment(AppStore.self) private var store
    @State private var showCreate = false
    @State private var showPro = false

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
                        showCreate = true
                    } label: {
                        Label("Tạo cửa hàng mới", systemImage: "plus.circle.fill")
                    }
                    .frame(minHeight: AppTheme.minTouch)
                } else {
                    Button {
                        showPro = true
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
        .sheet(isPresented: $showCreate) {
            NavigationStack { CreateShopView() }
        }
        .sheet(isPresented: $showPro) {
            NavigationStack { ProView() }
        }
    }
}

/// S19 Pro Lifetime: mua một lần (non-consumable), khôi phục mua. Giá lấy từ App Store.
struct ProView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: AppTheme.space16) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 52))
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
                } else {
                    PrimaryButton(title: "Đang tải gói Pro…", systemImage: "arrow.clockwise",
                                  isLoading: store.storeKit.isLoading) {
                        Task { await store.storeKit.refresh() }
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
    @Environment(AppStore.self) private var store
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
