import SwiftUI

/// S01 Chào mừng → S02 Tạo cửa hàng. Nhân viên có thể tham gia quầy có sẵn (S15/S16).
struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    @State private var showCreateShop = false
    @State private var showJoinShop = false

    var body: some View {
        NavigationStack {
            VStack(spacing: AppTheme.space24) {
                Spacer()
                Image(systemName: "storefront.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(AppTheme.palette.primaryButton)
                VStack(spacing: AppTheme.space8) {
                    Text("Quầy Tạp Hóa")
                        .font(.largeTitle.bold())
                        .foregroundStyle(AppTheme.palette.textPrimary)
                    Text("Tính tiền tại quầy nhanh, bán được cả khi mất Internet.")
                        .font(.body)
                        .foregroundStyle(AppTheme.palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: AppTheme.space12) {
                    Label("Quét mã, tính tiền, lưu đơn ngay trên máy", systemImage: "barcode.viewfinder")
                    Label("Xem phiếu, lịch sử và doanh thu ngày", systemImage: "chart.bar.fill")
                    Label("Ghép nhiều quầy qua Wi-Fi của cửa hàng", systemImage: "wifi")
                }
                .font(.subheadline)
                .foregroundStyle(AppTheme.palette.textPrimary)
                Spacer()
                PrimaryButton(title: "Tạo cửa hàng", systemImage: "plus.circle.fill") {
                    showCreateShop = true
                }
                SecondaryButton(title: "Tham gia quầy của chủ", systemImage: "person.2.fill") {
                    showJoinShop = true
                }
            }
            .padding(AppTheme.space24)
            .background(AppTheme.palette.appBackground)
            .navigationDestination(isPresented: $showCreateShop) {
                CreateShopView()
            }
            .navigationDestination(isPresented: $showJoinShop) {
                FindShopView()
            }
        }
    }
}

/// S02 Tạo cửa hàng. Dữ liệu mẫu (fixture Minh Anh) chỉ seed khi người dùng chọn.
struct CreateShopView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var useDemoData = false
    @State private var errorText: String?
    @State private var showPro = false
    @State private var showProLimitAlert = false
    @State private var showDatabaseAlert = false
    @State private var createErrorAlert: String?

    /// Bản miễn phí dùng 1 cửa hàng; thêm cửa hàng thứ hai cần Pro (domain-v1).
    private var proLimitReached: Bool { !store.shops.isEmpty && !store.isPro }
    private var existingShopName: String { store.currentShop?.name ?? store.shops.first?.name ?? "cửa hàng hiện tại" }

    private func doCreate() {
        do {
            try store.createShop(name: name, useDemoData: useDemoData)
        } catch let error as DomainError {
            #if DEBUG
            print("QuayTapHoa: createShop DomainError \(error.code): \(error.userMessage)")
            #endif
            if error == .proRequired {
                showProLimitAlert = true
            } else {
                errorText = error.userMessage
                createErrorAlert = error.userMessage
            }
        } catch {
            #if DEBUG
            print("QuayTapHoa: createShop error: \(error)")
            #endif
            errorText = "Không tạo được cửa hàng. Hãy thử lại."
            createErrorAlert = "Không tạo được cửa hàng: \(error.localizedDescription)"
        }
    }

    var body: some View {
        Form {
            if proLimitReached {
                Section {
                    Label("Bạn đang dùng bản miễn phí với 1 cửa hàng. Thêm cửa hàng nữa cần gói Pro Lifetime.",
                          systemImage: "lock.fill")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.palette.textPrimary)
                    SecondaryButton(title: "Xem gói Pro", systemImage: "crown.fill") {
                        showPro = true
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    SecondaryButton(title: "Vào \(existingShopName)", systemImage: "arrow.right.circle.fill") {
                        dismiss()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            if store.databaseFallbackToMemory {
                Section {
                    Label("App không mở được dữ liệu đã lưu trên máy nên đang chạy tạm: cửa hàng tạo lúc này sẽ không được lưu khi thoát app. Hãy chụp màn hình này gửi hỗ trợ và đừng xóa app.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.palette.error)
                }
            }
            Section("Tên cửa hàng") {
                TextField("Ví dụ: Tạp hóa Minh Anh", text: $name)
                    .frame(minHeight: AppTheme.minTouch)
                    .accessibilityLabel("Tên cửa hàng")
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(AppTheme.palette.error)
                }
            }
            Section {
                Toggle("Thêm 3 sản phẩm mẫu để thử ngay", isOn: $useDemoData)
                    .frame(minHeight: AppTheme.minTouch)
            } footer: {
                Text("Sản phẩm mẫu: Mì Hảo Hảo, Coca-Cola, Oreo. Bạn có thể sửa hoặc ẩn sau.")
            }
            Section {
                PrimaryButton(title: "Tạo cửa hàng", systemImage: "checkmark.circle.fill",
                              isEnabled: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
                    if proLimitReached {
                        showProLimitAlert = true
                    } else if store.databaseFallbackToMemory {
                        showDatabaseAlert = true
                    } else {
                        doCreate()
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Tạo cửa hàng")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") { dismiss() }
            }
        }
        .onAppear {
            if proLimitReached { showProLimitAlert = true }
        }
        .alert("Cần gói Pro để thêm cửa hàng", isPresented: $showProLimitAlert) {
            Button("Xem gói Pro") { showPro = true }
            Button("Vào \(existingShopName)") { dismiss() }
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("Bản miễn phí dùng 1 cửa hàng và bạn đang có \"\(existingShopName)\". Nâng cấp Pro Lifetime để thêm cửa hàng, hoặc vào cửa hàng hiện tại để bán tiếp.")
        }
        .alert("Không tạo được cửa hàng", isPresented: Binding(
            get: { createErrorAlert != nil },
            set: { if !$0 { createErrorAlert = nil } }
        )) {
            Button("Đã hiểu", role: .cancel) { createErrorAlert = nil }
        } message: {
            Text(createErrorAlert ?? "")
        }
        .alert("Dữ liệu sẽ không được lưu", isPresented: $showDatabaseAlert) {
            Button("Vẫn tạo để dùng thử") { doCreate() }
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("App không mở được dữ liệu đã lưu trên máy nên đang chạy tạm. Cửa hàng tạo lúc này sẽ mất khi thoát app. Hãy chụp màn hình này gửi hỗ trợ và đừng xóa app.")
        }
        .sheet(isPresented: $showPro) {
            NavigationStack { ProView() }
        }
    }
}
