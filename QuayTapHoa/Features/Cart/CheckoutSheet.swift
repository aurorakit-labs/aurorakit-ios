import SwiftUI

/// M0 checkout: cash only (transfer comes in M1 — it needs seller confirmation).
/// One idempotency key per sheet, so a double-tap or retry cannot create a second order.
public struct CheckoutSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var tenderedText = ""
    @State private var idempotencyKey = UUID().uuidString
    @State private var completedOrder: Order?
    @State private var isProcessing = false
    @State private var checkoutError: String?

    public init() {}

    private var tendered: Int64? { VND.parse(tenderedText) }

    private var change: Int64? {
        guard let tendered else { return nil }
        return try? Money.change(tendered: tendered, total: store.total)
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let order = completedOrder {
                    receiptView(order)
                } else {
                    formView
                }
            }
            .navigationTitle(completedOrder == nil ? "Thanh toán" : "Phiếu bán hàng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(completedOrder == nil ? "Hủy" : "Xong") { dismiss() }
                }
            }
        }
    }

    private var formView: some View {
        Form {
            Section("Đơn hàng") {
                Text("Khách cần trả \(VND.format(store.total))")
                Text("\(store.itemCount) món · \(store.cartLines.count) sản phẩm")
                    .foregroundStyle(Aqua.muted)
            }
            Section("Tiền mặt") {
                TextField("Khách đưa (đ)", text: $tenderedText)
                    .keyboardType(.numberPad)
                if tendered != nil {
                    HStack {
                        Text("Tiền trả lại")
                        Spacer()
                        if let change {
                            Text(VND.format(change)).monospacedDigit()
                        } else {
                            Text("Chưa đủ tiền").foregroundStyle(Aqua.danger)
                        }
                    }
                }
                Text("Chuyển khoản: có ở M1 (cần xác nhận đã nhận đủ).")
                    .font(.caption)
                    .foregroundStyle(Aqua.muted)
            }
            if let checkoutError {
                Section { Text(checkoutError).foregroundStyle(Aqua.danger) }
            }
            Section {
                Button("Xác nhận đã nhận tiền") { confirm() }
                    .disabled(isProcessing || tendered == nil || change == nil)
            }
        }
    }

    private func confirm() {
        guard let tendered, !isProcessing else { return }
        isProcessing = true
        defer { isProcessing = false }
        do {
            completedOrder = try store.checkout(tendered: tendered, idempotencyKey: idempotencyKey)
        } catch {
            checkoutError = error.localizedDescription
        }
    }

    private func receiptView(_ order: Order) -> some View {
        Form {
            Section("Đơn #\(order.receiptNumber)") {
                Text("Tổng: \(VND.format(order.totalVnd))")
                Text("Khách đưa: \(VND.format(order.tenderedVnd))")
                Text("Tiền trả lại: \(VND.format(order.changeVnd))")
                if order.discountVnd > 0 {
                    Text("Đã giảm: \(VND.format(order.discountVnd))")
                }
                Text("Đã lưu lúc \(Date(timeIntervalSince1970: TimeInterval(order.createdAt)).formatted(date: .abbreviated, time: .shortened))")
                    .foregroundStyle(Aqua.muted)
            }
            Section {
                Text("Phiếu chi tiết (S11) đầy đủ sẽ có ở M1.")
                    .font(.caption)
                    .foregroundStyle(Aqua.muted)
            }
        }
    }
}
