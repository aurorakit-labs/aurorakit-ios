import SwiftUI
import Network

/// S15 Tìm shop: khám phá Bonjour trong Wi-Fi cửa hàng.
struct FindShopView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selected: DiscoveredShop?
    @State private var scannedCode: String?
    @State private var showInviteScanner = false
    @State private var scannerDenied = false

    var body: some View {
        List {
            Section {
                Text("Đảm bảo máy chủ quầy đang mở \"Quầy chung\" và hai máy cùng một Wi-Fi. Quyền mạng cục bộ chỉ được hỏi khi ghép quầy.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                PrimaryButton(title: "Quét QR mã mời", systemImage: "qrcode.viewfinder") {
                    scannerDenied = false
                    showInviteScanner = true
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                if let scannedCode {
                    Label(store.clientService.discovered.isEmpty
                          ? "Đã quét mã mời \(scannedCode). Đang chờ thấy quầy chủ — kiểm tra chủ quầy đã mở Quầy chung và hai máy cùng Wi-Fi."
                          : "Đã quét mã mời \(scannedCode). Chạm vào quầy của bạn bên dưới để tham gia.",
                          systemImage: "checkmark.circle.fill")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.success)
                }
                if scannerDenied {
                    Text("App chưa có quyền camera. Hãy cấp quyền trong Cài đặt, hoặc chọn quầy bên dưới rồi nhập mã 6 số bằng tay.")
                        .font(.caption).foregroundStyle(AppTheme.palette.error)
                }
            }
            if store.clientService.discovered.isEmpty {
                EmptyStateView(systemImage: "wifi.slash",
                               title: "Chưa tìm thấy quầy chung",
                               message: "Kiểm tra Wi-Fi của cửa hàng, hoặc chủ quầy chưa mở Quầy chung. Bạn vẫn có thể tạo cửa hàng riêng và bán offline.",
                               buttonTitle: "Tìm lại") {
                    store.clientService.startBrowsing()
                }
                .listRowBackground(Color.clear)
            } else {
                ForEach(store.clientService.discovered) { shop in
                    Button {
                        selected = shop
                    } label: {
                        HStack {
                            Image(systemName: "storefront.fill")
                                .foregroundStyle(AppTheme.palette.primaryButton)
                            VStack(alignment: .leading) {
                                Text(shop.name).font(.body.weight(.medium)).foregroundStyle(AppTheme.palette.textPrimary)
                                Text("Chạm để nhập mã mời").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        .frame(minHeight: AppTheme.minTouch)
                    }
                }
            }
        }
        .navigationTitle("Tìm shop")
        .onAppear { store.clientService.startBrowsing() }
        .onDisappear { store.clientService.stopBrowsing() }
        .compatNavigationDestination(item: $selected) { shop in
            JoinShopView(shop: shop, prefilledCode: scannedCode ?? "")
        }
        .sheet(isPresented: $showInviteScanner) {
            CompatNavigationView {
                ZStack {
                    BarcodeScannerView(
                        onCode: { code in
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            showInviteScanner = false
                            handleInviteScan(code)
                        },
                        onPermissionDenied: {
                            scannerDenied = true
                            showInviteScanner = false
                        }
                    )
                    VStack {
                        Spacer()
                        Text("Quét QR mã mời trên máy chủ quầy")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(AppTheme.space12)
                            .background(.black.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                            .padding(AppTheme.space16)
                    }
                }
                .navigationTitle("Quét QR mã mời")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { showInviteScanner = false }
                    }
                }
            }
        }
    }

    /// QR mã mời chứa quaytaphoa://pair?code=XXXXXX (bản cũ chỉ chứa 6 số).
    /// Quét xong: nếu chỉ thấy một quầy chủ thì vào thẳng màn nhập mã với mã đã điền.
    private func handleInviteScan(_ raw: String) {
        let digits: String
        if let range = raw.range(of: "code=") {
            digits = String(raw[range.upperBound...].filter(\.isNumber).prefix(6))
        } else {
            digits = String(raw.filter(\.isNumber).prefix(6))
        }
        guard digits.count == 6 else { return }
        scannedCode = digits
        if store.clientService.discovered.count == 1 {
            selected = store.clientService.discovered[0]
        }
    }
}

/// S16 Tham gia shop: nhập mã mời 6 số (hoặc quét QR mã mời nếu chủ hiển thị).
struct JoinShopView: View {
    @EnvironmentObject private var store: AppStore
    var shop: DiscoveredShop
    var prefilledCode: String = ""
    @State private var inviteCode = ""
    @State private var isJoining = false
    @State private var errorText: String?
    @State private var joined = false

    var body: some View {
        Form {
            Section("Quầy chung") {
                HStack {
                    Image(systemName: "storefront.fill").foregroundStyle(AppTheme.palette.primaryButton)
                    Text(shop.name).font(.body.weight(.medium))
                }
                Text("Nhập mã mời 6 số mà chủ quầy đang hiển thị. Mã có hiệu lực 5 phút; chủ quầy sẽ xác nhận thiết bị này trên máy của họ.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            }
            Section("Mã mời") {
                TextField("6 số", text: $inviteCode)
                    .keyboardType(.numberPad)
                    .font(.money(.title2))
                    .multilineTextAlignment(.center)
                    .frame(minHeight: AppTheme.minTouch)
                    .accessibilityLabel("Mã mời 6 số")
                    .onChange(of: inviteCode) { newValue in
                        inviteCode = String(newValue.filter(\.isNumber).prefix(6))
                    }
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(AppTheme.palette.error)
                }
            }
            Section {
                PrimaryButton(title: "Tham gia quầy", systemImage: "person.badge.plus",
                              isLoading: isJoining, isEnabled: inviteCode.count == 6) {
                    join()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if joined {
                Section {
                    Label("Đã tham gia quầy. Danh mục đã đồng bộ, bạn có thể bán hàng ngay cả khi mất kết nối.",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.palette.success)
                }
            }
        }
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle("Tham gia shop")
        .onAppear {
            if inviteCode.isEmpty { inviteCode = prefilledCode }
        }
    }

    private func join() {
        isJoining = true
        errorText = nil
        store.clientService.lastDiscoveredName = shop.name
        Task {
            do {
                try await store.pairWithHost(endpoint: shop.endpoint, inviteCode: inviteCode)
                joined = true
            } catch LANClientError.pairingFailed {
                errorText = "Mã mời không đúng, đã hết hạn, hoặc chủ quầy chưa xác nhận. Hãy xin mã mới."
            } catch {
                errorText = "Chưa ghép được quầy. Kiểm tra Wi-Fi rồi thử lại — bạn vẫn bán offline được sau khi tạo cửa hàng riêng."
            }
            isJoining = false
        }
    }
}

/// S17 Thiết bị / Quầy chung: host mở quầy (Pro), mã mời, xác nhận thiết bị, thu hồi.
struct DevicesView: View {
    /// Mã mời phóng theo cỡ chữ trợ năng (Dynamic Type), giữ 44pt ở cỡ mặc định.
    @ScaledMetric(relativeTo: .largeTitle) private var codeSize: CGFloat = 44
    @EnvironmentObject private var store: AppStore
    @State private var devices: [DeviceRecord] = []
    @State private var errorText: String?
    @State private var showPro = false

    var body: some View {
        List {
            Section("Quầy chung") {
                if store.hostService.isHosting {
                    VStack(alignment: .center, spacing: AppTheme.space12) {
                        Label("Đang mở quầy chung", systemImage: "wifi")
                            .font(.headline)
                            .foregroundStyle(AppTheme.palette.success)
                        if let code = store.hostService.inviteCode {
                            Text("Mã mời cho nhân viên")
                                .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                            Text(code)
                                .font(.system(size: codeSize, weight: .bold).monospacedDigit())
                                .foregroundStyle(AppTheme.palette.textPrimary)
                                .accessibilityLabel("Mã mời \(code)")
                            Text("Còn \(store.hostService.inviteSecondsLeft) giây. Mã không dùng làm mật khẩu lâu dài.")
                                .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                                .multilineTextAlignment(.center)
                            if let qr = LabelRenderer.qrImage(code: "quaytaphoa://pair?code=\(code)", size: 180) {
                                Image(uiImage: qr)
                                    .resizable().interpolation(.none).scaledToFit()
                                    .frame(width: 180, height: 180)
                                    .padding(AppTheme.space12)
                                    .background(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusCard))
                                    .accessibilityLabel("QR mã mời \(code)")
                            }
                            Text("Nhân viên mở app → Tìm shop → Quét QR mã mời, hoặc nhập mã 6 số. Chỉ cần ghép một lần: máy đã ghép tự kết nối lại khi cùng Wi-Fi.")
                                .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                                .multilineTextAlignment(.center)
                        } else {
                            Text("Mã mời đã hết hạn.").font(.subheadline).foregroundStyle(AppTheme.palette.error)
                        }
                        Button("Tạo mã mời mới") {
                            store.hostService.issueInviteCode()
                        }
                        .frame(minHeight: AppTheme.minTouch)
                        Button("Đóng quầy chung", role: .destructive) {
                            store.stopHosting()
                        }
                        .frame(minHeight: AppTheme.minTouch)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AppTheme.space8)
                } else {
                    Text("Mở quầy chung để nhân viên ghép máy và gửi đơn về đây qua Wi-Fi cửa hàng.")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                    if store.isPro {
                        PrimaryButton(title: "Mở quầy chung", systemImage: "wifi") {
                            do {
                                try store.startHosting()
                            } catch let error as DomainError {
                                errorText = error.userMessage
                            } catch {
                                errorText = "Không mở được quầy chung. Hãy thử lại."
                            }
                        }
                    } else {
                        PrimaryButton(title: "Mở quầy chung (Pro)", systemImage: "crown.fill") {
                            showPro = true
                        }
                    }
                }
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(AppTheme.palette.error)
                }
            }

            Section("Cách quầy chung hoạt động") {
                Label("Ghép một lần: nhân viên quét QR hoặc nhập mã 6 số, chủ quầy bấm xác nhận thiết bị trên máy này. Máy chủ cấp mã quầy (Q02, Q03…) để mã đơn của từng quầy không trùng nhau.",
                      systemImage: "person.badge.plus")
                    .font(.subheadline)
                Label("Đã ghép thì không cần mã nữa: máy nhân viên tự kết nối lại mỗi khi cùng Wi-Fi với máy chủ đang mở quầy chung. Chỉ khi chủ quầy thu hồi thiết bị mới phải ghép lại.",
                      systemImage: "wifi")
                    .font(.subheadline)
                Label("Đơn tự gửi về máy chủ: bán xong, đơn của quầy nhân viên tự gửi về đây khi có kết nối và máy chủ xác nhận đã nhận. Mất mạng thì đơn xếp hàng trên máy nhân viên và gửi tiếp khi có mạng lại, không bị trùng.",
                      systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline)
            }

            Section("Thiết bị đã ghép") {
                if devices.isEmpty {
                    Text("Chưa có thiết bị nhân viên nào.").font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                }
                ForEach(devices) { device in
                    HStack(spacing: AppTheme.space12) {
                        Image(systemName: device.role == .owner ? "crown.fill" : "iphone")
                            .foregroundStyle(AppTheme.palette.primaryButton)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.displayName).font(.body.weight(.medium))
                            Text("Mã đối chiếu: \(device.publicKeyFingerprint)")
                                .font(.system(.caption, design: .monospaced)).foregroundStyle(AppTheme.palette.textSecondary)
                            Text(device.revokedAtUtc == nil ? "Đang hoạt động" : "Đã thu hồi")
                                .font(.caption)
                                .foregroundStyle(device.revokedAtUtc == nil ? AppTheme.palette.success : AppTheme.palette.error)
                        }
                        Spacer()
                        if device.revokedAtUtc == nil && device.role == .staff {
                            Button("Thu hồi", role: .destructive) {
                                try? store.repo.revokeDevice(id: device.id)
                                reload()
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: AppTheme.minTouch)
                        }
                    }
                }
            }

            if store.isStaff {
                Section("Trạng thái gửi đơn") {
                    Text(store.pendingOutboxCount > 0
                         ? "\(store.pendingOutboxCount) đơn trên thiết bị này đang chờ gửi về quầy chủ. App tự thử gửi khi thấy quầy chủ trong cùng Wi-Fi; bạn cũng có thể bấm Đồng bộ ngay."
                         : "Đã gửi hết đơn về quầy chủ. Đơn mới bán xong sẽ tự gửi khi quầy chủ đang mở trong cùng Wi-Fi.")
                        .font(.subheadline)
                    if store.clientService.isSyncing {
                        HStack(spacing: AppTheme.space8) {
                            ProgressView()
                            Text("Đang gửi đơn…").font(.subheadline)
                        }
                    }
                    Button {
                        syncNow()
                    } label: {
                        Label("Đồng bộ ngay", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .frame(minHeight: AppTheme.minTouch)
                    .disabled(store.clientService.isSyncing)
                    if let error = store.clientService.lastError {
                        Text(error).font(.caption).foregroundStyle(AppTheme.palette.error)
                    }
                }
            }
        }
        .navigationTitle("Thiết bị / Quầy chung")
        .onAppear { reload() }
        .sheet(isPresented: $showPro) {
            CompatNavigationView { ProView() }
        }
        .alert(item: Binding(
            get: { store.hostService.pendingPairRequest },
            set: { if $0 == nil { store.hostService.pendingPairRequest = nil } }
        )) { request in
            Alert(
                title: Text("Thiết bị muốn tham gia"),
                message: Text("\(request.deviceName) — mã đối chiếu \(request.fingerprint). Chỉ xác nhận nếu đây là máy nhân viên của bạn."),
                primaryButton: .default(Text("Xác nhận")) { request.approve(); reload() },
                secondaryButton: .cancel(Text("Từ chối")) { request.deny() }
            )
        }
    }

    private func reload() {
        guard let shop = store.currentShop else { return }
        devices = (try? store.repo.devices(shopId: shop.id)) ?? []
        store.refreshDerived()
    }

    private func syncNow() {
        Task {
            store.clientService.startBrowsing()
            // Chờ khám phá quầy chủ trong tối đa 5 giây.
            for _ in 0..<50 {
                if let host = store.clientService.discovered.first {
                    store.clientService.stopBrowsing()
                    await store.syncNow(endpoint: host.endpoint)
                    reload()
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            store.clientService.stopBrowsing()
            store.clientService.lastError = "Chưa thấy quầy chủ trong Wi-Fi này. Đơn vẫn chờ gửi trên thiết bị."
            reload()
        }
    }
}
