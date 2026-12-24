import SwiftUI

/// Luồng bán lõi: S08 Quét → S09 Giỏ → S10 Thanh toán → S11 Bill → Đơn mới hoặc về Trang chủ.
struct SellingFlowView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    /// Đóng luồng bán và về tab Trang chủ (RootView cấp).
    var onGoHome: () -> Void = {}
    @State private var path: [Step] = []
    @State private var discountVnd: Int64 = 0
    @State private var receipt: Receipt?

    enum Step: Hashable {
        case cart
        case checkout
        /// Mang theo orderId để màn phiếu tự nạp đúng đơn, không phụ thuộc state tạm.
        case bill(orderId: String)
    }

    /// iOS 15 không có NavigationStack(path:): chuỗi NavigationLink(isActive:)
    /// theo từng bước, binding suy ra từ cùng mảng path/Step như trước.
    /// "Đơn mới"/"Tiếp tục quét" xóa path → tắt mọi link, quay về màn Quét.
    /// Setter chỉ TRỪ bước của mình (idempotent): NavigationLink ghi false về
    /// binding khi màn bị pop — kể cả pop do path vừa bị xóa — nên setter gán
    /// tiền tố sẽ bật lại màn đã pop (Đơn mới từ Bill quay lại Thanh toán).
    private var cartActive: Binding<Bool> {
        Binding(
            get: { path.contains(.cart) },
            set: { if $0 { if path.isEmpty { path = [.cart] } } else { path.removeAll() } }
        )
    }

    private var checkoutActive: Binding<Bool> {
        Binding(
            get: { path.contains(.checkout) },
            set: { if $0 { if !path.contains(.checkout) { path = [.cart, .checkout] } } else { path = path.filter { $0 == .cart } } }
        )
    }

    private var billActive: Binding<Bool> {
        Binding(
            get: { path.contains { if case .bill = $0 { return true }; return false } },
            set: { if !$0 { path.removeAll { if case .bill = $0 { return true }; return false } } }
        )
    }

    private var billOrderId: String? {
        for step in path {
            if case .bill(let orderId) = step { return orderId }
        }
        return nil
    }

    var body: some View {
        CompatNavigationView {
            ScanView(onOpenCart: { path = [.cart] })
                .background(
                    NavigationLink(destination: cartDestination, isActive: cartActive) {
                        EmptyView()
                    }
                    .hidden()
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { dismiss() }
                    }
                }
        }
        .alert("Giá đã thay đổi", isPresented: Binding(
            get: { store.pricePrompt != nil },
            set: { if !$0 { store.resolvePricePrompt(applyNewPrice: false) } }
        )) {
            Button("Giữ giá trong giỏ") { store.resolvePricePrompt(applyNewPrice: false) }
            Button("Dùng giá mới") { store.resolvePricePrompt(applyNewPrice: true) }
        } message: {
            if let prompt = store.pricePrompt {
                Text("\(prompt.product.name) đang có giá \(Money.format(prompt.line.unitPriceVndSnapshot)) trong giỏ, giá danh mục là \(Money.format(prompt.product.priceVnd)). Áp dụng giá mới?")
            }
        }
    }

    private var cartDestination: some View {
        CartView(discountVnd: $discountVnd,
                 onCheckout: { path = [.cart, .checkout] },
                 onContinueScanning: { path.removeAll() })
            .background(
                NavigationLink(destination: checkoutDestination, isActive: checkoutActive) {
                    EmptyView()
                }
                .hidden()
            )
    }

    private var checkoutDestination: some View {
        CheckoutView(discountVnd: $discountVnd) { completed in
            receipt = completed
            path = [.cart, .checkout, .bill(orderId: completed.order.id)]
        }
        .background(
            NavigationLink(destination: billDestination, isActive: billActive) {
                EmptyView()
            }
            .hidden()
        )
    }

    @ViewBuilder
    private var billDestination: some View {
        if let orderId = billOrderId,
           let resolved = receipt?.order.id == orderId ? receipt : (try? store.receipt(for: orderId)) {
            BillView(receipt: resolved, onNewOrder: {
                discountVnd = 0
                path.removeAll()
            }, onGoHome: {
                discountVnd = 0
                onGoHome()
            })
        } else {
            EmptyStateView(systemImage: AppSymbol.receipt, title: "Chưa có phiếu",
                           message: "Hoàn tất thanh toán để xem phiếu bán hàng.")
        }
    }
}

/// S08 Quét mã: camera + nhập mã thủ công + thanh giỏ tạm tính.
/// iPad: khi phần nội dung >= 720pt, giỏ hiện cạnh vùng quét.
struct ScanView: View {
    /// Icon "chưa có quyền camera" phóng theo cỡ chữ trợ năng, giữ 40pt ở cỡ mặc định.
    @ScaledMetric(relativeTo: .largeTitle) private var deniedIconSize: CGFloat = 40
    @EnvironmentObject private var store: AppStore
    var onOpenCart: () -> Void
    @State private var manualCode = ""
    @State private var cameraDenied = false
    @State private var searchText = ""
    @State private var feedback: String?
    @State private var showQuickAdd = false
    @FocusState private var manualFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 720
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    scannerArea
                    manualEntry
                    searchResults
                    Spacer(minLength: 0)
                    if !wide {
                        CartTotalBar(itemCount: store.cartItemCount, subtotalVnd: store.cartSubtotalVnd,
                                     buttonTitle: "Xem giỏ", action: onOpenCart)
                    }
                }
                if wide {
                    Divider()
                    cartSidePanel
                        .frame(width: 340)
                }
            }
        }
        .background(AppTheme.palette.appBackground)
        .dismissKeyboardOnTap()
        .navigationTitle("Quét mã")
        .sheet(isPresented: $showQuickAdd) {
            QuickAddProductView(code: store.unknownCode ?? "") {
                showQuickAdd = false
                feedback = "Đã thêm sản phẩm vào giỏ."
            }
        }
    }

    private var scannerArea: some View {
        ZStack {
            if cameraDenied {
                VStack(spacing: AppTheme.space12) {
                    Image(systemName: "camera.slash.fill")
                        .resizable().scaledToFit()
                        .frame(width: deniedIconSize, height: deniedIconSize)
                        .foregroundStyle(AppTheme.palette.accentOrange)
                    Text("Chưa có quyền camera")
                        .font(.headline).foregroundStyle(.white)
                    Text("Bạn vẫn bán được bằng cách nhập mã thủ công hoặc tìm sản phẩm bên dưới.")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                    Button("Mở Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.palette.accentOrange)
                    .frame(minHeight: AppTheme.minTouch)
                }
                .padding(AppTheme.space24)
                .frame(maxWidth: .infinity)
                .background(AppTheme.palette.scanBackground)
            } else {
                BarcodeScannerView(
                    onCode: { code in handle(code) },
                    onPermissionDenied: { cameraDenied = true }
                )
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusCard))
                .padding(AppTheme.space12)
            }
        }
    }

    private var manualEntry: some View {
        VStack(spacing: AppTheme.space8) {
            HStack(spacing: AppTheme.space8) {
                TextField("Nhập mã vạch thủ công", text: $manualCode)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .padding(AppTheme.space12)
                    .frame(minHeight: AppTheme.minTouch)
                    .background(AppTheme.palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                    .focused($manualFocused)
                    .accessibilityLabel("Nhập mã vạch thủ công")
                Button("Thêm") {
                    handle(manualCode)
                    manualCode = ""
                }
                .font(.headline)
                .padding(.horizontal, AppTheme.space16)
                .frame(minHeight: AppTheme.minTouch)
                .foregroundStyle(AppTheme.palette.onPrimaryButton)
                .background(AppTheme.palette.primaryButton)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                .accessibilityLabel("Thêm mã vào giỏ")
            }
            TextField("Tìm sản phẩm theo tên", text: $searchText)
                .padding(AppTheme.space12)
                .frame(minHeight: AppTheme.minTouch)
                .background(AppTheme.palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                .accessibilityLabel("Tìm sản phẩm theo tên")
                .onChange(of: searchText) { newValue in
                    store.reloadProducts(search: newValue)
                }
            // Vùng phản hồi giữ chiều cao cố định để danh sách giỏ không nhảy vị trí
            // ngay sau khi quét — chạm vào nút +/- lúc hàng đang dịch chuyển dễ bị trượt.
            Text(feedback ?? " ")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.palette.success)
                .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                .opacity(feedback == nil ? 0 : 1)
                .accessibilityHidden(feedback == nil)
        }
        .padding(.horizontal, AppTheme.space12)
    }

    /// Mặc định chỉ hiện hàng đã quét vào giỏ. Chỉ khi đang gõ tìm kiếm mới hiện
    /// sản phẩm khớp để chạm thêm (không đổ toàn bộ danh mục ra màn quét).
    private var searchResults: some View {
        List {
            if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("Đã quét vào giỏ") {
                    if store.cartLines.isEmpty {
                        Text("Chưa quét sản phẩm nào. Quét mã để thêm hàng vào giỏ.")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.palette.textSecondary)
                    } else {
                        ForEach(store.cartLines) { line in
                            CartLineRow(line: line) { delta in
                                store.adjustQuantity(lineId: line.id, delta: delta)
                            }
                        }
                    }
                }
            } else {
                Section("Kết quả tìm kiếm") {
                    if store.products.isEmpty {
                        Text("Không tìm thấy sản phẩm khớp.")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.palette.textSecondary)
                    }
                    ForEach(store.products) { item in
                        ProductRow(item: item, quantityInCart: store.quantityInCart(productId: item.product.id)) {
                            store.addProductToCart(item)
                            feedback = "Đã thêm \(item.product.name)."
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .frame(minHeight: 160)
        .compatScrollDismissesKeyboard()
    }

    private var cartSidePanel: some View {
        VStack(spacing: AppTheme.space12) {
            Text("Giỏ hàng").font(.headline).foregroundStyle(AppTheme.palette.textPrimary)
            if store.cartLines.isEmpty {
                Text("Giỏ trống. Quét mã để thêm hàng.")
                    .font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
            } else {
                ForEach(store.cartLines) { line in
                    CartLineRow(line: line) { delta in
                        store.adjustQuantity(lineId: line.id, delta: delta)
                    }
                }
            }
            Spacer()
            CartTotalBar(itemCount: store.cartItemCount, subtotalVnd: store.cartSubtotalVnd,
                         buttonTitle: "Xem giỏ", action: onOpenCart)
        }
        .padding(AppTheme.space12)
        .background(AppTheme.palette.surface)
    }

    private func handle(_ code: String) {
        switch store.handleScannedCode(code) {
        case .added:
            feedback = "Đã thêm vào giỏ."
        case .needsPriceDecision:
            feedback = nil
        case .unknownCode(let unknown):
            if store.isStaff {
                feedback = "Mã \(unknown) chưa có trong danh mục. Hãy nhờ chủ quầy thêm hàng."
            } else {
                showQuickAdd = true
            }
        }
    }
}

/// Mã lạ: chủ thêm tên/giá ngay (domain-v1 mục 4).
struct QuickAddProductView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var code: String
    var onAdded: () -> Void
    @State private var name = ""
    @State private var productDescription = ""
    @State private var priceVnd: Int64 = 0
    @State private var errorText: String?
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case name, description }

    var body: some View {
        CompatNavigationView {
            Form {
                Section {
                    Text("Mã \(code) chưa có trong danh mục. Thêm nhanh để bán ngay.")
                        .font(.subheadline)
                    TextField("Tên sản phẩm", text: $name)
                        .frame(minHeight: AppTheme.minTouch)
                        .focused($focusedField, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .description }
                        .accessibilityLabel("Tên sản phẩm")
                    CompatMultilineTextField(placeholder: "Mô tả (không bắt buộc)", text: $productDescription, lineRange: 1...3)
                        .frame(minHeight: AppTheme.minTouch)
                        .focused($focusedField, equals: .description)
                        .accessibilityLabel("Mô tả sản phẩm")
                    MoneyField(title: "Giá bán", vnd: $priceVnd)
                    if let errorText {
                        Text(errorText).font(.caption).foregroundStyle(AppTheme.palette.error)
                    }
                }
                Section {
                    PrimaryButton(title: "Thêm và đưa vào giỏ", systemImage: "cart.badge.plus") {
                        do {
                            try store.quickAddUnknownProduct(name: name, priceVnd: priceVnd,
                                                             productDescription: productDescription)
                            focusedField = nil
                            dismissKeyboard()
                            onAdded()
                            dismiss()
                        } catch let error as DomainError {
                            errorText = error.userMessage
                        } catch {
                            errorText = "Không thêm được sản phẩm. Hãy thử lại."
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .dismissKeyboardOnTap()
            .compatScrollDismissesKeyboard()
            .navigationTitle("Thêm sản phẩm mới")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { focusedField = nil; dismissKeyboard(); dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Xong") { focusedField = nil; dismissKeyboard() }
                }
            }
            .onAppear { focusedField = .name }
        }
    }
}

/// S09 Giỏ hàng: chỉnh số lượng, giảm giá, tiếp tục quét.
struct CartView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var discountVnd: Int64
    var onCheckout: () -> Void
    var onContinueScanning: () -> Void
    @State private var discountError: String?

    private var totalVnd: Int64 {
        max(0, store.cartSubtotalVnd - discountVnd)
    }

    var body: some View {
        VStack(spacing: 0) {
            if store.cartLines.isEmpty {
                EmptyStateView(systemImage: "cart",
                               title: "Giỏ hàng trống",
                               message: "Quét mã hoặc tìm sản phẩm để thêm hàng vào giỏ.",
                               buttonTitle: "Tiếp tục quét", action: onContinueScanning)
                Spacer()
            } else {
                List {
                    ForEach(store.cartLines) { line in
                        CartLineRow(line: line) { delta in
                            store.adjustQuantity(lineId: line.id, delta: delta)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.setQuantity(lineId: line.id, quantity: 0)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                    }
                    Section("Giảm giá") {
                        MoneyField(title: "Giảm giá (VND)", vnd: $discountVnd, errorText: discountError)
                            .onChange(of: discountVnd) { newValue in
                                discountError = newValue > store.cartSubtotalVnd
                                    ? DomainError.discountExceedsSubtotal.userMessage : nil
                            }
                    }
                    Section {
                        HStack {
                            Text("Tạm tính").foregroundStyle(AppTheme.palette.textSecondary)
                            Spacer()
                            MoneyText(vnd: store.cartSubtotalVnd)
                        }
                        if discountVnd > 0 {
                            HStack {
                                Text("Giảm giá").foregroundStyle(AppTheme.palette.textSecondary)
                                Spacer()
                                Text("-\(Money.format(discountVnd))").font(.money())
                            }
                        }
                        HStack {
                            Text("Tổng cộng").font(.headline)
                            Spacer()
                            MoneyText(vnd: totalVnd, font: .moneyTotal())
                        }
                    }
                }
                .listStyle(.insetGrouped)

                VStack(spacing: AppTheme.space8) {
                    PrimaryButton(title: "Thanh toán \(Money.format(totalVnd))", systemImage: "creditcard.fill",
                                  isEnabled: discountError == nil, action: onCheckout)
                    SecondaryButton(title: "Tiếp tục quét", systemImage: "barcode.viewfinder", action: onContinueScanning)
                }
                .padding(AppTheme.space12)
            }
        }
        .background(AppTheme.palette.appBackground)
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle("Giỏ hàng")
    }
}

/// S10 Thanh toán: tiền mặt/chuyển khoản, tiền khách đưa, tiền trả lại.
/// Ghi rõ app không xác minh giao dịch ngân hàng — người bán xác nhận đã nhận đủ.
struct CheckoutView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var discountVnd: Int64
    var onCompleted: (Receipt) -> Void
    @State private var method: PaymentMethod = .cash
    @State private var cashReceivedVnd: Int64 = 0
    @State private var sellerConfirmed = false
    @State private var customerName = ""
    @State private var customerPhone = ""
    @State private var customerNote = ""
    @State private var reservedOrderCode: String?
    @State private var isPrintingSlip = false
    @State private var slipMessage: String?
    @State private var errorText: String?
    @State private var isSaving = false

    private var totalVnd: Int64 {
        max(0, store.cartSubtotalVnd - discountVnd)
    }
    private var changeVnd: Int64 {
        cashReceivedVnd - totalVnd
    }
    private var canSave: Bool {
        switch method {
        case .cash: return cashReceivedVnd >= totalVnd && !store.cartLines.isEmpty
        // Chuyển khoản/VietQR: chính nút "Đã nhận tiền" là xác nhận của người bán (một chạm).
        case .transfer: return !store.cartLines.isEmpty
        case .vietqr: return !store.cartLines.isEmpty && store.paymentAccount?.enabled == true
        }
    }

    private var vietQrPayload: String? {
        guard method == .vietqr, let config = store.paymentAccount, config.enabled,
              let reservedOrderCode else { return nil }
        return try? VietQR.payload(config: config, amountVnd: totalVnd, content: reservedOrderCode)
    }

    var body: some View {
        Form {
            Section("Tổng thanh toán") {
                HStack {
                    Text("Tạm tính").foregroundStyle(AppTheme.palette.textSecondary)
                    Spacer()
                    MoneyText(vnd: store.cartSubtotalVnd)
                }
                if discountVnd > 0 {
                    HStack {
                        Text("Giảm giá").foregroundStyle(AppTheme.palette.textSecondary)
                        Spacer()
                        Text("-\(Money.format(discountVnd))").font(.money())
                    }
                }
                HStack {
                    Text("Tổng cộng").font(.headline)
                    Spacer()
                    MoneyText(vnd: totalVnd, font: .moneyTotal())
                }
            }

            Section("Khách hàng (không bắt buộc)") {
                TextField("Tên khách hàng", text: $customerName)
                    .textInputAutocapitalization(.words)
                TextField("Số điện thoại", text: $customerPhone)
                    .keyboardType(.phonePad)
                CompatMultilineTextField(placeholder: "Ghi chú đơn hàng", text: $customerNote, lineRange: 2...3)
            }

            Section("Phương thức") {
                Picker("Phương thức thanh toán", selection: $method) {
                    Text("Tiền mặt").tag(PaymentMethod.cash)
                    Text("VietQR").tag(PaymentMethod.vietqr)
                    Text("Chuyển khoản").tag(PaymentMethod.transfer)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: AppTheme.minTouch)
            }

            if method == .cash {
                Section("Tiền mặt") {
                    MoneyField(title: "Tiền khách đưa", vnd: $cashReceivedVnd,
                               errorText: cashReceivedVnd > 0 && changeVnd < 0 ? DomainError.insufficientCash.userMessage : nil)
                    HStack(spacing: AppTheme.space8) {
                        ForEach(quickCashOptions, id: \.self) { amount in
                            Button {
                                cashReceivedVnd = amount
                            } label: {
                                Text(Money.format(amount))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(PressEffectButtonStyle())
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, AppTheme.space8)
                            .frame(minHeight: AppTheme.minTouch)
                            .background(AppTheme.palette.selectedBackground)
                            .foregroundStyle(AppTheme.palette.selectedText)
                            .clipShape(Capsule())
                        }
                    }
                    .listRowSeparator(.hidden)
                    HStack {
                        Text("Tiền trả lại").foregroundStyle(AppTheme.palette.textSecondary)
                        Spacer()
                        MoneyText(vnd: max(0, changeVnd), font: .money(.title3),
                                  color: changeVnd >= 0 ? AppTheme.palette.success : AppTheme.palette.error)
                    }
                }
            } else if method == .vietqr {
                Section {
                    if let config = store.paymentAccount, config.enabled {
                        HStack {
                            Text("Số tiền cần nhận").foregroundStyle(AppTheme.palette.textSecondary)
                            Spacer()
                            MoneyText(vnd: totalVnd, font: .money(.title3))
                        }
                        if let payload = vietQrPayload, let qr = LabelRenderer.qrImage(code: payload, size: 240) {
                            Image(uiImage: qr)
                                .resizable()
                                .interpolation(.none)
                                .scaledToFit()
                                .frame(maxWidth: 260, maxHeight: 260)
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel("Mã VietQR thanh toán")
                        }
                        CompatLabeledContent("Ngân hàng", value: config.bankName)
                        CompatLabeledContent("Chủ tài khoản", value: config.accountName)
                        CompatLabeledContent("Tài khoản", value: config.maskedAccountNumber)
                        CompatLabeledContent("Nội dung", value: reservedOrderCode ?? "Đang tạo mã đơn…")
                        SecondaryButton(title: isPrintingSlip ? "Đang in mã QR…" : "In mã QR cho khách", systemImage: "printer.fill") {
                            printPaymentSlip()
                        }
                        .disabled(isPrintingSlip)
                        if let slipMessage {
                            Text(slipMessage).font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        Text("Khách quét mã bằng app ngân hàng. Mã đã gồm đúng số tiền và mã đơn để đối soát. Khi tiền về, bấm \"Đã nhận tiền\".")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.palette.textSecondary)
                    } else {
                        Text("Chưa cấu hình tài khoản nhận VietQR. Chủ quầy vào Cài đặt → Thanh toán VietQR để thêm ngân hàng và số tài khoản, hoặc chọn Chuyển khoản thủ công.")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.palette.textSecondary)
                    }
                } header: {
                    Text("VietQR")
                } footer: {
                    Text("VietQR được tạo offline trên máy. App không xác minh giao dịch ngân hàng; chỉ bấm \"Đã nhận tiền\" khi đã kiểm tra và nhận đủ tiền.")
                }
            } else {
                Section {
                    HStack {
                        Text("Số tiền cần nhận").foregroundStyle(AppTheme.palette.textSecondary)
                        Spacer()
                        MoneyText(vnd: totalVnd, font: .money(.title3))
                    }
                    if let reservedOrderCode {
                        CompatLabeledContent("Nội dung chuyển khoản", value: reservedOrderCode)
                    }
                    Text("Kiểm tra tài khoản ngân hàng của bạn. Khi đã nhận đủ tiền, bấm nút \"Đã nhận tiền\" bên dưới để lưu đơn và xem phiếu ngay.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.palette.textSecondary)
                } header: {
                    Text("Chuyển khoản")
                } footer: {
                    Text("App không xác minh giao dịch ngân hàng. Chỉ bấm \"Đã nhận tiền\" khi bạn đã kiểm tra và nhận đủ tiền.")
                }
            }

            if let errorText {
                Section {
                    ErrorBanner(message: errorText)
                }
            }

            Section {
                PrimaryButton(title: method.isBankTransfer ? "Đã nhận tiền — lưu đơn và xem phiếu" : "Lưu đơn và xem phiếu",
                              systemImage: "checkmark.circle.fill",
                              isLoading: isSaving, isEnabled: canSave) {
                    save()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .compatScrollDismissesKeyboard()
        .navigationTitle("Thanh toán")
        .onAppear { reserveCodeIfNeeded() }
        .onChange(of: method) { _ in reserveCodeIfNeeded() }
        .onChange(of: store.cartLines.count) { _ in reservedOrderCode = nil; reserveCodeIfNeeded() }
    }

    private func reserveCodeIfNeeded() {
        guard method.isBankTransfer, !store.cartLines.isEmpty else { return }
        do {
            reservedOrderCode = try store.reserveOrderCode().orderCode
        } catch let error as DomainError {
            errorText = error.userMessage
        } catch {
            errorText = "Không tạo được mã đơn cho mã QR. Hãy thử lại."
        }
    }

    private func printPaymentSlip() {
        isPrintingSlip = true
        slipMessage = nil
        Task {
            do {
                let job = try await store.printPaymentSlip(discountVnd: discountVnd, customerName: customerName,
                                                           customerPhone: customerPhone, customerNote: customerNote)
                if let job {
                    slipMessage = job.status == .sent ? "Đã gửi mã QR tới máy in." : "Chưa rõ kết quả in mã QR, hãy kiểm tra giấy in."
                } else {
                    slipMessage = "Chưa chọn máy in mặc định. Vào Cài đặt → Máy in để cấu hình."
                }
            } catch let error as DomainError {
                slipMessage = error.userMessage
            } catch {
                slipMessage = "Không in được mã QR. Khách vẫn quét mã trên màn hình được."
            }
            isPrintingSlip = false
        }
    }

    private var quickCashOptions: [Int64] {
        let total = totalVnd
        var options: [Int64] = [total]
        for step: Int64 in [5000, 10000, 20000, 50000, 100000, 200000, 500000] where step > total {
            options.append(step)
            if options.count >= 3 { break }
        }
        return options
    }

    private func save() {
        isSaving = true
        errorText = nil
        do {
            // Bấm nút ở phương thức chuyển khoản/VietQR chính là xác nhận đã nhận đủ tiền.
            let receipt = try store.checkout(discountVnd: discountVnd, method: method,
                                             cashReceivedVnd: method == .cash ? cashReceivedVnd : nil,
                                             sellerConfirmed: method.isBankTransfer ? true : sellerConfirmed,
                                             customerName: customerName, customerPhone: customerPhone,
                                             customerNote: customerNote)
            isSaving = false
            onCompleted(receipt)
        } catch let error as DomainError {
            isSaving = false
            errorText = error.userMessage
        } catch {
            isSaving = false
            errorText = "Không lưu được đơn. Giỏ hàng vẫn được giữ, hãy thử lại."
        }
    }
}

/// S11 Bill/Phiếu bán hàng. Không phải hóa đơn điện tử thuế.
/// Trạng thái in: S11-S đã gửi dữ liệu in, S11-P chưa rõ kết quả in.
struct BillView: View {
    @EnvironmentObject private var store: AppStore
    var receipt: Receipt
    var onNewOrder: (() -> Void)? = nil
    /// Về tab Trang chủ, đóng hẳn luồng bán (chỉ có trong luồng bán).
    var onGoHome: (() -> Void)? = nil
    @State private var printJob: PrintJob?
    @State private var isPrinting = false
    @State private var isPreparingShare = false
    // Luồng "chưa kết nối máy in" (19/12): in bill (tự động hoặc bấm tay) mà chưa
    // kết nối máy in bill nào thì hiện popup tìm máy in; kết nối xong tự in tiếp,
    // bỏ qua thì báo chưa kết nối được máy in bill nào và phiếu chưa được in.
    @State private var pendingPrintAfterSetup = false
    @State private var printerSetupReason = "Chưa kết nối máy in bill nào."
    @State private var showNoPrinterAlert = false
    @State private var autoPrintAttempted = false
    // Một sheet duy nhất theo enum (nhiều .sheet trên cùng view khiến sheet sau không mở được).
    @State private var activeSheet: ReceiptSheet?

    private enum ReceiptSheet: Identifiable {
        case share(ShareableFile)
        case printerSetup
        var id: String {
            switch self {
            case .share(let file): return "share-\(file.id)"
            case .printerSetup: return "printerSetup"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppTheme.space16) {
                receiptCard
                printStatus
                VStack(spacing: AppTheme.space8) {
                    PrimaryButton(title: "In bill", systemImage: "printer.fill", isLoading: isPrinting) {
                        printBill()
                    }
                    HStack(spacing: AppTheme.space8) {
                        CompatShareButton(items: [receipt.plainText()]) {
                            Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: AppTheme.minTouch)
                                .foregroundStyle(AppTheme.palette.selectedText)
                                .background(AppTheme.palette.selectedBackground)
                                .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                        }
                        SecondaryButton(title: isPreparingShare ? "Đang tạo PDF…" : "Chia sẻ PDF", systemImage: "doc.richtext") {
                            sharePDF()
                        }
                        .disabled(isPreparingShare)
                    }
                    if let onNewOrder {
                        PrimaryButton(title: "Đơn mới", systemImage: "plus.circle.fill", action: onNewOrder)
                    }
                    if let onGoHome {
                        SecondaryButton(title: "Về trang chủ", systemImage: "house.fill", action: onGoHome)
                    }
                }
            }
            .padding(AppTheme.space16)
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle("Phiếu bán hàng")
        .navigationBarBackButtonHidden(onNewOrder != nil)
        .sheet(item: $activeSheet, onDismiss: handleSheetDismissed) { sheet in
            switch sheet {
            case .share(let file):
                ShareSheetView(url: file.url, subject: "Phiếu bán hàng \(receipt.order.displayOrderCode)")
            case .printerSetup:
                CompatNavigationView {
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: AppTheme.space4) {
                            Label(printerSetupReason, systemImage: AppSymbol.printerWarning)
                                .font(.headline)
                                .foregroundStyle(AppTheme.palette.textPrimary)
                            Text("Tìm và kết nối máy in bill để in phiếu này. Kết nối xong phiếu sẽ tự in; bỏ qua thì phiếu chưa được in.")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(AppTheme.space16)
                        PrintersView()
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Bỏ qua") { activeSheet = nil }
                        }
                    }
                }
            }
        }
        .alert("Chưa kết nối được máy in bill nào", isPresented: $showNoPrinterAlert) {
            Button("Tìm máy in") {
                printerSetupReason = "Chưa kết nối máy in bill nào."
                pendingPrintAfterSetup = true
                // Chờ alert đóng xong mới mở sheet để SwiftUI không nuốt lần trình bày.
                Task {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    activeSheet = .printerSetup
                }
            }
            Button("Đóng", role: .cancel) {}
        } message: {
            Text("Phiếu chưa được in. Đơn đã lưu thành công — kết nối máy in rồi bấm In bill để in lại.")
        }
        .onAppear {
            printJob = try? store.repo.latestPrintJob(orderId: receipt.order.id)
            // Pro: tự động in ngay sau khi thanh toán xong trong luồng bán (có nút Đơn mới/Về trang chủ).
            // Mở đơn cũ từ lịch sử không tự in — tránh nút In bill tự quay và báo chưa rõ kết quả.
            // Chưa kết nối máy in bill nào thì hiện popup tìm máy in thay vì lặng lẽ bỏ qua.
            if onNewOrder != nil, store.isPro, printJob == nil, receipt.order.status == .paid,
               !autoPrintAttempted {
                autoPrintAttempted = true
                runPrint(afterSetup: false)
            }
        }
    }

    /// Dòng thông tin phiếu: nhãn trái, giá trị phải, chữ số tabular để các dòng thẳng cột.
    private func infoRow(_ label: String, _ value: String, valueWeight: Font.Weight = .medium) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.space12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(AppTheme.palette.textSecondary)
            Spacer(minLength: AppTheme.space12)
            Text(value)
                .font(.subheadline.weight(valueWeight).monospacedDigit())
                .foregroundStyle(AppTheme.palette.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    /// Dấu trạng thái thay cho VietQR trên bill của đơn đã chốt, như chữ chìm trên phiếu giấy.
    private var paymentStamp: some View {
        let cancelled = receipt.order.status == .cancelled
        let color = cancelled ? AppTheme.palette.error : AppTheme.palette.success
        return HStack(spacing: AppTheme.space8) {
            Image(systemName: cancelled ? "xmark.circle.fill" : "checkmark.circle.fill")
            Text(cancelled ? "ĐÃ HỦY" : "ĐÃ THANH TOÁN")
                .font(.title3.weight(.heavy))
                .kerning(2)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppTheme.space8)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.radiusButton)
                .stroke(color.opacity(0.55), lineWidth: 1.5)
        )
        .padding(.top, AppTheme.space4)
        .accessibilityLabel(cancelled ? "Đơn đã hủy" : "Đơn đã thanh toán")
    }

    private func moneyRow(_ label: String, _ vnd: Int64, emphasized: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.space12) {
            Text(label)
                .font(emphasized ? .headline : .subheadline)
                .foregroundStyle(emphasized ? AppTheme.palette.textPrimary : AppTheme.palette.textSecondary)
            Spacer(minLength: AppTheme.space12)
            MoneyText(vnd: vnd, font: emphasized ? .moneyTotal() : .money(.body))
        }
    }

    private var receiptCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.space12) {
            // Đầu phiếu: tên shop căn giữa như phiếu giấy.
            VStack(spacing: 3) {
                Text(receipt.shopName)
                    .font(.title3.bold())
                    .foregroundStyle(AppTheme.palette.textPrimary)
                    .multilineTextAlignment(.center)
                if let address = receipt.shopAddress, !address.isEmpty {
                    Text(address).font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                if let phone = receipt.shopPhone, !phone.isEmpty {
                    Text("Điện thoại: \(phone)").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity)

            // Mã đơn trên dòng riêng, không vỡ dòng cạnh huy hiệu trạng thái.
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: AppTheme.space8) {
                    Text("MÃ ĐƠN")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppTheme.palette.textSecondary)
                    Spacer()
                    if receipt.order.status == .cancelled {
                        StatusBadge(text: "Đã hủy", systemImage: "xmark.circle.fill", color: AppTheme.palette.error)
                    } else {
                        StatusBadge(text: "Đã thanh toán", systemImage: "checkmark.circle.fill", color: AppTheme.palette.success)
                    }
                }
                Text(receipt.order.displayOrderCode)
                    .font(.system(.headline, design: .monospaced))
                    .foregroundStyle(AppTheme.palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(spacing: AppTheme.space12) {
                    Label(TimeUtil.displayTime(ms: receipt.order.createdAtUtc, timezoneId: receipt.shopTimezone),
                          systemImage: "clock")
                    Label(receipt.counterName ?? "Quầy \(receipt.order.counterCode)", systemImage: "storefront")
                }
                .font(.caption)
                .foregroundStyle(AppTheme.palette.textSecondary)
            }
            .padding(AppTheme.space12)
            .background(AppTheme.palette.selectedBackground.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))

            VStack(spacing: 6) {
                infoRow("Khách hàng", receipt.order.customerName ?? "Khách lẻ")
                if let phone = receipt.order.customerPhone, !phone.isEmpty {
                    infoRow("SĐT khách", phone)
                }
                if let note = receipt.order.customerNote, !note.isEmpty {
                    infoRow("Ghi chú", note, valueWeight: .regular)
                }
            }

            Divider()

            VStack(spacing: AppTheme.space12) {
                ForEach(receipt.lines) { line in
                    HStack(alignment: .top, spacing: AppTheme.space12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(line.productNameSnapshot).font(.body.weight(.semibold))
                                .foregroundStyle(AppTheme.palette.textPrimary)
                            if let barcode = line.barcodeSnapshot, !barcode.isEmpty {
                                Text("Mã: \(barcode)").font(.system(.caption, design: .monospaced)).foregroundStyle(AppTheme.palette.textSecondary)
                            }
                            Text("\(Money.format(line.unitPriceVnd)) × \(line.quantity)")
                                .font(.caption.monospacedDigit()).foregroundStyle(AppTheme.palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        MoneyText(vnd: line.lineTotalVnd)
                            .frame(width: 110, alignment: .trailing)
                    }
                }
            }

            Divider()

            VStack(spacing: 6) {
                moneyRow("Tạm tính", receipt.order.subtotalVnd)
                if receipt.order.discountVnd > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: AppTheme.space12) {
                        Text("Giảm giá").font(.subheadline).foregroundStyle(AppTheme.palette.textSecondary)
                        Spacer(minLength: AppTheme.space12)
                        Text("-\(Money.format(receipt.order.discountVnd))").font(.money(.body))
                            .foregroundStyle(AppTheme.palette.success)
                    }
                }
                moneyRow("Tổng cộng", receipt.order.totalVnd, emphasized: true)
            }

            // Khối thanh toán tách riêng cho dễ đối soát.
            VStack(spacing: 6) {
                switch receipt.order.paymentMethod {
                case .cash:
                    infoRow("Thanh toán", "Tiền mặt")
                    if let cash = receipt.order.cashReceivedVnd {
                        moneyRow("Khách đưa", cash)
                    }
                    if let change = receipt.order.changeVnd {
                        moneyRow("Tiền thừa", change)
                    }
                case .transfer, .vietqr:
                    infoRow("Thanh toán", receipt.order.paymentMethod.displayName)
                    if let bank = receipt.order.paymentBankName, !bank.isEmpty {
                        infoRow("Ngân hàng nhận", bank)
                    }
                    if let accountName = receipt.order.paymentAccountName, !accountName.isEmpty {
                        infoRow("Chủ tài khoản", accountName)
                    }
                    if let last4 = receipt.order.paymentAccountLast4, !last4.isEmpty {
                        infoRow("Tài khoản nhận", "••••\(last4)")
                    }
                    infoRow("Nội dung CK", receipt.order.paymentReference ?? receipt.order.displayOrderCode)
                }
                // Đơn đã lưu là đơn đã chốt: không hiện VietQR để quét trả tiền nữa
                // (QR chỉ ở luồng phiếu thanh toán khi chưa thanh toán). Thay bằng dấu trạng thái.
                paymentStamp
            }
            .padding(AppTheme.space12)
            .background(AppTheme.palette.selectedBackground.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))

            if let cancellation = receipt.cancellation {
                HStack(alignment: .top, spacing: AppTheme.space8) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(AppTheme.palette.error)
                    Text("Đơn đã hủy: \(cancellation.reason)")
                        .font(.subheadline).foregroundStyle(AppTheme.palette.error)
                }
                .padding(AppTheme.space12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.palette.error.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
            }

            Text("Phiếu bán hàng — không phải hóa đơn điện tử thuế.")
                .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .cardStyle()
    }

    @ViewBuilder
    private var printStatus: some View {
        if printJob == nil, store.defaultPrinterProfile() == nil {
            VStack(spacing: AppTheme.space4) {
                StatusBadge(text: "Chưa kết nối máy in", systemImage: AppSymbol.printerWarning, color: AppTheme.palette.accentOrange)
                Text("Bấm In bill để tìm và kết nối máy in bill.")
                    .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
            }
        }
        if let printJob {
            switch printJob.status {
            case .sent:
                VStack(spacing: AppTheme.space4) {
                    StatusBadge(text: "Đã gửi dữ liệu in", systemImage: "printer.fill", color: AppTheme.palette.success)
                    if let name = store.printerName(profileId: printJob.printerProfileId) {
                        Text("Máy in: \(name)").font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                    }
                }
            case .unknown:
                VStack(spacing: AppTheme.space8) {
                    StatusBadge(text: "Chưa rõ kết quả in", systemImage: "questionmark.circle.fill", color: AppTheme.palette.accentOrange)
                    Text("Hãy kiểm tra giấy trên máy in. Nếu chưa in được, bấm In bill để in lại.")
                        .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                }
            case .failed:
                StatusBadge(text: "In chưa thành công", systemImage: "exclamationmark.triangle.fill", color: AppTheme.palette.error)
            case .queued, .sending:
                StatusBadge(text: "Đang in…", systemImage: "printer", color: AppTheme.palette.selectedText)
            }
        }
    }

    private func printBill() {
        runPrint(afterSetup: false)
    }

    /// Một lượt in bill (tự động sau thanh toán hoặc bấm In bill): chưa kết nối
    /// máy in bill nào — chưa có hồ sơ máy in, hoặc mọi máy đã lưu đều không kết
    /// nối được trước khi gửi dữ liệu — thì hiện popup tìm máy in và chờ kết nối;
    /// chưa rõ kết quả (có thể đã in một phần) thì không mở popup để tránh in trùng.
    private func runPrint(afterSetup: Bool) {
        isPrinting = true
        Task {
            let outcome = await store.attemptPrint(receipt)
            isPrinting = false
            switch outcome {
            case .printed(let job), .unknownResult(let job):
                printJob = job
                pendingPrintAfterSetup = false
            case .noPrinterConfigured:
                printerSetupReason = "Chưa kết nối máy in bill nào."
                pendingPrintAfterSetup = true
                activeSheet = .printerSetup
            case .allPrintersUnreachable(let job):
                printJob = job
                if afterSetup {
                    // Vừa kết nối trong popup mà vẫn không in được: báo rõ thay vì mở popup lặp lại.
                    pendingPrintAfterSetup = false
                    showNoPrinterAlert = true
                } else {
                    printerSetupReason = "Không kết nối được máy in bill đã lưu."
                    pendingPrintAfterSetup = true
                    activeSheet = .printerSetup
                }
            }
        }
    }

    /// Đóng popup tìm máy in: đã có máy in kết nối được thì in tiếp phiếu đang chờ;
    /// vẫn chưa có máy nào thì không in và báo chưa kết nối được máy in bill nào.
    private func handleSheetDismissed() {
        guard pendingPrintAfterSetup else { return }
        pendingPrintAfterSetup = false
        if store.defaultPrinterProfile() != nil {
            runPrint(afterSetup: true)
        } else {
            showNoPrinterAlert = true
        }
    }

    private func sharePDF() {
        // Render bitmap + PDF ngoài luồng chính để không khựng giao diện (hang 0,4–0,5s).
        let receipt = self.receipt
        isPreparingShare = true
        Task {
            let url = await Task.detached(priority: .userInitiated) { () -> URL? in
                let data = ReceiptPDFRenderer.pdfData(receipt: receipt)
                return ShareFileWriter.write(data, fileName: "phieu-\(receipt.order.displayOrderCode).pdf")
            }.value
            isPreparingShare = false
            if let url {
                activeSheet = .share(ShareableFile(url: url))
            }
        }
    }
}
