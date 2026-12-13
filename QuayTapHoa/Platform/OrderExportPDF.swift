import UIKit

/// PDF báo cáo đơn hàng A4 nhiều trang cho đối soát/khai thuế (domain-v1 §20).
/// Mọi ô chữ xuống dòng theo chiều rộng cột thay vì bị cắt; mỗi đơn có dòng phụ liệt kê sản phẩm.
enum OrderExportPDF {
    private struct Column {
        var title: String
        var width: CGFloat
        var alignment: NSTextAlignment = .left
    }

    // Tổng 523pt = khổ A4 595 trừ lề 36 hai bên. Cột Thanh toán đủ rộng cho "Chuyển khoản",
    // cột Trạng thái chứa trọn "Đã thanh toán" (xuống dòng nếu cần).
    private static let columns: [Column] = [
        Column(title: "Mã đơn", width: 128),
        Column(title: "Thời gian", width: 92),
        Column(title: "Khách hàng", width: 92),
        Column(title: "Tổng cộng", width: 72, alignment: .right),
        Column(title: "Thanh toán", width: 84),
        Column(title: "Trạng thái", width: 55),
    ]

    private static let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let margin: CGFloat = 36
    private static var contentWidth: CGFloat { pageRect.width - margin * 2 }
    private static let headerHeight: CGFloat = 15
    private static let footerHeight: CGFloat = 14

    static func data(details: [OrderDetail], shopName: String, timezoneId: String,
                     fromBusinessDate: String, toBusinessDate: String) -> Data {
        let summary = OrderExport.summary(details: details)
        let titleHeight = measureTitle(shopName: shopName, from: fromBusinessDate, to: toBusinessDate,
                                       summary: summary, width: contentWidth)
        let rowHeights = details.map { rowHeight(detail: $0, timezoneId: timezoneId) }

        // Chia trang theo chiều cao thật của từng dòng (dòng sản phẩm dài thì dòng đơn cao hơn).
        let pageBottom = pageRect.height - margin - footerHeight
        let firstPageCapacity = pageBottom - margin - titleHeight - headerHeight
        let laterPageCapacity = pageBottom - margin - headerHeight
        var pages: [[Int]] = [[]]
        var remaining = firstPageCapacity
        for (index, height) in rowHeights.enumerated() {
            if height > remaining, !pages[pages.count - 1].isEmpty {
                pages.append([])
                remaining = laterPageCapacity
            }
            pages[pages.count - 1].append(index)
            remaining -= height
        }
        let pageCount = pages.count

        return UIGraphicsPDFRenderer(bounds: pageRect).pdfData { ctx in
            for (pageIndex, rowIndexes) in pages.enumerated() {
                ctx.beginPage()
                var y = margin
                if pageIndex == 0 {
                    y = drawTitle(shopName: shopName, from: fromBusinessDate, to: toBusinessDate,
                                  summary: summary, x: margin, y: y, width: contentWidth)
                }
                y = drawHeader(x: margin, y: y)
                for rowIndex in rowIndexes {
                    y += drawRow(detail: details[rowIndex], timezoneId: timezoneId, x: margin, y: y)
                }
                drawFooter(page: pageIndex + 1, pageCount: pageCount, x: margin,
                           y: pageRect.height - margin, width: contentWidth)
            }
        }
    }

    // MARK: - Đo chiều cao

    private static func summaryLines(_ summary: OrderExportSummary) -> [String] {
        [
            "Đơn đã thanh toán: \(summary.paidOrderCount) · Đơn đã hủy: \(summary.cancelledOrderCount)",
            "Doanh thu: \(Money.format(summary.revenueVnd)) (tiền mặt \(Money.format(summary.cashRevenueVnd)), chuyển khoản/VietQR \(Money.format(summary.transferRevenueVnd)))",
            "Tổng giảm giá: \(Money.format(summary.discountVnd))",
        ]
    }

    private static func measureTitle(shopName: String, from: String, to: String,
                                     summary: OrderExportSummary, width: CGFloat) -> CGFloat {
        var height = textHeight(shopName, font: .systemFont(ofSize: 16, weight: .bold), width: width) + 2
        height += textHeight("Báo cáo đơn hàng từ \(from) đến \(to)",
                             font: .systemFont(ofSize: 12, weight: .semibold), width: width) + 2
        for line in summaryLines(summary) {
            height += textHeight(line, font: .systemFont(ofSize: 10), width: width) + 1
        }
        return height + 8
    }

    private static func rowValues(detail: OrderDetail, timezoneId: String) -> [String] {
        let order = detail.order
        return [
            order.displayOrderCode,
            TimeUtil.displayTime(ms: order.createdAtUtc, timezoneId: timezoneId),
            order.customerName ?? "Khách lẻ",
            Money.format(order.totalVnd),
            order.paymentMethod.displayName,
            order.status == .cancelled ? "Đã hủy" : "Đã thanh toán",
        ]
    }

    private static func productsLine(detail: OrderDetail) -> String {
        OrderExport.productsText(lines: detail.lines)
    }

    /// Dòng phụ chi tiết đối soát: quầy, SĐT khách, giảm giá, nội dung CK, lý do hủy (khi có).
    private static func metaLine(detail: OrderDetail) -> String {
        let order = detail.order
        var parts = ["Quầy \(order.counterCode)"]
        if let phone = order.customerPhone, !phone.isEmpty { parts.append("SĐT \(phone)") }
        if order.discountVnd > 0 { parts.append("Giảm \(Money.format(order.discountVnd))") }
        if order.paymentMethod != .cash, let reference = order.paymentReference, !reference.isEmpty {
            parts.append("Nội dung CK: \(reference)")
        }
        if let cancellation = detail.cancellation { parts.append("Lý do hủy: \(cancellation.reason)") }
        return parts.joined(separator: " · ")
    }

    private static func rowHeight(detail: OrderDetail, timezoneId: String) -> CGFloat {
        let font = UIFont.systemFont(ofSize: 9)
        var mainHeight: CGFloat = 12
        for (column, value) in zip(columns, rowValues(detail: detail, timezoneId: timezoneId)) {
            mainHeight = max(mainHeight, textHeight(value, font: font, width: column.width - 4))
        }
        var height = mainHeight + 4
        let products = productsLine(detail: detail)
        if !products.isEmpty {
            height += textHeight(products, font: .systemFont(ofSize: 8), width: contentWidth - 12) + 2
        }
        let meta = metaLine(detail: detail)
        if !meta.isEmpty {
            height += textHeight(meta, font: .systemFont(ofSize: 8), width: contentWidth - 12) + 2
        }
        return height
    }

    private static func textHeight(_ text: String, font: UIFont, width: CGFloat) -> CGFloat {
        guard width > 0 else { return font.lineHeight }
        let rect = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font], context: nil)
        return ceil(rect.height)
    }

    // MARK: - Vẽ

    private static func drawTitle(shopName: String, from: String, to: String,
                                  summary: OrderExportSummary, x: CGFloat, y: CGFloat,
                                  width: CGFloat) -> CGFloat {
        var cursor = y
        cursor += drawWrapped(shopName, font: .systemFont(ofSize: 16, weight: .bold),
                              x: x, y: cursor, width: width) + 2
        cursor += drawWrapped("Báo cáo đơn hàng từ \(from) đến \(to)",
                              font: .systemFont(ofSize: 12, weight: .semibold),
                              x: x, y: cursor, width: width) + 2
        for line in summaryLines(summary) {
            cursor += drawWrapped(line, font: .systemFont(ofSize: 10), x: x, y: cursor, width: width) + 1
        }
        return cursor + 8
    }

    private static func drawHeader(x: CGFloat, y: CGFloat) -> CGFloat {
        var cursorX = x
        let font = UIFont.systemFont(ofSize: 9.5, weight: .bold)
        for column in columns {
            drawWrapped(column.title, font: font, x: cursorX, y: y, width: column.width - 4,
                        alignment: column.alignment)
            cursorX += column.width
        }
        let lineY = y + 14
        UIColor.black.setStroke()
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: lineY))
        path.addLine(to: CGPoint(x: cursorX, y: lineY))
        path.lineWidth = 0.75
        path.stroke()
        return y + headerHeight
    }

    /// Vẽ một đơn: dòng chính theo cột, rồi dòng phụ liệt kê sản phẩm (chữ nhỏ, xuống dòng trọn bề ngang).
    /// Trả chiều cao đã dùng.
    private static func drawRow(detail: OrderDetail, timezoneId: String, x: CGFloat, y: CGFloat) -> CGFloat {
        let font = UIFont.systemFont(ofSize: 9)
        var cursorX = x
        var mainHeight: CGFloat = 12
        for (column, value) in zip(columns, rowValues(detail: detail, timezoneId: timezoneId)) {
            let used = drawWrapped(value, font: font, x: cursorX, y: y, width: column.width - 4,
                                   alignment: column.alignment)
            mainHeight = max(mainHeight, used)
            cursorX += column.width
        }
        var cursorY = y + mainHeight + 4
        let products = productsLine(detail: detail)
        if !products.isEmpty {
            cursorY += drawWrapped(products, font: .systemFont(ofSize: 8),
                                   x: x + 12, y: cursorY, width: contentWidth - 12,
                                   color: UIColor(white: 0.30, alpha: 1)) + 2
        }
        let meta = metaLine(detail: detail)
        if !meta.isEmpty {
            cursorY += drawWrapped(meta, font: .systemFont(ofSize: 8),
                                   x: x + 12, y: cursorY, width: contentWidth - 12,
                                   color: UIColor(white: 0.30, alpha: 1)) + 2
        }
        // Vạch ngăn mờ giữa các đơn.
        UIColor(white: 0.85, alpha: 1).setStroke()
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: cursorY - 1))
        path.addLine(to: CGPoint(x: x + contentWidth, y: cursorY - 1))
        path.lineWidth = 0.5
        path.stroke()
        return cursorY - y
    }

    private static func drawFooter(page: Int, pageCount: Int, x: CGFloat, y: CGFloat, width: CGFloat) {
        drawWrapped("Trang \(page)/\(pageCount) · Phiếu bán hàng — không phải hóa đơn điện tử thuế.",
                    font: .systemFont(ofSize: 8.5), x: x, y: y, width: width, alignment: .center)
    }

    /// Vẽ chữ xuống dòng theo bề rộng (không cắt đuôi), trả chiều cao đã dùng.
    @discardableResult
    private static func drawWrapped(_ text: String, font: UIFont, x: CGFloat, y: CGFloat,
                                    width: CGFloat, alignment: NSTextAlignment = .left,
                                    color: UIColor = .black) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        let height = textHeight(text, font: font, width: width)
        (text as NSString).draw(in: CGRect(x: x, y: y, width: width, height: height),
                                withAttributes: [.font: font, .paragraphStyle: paragraph,
                                                 .foregroundColor: color])
        return height
    }
}
