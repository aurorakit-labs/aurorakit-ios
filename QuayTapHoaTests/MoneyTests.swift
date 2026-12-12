import XCTest
@testable import QuayTapHoa

/// Fixture math from docs/contracts/qa-fixtures-v1.json (domain-v1 §2, §5).
final class MoneyTests: XCTestCase {
    func testCartTotalFixture() throws {
        // cart-total: 000001 ×5, 000002 ×2, 000003 ×1
        let lines = [
            (unitPrice: Int64(4500), quantity: Int64(5)),
            (unitPrice: Int64(10000), quantity: Int64(2)),
            (unitPrice: Int64(15000), quantity: Int64(1)),
        ]
        XCTAssertEqual(try Money.subtotal(lines), 57500)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.quantity }, 8)
    }

    func testCashExactChange() throws {
        // cash-exact-change: total 57.500đ, tendered 100.000đ → change 42.500đ
        let total = try Money.total(subtotal: 57500, discount: 0)
        XCTAssertEqual(total, 57500)
        XCTAssertEqual(try Money.change(tendered: 100000, total: total), 42500)
    }

    func testCashWithDiscount() throws {
        // cash-with-discount: discount 2.500đ → total 55.000đ, change 45.000đ
        let total = try Money.total(subtotal: 57500, discount: 2500)
        XCTAssertEqual(total, 55000)
        XCTAssertEqual(try Money.change(tendered: 100000, total: total), 45000)
    }

    func testCashInsufficientWithDiscount() throws {
        // cash-insufficient-with-discount: tendered 54.999đ < total 55.000đ → must NOT save
        let total = try Money.total(subtotal: 57500, discount: 2500)
        XCTAssertThrowsError(try Money.change(tendered: 54999, total: total)) { error in
            XCTAssertEqual(error as? MoneyError, .insufficientCash)
        }
    }

    func testDiscountBounds() throws {
        XCTAssertFalse(Money.isDiscountValid(-1, subtotal: 57500))
        XCTAssertTrue(Money.isDiscountValid(0, subtotal: 57500))
        XCTAssertTrue(Money.isDiscountValid(57500, subtotal: 57500))
        XCTAssertFalse(Money.isDiscountValid(57501, subtotal: 57500))
        XCTAssertThrowsError(try Money.total(subtotal: 57500, discount: -1))
        XCTAssertThrowsError(try Money.total(subtotal: 57500, discount: 57501))
    }

    func testOverflowRejected() throws {
        XCTAssertThrowsError(try Money.lineTotal(unitPrice: Int64.max / 2, quantity: 3)) { error in
            XCTAssertEqual(error as? MoneyError, .overflow)
        }
        XCTAssertThrowsError(try Money.subtotal([(Int64.max, 1), (1, 1)])) { error in
            XCTAssertEqual(error as? MoneyError, .overflow)
        }
    }

    func testNegativeRejected() throws {
        XCTAssertThrowsError(try Money.lineTotal(unitPrice: -1, quantity: 1))
        XCTAssertThrowsError(try Money.total(subtotal: -5, discount: 0))
    }

    func testVNDFormat() {
        XCTAssertEqual(VND.format(57500), "57.500 đ")
        XCTAssertEqual(VND.format(100000), "100.000 đ")
        XCTAssertEqual(VND.format(42500), "42.500 đ")
        XCTAssertEqual(VND.format(0), "0 đ")
    }

    func testVNDParse() {
        XCTAssertEqual(VND.parse("100.000"), 100000)
        XCTAssertEqual(VND.parse("100000"), 100000)
        XCTAssertEqual(VND.parse("57.500 đ"), 57500)
        XCTAssertNil(VND.parse(""))
        XCTAssertNil(VND.parse("abc"))
    }
}
