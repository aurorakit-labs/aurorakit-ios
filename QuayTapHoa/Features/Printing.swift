import SwiftUI
import CoreBluetooth

/// S21 Máy in của tôi: profile BLE/LAN 58/80mm, gồm máy in mạng và giả lập ESC/POS khi dev.
struct PrintersView: View {
    @Environment(AppStore.self) private var store
    @State private var profiles: [PrinterProfile] = []
    @State private var showDiscovery = false
    @State private var newLANProfile: PrinterProfile?

    var body: some View {
        List {
            if profiles.isEmpty {
                EmptyStateView(systemImage: "printer",
                               title: "Chưa có máy in",
                               message: "Kết nối máy in nhiệt Bluetooth 58mm hoặc 80mm để in phiếu bán hàng. Bạn vẫn chia sẻ phiếu dạng PDF khi chưa có máy in.",
                               buttonTitle: "Tìm máy in") {
                    showDiscovery = true
                }
                .listRowBackground(Color.clear)
            }
            ForEach(profiles) { profile in
                NavigationLink {
                    PrinterConfigView(profile: profile)
                } label: {
                    HStack(spacing: AppTheme.space12) {
                        Image(systemName: "printer.fill").foregroundStyle(AppTheme.palette.primaryButton)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.displayName).font(.body.weight(.medium))
                                .foregroundStyle(AppTheme.palette.textPrimary)
                            Text("\(profile.paperWidthMm)mm · \(profile.encodingFallback == "bitmap" ? "In bitmap tiếng Việt" : "In chữ gốc")")
                                .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                            if profile.isLAN {
                                Text(profile.endpointDescription)
                                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                            }
                        }
                        Spacer()
                        if profile.isEmulator {
                            StatusBadge(text: "Giả lập", systemImage: "desktopcomputer", color: AppTheme.palette.accentOrange)
                        } else if profile.isLAN {
                            StatusBadge(text: "LAN", systemImage: "network", color: AppTheme.palette.selectedText)
                        } else {
                            StatusBadge(text: "BLE", systemImage: "dot.radiowaves.left.and.right", color: AppTheme.palette.selectedText)
                        }
                    }
                    .frame(minHeight: AppTheme.minTouch)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        try? store.repo.deletePrinterProfile(id: profile.id)
                        reload()
                    } label: {
                        Label("Xóa", systemImage: "trash")
                    }
                }
            }
            Section {
                Button {
                    showDiscovery = true
                } label: {
                    Label("Tìm máy in Bluetooth", systemImage: "magnifyingglass")
                }
                .frame(minHeight: AppTheme.minTouch)
                Button {
                    guard let shop = store.currentShop else { return }
                    newLANProfile = PrinterProfile(shopId: shop.id, displayName: "Máy in LAN",
                                                   transport: "lan", host: "", port: 9100)
                } label: {
                    Label("Thêm máy in LAN", systemImage: "network")
                }
                .frame(minHeight: AppTheme.minTouch)
                Button {
                    guard let shop = store.currentShop else { return }
                    newLANProfile = PrinterProfile(shopId: shop.id, displayName: "Giả lập ESC/POS trên máy tính",
                                                   transport: "lan", host: Self.defaultEmulatorHost, port: 9100,
                                                   isEmulator: true)
                } label: {
                    Label("Thêm giả lập máy in (dev)", systemImage: "desktopcomputer")
                }
                .frame(minHeight: AppTheme.minTouch)
            } footer: {
                Text("Giả lập chỉ là hồ sơ LAN lưu trên máy dev. Mở phần mềm giả lập ESC/POS trên máy tính, nhập IP của máy tính và cổng 9100. Bản TestFlight không tự tạo hồ sơ giả lập.")
            }
        }
        .navigationTitle("Máy in của tôi")
        .onAppear { reload() }
        .sheet(isPresented: $showDiscovery) {
            NavigationStack { PrinterDiscoveryView() }
        }
        .sheet(item: $newLANProfile) { profile in
            NavigationStack { PrinterConfigView(profile: profile, isNew: true) }
        }
    }

    static var defaultEmulatorHost: String {
        #if DEBUG
        #if targetEnvironment(simulator)
        return "127.0.0.1"
        #else
        return ""
        #endif
        #else
        return ""
        #endif
    }

    private func reload() {
        guard let shop = store.currentShop else { return }
        profiles = (try? store.repo.printerProfiles(shopId: shop.id)) ?? []
    }
}

/// S22 Tìm và kết nối máy in: trạng thái đang tìm, quyền Bluetooth.
struct PrinterDiscoveryView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var found: [(identifier: String, name: String)] = []
    @State private var isSearching = true
    @State private var bluetoothState: CBManagerState = .unknown
    @State private var selected: (identifier: String, name: String)?

    var body: some View {
        List {
            Section {
                switch bluetoothState {
                case .poweredOff:
                    ErrorBanner(message: "Bluetooth đang tắt. Hãy bật Bluetooth để tìm máy in.", retryTitle: "Mở Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                case .unauthorized:
                    ErrorBanner(message: "App chưa có quyền Bluetooth. Hãy cấp quyền trong Cài đặt để kết nối máy in.", retryTitle: "Mở Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                default:
                    if isSearching {
                        HStack(spacing: AppTheme.space12) {
                            ProgressView()
                            Text("Đang tìm máy in gần đây… Hãy bật máy in và đưa lại gần.")
                                .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        .frame(minHeight: AppTheme.minTouch)
                    }
                }
            }
            Section("Máy in tìm thấy") {
                if found.isEmpty {
                    Text("Chưa thấy máy in nào. Kiểm tra máy in đã bật và chưa kết nối với máy khác.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
                ForEach(found, id: \.identifier) { printer in
                    Button {
                        selected = printer
                    } label: {
                        HStack {
                            Image(systemName: "printer.fill").foregroundStyle(AppTheme.palette.primaryButton)
                            Text(printer.name).font(.body.weight(.medium)).foregroundStyle(AppTheme.palette.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        .frame(minHeight: AppTheme.minTouch)
                    }
                }
            }
        }
        .navigationTitle("Tìm máy in")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") { dismiss() }
            }
        }
        .onAppear {
            bluetoothState = store.printService.bluetoothState
            store.printService.startDiscovery { identifier, name in
                if !found.contains(where: { $0.identifier == identifier }) {
                    found.append((identifier, name))
                }
                bluetoothState = store.printService.bluetoothState
            }
        }
        .onDisappear { store.printService.stopDiscovery() }
        .navigationDestination(item: Binding(
            get: { selected.map { DiscoveredPrinter(identifier: $0.identifier, name: $0.name) } },
            set: { selected = $0.map { ($0.identifier, $0.name) } }
        )) { printer in
            PrinterConfigView(profile: PrinterProfile(shopId: store.currentShop?.id ?? "",
                                                      displayName: printer.name,
                                                      peripheralIdentifier: printer.identifier),
                              isNew: true)
        }
    }

    struct DiscoveredPrinter: Identifiable, Hashable {
        var identifier: String
        var name: String
        var id: String { identifier }
    }
}

/// S23 Cấu hình và in thử: khổ giấy 58/80mm, fallback bitmap tiếng Việt, trạng thái hết giấy/không rõ.
struct PrinterConfigView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var profile: PrinterProfile
    var isNew: Bool = false
    @State private var isTesting = false
    @State private var testResult: String?
    @State private var testSuccess: Bool?

    var body: some View {
        Form {
            Section("Máy in") {
                TextField("Tên máy in", text: $profile.displayName)
                    .frame(minHeight: AppTheme.minTouch)
                    .accessibilityLabel("Tên máy in")
                Picker("Kết nối", selection: $profile.transport) {
                    Text("Bluetooth (BLE)").tag("ble")
                    Text("Mạng LAN").tag("lan")
                }
                .pickerStyle(.segmented)
                .frame(minHeight: AppTheme.minTouch)
                if profile.isLAN {
                    TextField("Địa chỉ IP hoặc tên máy", text: Binding(
                        get: { profile.host ?? "" },
                        set: { profile.host = $0 }
                    ))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    TextField("Cổng", value: $profile.port, format: .number)
                        .keyboardType(.numberPad)
                    Toggle("Đây là giả lập trên máy tính (dev)", isOn: $profile.isEmulator)
                    Text(profile.isEmulator
                         ? "Mở phần mềm giả lập ESC/POS trên máy tính, cho nghe cổng 9100. iPhone thật nhập IP LAN của máy tính; Simulator dùng 127.0.0.1."
                         : "Máy in mạng thật thường dùng cổng 9100. Điện thoại và máy in cần cùng mạng LAN.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
                Picker("Khổ giấy", selection: $profile.paperWidthMm) {
                    Text("58mm").tag(Int64(58))
                    Text("80mm").tag(Int64(80))
                }
                .pickerStyle(.segmented)
                .frame(minHeight: AppTheme.minTouch)
                Picker("Tiếng Việt", selection: $profile.encodingFallback) {
                    Text("Bitmap (khuyên dùng)").tag("bitmap")
                    Text("Chữ gốc máy in").tag("native")
                }
                .frame(minHeight: AppTheme.minTouch)
            }
            Section {
                PrimaryButton(title: "In thử", systemImage: "printer.fill", isLoading: isTesting) {
                    testPrint()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                if let testResult {
                    Label(testResult, systemImage: testSuccess == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(testSuccess == true ? AppTheme.palette.success : AppTheme.palette.error)
                }
            } footer: {
                Text("Nếu máy in hết giấy hoặc mất kết nối giữa chừng, app báo chưa rõ kết quả thay vì tự in lại. Hãy kiểm tra giấy rồi bấm In thử/In lại.")
            }
            Section {
                PrimaryButton(title: isNew ? "Lưu máy in" : "Lưu cấu hình", systemImage: "checkmark.circle.fill") {
                    try? store.repo.savePrinterProfile(profile)
                    dismiss()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Cấu hình máy in")
    }

    private func testPrint() {
        isTesting = true
        testResult = nil
        Task {
            let ok = await store.printService.printTest(shopName: store.currentShop?.name ?? "Quầy Tạp Hóa",
                                                        profile: profile)
            isTesting = false
            testSuccess = ok
            testResult = ok
                ? "Đã gửi dữ liệu in thử. Kiểm tra phiếu có đủ mã đơn, số tiền, QR và tiếng Việt không."
                : (profile.isLAN
                   ? "Chưa gửi được dữ liệu in. Kiểm tra IP/cổng, máy giả lập hoặc máy in LAN đã mở và cùng mạng Wi-Fi."
                   : "Chưa gửi được dữ liệu in. Kiểm tra Bluetooth, giấy và khoảng cách tới máy in.")
        }
    }
}
