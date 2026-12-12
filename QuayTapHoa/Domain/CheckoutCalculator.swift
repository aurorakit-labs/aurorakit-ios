import Foundation

/// Tính tiền thanh toán — thuần, kiểm tra tràn số (domain-v1 mục 5).
public enum CheckoutCalculator {

    public struct Totals: Equatable, Sendable {
        public var subtotalVnd: Int64
        public var discountVnd: Int64
        public var totalVnd: Int64
        public var changeVnd: Int64?
    }

    public static func subtotal(lines: [CartLine]) throws -> Int64 {
        var sum: Int64 = 0
        for line in lines {
            guard line.quantity > 0 else { throw DomainError.invalidQuantity }
            guard line.unitPriceVndSnapshot >= 0 else { throw DomainError.invalidPrice }
            let product = line.unitPriceVndSnapshot.multipliedReportingOverflow(by: line.quantity)
            guard !product.overflow else { throw DomainError.overflow }
            let added = sum.addingReportingOverflow(product.partialValue)
            guard !added.overflow else { throw DomainError.overflow }
            sum = added.partialValue
        }
        return sum
    }

    /// Kiểm tra toàn bộ điều kiện thanh toán và trả về tổng tiền.
    /// - Tiền mặt: `cashReceivedVnd` bắt buộc >= total, tiền thiếu → `insufficientCash`, không lưu đơn.
    /// - Chuyển khoản: `sellerConfirmed` phải true.
    public static func totals(lines: [CartLine], discountVnd: Int64, method: PaymentMethod,
                              cashReceivedVnd: Int64?, sellerConfirmed: Bool) throws -> Totals {
        guard !lines.isEmpty else { throw DomainError.emptyCart }
        let sub = try subtotal(lines: lines)
        guard discountVnd >= 0 else { throw DomainError.invalidPrice }
        guard discountVnd <= sub else { throw DomainError.discountExceedsSubtotal }
        let total = sub - discountVnd
        switch method {
        case .cash:
            guard let cash = cashReceivedVnd else { throw DomainError.insufficientCash }
            guard cash >= total else { throw DomainError.insufficientCash }
            return Totals(subtotalVnd: sub, discountVnd: discountVnd, totalVnd: total, changeVnd: cash - total)
        case .transfer, .vietqr:
            guard sellerConfirmed else { throw DomainError.transferNotConfirmed }
            return Totals(subtotalVnd: sub, discountVnd: discountVnd, totalVnd: total, changeVnd: nil)
        }
    }

    /// Kiểm tra giá sản phẩm khi tạo/sửa.
    public static func validateProduct(name: String, priceVnd: Int64) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DomainError.invalidName
        }
        guard priceVnd >= 0 else { throw DomainError.invalidPrice }
    }

    /// Doanh thu ngày: tổng totalVnd của đơn paid trong businessDate (đơn hủy bị loại).
    public static func revenue(orders: [Order], businessDate: String) -> Int64 {
        orders
            .filter { $0.status == .paid && $0.businessDate == businessDate }
            .reduce(Int64(0)) { $0 + $1.totalVnd }
    }
}

/// Chặn quét lặp cùng mã còn trong khung hình (domain-v1 mục 4).
/// Mã được phép quét lại khi đã rời khung (gọi `codeLeftFrame`) hoặc khi người dùng chủ đích quét lại (`allowRescan`).
public struct ScanRepeatGuard: Sendable {
    public private(set) var lockedCode: String?
    public init() {}

    /// Trả true nếu mã được chấp nhận (thêm vào giỏ), false nếu đang bị khóa lặp.
    public mutating func accept(code: String) -> Bool {
        if lockedCode == code { return false }
        lockedCode = code
        return true
    }

    public mutating func codeLeftFrame() {
        lockedCode = nil
    }

    public mutating func allowRescan() {
        lockedCode = nil
    }
}

/// Quyết định khi giá danh mục khác giá snapshot trong giỏ: phải hỏi người dùng (domain-v1 mục 3).
public enum PriceChangeDecision: Equatable, Sendable {
    case keepSnapshot
    case applyNewPrice
}

public func needsPricePrompt(cartUnitPriceVnd: Int64, catalogPriceVnd: Int64) -> Bool {
    cartUnitPriceVnd != catalogPriceVnd
}
