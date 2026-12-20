import SwiftUI
import UIKit

/// S01 Chào mừng → S02 Tạo cửa hàng. Nhân viên có thể tham gia quầy có sẵn (S15/S16).
struct OnboardingView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showCreateShop = false
    @State private var showJoinShop = false

    /// Logo phóng theo cỡ chữ trợ năng (Dynamic Type), giữ 64pt ở cỡ mặc định.
    @ScaledMetric(relativeTo: .largeTitle) private var logoSize: CGFloat = 64

    var body: some View {
        CompatNavigationView {
            VStack(spacing: AppTheme.space24) {
                Spacer()
                Image(systemName: "storefront.fill")
                    .resizable().scaledToFit()
                    .frame(width: logoSize, height: logoSize)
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
            .compatNavigationDestination(isPresented: $showCreateShop) {
                CreateShopView()
            }
            .compatNavigationDestination(isPresented: $showJoinShop) {
                FindShopView()
            }
        }
    }
}

/// S02 Tạo cửa hàng. Dữ liệu mẫu (fixture Minh Anh) chỉ seed khi người dùng chọn.
struct CreateShopView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var useDemoData = false
    @State private var errorText: String?
    @State private var showPro = false
    @State private var isCreating = false
    @State private var activeAlert: CreateAlert?

    /// Một hộp thoại duy nhất cho mọi tình huống: gắn nhiều .alert cùng view
    /// khiến SwiftUI có thể không hiện hộp thoại nào.
    private enum CreateAlert: Identifiable {
        case proLimit
        case databaseFallback
        case failure(String)

        var id: String {
            switch self {
            case .proLimit: return "proLimit"
            case .databaseFallback: return "databaseFallback"
            case .failure(let message): return "failure-\(message)"
            }
        }
    }

    private var alertTitle: String {
        switch activeAlert {
        case .proLimit: return "Cần gói Pro để thêm cửa hàng"
        case .databaseFallback: return "Dữ liệu sẽ không được lưu"
        case .failure, .none: return "Không tạo được cửa hàng"
        }
    }

    private func alertMessage(_ alert: CreateAlert) -> String {
        switch alert {
        case .proLimit:
            return "Bản miễn phí dùng 1 cửa hàng và bạn đang có \"\(existingShopName)\". Nâng cấp Pro Lifetime để thêm cửa hàng, hoặc vào cửa hàng hiện tại để bán tiếp."
        case .databaseFallback:
            return "App không mở được dữ liệu đã lưu trên máy nên đang chạy tạm. Cửa hàng tạo lúc này sẽ mất khi thoát app. Hãy chụp màn hình này gửi hỗ trợ và đừng xóa app."
        case .failure(let message):
            return message
        }
    }

    /// Bản miễn phí dùng 1 cửa hàng; thêm cửa hàng thứ hai cần Pro (domain-v1).
    private var proLimitReached: Bool { !store.shops.isEmpty && !store.isPro }
    private var existingShopName: String { store.currentShop?.name ?? store.shops.first?.name ?? "cửa hàng hiện tại" }

    private func doCreate() {
        #if DEBUG
        print("QuayTapHoa: createShop tapped, name=\(name)")
        #endif
        isCreating = true
        // Nhường một nhịp để nút kịp hiện trạng thái "Đang tạo..." trước khi ghi dữ liệu.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 80_000_000)
            do {
                try store.createShop(name: name, useDemoData: useDemoData)
                #if DEBUG
                print("QuayTapHoa: createShop succeeded")
                #endif
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                // Đóng màn tạo; RootView hiện popup "Đã tạo cửa hàng" xác nhận thành công.
                dismiss()
            } catch let error as DomainError {
                #if DEBUG
                print("QuayTapHoa: createShop DomainError \(error.code): \(error.userMessage)")
                #endif
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                if error == .proRequired {
                    activeAlert = .proLimit
                } else {
                    errorText = error.userMessage
                    activeAlert = .failure(error.userMessage)
                }
            } catch {
                #if DEBUG
                print("QuayTapHoa: createShop error: \(error)")
                #endif
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                errorText = "Không tạo được cửa hàng. Hãy thử lại."
                activeAlert = .failure("Không tạo được cửa hàng: \(error.localizedDescription)")
            }
            isCreating = false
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
                PrimaryButton(title: isCreating ? "Đang tạo cửa hàng..." : "Tạo cửa hàng",
                              systemImage: "checkmark.circle.fill",
                              isLoading: isCreating,
                              isEnabled: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if proLimitReached {
                        activeAlert = .proLimit
                    } else if store.databaseFallbackToMemory {
                        activeAlert = .databaseFallback
                    } else {
                        doCreate()
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle("Tạo cửa hàng")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") { dismiss() }
            }
        }
        .onAppear {
            if proLimitReached { activeAlert = .proLimit }
        }
        .alert(alertTitle, isPresented: Binding(
            get: { activeAlert != nil },
            set: { if !$0 { activeAlert = nil } }
        ), presenting: activeAlert) { alert in
            switch alert {
            case .proLimit:
                Button("Xem gói Pro") { showPro = true }
                Button("Vào \(existingShopName)") { dismiss() }
                Button("Đóng", role: .cancel) {}
            case .databaseFallback:
                Button("Vẫn tạo để dùng thử") { doCreate() }
                Button("Đóng", role: .cancel) {}
            case .failure:
                Button("Đã hiểu", role: .cancel) {}
            }
        } message: { alert in
            Text(alertMessage(alert))
        }
        .sheet(isPresented: $showPro) {
            CompatNavigationView { ProView() }
        }
    }
}
