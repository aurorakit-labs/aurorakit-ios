import Foundation

/// Tổng kết báo cáo đơn hàng: doanh thu chỉ tính đơn đã thanh toán, đơn hủy liệt kê riêng (domain-v1 §20).
public struct OrderExportSummary: Equatable, Sendable {
    public var paidOrderCount = 0
    public var cancelledOrderCount = 0
    public var revenueVnd: Int64 = 0
    public var discountVnd: Int64 = 0
    public var cashRevenueVnd: Int64 = 0
    public var transferRevenueVnd: Int64 = 0

    public init() {}
}

/// Sinh nội dung xuất báo cáo đơn hàng (CSV cho Excel/khai thuế). PDF dựng ở tầng Platform từ cùng dữ liệu.
public enum OrderExport {
    public static func summary(details: [OrderDetail]) -> OrderExportSummary {
        var summary = OrderExportSummary()
        for detail in details {
            let order = detail.order
            if order.status == .cancelled {
                summary.cancelledOrderCount += 1
            } else {
                summary.paidOrderCount += 1
                summary.revenueVnd += order.totalVnd
                summary.discountVnd += order.discountVnd
                if order.paymentMethod == .cash {
                    summary.cashRevenueVnd += order.totalVnd
                } else {
                    summary.transferRevenueVnd += order.totalVnd
                }
            }
        }
        return summary
    }

    public static func productsText(lines: [OrderLine]) -> String {
        lines.map { "\($0.productNameSnapshot) x\($0.quantity)" }.joined(separator: "; ")
    }

    /// CSV UTF-8 kèm BOM để Excel đọc đúng tiếng Việt và mã vạch giữ số 0 đầu.
    public static func csv(details: [OrderDetail], shopName: String, timezoneId: String,
                           fromBusinessDate: String, toBusinessDate: String) -> String {
        var out = "\u{FEFF}"
        out += csvField("Báo cáo đơn hàng — \(shopName)") + "\n"
        out += "Từ ngày,\(fromBusinessDate),Đến ngày,\(toBusinessDate)\n"
        out += "Mã đơn,Thời gian,Quầy,Khách hàng,SĐT khách,Sản phẩm,Tạm tính (đ),Giảm giá (đ),Tổng cộng (đ),Thanh toán,Nội dung CK,Trạng thái\n"
        for detail in details {
            let order = detail.order
            let fields = [
                csvField(order.displayOrderCode),
                csvField(TimeUtil.displayTime(ms: order.createdAtUtc, timezoneId: timezoneId)),
                csvField(order.counterCode),
                csvField(order.customerName ?? "Khách lẻ"),
                csvPhoneField(order.customerPhone ?? ""),
                csvField(productsText(lines: detail.lines)),
                csvField(String(order.subtotalVnd)),
                csvField(String(order.discountVnd)),
                csvField(String(order.totalVnd)),
                csvField(order.paymentMethod.displayName),
                csvField(order.paymentReference ?? ""),
                csvField(order.status == .cancelled ? "Đã hủy" : "Đã thanh toán"),
            ]
            out += fields.joined(separator: ",") + "\n"
        }
        let summary = summary(details: details)
        out += "\n"
        out += "Tổng kết\n"
        out += "Số đơn đã thanh toán,\(summary.paidOrderCount)\n"
        out += "Số đơn đã hủy,\(summary.cancelledOrderCount)\n"
        out += "Doanh thu (đơn đã thanh toán) (đ),\(summary.revenueVnd)\n"
        out += "Trong đó tiền mặt (đ),\(summary.cashRevenueVnd)\n"
        out += "Trong đó chuyển khoản/VietQR (đ),\(summary.transferRevenueVnd)\n"
        out += "Tổng giảm giá (đ),\(summary.discountVnd)\n"
        out += "Phiếu bán hàng — không phải hóa đơn điện tử thuế.\n"
        return out
    }

    public static func csvField(_ raw: String) -> String {
        // Chống formula injection: ô bắt đầu bằng =, +, -, @ bị Excel hiểu là công thức,
        // thêm dấu nháy đơn phía trước để Excel coi là văn bản thường.
        var value = raw
        if let first = value.first, "=+-@".contains(first) {
            value = "'" + value
        }
        return csvQuoted(value)
    }

    /// SĐT toàn chữ số bắt đầu bằng 0 được bọc dạng ="090..." để Excel giữ số 0 đầu.
    /// Đây là công thức có chủ đích của app nên không qua lớp chống injection ở csvField.
    public static func csvPhoneField(_ phone: String) -> String {
        guard phone.hasPrefix("0"), phone.count > 1,
              phone.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return csvField(phone)
        }
        return csvQuoted("=\"\(phone)\"")
    }

    private static func csvQuoted(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
