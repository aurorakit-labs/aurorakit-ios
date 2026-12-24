import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// S05 Danh mục sản phẩm. Tìm kiếm debounce ~200ms, hủy truy vấn cũ.
struct ProductListView: View {
    @EnvironmentObject private var store: AppStore
    var onStartSelling: () -> Void
    @State private var searchText = ""
    @State private var showHidden = false
    @State private var searchTask: Task<Void, Never>?
    @State private var scannerDenied = false
    // Một sheet duy nhất theo enum: nhiều modifier .sheet trên cùng một view
    // khiến sheet sau không trình bày được (xem PaymentAccountView).
    @State private var activeSheet: ProductListSheet?

    enum ProductListSheet: Identifiable {
        case add
        case bulkImport
        case catalogScanner
        case scanTarget(CatalogScanTarget)

        var id: String {
            switch self {
            case .add: return "add"
            case .bulkImport: return "bulkImport"
            case .catalogScanner: return "catalogScanner"
            case .scanTarget(let target): return "scanTarget-\(target.id)"
            }
        }
    }

    /// Kết quả quét mã ở màn Sản phẩm: đã có trong kho → mở sửa; chưa có → mở thêm mới với mã điền sẵn.
    enum CatalogScanTarget: Identifiable {
        case edit(ProductWithBarcode)
        case add(barcode: String)

        var id: String {
            switch self {
            case .edit(let item): return "edit-\(item.product.id)"
            case .add(let barcode): return "add-\(barcode)"
            }
        }
    }

    /// Tiêu đề lớn kèm nút chức năng ngang hàng: Quét mã để bán ngay, Thêm sản phẩm nổi bật.
    private var headerBar: some View {
        HStack(alignment: .center, spacing: AppTheme.space12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Sản phẩm")
                    .font(.largeTitle.bold())
                    .foregroundStyle(AppTheme.palette.textPrimary)
                Text("\(store.products.count) sản phẩm\(store.cartItemCount > 0 ? " · \(store.cartItemCount) món trong giỏ" : "")")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.palette.textSecondary)
            }
            Spacer()
            Button {
                // Chủ quầy: quét để thêm/sửa sản phẩm trong kho. Nhân viên: quét để bán.
                if store.isStaff {
                    onStartSelling()
                } else {
                    scannerDenied = false
                    activeSheet = .catalogScanner
                }
            } label: {
                Image(systemName: "barcode.viewfinder")
                    .font(.title3)
                    .frame(width: AppTheme.minTouch, height: AppTheme.minTouch)
                    .foregroundStyle(AppTheme.palette.selectedText)
                    .background(AppTheme.palette.selectedBackground)
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
            }
            .accessibilityLabel(store.isStaff ? "Quét mã để bán hàng" : "Quét mã vạch để thêm hoặc sửa sản phẩm")
            if !store.isStaff {
                Button {
                    activeSheet = .bulkImport
                } label: {
                    Image(systemName: "square.and.arrow.down.on.square")
                        .font(.title3)
                        .frame(width: AppTheme.minTouch, height: AppTheme.minTouch)
                        .foregroundStyle(AppTheme.palette.selectedText)
                        .background(AppTheme.palette.selectedBackground)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                }
                .accessibilityLabel("Nhập sản phẩm theo lô bằng file mẫu")
                Button {
                    activeSheet = .add
                } label: {
                    Label("Thêm", systemImage: "plus")
                        .font(.headline)
                        .padding(.horizontal, AppTheme.space12)
                        .frame(minHeight: AppTheme.minTouch)
                        .foregroundStyle(AppTheme.palette.onPrimaryButton)
                        .background(AppTheme.palette.primaryButton)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                }
                .accessibilityLabel("Thêm sản phẩm")
            }
        }
        .padding(.horizontal, AppTheme.space16)
        .padding(.top, AppTheme.space8)
        .padding(.bottom, AppTheme.space4)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            List {
                if store.products.isEmpty {
                    // Chỉ một nút Thêm ở thanh tiêu đề phía trên; trạng thái trống không lặp lại nút.
                    EmptyStateView(systemImage: "shippingbox",
                                   title: searchText.isEmpty ? "Chưa có sản phẩm" : "Không tìm thấy sản phẩm",
                                   message: searchText.isEmpty
                                       ? "Bấm Thêm ở phía trên để tạo sản phẩm đầu tiên, hoặc quét mã vạch để thêm nhanh vào kho."
                                       : "Thử tìm bằng tên hoặc mã vạch khác.")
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
            .onChange(of: searchText) { newValue in
                searchTask?.cancel()
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard !Task.isCancelled else { return }
                    store.reloadProducts(search: newValue, includeHidden: showHidden)
                }
            }
            .onChange(of: showHidden) { newValue in
                store.reloadProducts(search: searchText, includeHidden: newValue)
            }

            if store.cartItemCount > 0 {
                CartTotalBar(itemCount: store.cartItemCount, subtotalVnd: store.cartSubtotalVnd,
                             buttonTitle: "Xem giỏ", action: onStartSelling)
            }
        }
        .background(AppTheme.palette.appBackground)
        // Tiêu đề lớn nằm trong headerBar để nút chức năng ngang hàng với chữ "Sản phẩm".
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("Hiện sản phẩm đã ẩn", isOn: $showHidden)
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("Bộ lọc sản phẩm")
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .add:
                CompatNavigationView { ProductEditView(existing: nil) }
            case .bulkImport:
                CompatNavigationView { BulkImportView() }
            case .scanTarget(let target):
                CompatNavigationView {
                    switch target {
                    case .edit(let item):
                        ProductEditView(existing: item)
                    case .add(let barcode):
                        ProductEditView(existing: nil, initialBarcode: barcode)
                    }
                }
            case .catalogScanner:
            CompatNavigationView {
                ZStack {
                    BarcodeScannerView(
                        onCode: { code in
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            activeSheet = nil
                            handleCatalogScan(code)
                        },
                        onPermissionDenied: {
                            scannerDenied = true
                            activeSheet = nil
                        }
                    )
                    VStack {
                        Spacer()
                        Text("Quét mã vạch để thêm sản phẩm vào kho, hoặc mở sản phẩm đã có để sửa")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(AppTheme.space12)
                            .background(.black.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                            .padding(AppTheme.space16)
                    }
                }
                .navigationTitle("Quét mã vào kho")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { activeSheet = nil }
                    }
                }
            }
            }
        }
        // Một .alert duy nhất theo enum: hai .alert trên cùng view khiến hộp thoại
        // thứ hai có thể không hiện (cùng lớp lỗi với .sheet ở PaymentAccountView).
        .alert(productListAlertTitle, isPresented: Binding(
            get: { productListAlertBinding.wrappedValue != nil },
            set: { if !$0 { productListAlertBinding.wrappedValue = nil } }
        ), presenting: productListAlertBinding.wrappedValue) { alert in
            switch alert {
            case .scannerDenied:
                Button("Đã hiểu", role: .cancel) {}
            case .pricePrompt:
                Button("Giữ giá trong giỏ") { store.resolvePricePrompt(applyNewPrice: false) }
                Button("Dùng giá mới") { store.resolvePricePrompt(applyNewPrice: true) }
            }
        } message: { alert in
            switch alert {
            case .scannerDenied:
                Text("Hãy cấp quyền camera trong Cài đặt, hoặc bấm Thêm để nhập mã vạch bằng tay.")
            case .pricePrompt:
                if let prompt = store.pricePrompt {
                    Text("\(prompt.product.name) đang có giá \(Money.format(prompt.line.unitPriceVndSnapshot)) trong giỏ, giá danh mục là \(Money.format(prompt.product.priceVnd)). Áp dụng giá mới?")
                }
            }
        }
        .onAppear { store.reloadProducts(search: searchText, includeHidden: showHidden) }
    }

    private enum ProductListAlert: Identifiable {
        case scannerDenied
        case pricePrompt
        var id: String { self == .scannerDenied ? "scannerDenied" : "pricePrompt" }
    }

    private var productListAlertTitle: String {
        store.pricePrompt != nil ? "Giá đã thay đổi" : "Chưa có quyền camera"
    }

    private var productListAlertBinding: Binding<ProductListAlert?> {
        Binding(
            get: {
                if store.pricePrompt != nil { return .pricePrompt }
                return scannerDenied ? .scannerDenied : nil
            },
            set: { newValue in
                if newValue == nil {
                    if store.pricePrompt != nil { store.resolvePricePrompt(applyNewPrice: false) }
                    scannerDenied = false
                }
            })
    }

    /// Quét ở màn Sản phẩm là quét vào kho: mã đã có → mở sửa, mã mới → mở thêm với mã điền sẵn.
    /// Khác với quét ở luồng bán hàng (thêm vào giỏ).
    private func handleCatalogScan(_ code: String) {
        guard let shop = store.currentShop else { return }
        let target: CatalogScanTarget
        if let existing = try? store.repo.lookupBarcode(shopId: shop.id, code: code) {
            target = .edit(existing)
        } else {
            target = .add(barcode: code)
        }
        // Chờ sheet quét đóng xong mới trình bày sheet đích (cùng một modifier sheet).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            activeSheet = .scanTarget(target)
        }
    }
}

/// S06 Thêm/sửa sản phẩm (Thông tin sản phẩm). Lỗi trùng mã hiển thị tại trường mã.
struct ProductEditView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var existing: ProductWithBarcode?
    /// Mã vạch điền sẵn khi thêm mới bằng quét mã ở màn Sản phẩm.
    var initialBarcode: String = ""
    @State private var name = ""
    @State private var productDescription = ""
    @State private var priceVnd: Int64 = 0
    @State private var barcode = ""
    @State private var isHidden = false
    @State private var nameError: String?
    @State private var priceError: String?
    @State private var barcodeError: String?
    @State private var activeSheet: ProductEditSheet?

    private enum ProductEditSheet: Identifiable {
        case label
        case barcodeScanner
        var id: String { self == .label ? "label" : "barcodeScanner" }
    }
    @State private var scannerDenied = false

    var body: some View {
        Form {
            Section("Thông tin sản phẩm") {
                TextField("Tên sản phẩm", text: $name)
                    .frame(minHeight: AppTheme.minTouch)
                    .accessibilityLabel("Tên sản phẩm")
                if let nameError { fieldError(nameError) }
                CompatMultilineTextField(placeholder: "Mô tả (không bắt buộc)", text: $productDescription, lineRange: 1...3)
                    .frame(minHeight: AppTheme.minTouch)
                    .accessibilityLabel("Mô tả sản phẩm")
                MoneyField(title: "Giá bán", vnd: $priceVnd, errorText: priceError)
                HStack(spacing: AppTheme.space8) {
                    TextField("Mã vạch (giữ số 0 đầu, ví dụ 000001)", text: $barcode)
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                        .frame(minHeight: AppTheme.minTouch)
                        .accessibilityLabel("Mã vạch")
                    Button {
                        scannerDenied = false
                        activeSheet = .barcodeScanner
                    } label: {
                        Label("Quét mã", systemImage: "barcode.viewfinder")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, AppTheme.space12)
                            .frame(minHeight: AppTheme.minTouch)
                            .foregroundStyle(AppTheme.palette.selectedText)
                            .background(AppTheme.palette.selectedBackground)
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                    }
                    .buttonStyle(PressEffectButtonStyle())
                    .accessibilityLabel("Quét mã vạch bằng camera")
                }
                if scannerDenied {
                    fieldError("App chưa có quyền camera. Hãy cấp quyền trong Cài đặt hoặc nhập mã bằng tay.")
                }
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
                        activeSheet = .label
                    } label: {
                        Label("Tạo tem mã vạch", systemImage: "barcode")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressEffectButtonStyle())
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
        .compatScrollDismissesKeyboard()
        .navigationTitle(existing == nil ? "Thêm sản phẩm" : "Thông tin sản phẩm")
        .onAppear {
            if let existing {
                name = existing.product.name
                productDescription = existing.product.productDescription ?? ""
                priceVnd = existing.product.priceVnd
                barcode = existing.barcode ?? ""
                isHidden = existing.product.isHidden
            } else if barcode.isEmpty {
                barcode = initialBarcode
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .label:
                if let existing {
                    CompatNavigationView { LabelView(item: existing) }
                }
            case .barcodeScanner:
            CompatNavigationView {
                ZStack {
                    BarcodeScannerView(
                        onCode: { code in
                            barcode = code
                            barcodeError = nil
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            activeSheet = nil
                        },
                        onPermissionDenied: {
                            scannerDenied = true
                            activeSheet = nil
                        }
                    )
                    VStack {
                        Spacer()
                        Text("Đưa mã vạch vào khung hình để điền vào sản phẩm")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(AppTheme.space12)
                            .background(.black.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: AppTheme.radiusButton))
                            .padding(AppTheme.space16)
                    }
                }
                .navigationTitle("Quét mã vạch")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { activeSheet = nil }
                    }
                }
            }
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
    @EnvironmentObject private var store: AppStore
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
/// Kèm nguồn dữ liệu có tiêu đề + loại file rõ ràng để share sheet nhận diện đúng PDF/PNG,
/// tránh hệ thống phải dò loại file (nguồn của các dòng log "error fetching item" khi chia sẻ).
struct ShareSheetView: UIViewControllerRepresentable {
    var url: URL
    var subject: String? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [ShareFileItemSource(url: url, subject: subject)],
                                 applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

final class ShareFileItemSource: NSObject, UIActivityItemSource {
    private let url: URL
    private let subject: String?

    init(url: URL, subject: String?) {
        self.url = url
        self.subject = subject
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        url
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        url
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
        subject ?? url.lastPathComponent
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                dataTypeIdentifierForActivityType activityType: UIActivity.ActivityType?) -> String {
        url.pathExtension.lowercased() == "pdf" ? "com.adobe.pdf" : "public.data"
    }
}

/// Nhập sản phẩm theo lô: chỉ theo file mẫu CSV của app (domain-v1 §20).
/// Tải mẫu → điền bằng Excel/Sheets → chọn file → xem trước → nhập.
struct BulkImportView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showFileImporter = false
    @State private var parseResult: BulkImportParseResult?
    @State private var fileName: String?
    @State private var updateExisting = false
    @State private var isImporting = false
    @State private var outcome: StoreRepository.BulkImportOutcome?
    @State private var shareFile: ShareableFile?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Text("1. Dùng mẫu Excel của app (sheet Nhập sản phẩm: nhập mã lô, tên, giá, mô tả — cột Mã để in và nhập tự sinh mã, giữ số 0 đầu) hoặc file mẫu CSV.\n2. Giữ nguyên hàng tiêu đề, điền sản phẩm bên dưới.\n3. Chọn file .xlsx hoặc .csv ở đây để xem trước rồi nhập. Toàn bộ xử lý offline.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.palette.textPrimary)
                PrimaryButton(title: "Tải mẫu Excel", systemImage: "arrow.down.doc") {
                    if let url = Bundle.main.url(forResource: "Mau-Nhap-San-Pham-va-Tem-In", withExtension: "xlsx") {
                        shareFile = ShareableFile(url: url)
                    } else {
                        errorMessage = "Không tìm thấy file mẫu Excel trong app. Hãy thử lại hoặc dùng mẫu CSV."
                    }
                }
                SecondaryButton(title: "Tải mẫu CSV (cũ)", systemImage: "doc.text") {
                    let data = Data(ProductCSV.templateText.utf8)
                    if let url = ShareFileWriter.write(data, fileName: "mau-nhap-san-pham.csv") {
                        shareFile = ShareableFile(url: url)
                    } else {
                        errorMessage = "Không tạo được file mẫu. Hãy thử lại."
                    }
                }
                SecondaryButton(title: fileName.map { "File đã chọn: \($0)" } ?? "Chọn file Excel/CSV đã điền",
                                systemImage: "doc.badge.plus") {
                    showFileImporter = true
                }
            } header: {
                Text("Cách nhập theo lô")
            }

            if let parseResult {
                Section {
                    if parseResult.headerValid {
                        Label("\(parseResult.rows.count) dòng hợp lệ sẵn sàng nhập",
                              systemImage: "checkmark.circle.fill")
                            .foregroundStyle(AppTheme.palette.success)
                    }
                    ForEach(Array(parseResult.errors.enumerated()), id: \.offset) { _, message in
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.palette.error)
                    }
                    ForEach(Array(parseResult.rows.prefix(20).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: AppTheme.space8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.name).font(.body.weight(.medium))
                                Text(row.barcode.map { "Mã: \($0)" } ?? "Không có mã vạch")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(AppTheme.palette.textSecondary)
                            }
                            Spacer()
                            MoneyText(vnd: row.priceVnd, font: .money(.body))
                        }
                    }
                    if parseResult.rows.count > 20 {
                        Text("… và \(parseResult.rows.count - 20) sản phẩm nữa.")
                            .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                    }
                } header: {
                    Text("Xem trước")
                }

                if !parseResult.rows.isEmpty {
                    Section {
                        Toggle("Cập nhật sản phẩm đã có (theo mã vạch)", isOn: $updateExisting)
                        Text(updateExisting
                             ? "Dòng trùng mã vạch sẽ cập nhật tên, giá và mô tả của sản phẩm đã có."
                             : "Dòng trùng mã vạch với sản phẩm đã có sẽ bị bỏ qua.")
                            .font(.caption).foregroundStyle(AppTheme.palette.textSecondary)
                        PrimaryButton(title: "Nhập \(parseResult.rows.count) sản phẩm",
                                      systemImage: "square.and.arrow.down.on.square",
                                      isLoading: isImporting) {
                            runImport()
                        }
                        .disabled(isImporting)
                    }
                }
            }

            if let outcome {
                Section {
                    Label("Đã thêm mới \(outcome.added) sản phẩm", systemImage: "plus.circle.fill")
                        .foregroundStyle(AppTheme.palette.success)
                    if outcome.updated > 0 {
                        Label("Đã cập nhật \(outcome.updated) sản phẩm", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                            .foregroundStyle(AppTheme.palette.selectedText)
                    }
                    ForEach(Array(outcome.skipped.enumerated()), id: \.offset) { _, message in
                        Label(message, systemImage: "minus.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.palette.accentOrange)
                    }
                    PrimaryButton(title: "Xong", systemImage: "checkmark") { dismiss() }
                } header: {
                    Text("Kết quả nhập")
                }
            }
        }
        .background(AppTheme.palette.appBackground)
        .navigationTitle("Nhập sản phẩm theo lô")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") { dismiss() }
            }
        }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.commaSeparatedText, .plainText, .text, .spreadsheet]) { result in
            handlePickedFile(result)
        }
        .sheet(item: $shareFile) { file in
            ShareSheetView(url: file.url, subject: "File mẫu nhập sản phẩm Quầy Tạp Hóa")
        }
        .alert("Không nhập được", isPresented: Binding(get: { errorMessage != nil },
                                                       set: { if !$0 { errorMessage = nil } })) {
            Button("Đóng", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func handlePickedFile(_ result: Result<URL, Error>) {
        outcome = nil
        switch result {
        case .failure(let error):
            errorMessage = "Không mở được file: \(error.localizedDescription)"
        case .success(let url):
            fileName = url.lastPathComponent
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = "Không đọc được nội dung file. Hãy chọn lại file Excel hoặc CSV."
                return
            }
            // XLSX là file ZIP (mở đầu PK): đọc sheet Nhập sản phẩm lấy giá trị đã tính.
            let isXLSX = url.pathExtension.lowercased() == "xlsx"
                || (data.count >= 2 && data[0] == 0x50 && data[1] == 0x4B)
            if isXLSX {
                parseResult = ProductXLSX.parse(data)
                return
            }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
            guard let text else {
                errorMessage = "File không đọc được dạng chữ. Hãy lưu lại dạng CSV UTF-8 hoặc dùng mẫu Excel rồi chọn lại."
                return
            }
            parseResult = ProductCSV.parse(text)
        }
    }

    private func runImport() {
        guard let parseResult, !parseResult.rows.isEmpty else { return }
        isImporting = true
        Task {
            // Cho vòng xoay hiện rõ trước khi ghi DB.
            try? await Task.sleep(nanoseconds: 80_000_000)
            do {
                outcome = try store.importProducts(rows: parseResult.rows, updateExisting: updateExisting)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                errorMessage = (error as? DomainError)?.userMessage ?? error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            isImporting = false
        }
    }
}
