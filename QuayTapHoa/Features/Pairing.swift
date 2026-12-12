import SwiftUI
import Network

/// S15 Tìm shop: khám phá Bonjour trong Wi-Fi cửa hàng.
struct FindShopView: View {
    @Environment(AppStore.self) private var store
    @State private var selected: DiscoveredShop?

    var body: some View {
        List {
            Section {
                Text("Đảm bảo máy chủ quầy đang mở \"Quầy chung\" và hai máy cùng một Wi-Fi. Quyền mạng cục bộ chỉ được hỏi khi ghép quầy.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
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
        .navigationDestination(item: $selected) { shop in
            JoinShopView(shop: shop)
        }
    }
}

/// S16 Tham gia shop: nhập mã mời 6 số (hoặc quét QR mã mời nếu chủ hiển thị).
struct JoinShopView: View {
    @Environment(AppStore.self) private var store
    var shop: DiscoveredShop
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
                    .onChange(of: inviteCode) { _, newValue in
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
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Tham gia shop")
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
    @Environment(AppStore.self) private var store
    @State private var devices: [DeviceRecord] = []
    @State private var errorText: String?
    @State private var showPro = false

    var body: some View {
        List {
            Section("Quầy chung") {
                if store.hostService.isHosting {
                    VStack(alignment: .leading, spacing: AppTheme.space8) {
                        Label("Đang mở quầy chung", systemImage: "wifi")
                            .foregroundStyle(AppTheme.palette.success)
                        if let code = store.hostService.inviteCode {
                            Text("Mã mời cho nhân viên")
                                .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                            Text(code)
                                .font(.system(size: 40, weight: .bold).monospacedDigit())
                                .foregroundStyle(AppTheme.palette.textPrimary)
                                .accessibilityLabel("Mã mời \(code)")
                            Text("Còn \(store.hostService.inviteSecondsLeft) giây. Mã không dùng làm mật khẩu lâu dài.")
                                .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                            if let qr = LabelRenderer.qrImage(code: code, size: 160) {
                                Image(uiImage: qr)
                                    .resizable().scaledToFit().frame(width: 160, height: 160)
                                    .accessibilityLabel("QR mã mời")
                            }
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
                                .font(.caption.monospaced()).foregroundStyle(AppTheme.palette.textSecondary)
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
                         ? "\(store.pendingOutboxCount) đơn trên thiết bị này đang chờ gửi về quầy chủ."
                         : "Đã gửi hết đơn về quầy chủ.")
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
            NavigationStack { ProView() }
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
