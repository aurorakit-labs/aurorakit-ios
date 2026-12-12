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
    @State private var name = ""
    @State private var useDemoData = false
    @State private var errorText: String?

    var body: some View {
        Form {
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
                    do {
                        try store.createShop(name: name, useDemoData: useDemoData)
                    } catch let error as DomainError {
                        errorText = error.userMessage
                    } catch {
                        errorText = "Không tạo được cửa hàng. Hãy thử lại."
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Tạo cửa hàng")
    }
}
