import SwiftUI

/// S05 — Danh mục (M0): search + row list + add product.
/// Product lists are vertical ROWS (not grids) on iPhone and iPad (Figma).
/// On regular width the cart is shown beside the catalog.
public struct CatalogView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showingAddProduct = false

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            SearchField("Tìm theo tên hoặc mã", text: Binding(
                get: { store.searchQuery },
                set: { store.searchQuery = $0 }
            ))
                .padding(.horizontal, Space.s16)
                .padding(.top, Space.s12)
                .onChange(of: store.searchQuery) { _, _ in store.refreshProducts() }

            if horizontalSizeClass == .regular {
                HStack(alignment: .top, spacing: Space.s16) {
                    productList
                    CartView(embedded: true)
                        .frame(width: 360)
                }
                .padding(Space.s16)
            } else {
                productList
                    .padding(Space.s16)
            }

            Button("Thêm sản phẩm") { showingAddProduct = true }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, Space.s16)
                .padding(.vertical, Space.s12)
                .background(Aqua.canvas)
        }
        .background(Aqua.canvas)
        .navigationTitle("Danh mục")
        .sheet(isPresented: $showingAddProduct) {
            AddProductSheet()
        }
    }

    private var productList: some View {
        ScrollView {
            LazyVStack(spacing: Space.s8) {
                if store.products.isEmpty {
                    Text("Chưa có sản phẩm nào.")
                        .foregroundStyle(Aqua.muted)
                        .padding(.top, Space.s32)
                }
                ForEach(store.products) { row in
                    productRow(row)
                }
            }
        }
    }

    private func productRow(_ row: ProductRow) -> some View {
        HStack(spacing: Space.s12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.product.name)
                    .font(.body)
                    .foregroundStyle(Aqua.ink)
                if let barcode = row.barcode {
                    Text(barcode)
                        .font(.caption)
                        .foregroundStyle(Aqua.muted)
                }
            }
            Spacer()
            MoneyText(row.product.priceVnd, font: .body.bold())
                .foregroundStyle(Aqua.ink)
            Button {
                store.addToCart(product: row.product)
            } label: {
                Image(systemName: "plus")
                    .frame(width: Space.touch, height: Space.touch)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Aqua.primary)
            .accessibilityLabel("Thêm \(row.product.name) vào giỏ")
        }
        .padding(.horizontal, Space.s12)
        .padding(.vertical, Space.s8)
        .background(Aqua.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Aqua.line, lineWidth: 1))
    }
}
