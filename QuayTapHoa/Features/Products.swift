import SwiftUI

/// S05 Danh mục sản phẩm. Tìm kiếm debounce ~200ms, hủy truy vấn cũ.
struct ProductListView: View {
    @Environment(AppStore.self) private var store
    var onStartSelling: () -> Void
    @State private var searchText = ""
    @State private var showHidden = false
    @State private var showAddProduct = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            List {
                if store.products.isEmpty {
                    EmptyStateView(systemImage: "shippingbox",
                                   title: searchText.isEmpty ? "Chưa có sản phẩm" : "Không tìm thấy sản phẩm",
                                   message: searchText.isEmpty
                                       ? "Thêm sản phẩm đầu tiên để bắt đầu bán hàng."
                                       : "Thử tìm bằng tên hoặc mã vạch khác.",
                                   buttonTitle: store.isStaff ? nil : "Thêm sản phẩm") {
                        showAddProduct = true
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(store.products) { item in
                        NavigationLink {
                            ProductEditView(existing: item)
                        } label: {
                            ProductRow(item: item, quantityInCart: store.quantityInCart(productId: item.product.id))
                        }
                        .swipeActions(edge: .trailing) {
                            if !store.isStaff {
                                Button {
                                    try? store.repo.setProductHidden(id: item.product.id, hidden: !item.product.isHidden)
                                    store.reloadProducts(search: searchText, includeHidden: showHidden)
                                } label: {
                                    Label(item.product.isHidden ? "Hiện lại" : "Ẩn",
                                          systemImage: item.product.isHidden ? "eye" : "eye.slash")
                                }
                            }
                            Button {
                                store.addProductToCart(item)
                            } label: {
                                Label("Thêm vào giỏ", systemImage: "cart.badge.plus")
                            }
                            .tint(AppTheme.palette.primaryButton)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: "Tìm tên hoặc mã vạch")
            .onChange(of: searchText) { _, newValue in
                searchTask?.cancel()
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard !Task.isCancelled else { return }
                    store.reloadProducts(search: newValue, includeHidden: showHidden)
                }
            }
            .onChange(of: showHidden) { _, newValue in
                store.reloadProducts(search: searchText, includeHidden: newValue)
            }

            if store.cartItemCount > 0 {
                CartTotalBar(itemCount: store.cartItemCount, subtotalVnd: store.cartSubtotalVnd,
                             buttonTitle: "Xem giỏ", action: onStartSelling)
            }
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle("Sản phẩm")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("Hiện sản phẩm đã ẩn", isOn: $showHidden)
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("Bộ lọc sản phẩm")
            }
            if !store.isStaff {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddProduct = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Thêm sản phẩm")
                }
            }
        }
        .sheet(isPresented: $showAddProduct) {
            NavigationStack { ProductEditView(existing: nil) }
        }
        .onAppear { store.reloadProducts(search: searchText, includeHidden: showHidden) }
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
}

/// S06 Thêm/sửa sản phẩm (Thông tin sản phẩm). Lỗi trùng mã hiển thị tại trường mã.
struct ProductEditView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var existing: ProductWithBarcode?
    @State private var name = ""
    @State private var productDescription = ""
    @State private var priceVnd: Int64 = 0
    @State private var barcode = ""
    @State private var isHidden = false
    @State private var nameError: String?
    @State private var priceError: String?
    @State private var barcodeError: String?
    @State private var showLabel = false

    var body: some View {
        Form {
            Section("Thông tin sản phẩm") {
                TextField("Tên sản phẩm", text: $name)
                    .frame(minHeight: AppTheme.minTouch)
                    .accessibilityLabel("Tên sản phẩm")
                if let nameError { fieldError(nameError) }
                TextField("Mô tả (không bắt buộc)", text: $productDescription, axis: .vertical)
                    .lineLimit(1...3)
                    .frame(minHeight: AppTheme.minTouch)
                    .accessibilityLabel("Mô tả sản phẩm")
                MoneyField(title: "Giá bán", vnd: $priceVnd, errorText: priceError)
                TextField("Mã vạch (giữ số 0 đầu, ví dụ 000001)", text: $barcode)
                    .keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled()
                    .frame(minHeight: AppTheme.minTouch)
                    .accessibilityLabel("Mã vạch")
                if let barcodeError { fieldError(barcodeError) }
            }
            if existing != nil {
                Section {
                    Toggle("Ẩn khỏi bán hàng", isOn: $isHidden).frame(minHeight: AppTheme.minTouch)
                } footer: {
                    Text("Sản phẩm đã ẩn vẫn giữ lịch sử đơn và mở lại được tại đây.")
                }
                Section {
                    Button {
                        showLabel = true
                    } label: {
                        Label("Tạo tem mã vạch", systemImage: "barcode")
                    }
                    .frame(minHeight: AppTheme.minTouch)
                }
            }
            Section {
                PrimaryButton(title: existing == nil ? "Thêm sản phẩm" : "Lưu thay đổi",
                              systemImage: "checkmark.circle.fill") {
                    save()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .dismissKeyboardOnTap()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(existing == nil ? "Thêm sản phẩm" : "Thông tin sản phẩm")
        .onAppear {
            if let existing {
                name = existing.product.name
                productDescription = existing.product.productDescription ?? ""
                priceVnd = existing.product.priceVnd
                barcode = existing.barcode ?? ""
                isHidden = existing.product.isHidden
            }
        }
        .sheet(isPresented: $showLabel) {
            if let existing {
                NavigationStack { LabelView(item: existing) }
            }
        }
    }

    private func fieldError(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(AppTheme.palette.error)
    }

    private func save() {
        nameError = nil; priceError = nil; barcodeError = nil
        do {
            try store.saveProduct(existingId: existing?.product.id, name: name, priceVnd: priceVnd,
                                  barcode: barcode.isEmpty ? nil : barcode, isHidden: isHidden,
                                  productDescription: productDescription)
            dismissKeyboard()
            dismiss()
        } catch let error as DomainError {
            switch error {
            case .duplicateBarcode:
                barcodeError = error.userMessage
            case .invalidPrice:
                priceError = error.userMessage
            case .invalidName:
                nameError = error.userMessage
            default:
                barcodeError = error.userMessage
            }
        } catch {
            barcodeError = "Không lưu được sản phẩm. Hãy thử lại."
        }
    }
}

/// S07 Tạo/xem tem: Code128 hoặc QR, xuất PNG/PDF.
struct LabelView: View {
    @Environment(AppStore.self) private var store
    var item: ProductWithBarcode
    @State private var useQR = false
    @State private var copies = 1
    @State private var shareFile: ShareableFile?

    private var content: LabelRenderer.LabelContent {
        LabelRenderer.LabelContent(productName: item.product.name, priceVnd: item.product.priceVnd,
                                   code: item.barcode ?? item.product.id,
                                   shopName: store.currentShop?.name ?? "Quầy Tạp Hóa")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppTheme.space16) {
                Image(uiImage: LabelRenderer.labelImage(content: content, useQR: useQR))
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 400)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.palette.border))
                    .accessibilityLabel("Tem \(item.product.name), giá \(Money.format(item.product.priceVnd)), mã \(content.code)")

                Picker("Loại mã", selection: $useQR) {
                    Text("Code 128").tag(false)
                    Text("QR").tag(true)
                }
                .pickerStyle(.segmented)

                Stepper("Số tem trong PDF: \(copies)", value: $copies, in: 1...60)
                    .frame(minHeight: AppTheme.minTouch)

                PrimaryButton(title: "Xuất PDF tem", systemImage: "doc.richtext") {
                    let data = LabelRenderer.pdfData(content: content, useQR: useQR, copies: copies)
                    if let url = ShareFileWriter.write(data, fileName: "tem-\(content.code).pdf") {
                        shareFile = ShareableFile(url: url)
                    }
                }
                SecondaryButton(title: "Xuất PNG tem", systemImage: "photo") {
                    if let data = LabelRenderer.pngData(content: content, useQR: useQR),
                       let url = ShareFileWriter.write(data, fileName: "tem-\(content.code).png") {
                        shareFile = ShareableFile(url: url)
                    }
                }
            }
            .padding(AppTheme.space16)
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle("Tạo tem")
        .sheet(item: $shareFile) { file in
            ShareSheetView(url: file.url)
        }
    }
}

/// Chia sẻ file qua UIActivityViewController (giao diện hệ thống).
struct ShareSheetView: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
