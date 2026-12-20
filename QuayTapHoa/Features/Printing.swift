import SwiftUI
import CoreBluetooth

/// S21 Máy in của tôi: profile BLE/LAN 58/80mm, gồm máy in mạng và giả lập ESC/POS khi dev.
struct PrintersView: View {
    @EnvironmentObject private var store: AppStore
    @State private var profiles: [PrinterProfile] = []
    // Một sheet duy nhất theo enum (nhiều .sheet trên cùng view khiến sheet sau không mở được).
    @State private var activeSheet: PrintersSheet?

    private enum PrintersSheet: Identifiable {
        case discovery
        case newProfile(PrinterProfile)
        var id: String {
            switch self {
            case .discovery: return "discovery"
            case .newProfile(let profile): return "newProfile-\(profile.id)"
            }
        }
    }

    var body: some View {
        List {
            if profiles.isEmpty {
                // Chỉ một nút "Tìm máy in" ở section dưới; trạng thái trống không lặp lại nút.
                EmptyStateView(systemImage: "printer",
                               title: "Chưa có máy in",
                               message: "Kết nối máy in nhiệt Bluetooth 58mm hoặc 80mm để in phiếu bán hàng. Bạn vẫn chia sẻ phiếu dạng PDF khi chưa có máy in.")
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
                            Text("\(profile.paperWidthMm)mm · \(profile.resolvedPrintDots) dot · \(profile.encodingFallback == "bitmap" ? "In bitmap tiếng Việt" : "In chữ gốc")")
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
                PrimaryButton(title: "Tìm máy in", systemImage: "magnifyingglass") {
                    activeSheet = .discovery
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                Text("Một lần tìm cho cả máy in Bluetooth và máy in mạng LAN. Máy in mạng quảng bá Bonjour (kể cả giả lập có đăng ký Bonjour) sẽ tự hiện trong danh sách; máy không quảng bá thì nhập IP tay trong màn tìm kiếm.")
            }
        }
        .navigationTitle("Máy in của tôi")
        .onAppear { reload() }
        .sheet(item: $activeSheet) { sheet in
            CompatNavigationView {
                switch sheet {
                case .discovery:
                    PrinterDiscoveryView()
                case .newProfile(let profile):
                    PrinterConfigView(profile: profile, isNew: true)
                }
            }
        }
    }

    private func reload() {
        guard let shop = store.currentShop else { return }
        profiles = (try? store.repo.printerProfiles(shopId: shop.id)) ?? []
    }
}

/// S22 Tìm và kết nối máy in: một lần tìm cho cả Bluetooth và mạng LAN,
/// kèm nhập IP tay cho máy in/giả lập không quảng bá Bonjour.
struct PrinterDiscoveryView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var foundBLE: [(identifier: String, name: String, likelyPrinter: Bool)] = []
    @State private var foundLAN: [DiscoveredLANPrinter] = []
    @State private var bluetoothState: CBManagerState = .unknown
    @State private var lanState: LANPrinterDiscoveryState = .searching
    @State private var lanHintVisible = false
    @State private var selectedProfile: PrinterProfile?
    @State private var selectedIsNew = true
    @State private var showOtherDevices = false

    /// Hồ sơ đã lưu của shop hiện tại: quét lại máy đã lưu phải mở đúng hồ sơ đó
    /// (giữ khổ giấy/vùng in đã chọn), không tạo hồ sơ mới theo suy đoán.
    private var savedProfiles: [PrinterProfile] {
        guard let shop = store.currentShop else { return [] }
        return (try? store.repo.printerProfiles(shopId: shop.id)) ?? []
    }

    private func openDiscovered(_ profile: PrinterProfile, isNew: Bool) {
        selectedIsNew = isNew
        selectedProfile = profile
    }

    private var likelyPrinters: [(identifier: String, name: String, likelyPrinter: Bool)] {
        foundBLE.filter(\.likelyPrinter)
    }
    private var otherDevices: [(identifier: String, name: String, likelyPrinter: Bool)] {
        foundBLE.filter { !$0.likelyPrinter }
    }

    @ViewBuilder
    private func bleRow(_ printer: (identifier: String, name: String, likelyPrinter: Bool)) -> some View {
        let saved = savedProfiles.first { $0.matchesDiscovered(transport: "ble", host: nil, port: 9100, peripheralIdentifier: printer.identifier) }
        Button {
            if let saved {
                openDiscovered(saved, isNew: false)
            } else {
                openDiscovered(PrinterProfile(shopId: store.currentShop?.id ?? "",
                                              displayName: printer.name,
                                              paperWidthMm: PrinterProfile.inferredPaperWidthMm(name: printer.name, transport: "ble"),
                                              peripheralIdentifier: printer.identifier), isNew: true)
            }
        } label: {
            HStack(spacing: AppTheme.space12) {
                Image(systemName: printer.likelyPrinter ? "printer.fill" : "dot.radiowaves.left.and.right")
                    .foregroundStyle(AppTheme.palette.primaryButton)
                VStack(alignment: .leading, spacing: 2) {
                    Text(printer.name).font(.body.weight(.medium)).foregroundStyle(AppTheme.palette.textPrimary)
                    if let saved {
                        Text("Đã lưu: \(saved.paperWidthMm)mm · \(saved.resolvedPrintDots) dot")
                            .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                    }
                }
                Spacer()
                StatusBadge(text: "BLE", systemImage: "dot.radiowaves.left.and.right", color: AppTheme.palette.selectedText)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
            }
            .frame(minHeight: AppTheme.minTouch)
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: AppTheme.space12) {
                    ProgressView()
                    Text("Đang tìm máy in Bluetooth và máy in mạng… Hãy bật máy in, đưa lại gần và nối cùng Wi-Fi.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
                .frame(minHeight: AppTheme.minTouch)
                switch bluetoothState {
                case .poweredOff:
                    ErrorBanner(message: "Bluetooth đang tắt nên không tìm được máy in Bluetooth. Máy in mạng vẫn tìm được.", retryTitle: "Mở Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                case .unauthorized:
                    ErrorBanner(message: "App chưa có quyền Bluetooth nên không tìm được máy in Bluetooth. Máy in mạng vẫn tìm được.", retryTitle: "Mở Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                default:
                    EmptyView()
                }
            }
            Section("Máy in Bluetooth") {
                if likelyPrinters.isEmpty {
                    Text(otherDevices.isEmpty
                         ? "Chưa thấy máy in Bluetooth nào. Kiểm tra máy in đã bật và chưa kết nối với máy khác."
                         : "Chưa thấy thiết bị nào giống máy in. Nếu máy in của bạn có tên lạ, bật \"Hiện thiết bị khác\" ở dưới để tìm trong mọi thiết bị Bluetooth gần đây.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
                ForEach(likelyPrinters, id: \.identifier) { printer in
                    bleRow(printer)
                }
            }
            Section {
                Toggle("Hiện thiết bị Bluetooth khác", isOn: $showOtherDevices)
                    .frame(minHeight: AppTheme.minTouch)
                if showOtherDevices {
                    if otherDevices.isEmpty {
                        Text("Chưa thấy thiết bị Bluetooth nào khác quanh đây.")
                            .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                    }
                    ForEach(otherDevices, id: \.identifier) { printer in
                        bleRow(printer)
                    }
                }
            } header: {
                Text("Thiết bị khác")
            } footer: {
                Text("App chỉ hiện mặc định thiết bị quảng bá dịch vụ máy in hoặc có tên giống máy in, để MacBook, tai nghe, điện thoại không lẫn vào danh sách. Chỉ chọn thiết bị khác khi bạn chắc chắn đó là máy in.")
            }
            Section("Máy in mạng LAN") {
                if case .failed(let message) = lanState {
                    ErrorBanner(message: message, retryTitle: "Mở Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                if foundLAN.isEmpty {
                    Text(lanHintVisible
                         ? "Chưa thấy máy in mạng nào sau một lúc quét. Kiểm tra: điện thoại và máy in cùng Wi-Fi, máy in/giả lập đã bật và quảng bá Bonjour, và quyền Mạng cục bộ của app trong Cài đặt > Quyền riêng tư & Bảo mật > Mạng cục bộ. Máy không quảng bá Bonjour thì nhập IP tay ở dưới."
                         : "Đang quét mạng cục bộ tìm máy in Bonjour…")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
                ForEach(foundLAN) { printer in
                    let saved = savedProfiles.first { $0.matchesDiscovered(transport: "lan", host: printer.host, port: printer.port, peripheralIdentifier: nil) }
                    Button {
                        if let saved {
                            openDiscovered(saved, isNew: false)
                        } else {
                            openDiscovered(PrinterProfile(shopId: store.currentShop?.id ?? "",
                                                          displayName: printer.name,
                                                          paperWidthMm: PrinterProfile.inferredPaperWidthMm(name: printer.name, transport: "lan"),
                                                          transport: "lan", host: printer.host, port: printer.port), isNew: true)
                        }
                    } label: {
                        HStack(spacing: AppTheme.space12) {
                            Image(systemName: "printer.fill").foregroundStyle(AppTheme.palette.primaryButton)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(printer.name).font(.body.weight(.medium)).foregroundStyle(AppTheme.palette.textPrimary)
                                Text("\(printer.host):\(printer.port)").font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(AppTheme.palette.textSecondary)
                                if let saved {
                                    Text("Đã lưu: \(saved.paperWidthMm)mm · \(saved.resolvedPrintDots) dot")
                                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                                }
                            }
                            Spacer()
                            StatusBadge(text: "LAN", systemImage: "network", color: AppTheme.palette.selectedText)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        .frame(minHeight: AppTheme.minTouch)
                    }
                }
            }
            Section {
                Button {
                    openDiscovered(PrinterProfile(shopId: store.currentShop?.id ?? "",
                                                  displayName: "Máy in LAN", paperWidthMm: 80,
                                                  transport: "lan", host: "", port: 9100), isNew: true)
                } label: {
                    Label("Nhập IP máy in thủ công", systemImage: "keyboard")
                        .frame(minHeight: AppTheme.minTouch)
                }
            } footer: {
                Text("Máy in mạng thật thường dùng cổng 9100. Giả lập ESC/POS trên máy tính: mở phần mềm giả lập cho nghe cổng 9100 rồi nhập IP của máy tính. Điện thoại và máy in/giả lập cần cùng mạng LAN.")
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
            lanState = .searching
            lanHintVisible = false
            store.printService.startUnifiedDiscovery(
                onBLEFound: { identifier, name, likelyPrinter in
                    if !foundBLE.contains(where: { $0.identifier == identifier }) {
                        foundBLE.append((identifier, name, likelyPrinter))
                    }
                    bluetoothState = store.printService.bluetoothState
                },
                onLANFound: { printer in
                    if let index = foundLAN.firstIndex(where: { $0.id == printer.id }) {
                        foundLAN[index] = printer
                    } else {
                        foundLAN.append(printer)
                    }
                },
                onLANRemoved: { printer in
                    foundLAN.removeAll { $0.id == printer.id }
                },
                onLANState: { state in
                    lanState = state
                }
            )
            Task {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                if foundLAN.isEmpty { lanHintVisible = true }
            }
        }
        .onDisappear { store.printService.stopUnifiedDiscovery() }
        .compatNavigationDestination(item: $selectedProfile) { profile in
            PrinterConfigView(profile: profile, isNew: selectedIsNew)
        }
    }
}

/// S23 Cấu hình và in thử: khổ giấy 58/80mm, fallback bitmap tiếng Việt, trạng thái hết giấy/không rõ.
struct PrinterConfigView: View {
    @EnvironmentObject private var store: AppStore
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
                         ? "Mở phần mềm giả lập ESC/POS trên máy tính, cho nghe cổng 9100. iPhone thật nhập IP LAN của máy tính; Simulator dùng địa chỉ máy cục bộ."
                         : "Máy in mạng thật thường dùng cổng 9100. Điện thoại và máy in cần cùng mạng LAN.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
                Picker("Khổ giấy", selection: $profile.paperWidthMm) {
                    Text("58mm").tag(Int64(58))
                    Text("80mm").tag(Int64(80))
                }
                .pickerStyle(.segmented)
                .frame(minHeight: AppTheme.minTouch)
                .onChange(of: profile.paperWidthMm) { newValue in
                    // Đổi khổ giấy thì vùng in về mặc định của khổ đó (58→384, 80→576).
                    profile.printableDots = newValue >= 80 ? 576 : 384
                }
                Picker("Vùng in (dot)", selection: $profile.printableDots) {
                    if profile.paperWidthMm >= 80 {
                        Text("576 dot").tag(Int64(576))
                        Text("512 dot").tag(Int64(512))
                    } else {
                        Text("384 dot").tag(Int64(384))
                    }
                }
                .frame(minHeight: AppTheme.minTouch)
                Text("Khổ giấy và vùng in phải khớp đầu in thì phiếu mới fit trọn: POS-58, MTP-2 là 58mm/384 dot; XP-Q200, XP-80C, POS-80 là 80mm (đa số 576 dot, một số máy K80 dùng đầu in 512 dot). Phiếu in thử có thước căn mép ở đầu — vạch nào bị cắt khỏi giấy thì đổi khổ/vùng in rồi in thử lại. Máy quét qua Bonjour chưa rõ khổ giấy: chọn tại đây trước khi lưu, app giữ nguyên lựa chọn ở các lần quét sau.")
                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                Picker("Tiếng Việt", selection: $profile.encodingFallback) {
                    Text("Bitmap (khuyên dùng)").tag("bitmap")
                    Text("Chữ gốc máy in").tag("native")
                }
                .frame(minHeight: AppTheme.minTouch)
                if profile.encodingFallback == "native" {
                    Text("Chữ gốc chỉ đúng dấu trên máy in có bảng mã tiếng Việt. Máy không hỗ trợ sẽ in lỗi dấu, mất watermark ảnh và có thể ra ký tự rác — khi đó hãy chuyển về Bitmap rồi in thử lại.")
                        .font(.caption).foregroundStyle(AppTheme.palette.error)
                } else {
                    Text("Bitmap in phiếu dạng ảnh: tiếng Việt đủ dấu, watermark và QR giữ nguyên trên mọi máy in nhiệt.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
            }
            Section {
                PrimaryButton(title: "In thử", systemImage: "printer.fill", isLoading: isTesting) {
                    testPrint()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                if let testResult {
                    // Banner cùng bề rộng và lề với nút In thử để hai khối thẳng hàng, cân đối.
                    HStack(alignment: .top, spacing: AppTheme.space8) {
                        Image(systemName: testSuccess == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(testSuccess == true ? AppTheme.palette.success : AppTheme.palette.error)
                        Text(testResult)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(AppTheme.space12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background((testSuccess == true ? AppTheme.palette.success : AppTheme.palette.error).opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusCard))
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .accessibilityLabel(testResult)
                }
            } footer: {
                Text("Nếu máy in hết giấy hoặc mất kết nối giữa chừng, app báo chưa rõ kết quả thay vì tự in lại. Hãy kiểm tra giấy rồi bấm In thử/In lại.")
            }
            #if DEBUG
            Section {
                let image = ESCPOSDriver.testImage(shopName: store.currentShop?.name ?? "Quầy Tạp Hóa", profile: profile)
                if let cg = image.cgImage {
                    let bytesPerRow = (cg.width + 7) / 8
                    let blocks = (cg.height + ESCPOSDriver.rasterBandRows - 1) / ESCPOSDriver.rasterBandRows
                    Text("Ảnh phiếu in thử trước mã hóa: \(cg.width) dot · \(bytesPerRow) byte/dòng · cao \(cg.height) dot · \(blocks) khối GS v 0 (tối đa \(ESCPOSDriver.rasterBandRows) dòng/khối). Ảnh nguồn đúng mà bản in xé dòng/lệch cột thì lỗi nằm ở decoder/khổ giấy của máy in, không phải layout.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
                if let url = debugReceiptImageURL(image: image) {
                    CompatShareButton(items: [url]) {
                        Label("Chia sẻ ảnh phiếu in thử (Debug)", systemImage: "square.and.arrow.up")
                    }
                    .frame(minHeight: AppTheme.minTouch)
                }
            } header: {
                Text("Debug: ảnh phiếu trước mã hóa")
            }
            #endif
            Section {
                PrimaryButton(title: isNew ? "Lưu máy in" : "Lưu cấu hình", systemImage: "checkmark.circle.fill") {
                    do {
                        try store.repo.savePrinterProfile(profile)
                        // Máy vừa lưu là máy người dùng chọn dùng: ưu tiên kết nối lại máy này lần sau.
                        store.rememberLastUsedPrinter(profile)
                    } catch {}
                    dismiss()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle("Cấu hình máy in")
        .onAppear {
            // Hồ sơ cũ (printableDots = 0) hoặc hồ sơ mới: hiện đúng vùng in sẽ dùng khi in.
            profile.printableDots = profile.resolvedPrintDots
        }
    }

    #if DEBUG
    /// Ghi PNG ảnh phiếu in thử ra thư mục tạm để chia sẻ đối chiếu với bản in (chỉ Debug).
    private func debugReceiptImageURL(image: UIImage) -> URL? {
        guard let png = image.pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("phieu-in-thu-\(profile.paperWidthMm)mm.png")
        do {
            try png.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
    #endif

    private func testPrint() {
        isTesting = true
        testResult = nil
        Task {
            let result = await store.printService.printTestResult(shopName: store.currentShop?.name ?? "Quầy Tạp Hóa",
                                                                  profile: profile)
            isTesting = false
            switch result {
            case .success:
                testSuccess = true
                // In thử thành công nghĩa là máy này dùng được: ghi nhớ để ưu tiên lần in thật sau.
                store.rememberLastUsedPrinter(profile)
                testResult = "Đã gửi dữ liệu in thử. Kiểm tra phiếu có đủ mã đơn, số tiền, chữ chìm ĐÃ THANH TOÁN và tiếng Việt không."
            case .failure(let error):
                testSuccess = false
                testResult = error.userMessage(profile: profile)
            }
        }
    }
}
