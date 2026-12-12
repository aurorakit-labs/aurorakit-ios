import Foundation

/// Pure VND money math (domain-v1 §2, §5). Int64, overflow-checked.
/// No database access here, so it is unit-testable on its own.
public enum MoneyError: Error, LocalizedError, Equatable {
    case negativeAmount
    case overflow
    case discountOutOfRange
    case insufficientCash
    case emptyCart

    public var errorDescription: String? {
        switch self {
        case .negativeAmount: return "Số tiền không được âm."
        case .overflow: return "Số tiền vượt quá giới hạn."
        case .discountOutOfRange: return "Giảm giá phải nằm trong 0 … tạm tính."
        case .insufficientCash: return "Khách đưa chưa đủ tiền."
        case .emptyCart: return "Giỏ hàng đang trống."
        }
    }
}

public enum Money {
    /// qty × unitPrice, overflow-checked.
    public static func lineTotal(unitPrice: Int64, quantity: Int64) throws -> Int64 {
        guard unitPrice >= 0, quantity >= 0 else { throw MoneyError.negativeAmount }
        let result = unitPrice.multipliedReportingOverflow(by: quantity)
        guard !result.overflow else { throw MoneyError.overflow }
        return result.partialValue
    }

    /// Sum of line totals, overflow-checked.
    public static func subtotal(_ lines: [(unitPrice: Int64, quantity: Int64)]) throws -> Int64 {
        var sum: Int64 = 0
        for line in lines {
            let lineTotal = try lineTotal(unitPrice: line.unitPrice, quantity: line.quantity)
            let result = sum.addingReportingOverflow(lineTotal)
            guard !result.overflow else { throw MoneyError.overflow }
            sum = result.partialValue
        }
        return sum
    }

    /// total = subtotal − discount; discount must be in 0 … subtotal.
    public static func total(subtotal: Int64, discount: Int64) throws -> Int64 {
        guard subtotal >= 0 else { throw MoneyError.negativeAmount }
        guard discount >= 0, discount <= subtotal else { throw MoneyError.discountOutOfRange }
        return subtotal - discount
    }

    /// change = tendered − total; tendered must cover total.
    public static func change(tendered: Int64, total: Int64) throws -> Int64 {
        guard tendered >= 0, total >= 0 else { throw MoneyError.negativeAmount }
        guard tendered >= total else { throw MoneyError.insufficientCash }
        return tendered - total
    }

    public static func isDiscountValid(_ discount: Int64, subtotal: Int64) -> Bool {
        discount >= 0 && discount <= subtotal
    }
}
