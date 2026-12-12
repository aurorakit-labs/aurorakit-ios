import Foundation
import SwiftUI

/// Shared UI state (M0). @MainActor; GRDB calls are synchronous and fast at M0 data sizes.
@MainActor
@Observable
public final class AppStore {
    public enum Tab: String, CaseIterable, Hashable {
        case home, catalog, scan, cart
    }

    public var selectedTab: Tab = .home
    public var shop: Shop?
    public var products: [ProductRow] = []
    public var searchQuery = ""
    public var cartLines: [CartLine] = []
    public var cartDiscount: Int64 = 0
    public var todayRevenue: Int64 = 0
    public var todayOrderCount: Int = 0
    public var errorMessage: String?
    public var unknownBarcode: String?
    public var lastAddedMessage: String?

    private let database: AppDatabase
    private var cartId = ""

    public var subtotal: Int64 {
        (try? Money.subtotal(cartLines.map { (unitPrice: $0.unitPriceVnd, quantity: Int64($0.quantity)) })) ?? 0
    }
    public var itemCount: Int { cartLines.reduce(0) { $0 + $1.quantity } }
    public var total: Int64 { (try? Money.total(subtotal: subtotal, discount: cartDiscount)) ?? subtotal }

    public init(database: AppDatabase) {
        self.database = database
    }

    public func load() {
        do {
            shop = try database.fetchShop()
            guard let shop else { return }
            let cart = try database.fetchOrCreateCart(shopId: shop.id)
            cartId = cart.id
            cartDiscount = cart.discountVnd
            refreshProducts()
            refreshCart()
            refreshRevenue()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func refreshProducts() {
        guard let shop else { return }
        do {
            products = try database.fetchProducts(shopId: shop.id, query: searchQuery)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func refreshCart() {
        guard !cartId.isEmpty else { return }
        do {
            cartLines = try database.fetchCartLines(cartId: cartId)
            if let cart = try database.fetchCart(cartId: cartId) {
                cartDiscount = cart.discountVnd
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func refreshRevenue() {
        guard let shop else { return }
        do {
            let result = try database.todayRevenue(shopId: shop.id, timezone: shop.timezone)
            todayRevenue = result.revenue
            todayOrderCount = result.orderCount
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addToCart(barcode: String) {
        let code = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, let shop else { return }
        do {
            try database.addToCart(cartId: cartId, shopId: shop.id, barcode: code)
            unknownBarcode = nil
            lastAddedMessage = "Đã thêm mã \(code) vào giỏ"
            refreshCart()
        } catch let StoreError.barcodeNotFound(missing) {
            unknownBarcode = missing
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addToCart(product: Product) {
        do {
            try database.addToCart(cartId: cartId, productId: product.id)
            lastAddedMessage = "Đã thêm \(product.name) vào giỏ"
            refreshCart()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func setQuantity(lineId: String, quantity: Int) {
        do {
            try database.setCartLineQuantity(lineId: lineId, quantity: quantity)
            refreshCart()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func removeLine(lineId: String) {
        setQuantity(lineId: lineId, quantity: 0)
    }

    public func clearCart() {
        do {
            try database.clearCart(cartId: cartId)
            cartDiscount = 0
            refreshCart()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func applyDiscount(_ value: Int64) {
        guard Money.isDiscountValid(value, subtotal: subtotal) else {
            errorMessage = MoneyError.discountOutOfRange.localizedDescription
            return
        }
        do {
            try database.setCartDiscount(cartId: cartId, discount: value)
            cartDiscount = value
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addProduct(name: String, priceVnd: Int64, barcode: String) throws {
        guard let shop else { throw StoreError.shopNotFound }
        _ = try database.addProduct(shopId: shop.id, name: name, priceVnd: priceVnd, barcode: barcode)
        refreshProducts()
    }

    /// Checkout with a caller-provided idempotency key (one per confirm sheet,
    /// so a double-tap or retry cannot create a second order).
    public func checkout(tendered: Int64, idempotencyKey: String) throws -> Order {
        guard let shop else { throw StoreError.shopNotFound }
        let order = try database.checkout(cartId: cartId, shopId: shop.id, discount: cartDiscount, tendered: tendered, paymentMethod: "cash", idempotencyKey: idempotencyKey)
        cartDiscount = 0
        refreshCart()
        refreshRevenue()
        return order
    }
}
