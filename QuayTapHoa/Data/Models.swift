import Foundation
import GRDB

/// GRDB records (domain-v1 §8). All timestamps are Unix epoch seconds (UTC).
/// Barcode codes are Strings and keep leading zeros (domain-v1 §3).

public struct Shop: Codable, FetchableRecord, PersistableRecord, Equatable {
    public var id: String
    public var name: String
    public var timezone: String
    public var currency: String
    public var createdAt: Int64
    public static let databaseTableName = "shop"
}

public struct Product: Codable, FetchableRecord, PersistableRecord, Equatable, Identifiable {
    public var id: String
    public var shopId: String
    public var name: String
    public var priceVnd: Int64
    public var isHidden: Bool
    public var createdAt: Int64
    public static let databaseTableName = "product"
}

public struct Barcode: Codable, FetchableRecord, PersistableRecord, Equatable {
    public var shopId: String
    public var code: String
    public var productId: String
    public static let databaseTableName = "barcode"
}

public struct Cart: Codable, FetchableRecord, PersistableRecord, Equatable {
    public var id: String
    public var shopId: String
    public var discountVnd: Int64
    public var updatedAt: Int64
    public static let databaseTableName = "cart"
}

public struct CartLine: Codable, FetchableRecord, PersistableRecord, Equatable, Identifiable {
    public var id: String
    public var cartId: String
    public var productId: String
    public var productName: String
    public var unitPriceVnd: Int64
    public var quantity: Int
    public var createdAt: Int64
    public static let databaseTableName = "cart_line"
}

public struct Order: Codable, FetchableRecord, PersistableRecord, Equatable, Identifiable {
    public var id: String
    public var shopId: String
    public var idempotencyKey: String
    public var receiptNumber: String
    public var subtotalVnd: Int64
    public var discountVnd: Int64
    public var totalVnd: Int64
    public var tenderedVnd: Int64
    public var changeVnd: Int64
    public var paymentMethod: String
    public var status: String
    public var createdAt: Int64
    public static let databaseTableName = "orders"
}

public struct OrderLine: Codable, FetchableRecord, PersistableRecord, Equatable {
    public var id: String
    public var orderId: String
    public var productId: String
    public var productName: String
    public var unitPriceVnd: Int64
    public var quantity: Int
    public static let databaseTableName = "order_line"
}

/// A catalog row for the UI: product + its (first) barcode, if any.
public struct ProductRow: Equatable, Identifiable {
    public var id: String { product.id }
    public let product: Product
    public let barcode: String?
}
