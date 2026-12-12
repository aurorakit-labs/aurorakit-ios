import SwiftUI

/// Add a product (S06, M0 subset). Barcode is optional; a duplicate barcode
/// in the same shop is rejected (domain-v1 §3).
public struct AddProductSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var priceText = ""
    @State private var barcode = ""
    @State private var formError: String?

    public init(prefilledBarcode: String = "") {
        _barcode = State(initialValue: prefilledBarcode)
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Sản phẩm mới") {
                    TextField("Tên sản phẩm", text: $name)
                    TextField("Giá bán (đ)", text: $priceText)
                        .keyboardType(.numberPad)
                    TextField("Mã vạch (để trống nếu chưa có)", text: $barcode)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                if let formError {
                    Section { Text(formError).foregroundStyle(Aqua.danger) }
                }
            }
            .navigationTitle("Thêm sản phẩm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save() }
                }
            }
        }
    }

    private func save() {
        guard let price = VND.parse(priceText) else {
            formError = "Nhập giá bán hợp lệ (số VND)."
            return
        }
        do {
            try store.addProduct(name: name, priceVnd: price, barcode: barcode)
            dismiss()
        } catch {
            formError = error.localizedDescription
        }
    }
}
