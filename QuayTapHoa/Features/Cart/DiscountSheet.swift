import SwiftUI

/// Discount entry (domain-v1 §5): amount VND in 0 … subtotal.
public struct DiscountSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var formError: String?

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section("Giảm giá (VND)") {
                    Text("Tạm tính: \(VND.format(store.subtotal))")
                    TextField("Số tiền giảm", text: $amountText)
                        .keyboardType(.numberPad)
                    if let formError {
                        Text(formError).foregroundStyle(Aqua.danger)
                    }
                }
                Section {
                    Button("Áp dụng") { apply() }
                    Button("Bỏ giảm giá", role: .destructive) {
                        store.applyDiscount(0)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Giảm giá")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
            }
            .onAppear {
                amountText = store.cartDiscount > 0 ? "\(store.cartDiscount)" : ""
            }
        }
    }

    private func apply() {
        guard let value = VND.parse(amountText) else {
            formError = "Nhập số tiền giảm hợp lệ."
            return
        }
        guard Money.isDiscountValid(value, subtotal: store.subtotal) else {
            formError = "Giảm giá phải nằm trong 0 … \(VND.format(store.subtotal))."
            return
        }
        store.applyDiscount(value)
        dismiss()
    }
}
