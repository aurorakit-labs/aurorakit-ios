import SwiftUI

/// S09 — Giỏ hàng (M0): persisted cart rows, steppers, discount, total, checkout (cash).
/// When `embedded` (iPad catalog side-by-side), the navigation title is left to the parent.
public struct CartView: View {
    @Environment(AppStore.self) private var store
    @State private var showingDiscount = false
    @State private var showingCheckout = false
    @State private var showingClearConfirm = false

    private let embedded: Bool

    public init(embedded: Bool = false) {
        self.embedded = embedded
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !embedded {
                header
            }
            if store.cartLines.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: Space.s8) {
                        ForEach(store.cartLines) { line in
                            cartRow(line)
                        }
                        discountRow
                        totalRow
                    }
                    .padding(Space.s16)
                }
                footerButtons
            }
        }
        .background(Aqua.canvas)
        .if(!embedded) { $0.navigationTitle("Giỏ hàng") }
        .sheet(isPresented: $showingDiscount) { DiscountSheet() }
        .sheet(isPresented: $showingCheckout) { CheckoutSheet() }
        .alert("Xóa giỏ hàng?", isPresented: $showingClearConfirm) {
            Button("Xóa giỏ", role: .destructive) { store.clearCart() }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Toàn bộ món trong giỏ sẽ bị xóa.")
        }
    }

    private var header: some View {
        HStack {
            Text("Giỏ hàng — Đơn đang bán · \(store.itemCount) món")
                .font(.headline)
                .foregroundStyle(Aqua.ink)
            Spacer()
            Button("Xóa giỏ") { showingClearConfirm = true }
                .foregroundStyle(Aqua.danger)
        }
        .padding(.horizontal, Space.s16)
        .padding(.top, Space.s12)
    }

    private var emptyState: some View {
        VStack(spacing: Space.s16) {
            Spacer()
            Image(systemName: "cart")
                .font(.system(size: 48))
                .foregroundStyle(Aqua.muted)
            Text("Giỏ hàng đang trống")
                .font(.headline)
                .foregroundStyle(Aqua.ink)
            Text("Quét mã hoặc thêm sản phẩm từ danh mục.")
                .font(.subheadline)
                .foregroundStyle(Aqua.muted)
            Button("Quét mã") { store.selectedTab = .scan }
                .buttonStyle(PrimaryButtonStyle())
                .frame(maxWidth: 240)
            Spacer()
        }
        .padding(Space.s16)
    }

    private func lineTotalText(_ line: CartLine) -> String {
        (try? Money.lineTotal(unitPrice: line.unitPriceVnd, quantity: Int64(line.quantity)))
            .map(VND.format) ?? "—"
    }

    private func cartRow(_ line: CartLine) -> some View {
        HStack(spacing: Space.s12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.productName)
                    .font(.body)
                    .foregroundStyle(Aqua.ink)
                Text("\(VND.format(line.unitPriceVnd)) × \(line.quantity)")
                    .font(.caption)
                    .foregroundStyle(Aqua.muted)
                    .monospacedDigit()
            }
            Spacer()
            Text(lineTotalText(line))
                .font(.body.bold().monospacedDigit())
                .foregroundStyle(Aqua.ink)
            QtyStepper(quantity: line.quantity, canDecrease: line.quantity > 1) {
                store.setQuantity(lineId: line.id, quantity: line.quantity - 1)
            } onIncrease: {
                store.setQuantity(lineId: line.id, quantity: line.quantity + 1)
            }
            Button { store.removeLine(lineId: line.id) } label: {
                Image(systemName: "trash")
                    .frame(width: Space.touch, height: Space.touch)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Aqua.danger)
            .accessibilityLabel("Xóa \(line.productName) khỏi giỏ")
        }
        .padding(.horizontal, Space.s12)
        .padding(.vertical, Space.s8)
        .background(Aqua.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Aqua.line, lineWidth: 1))
    }

    private var discountRow: some View {
        Button { showingDiscount = true } label: {
            HStack {
                Text("Giảm giá")
                    .font(.body)
                    .foregroundStyle(Aqua.ink)
                Spacer()
                Text(store.cartDiscount > 0 ? "−\(VND.format(store.cartDiscount))" : "Chưa áp dụng")
                    .font(.body)
                    .foregroundStyle(store.cartDiscount > 0 ? Aqua.success : Aqua.muted)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Aqua.muted)
            }
            .padding(Space.s12)
            .background(Aqua.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Aqua.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var totalRow: some View {
        HStack {
            Text("Tổng thanh toán")
                .font(.headline)
                .foregroundStyle(Aqua.ink)
            Spacer()
            MoneyText(store.total, font: .system(size: 24, weight: .bold))
                .foregroundStyle(Aqua.ink)
        }
        .padding(Space.s12)
    }

    private var footerButtons: some View {
        HStack(spacing: Space.s12) {
            Button("Tiếp tục quét") { store.selectedTab = .scan }
                .buttonStyle(OutlineButtonStyle())
            Button("Thanh toán") { showingCheckout = true }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s12)
        .background(Aqua.surface)
        .overlay(alignment: .top) { Divider() }
    }
}
