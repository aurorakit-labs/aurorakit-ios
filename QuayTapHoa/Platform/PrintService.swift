import Foundation
import UIKit
import CoreBluetooth
import Network
import os
#if DEBUG
import CryptoKit
#endif

/// Pipeline in: Receipt → Template → PrintService → Driver → Transport (domain-v1 mục 9).
/// Lưu đơn trước khi tạo print job; mỗi lần in lại cùng orderId, job mới.
/// Trạng thái: queued/sending/sent/failed/unknown. Không tự gửi lại khi unknown.

// MARK: - Template: Receipt → dữ liệu ESC/POS

enum ReceiptTextStyle {
    case title, heading, body, bold, small
}

enum ReceiptLayoutBlock {
    case center(String, ReceiptTextStyle)
    case row(String, String, ReceiptTextStyle)
    case wrapped(String, ReceiptTextStyle)
    case divider
    case spacer(CGFloat)
    case qr(String)
}

struct ReceiptLayoutMetrics {
    var width: CGFloat
    var padding: CGFloat
    var titleSize: CGFloat
    var headingSize: CGFloat
    var bodySize: CGFloat
    var smallSize: CGFloat
    var qrSize: CGFloat

    func font(_ style: ReceiptTextStyle) -> UIFont {
        switch style {
        case .title: return UIFont.systemFont(ofSize: titleSize, weight: .bold)
        case .heading: return UIFont.systemFont(ofSize: headingSize, weight: .semibold)
        case .body: return UIFont.systemFont(ofSize: bodySize, weight: .regular)
        case .bold: return UIFont.systemFont(ofSize: bodySize, weight: .bold)
        case .small: return UIFont.systemFont(ofSize: smallSize, weight: .regular)
        }
    }

    func lineHeight(_ style: ReceiptTextStyle) -> CGFloat {
        font(style).lineHeight * 1.18
    }
}

enum ReceiptLayout {
    static func blocks(receipt: Receipt) -> [ReceiptLayoutBlock] {
        var blocks: [ReceiptLayoutBlock] = []
        blocks.append(.center(receipt.shopName, .title))
        if let address = receipt.shopAddress, !address.isEmpty {
            blocks.append(.center(address, .small))
        }
        if let phone = receipt.shopPhone, !phone.isEmpty {
            blocks.append(.center("Điện thoại: \(phone)", .small))
        }
        blocks.append(.center(receipt.isPaymentSlip ? "PHIẾU THANH TOÁN VIETQR" : "PHIẾU BÁN HÀNG", .heading))
        blocks.append(.row("Mã đơn", receipt.order.displayOrderCode, .bold))
        blocks.append(.row("Thời gian", TimeUtil.displayTime(ms: receipt.order.createdAtUtc, timezoneId: receipt.shopTimezone), .body))
        blocks.append(.row("Quầy", receipt.counterName ?? receipt.order.counterCode, .body))
        blocks.append(.row("Trạng thái", receipt.statusText, .body))
        blocks.append(.row("Khách hàng", receipt.order.customerName ?? "Khách lẻ", .body))
        if let phone = receipt.order.customerPhone, !phone.isEmpty {
            blocks.append(.row("SĐT khách", phone, .body))
        }
        if let note = receipt.order.customerNote, !note.isEmpty {
            blocks.append(.wrapped("Ghi chú: \(note)", .body))
        }
        blocks.append(.divider)
        for line in receipt.lines {
            blocks.append(.wrapped(line.productNameSnapshot, .bold))
            if let barcode = line.barcodeSnapshot, !barcode.isEmpty {
                blocks.append(.wrapped("Mã: \(barcode)", .small))
            }
            blocks.append(.row("\(Money.format(line.unitPriceVnd)) × \(line.quantity)", Money.format(line.lineTotalVnd), .body))
        }
        blocks.append(.divider)
        blocks.append(.row("Tạm tính", Money.format(receipt.order.subtotalVnd), .body))
        if receipt.order.discountVnd > 0 {
            blocks.append(.row("Giảm giá", "-" + Money.format(receipt.order.discountVnd), .body))
        }
        blocks.append(.row("TỔNG CỘNG", Money.format(receipt.order.totalVnd), .bold))
        switch receipt.order.paymentMethod {
        case .cash:
            blocks.append(.row("Thanh toán", "Tiền mặt", .body))
            if let cash = receipt.order.cashReceivedVnd { blocks.append(.row("Khách đưa", Money.format(cash), .body)) }
            if let change = receipt.order.changeVnd { blocks.append(.row("Tiền thừa", Money.format(change), .body)) }
        case .transfer, .vietqr:
            blocks.append(.row("Thanh toán", receipt.order.paymentMethod.displayName, .body))
            if let bank = receipt.order.paymentBankName, !bank.isEmpty { blocks.append(.row("Ngân hàng nhận", bank, .body)) }
            if let accountName = receipt.order.paymentAccountName, !accountName.isEmpty { blocks.append(.row("Chủ tài khoản", accountName, .body)) }
            if let last4 = receipt.order.paymentAccountLast4, !last4.isEmpty { blocks.append(.row("Tài khoản nhận", "••••\(last4)", .body)) }
            blocks.append(.wrapped("Nội dung chuyển khoản: \(receipt.order.paymentReference ?? receipt.order.displayOrderCode)", .body))
            // QR chỉ in trên phiếu chưa thanh toán để khách quét trả tiền.
            // Đơn đã thanh toán in watermark "ĐÃ THANH TOÁN" thay cho QR (domain-v1 §19.4).
            if receipt.isPaymentSlip, let payload = receipt.order.vietQrPayload, !payload.isEmpty {
                blocks.append(.qr(payload))
                blocks.append(.center("Quét VietQR để thanh toán", .small))
                blocks.append(.center("Số tiền: \(Money.format(receipt.order.totalVnd))", .small))
            }
        }
        if let cancellation = receipt.cancellation {
            blocks.append(.wrapped("ĐÃ HỦY: \(cancellation.reason)", .bold))
        }
        blocks.append(.divider)
        blocks.append(.center("Cảm ơn quý khách!", .body))
        blocks.append(.center("Phiếu bán hàng — không phải hóa đơn điện tử thuế.", .small))
        blocks.append(.center("Mã đối soát: \(receipt.order.displayOrderCode)", .small))
        return blocks
    }

    static func wrappedLines(_ text: String, font: UIFont, maxWidth: CGFloat) -> [String] {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        func width(_ value: String) -> CGFloat { (value as NSString).size(withAttributes: attrs).width }
        var lines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var current = ""
            for rawWord in paragraph.split(separator: " ") {
                var word = String(rawWord)
                while width(word) > maxWidth, word.count > 1 {
                    var prefix = ""
                    for character in word {
                        if width(prefix + String(character)) > maxWidth { break }
                        prefix.append(character)
                    }
                    if prefix.isEmpty { prefix = String(word.prefix(1)) }
                    if !current.isEmpty { lines.append(current); current = "" }
                    lines.append(prefix)
                    word = String(word.dropFirst(prefix.count))
                }
                if current.isEmpty {
                    current = word
                } else if width(current + " " + word) <= maxWidth {
                    current += " " + word
                } else {
                    lines.append(current)
                    current = word
                }
            }
            lines.append(current)
        }
        return lines.isEmpty ? [""] : lines
    }

    /// Hàng nhãn/giá trị xếp chồng khi giá trị phải chiếm quá nửa chiều rộng nội dung,
    /// để nhãn không bị ép và không nội dung nào chạm mép giấy ở mọi khổ 58/80mm.
    static func rowStacks(rightWidth: CGFloat, contentWidth: CGFloat) -> Bool {
        rightWidth > contentWidth * 0.52
    }

    static func height(blocks: [ReceiptLayoutBlock], metrics: ReceiptLayoutMetrics) -> CGFloat {
        var height: CGFloat = metrics.padding * 2
        let contentWidth = metrics.width - metrics.padding * 2
        for block in blocks {
            switch block {
            case .center(let text, let style), .wrapped(let text, let style):
                height += CGFloat(wrappedLines(text, font: metrics.font(style), maxWidth: contentWidth).count) * metrics.lineHeight(style)
            case .row(let left, let right, let style):
                let font = metrics.font(style)
                let rightWidth = (right as NSString).size(withAttributes: [.font: font]).width
                if rowStacks(rightWidth: rightWidth, contentWidth: contentWidth) {
                    // Giá trị phải quá dài: xếp chồng, nhãn trước rồi giá trị xuống dòng căn phải.
                    let count = wrappedLines(left, font: font, maxWidth: contentWidth).count
                        + wrappedLines(right, font: font, maxWidth: contentWidth).count
                    height += CGFloat(count) * metrics.lineHeight(style)
                } else {
                    let leftWidth = contentWidth - rightWidth - 12
                    height += CGFloat(wrappedLines(left, font: font, maxWidth: leftWidth).count) * metrics.lineHeight(style)
                }
            case .divider:
                height += metrics.lineHeight(.body) * 0.75
            case .spacer(let value):
                height += value
            case .qr:
                height += metrics.qrSize + metrics.lineHeight(.small)
            }
        }
        return height
    }

    /// Chữ chìm trên phiếu đã chốt: đơn đã thanh toán "ĐÃ THANH TOÁN", đơn hủy "ĐÃ HỦY".
    /// Phiếu thanh toán chưa thanh toán không có chữ chìm — nơi đó hiện QR để khách quét.
    static func watermarkText(receipt: Receipt) -> String? {
        if receipt.isPaymentSlip { return nil }
        return receipt.order.status == .cancelled ? "ĐÃ HỦY" : "ĐÃ THANH TOÁN"
    }

    static func draw(blocks: [ReceiptLayoutBlock], metrics: ReceiptLayoutMetrics, watermark: String? = nil) {
        let contentWidth = metrics.width - metrics.padding * 2
        var y = metrics.padding
        if let watermark, let context = UIGraphicsGetCurrentContext() {
            // Chữ chìm chéo vẽ trước, nằm dưới chữ chính: xám nhạt nên trên giấy nhiệt
            // raster dithering biến thành chấm mờ, đọc được mà không che nội dung.
            let totalHeight = height(blocks: blocks, metrics: metrics)
            context.saveGState()
            context.translateBy(x: metrics.width / 2, y: totalHeight * 0.48)
            context.rotate(by: -0.42)
            let fontSize = metrics.width / 6.2
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
                // 0.62 cho mật độ điểm Bayer ~37%: đủ rõ trên giấy nhiệt đen trắng
                // (0.74 chỉ ~25% điểm, trên giả lập trông như mất watermark),
                // vẫn nhẹ hơn chữ đen nên không che số tiền/mã đơn/QR.
                .foregroundColor: UIColor(white: 0.62, alpha: 1),
            ]
            let textSize = (watermark as NSString).size(withAttributes: attrs)
            (watermark as NSString).draw(at: CGPoint(x: -textSize.width / 2, y: -textSize.height / 2),
                                         withAttributes: attrs)
            context.restoreGState()
        }
        func attrs(_ style: ReceiptTextStyle) -> [NSAttributedString.Key: Any] {
            [.font: metrics.font(style), .foregroundColor: UIColor.black]
        }
        for block in blocks {
            switch block {
            case .center(let text, let style):
                for line in wrappedLines(text, font: metrics.font(style), maxWidth: contentWidth) {
                    let size = (line as NSString).size(withAttributes: attrs(style))
                    (line as NSString).draw(at: CGPoint(x: metrics.padding + max(0, (contentWidth - size.width) / 2), y: y), withAttributes: attrs(style))
                    y += metrics.lineHeight(style)
                }
            case .wrapped(let text, let style):
                for line in wrappedLines(text, font: metrics.font(style), maxWidth: contentWidth) {
                    (line as NSString).draw(at: CGPoint(x: metrics.padding, y: y), withAttributes: attrs(style))
                    y += metrics.lineHeight(style)
                }
            case .row(let left, let right, let style):
                let font = metrics.font(style)
                let rightSize = (right as NSString).size(withAttributes: attrs(style))
                if rowStacks(rightWidth: rightSize.width, contentWidth: contentWidth) {
                    // Giá trị phải quá dài: nhãn một phần, giá trị xuống dòng căn phải, không cắt mép.
                    for line in wrappedLines(left, font: font, maxWidth: contentWidth) {
                        (line as NSString).draw(at: CGPoint(x: metrics.padding, y: y), withAttributes: attrs(style))
                        y += metrics.lineHeight(style)
                    }
                    for line in wrappedLines(right, font: font, maxWidth: contentWidth) {
                        let size = (line as NSString).size(withAttributes: attrs(style))
                        (line as NSString).draw(at: CGPoint(x: metrics.width - metrics.padding - size.width, y: y), withAttributes: attrs(style))
                        y += metrics.lineHeight(style)
                    }
                } else {
                    let leftWidth = contentWidth - rightSize.width - 12
                    let lines = wrappedLines(left, font: font, maxWidth: leftWidth)
                    for line in lines {
                        (line as NSString).draw(at: CGPoint(x: metrics.padding, y: y), withAttributes: attrs(style))
                        y += metrics.lineHeight(style)
                    }
                    let rightY = y - CGFloat(lines.count) * metrics.lineHeight(style)
                    (right as NSString).draw(at: CGPoint(x: metrics.width - metrics.padding - rightSize.width, y: rightY), withAttributes: attrs(style))
                }
            case .divider:
                let lineY = y + metrics.lineHeight(.body) * 0.35
                UIColor.black.setStroke()
                let path = UIBezierPath()
                path.move(to: CGPoint(x: metrics.padding, y: lineY))
                path.addLine(to: CGPoint(x: metrics.width - metrics.padding, y: lineY))
                path.lineWidth = 1
                path.stroke()
                y += metrics.lineHeight(.body) * 0.75
            case .spacer(let value):
                y += value
            case .qr(let payload):
                if let qr = LabelRenderer.qrImage(code: payload, size: metrics.qrSize * 3) {
                    let x = (metrics.width - metrics.qrSize) / 2
                    qr.draw(in: CGRect(x: x, y: y, width: metrics.qrSize, height: metrics.qrSize))
                }
                y += metrics.qrSize + metrics.lineHeight(.small)
            }
        }
    }
}

enum ReceiptTemplate {
    /// Số ký tự mỗi dòng ở chế độ chữ gốc theo vùng in dot (font A của máy in nhiệt):
    /// 384 dot → 32 ký tự, 512 → 38, 576 → 42.
    static func nativeCharWidth(printDots: Int64) -> Int {
        switch printDots {
        case 576: return 42
        case 512: return 38
        default: return 32
        }
    }

    /// Dòng văn bản cho máy in native: luôn xuống dòng theo độ rộng, không cắt tiền/mã đơn.
    static func textLines(receipt: Receipt, printDots: Int64) -> [String] {
        let width = nativeCharWidth(printDots: printDots)
        func wrap(_ text: String, _ maxWidth: Int) -> [String] {
            var lines: [String] = []
            for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
                var current = ""
                for rawWord in paragraph.split(separator: " ") {
                    var word = String(rawWord)
                    while word.count > maxWidth {
                        if !current.isEmpty { lines.append(current); current = "" }
                        lines.append(String(word.prefix(maxWidth)))
                        word = String(word.dropFirst(maxWidth))
                    }
                    if current.isEmpty { current = word }
                    else if current.count + 1 + word.count <= maxWidth { current += " " + word }
                    else { lines.append(current); current = word }
                }
                lines.append(current)
            }
            return lines
        }
        func centered(_ text: String) -> [String] {
            wrap(text, width).map { line in
                let pad = max(0, (width - line.count) / 2)
                return String(repeating: " ", count: pad) + line
            }
        }
        func row(_ left: String, _ right: String) -> [String] {
            if right.count + 1 + 10 > width {
                // Giá trị phải quá dài: nhãn một phần, giá trị xuống dòng căn phải.
                return wrap(left, width) + wrap(right, width).map { line in
                    String(repeating: " ", count: max(0, width - line.count)) + line
                }
            }
            let leftWidth = width - right.count - 1
            var lines = wrap(left, leftWidth)
            if lines.isEmpty { lines = [""] }
            let last = lines.removeLast()
            let space = max(1, width - last.count - right.count)
            lines.append(last + String(repeating: " ", count: space) + right)
            return lines
        }
        var lines: [String] = []
        for block in ReceiptLayout.blocks(receipt: receipt) {
            switch block {
            case .center(let text, _): lines.append(contentsOf: centered(text))
            case .wrapped(let text, _): lines.append(contentsOf: wrap(text, width))
            case .row(let left, let right, _): lines.append(contentsOf: row(left, right))
            case .divider: lines.append(String(repeating: "-", count: width))
            case .spacer: lines.append("")
            case .qr:
                lines.append(contentsOf: centered("[Mã VietQR in kèm]"))
            }
        }
        // Chế độ chữ gốc không có chữ chìm như bitmap: đóng dấu trạng thái bằng dòng chữ rõ,
        // đặt trước vạch phân cách cuối (trên lời cảm ơn) giống bản Android.
        if !receipt.isPaymentSlip {
            let stamp = receipt.order.status == .cancelled ? "*** ĐÃ HỦY ***" : "*** ĐÃ THANH TOÁN ***"
            let divider = String(repeating: "-", count: width)
            if let dividerIndex = lines.lastIndex(of: divider) {
                lines.insert(contentsOf: centered(stamp), at: dividerIndex)
            } else {
                lines.append(contentsOf: centered(stamp))
            }
        }
        return lines
    }

    /// Bitmap nhiệt: đo chữ thật theo pixel nên số tiền và dòng cuối không bị cắt ở mép phải.
    /// Dựng đúng vùng in dot của hồ sơ máy (384/512/576) ở tỉ lệ 1:1; lề an toàn giữ
    /// nội dung trong vùng in thật của đầu in để mép giấy lệch nhẹ cũng không mất chữ.
    static func bitmap(receipt: Receipt, printDots: Int64) -> UIImage {
        let width = CGFloat(printDots)
        // Bảng metric theo vùng in: 384/576 giữ nguyên giá trị đã kiểm chứng, 512 nội suy giữa hai khổ.
        let metrics: ReceiptLayoutMetrics
        switch printDots {
        case 576:
            metrics = ReceiptLayoutMetrics(width: width, padding: 28, titleSize: 28, headingSize: 24,
                                           bodySize: 22, smallSize: 18, qrSize: 280)
        case 512:
            metrics = ReceiptLayoutMetrics(width: width, padding: 24, titleSize: 26, headingSize: 23,
                                           bodySize: 21, smallSize: 17, qrSize: 250)
        default:
            metrics = ReceiptLayoutMetrics(width: width, padding: 20, titleSize: 23, headingSize: 21,
                                           bodySize: 19, smallSize: 16, qrSize: 220)
        }
        let blocks = ReceiptLayout.blocks(receipt: receipt)
        let height = ReceiptLayout.height(blocks: blocks, metrics: metrics)
        let size = CGSize(width: width, height: height)
        // Bắt buộc scale = 1: mặc định UIGraphicsImageRenderer dùng tỉ lệ màn hình (2x/3x),
        // ảnh raster sẽ rộng gấp 2–3 lần khổ giấy (576 điểm) và máy in cắt mất mép phải.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ReceiptLayout.draw(blocks: blocks, metrics: metrics, watermark: ReceiptLayout.watermarkText(receipt: receipt))
        }
    }
}

enum ReceiptPDFRenderer {
    static func pdfData(receipt: Receipt) -> Data {
        let metrics = ReceiptLayoutMetrics(width: 420, padding: 28, titleSize: 21, headingSize: 16,
                                           bodySize: 12.5, smallSize: 10.5, qrSize: 190)
        let blocks = ReceiptLayout.blocks(receipt: receipt)
        let height = max(320, ReceiptLayout.height(blocks: blocks, metrics: metrics))
        let pageRect = CGRect(x: 0, y: 0, width: metrics.width, height: height)
        return UIGraphicsPDFRenderer(bounds: pageRect).pdfData { ctx in
            ctx.beginPage()
            UIColor.white.setFill()
            ctx.fill(pageRect)
            ReceiptLayout.draw(blocks: blocks, metrics: metrics, watermark: ReceiptLayout.watermarkText(receipt: receipt))
        }
    }
}

// MARK: - Driver ESC/POS

enum ESCPOSDriver {
    static let initialize: [UInt8] = [0x1B, 0x40]
    static let cutPaper: [UInt8] = [0x1D, 0x56, 0x42, 0x00]
    static let feedLines: [UInt8] = [0x1B, 0x64, 0x03]

    /// Ngưỡng chấm đen theo ma trận Bayer 4x4: đen/trắng thuần giữ nguyên,
    /// xám (chữ chìm ĐÃ THANH TOÁN, viền chữ khử răng cưa) thành chấm mờ đều.
    static func isBlackDot(gray: UInt8, x: Int, y: Int) -> Bool {
        let bayer: [[Int]] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
        let threshold = (Double(bayer[y % 4][x % 4]) + 0.5) / 16.0 * 255.0
        return Double(gray) < threshold
    }

    /// Số dòng tối đa mỗi khối GS v 0. 128 dòng nằm dưới giới hạn chiều cao khối của
    /// nhiều bộ giải mã/máy in (một số máy cắt khối cao hơn 128–255 dòng, phần byte
    /// thừa bị hiểu thành lệnh/chữ → ký tự rác cuối phiếu). yH luôn 0 nên bộ giải mã
    /// bỏ qua yH vẫn đọc đúng từng khối.
    static let rasterBandRows = 128

    /// Mã hóa raster bitmap đơn sắc: GS v 0 theo khối, stream tối thiểu
    /// (ESC @ + GS v 0 + ESC d + GS V). Không gửi GS P/GS L/GS W: ba lệnh này
    /// chỉ lặp lại mặc định của máy in (đơn vị 203dpi, lề 0, vùng in tối đa),
    /// nhưng bộ giải mã/giả lập không biết chúng sẽ hiểu byte tham số thành
    /// dữ liệu in gây ký tự rác (bằng chứng: repro4.py, decoder tối thiểu lọt
    /// 6 byte rác với stream cũ, 0 byte với stream tối thiểu). Chiều rộng
    /// raster nằm ngay trong header GS v 0 (xL/xH) nên máy in không cần GS W.
    static func rasterData(image: UIImage) -> Data {
        guard let cg = image.cgImage else { return Data() }
        let width = cg.width
        let height = cg.height
        let bytesPerRow = (width + 7) / 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return Data() }
        #if DEBUG
        exportDebugReceiptImage(image, width: width, height: height, bytesPerRow: bytesPerRow)
        #endif
        var out = Data()
        out.append(contentsOf: initialize)
        var y = 0
        while y < height {
            let rows = min(rasterBandRows, height - y)
            // GS v 0 m xL xH yL yH
            out.append(contentsOf: [0x1D, 0x76, 0x30, 0x00,
                                    UInt8(bytesPerRow & 0xFF), UInt8((bytesPerRow >> 8) & 0xFF),
                                    UInt8(rows & 0xFF), UInt8((rows >> 8) & 0xFF)])
            for row in y..<(y + rows) {
                for byteIndex in 0..<bytesPerRow {
                    var byte: UInt8 = 0
                    for bit in 0..<8 {
                        let x = byteIndex * 8 + bit
                        if x < width, isBlackDot(gray: pixels[row * width + x], x: x, y: row) {
                            byte |= UInt8(0x80 >> bit)
                        }
                    }
                    out.append(byte)
                }
            }
            y += rows
        }
        out.append(contentsOf: feedLines)
        out.append(contentsOf: cutPaper)
        return out
    }

    #if DEBUG
    /// Xuất ảnh phiếu trước khi mã hóa ESC/POS (chỉ bản Debug) để đối chiếu
    /// ảnh nguồn với bản in: Documents/DebugReceipts/receipt-<ms>.png, giữ 20 file mới nhất.
    private static func exportDebugReceiptImage(_ image: UIImage, width: Int, height: Int, bytesPerRow: Int) {
        let log = Logger(subsystem: "com.tuanid.quaytaphoa.app", category: "ReceiptDebug")
        let blocks = (height + rasterBandRows - 1) / rasterBandRows
        log.info("Ảnh phiếu trước mã hóa: \(width) dot, \(bytesPerRow) byte/dòng, cao \(height) dot, \(blocks) khối GS v 0")
        guard let png = image.pngData(),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let dir = documents.appendingPathComponent("DebugReceipts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("receipt-\(TimeUtil.nowMs()).png")
        do {
            try png.write(to: file, options: .atomic)
            log.info("Đã xuất ảnh phiếu Debug: \(file.lastPathComponent, privacy: .public)")
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "png" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }) ?? []
            for old in files.dropLast(20) { try? FileManager.default.removeItem(at: old) }
        } catch {
            log.error("Xuất ảnh phiếu Debug thất bại: \(String(describing: error), privacy: .public)")
        }
    }
    #endif

    /// Văn bản thuần cho máy in hỗ trợ codepage tiếng Việt (native). Mặc định app dùng bitmap.
    static func textData(lines: [String]) -> Data {
        var out = Data()
        out.append(contentsOf: initialize)
        for line in lines {
            out.append(Data(line.utf8))
            out.append(contentsOf: [0x0A])
        }
        out.append(contentsOf: feedLines)
        out.append(contentsOf: cutPaper)
        return out
    }

    /// QR ESC/POS gốc (GS ( k), dùng cho chế độ chữ native; bitmap đã chứa QR trong ảnh.
    static func qrData(payload: String) -> Data {
        var out = Data()
        out.append(contentsOf: [0x1B, 0x61, 0x01]) // căn giữa
        out.append(contentsOf: [0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00]) // model 2
        out.append(contentsOf: [0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x08]) // cỡ module 8
        out.append(contentsOf: [0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31]) // sửa lỗi M
        let bytes = [UInt8](payload.utf8)
        let storeLength = bytes.count + 3
        out.append(contentsOf: [0x1D, 0x28, 0x6B, UInt8(storeLength & 0xFF), UInt8((storeLength >> 8) & 0xFF), 0x31, 0x50, 0x30])
        out.append(contentsOf: bytes)
        out.append(contentsOf: [0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]) // in QR
        out.append(contentsOf: [0x1B, 0x61, 0x00]) // căn trái
        out.append(contentsOf: [0x0A])
        return out
    }

    static func printData(receipt: Receipt, profile: PrinterProfile) -> Data {
        if profile.encodingFallback == "native" {
            var out = Data()
            out.append(contentsOf: initialize)
            for line in ReceiptTemplate.textLines(receipt: receipt, printDots: profile.resolvedPrintDots) {
                if line.contains("[Mã VietQR in kèm]"), let payload = receipt.order.vietQrPayload {
                    out.append(qrData(payload: payload))
                } else {
                    out.append(Data(line.utf8))
                    out.append(contentsOf: [0x0A])
                }
            }
            out.append(contentsOf: feedLines)
            out.append(contentsOf: cutPaper)
            return out
        }
        return rasterData(image: ReceiptTemplate.bitmap(receipt: receipt, printDots: profile.resolvedPrintDots))
    }

    /// Phiếu in thử (S23): dùng cùng layout phiếu thật, dựng như đơn ĐÃ THANH TOÁN
    /// để thấy cả chữ chìm ĐÃ THANH TOÁN trên bản in thử.
    static func testData(shopName: String, profile: PrinterProfile) -> Data {
        let now = TimeUtil.nowMs()
        let businessDate = TimeUtil.businessDate(timezoneId: "Asia/Ho_Chi_Minh")
        let order = Order(shopId: profile.shopId, deviceId: "printer-test", receiptNumber: 1,
                          orderCode: OrderCode.make(businessDate: businessDate, counterCode: "Q01", dailySequence: 1),
                          counterCode: "Q01", dailySequence: 1,
                          subtotalVnd: 57_500, discountVnd: 2_500, totalVnd: 55_000,
                          paymentMethod: .vietqr, customerName: "Khách in thử",
                          paymentReference: "IN-THU-MAY-IN", vietQrPayload: "QUAYTAPHOA-TEST-PRINT",
                          paymentBankName: "Máy in thử", paymentAccountName: "QUAY TAP HOA",
                          paymentAccountLast4: "0000",
                          checkoutAttemptId: "printer-test", createdAtUtc: now, businessDate: businessDate)
        let receipt = Receipt(shopName: shopName, shopTimezone: "Asia/Ho_Chi_Minh",
                              counterName: "Quầy Q01 (máy này)", order: order,
                              lines: [
                                OrderLine(orderId: order.id, productId: nil, productNameSnapshot: "Mì Hảo Hảo",
                                          barcodeSnapshot: "000001", unitPriceVnd: 4_500, quantity: 5, lineTotalVnd: 22_500),
                                OrderLine(orderId: order.id, productId: nil, productNameSnapshot: "Coca-Cola",
                                          barcodeSnapshot: "000002", unitPriceVnd: 10_000, quantity: 2, lineTotalVnd: 20_000),
                                OrderLine(orderId: order.id, productId: nil, productNameSnapshot: "Oreo",
                                          barcodeSnapshot: "000003", unitPriceVnd: 15_000, quantity: 1, lineTotalVnd: 15_000),
                              ], isPaymentSlip: false)
        if profile.encodingFallback == "bitmap" {
            return rasterData(image: testImage(shopName: shopName, profile: profile))
        }
        return printData(receipt: receipt, profile: profile)
    }

    /// Ảnh phiếu in thử (đã kèm thước căn mép) — nguồn của testData ở chế độ bitmap;
    /// bản Debug dùng để chia sẻ ảnh trước mã hóa đối chiếu với bản in.
    static func testImage(shopName: String, profile: PrinterProfile) -> UIImage {
        let now = TimeUtil.nowMs()
        let businessDate = TimeUtil.businessDate(timezoneId: "Asia/Ho_Chi_Minh")
        let order = Order(shopId: profile.shopId, deviceId: "printer-test", receiptNumber: 1,
                          orderCode: OrderCode.make(businessDate: businessDate, counterCode: "Q01", dailySequence: 1),
                          counterCode: "Q01", dailySequence: 1,
                          subtotalVnd: 57_500, discountVnd: 2_500, totalVnd: 55_000,
                          paymentMethod: .vietqr, customerName: "Khách in thử",
                          paymentReference: "IN-THU-MAY-IN", vietQrPayload: "QUAYTAPHOA-TEST-PRINT",
                          paymentBankName: "Máy in thử", paymentAccountName: "QUAY TAP HOA",
                          paymentAccountLast4: "0000",
                          checkoutAttemptId: "printer-test", createdAtUtc: now, businessDate: businessDate)
        let receipt = Receipt(shopName: shopName, shopTimezone: "Asia/Ho_Chi_Minh",
                              counterName: "Quầy Q01 (máy này)", order: order,
                              lines: [
                                OrderLine(orderId: order.id, productId: nil, productNameSnapshot: "Mì Hảo Hảo",
                                          barcodeSnapshot: "000001", unitPriceVnd: 4_500, quantity: 5, lineTotalVnd: 22_500),
                                OrderLine(orderId: order.id, productId: nil, productNameSnapshot: "Coca-Cola",
                                          barcodeSnapshot: "000002", unitPriceVnd: 10_000, quantity: 2, lineTotalVnd: 20_000),
                                OrderLine(orderId: order.id, productId: nil, productNameSnapshot: "Oreo",
                                          barcodeSnapshot: "000003", unitPriceVnd: 15_000, quantity: 1, lineTotalVnd: 15_000),
                              ], isPaymentSlip: false)
        let image = ReceiptTemplate.bitmap(receipt: receipt, printDots: profile.resolvedPrintDots)
        return fitRulerImage(base: image, profile: profile)
    }

    /// Dải thước căn mép ở đầu phiếu in thử: hai vạch hai đầu trùng mép nội dung.
    /// Vạch nào bị cắt khỏi giấy thì khổ giấy đang chọn chưa khớp máy in.
    static func fitRulerImage(base: UIImage, profile: PrinterProfile) -> UIImage {
        guard let cg = base.cgImage else { return base }
        let width = CGFloat(cg.width)
        let stripHeight: CGFloat = 52
        let size = CGSize(width: width, height: CGFloat(cg.height) + stripHeight)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            base.draw(at: CGPoint(x: 0, y: stripHeight))
            let padding: CGFloat = profile.resolvedPrintDots >= 576 ? 28 : (profile.resolvedPrintDots >= 512 ? 24 : 20)
            let lineY: CGFloat = 30
            UIColor.black.setStroke()
            let ruler = UIBezierPath()
            ruler.move(to: CGPoint(x: padding, y: lineY))
            ruler.addLine(to: CGPoint(x: width - padding, y: lineY))
            ruler.move(to: CGPoint(x: padding, y: lineY - 8))
            ruler.addLine(to: CGPoint(x: padding, y: lineY + 8))
            ruler.move(to: CGPoint(x: width - padding, y: lineY - 8))
            ruler.addLine(to: CGPoint(x: width - padding, y: lineY + 8))
            ruler.lineWidth = 2
            ruler.stroke()
            let label = "Khổ \(profile.paperWidthMm)mm · vùng in \(profile.resolvedPrintDots) dot — hai vạch phải nằm trọn trên giấy"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: profile.paperWidthMm >= 80 ? 17 : 15, weight: .semibold),
                .foregroundColor: UIColor.black,
            ]
            let labelSize = (label as NSString).size(withAttributes: attrs)
            (label as NSString).draw(at: CGPoint(x: max(padding, (width - labelSize.width) / 2), y: 2),
                                     withAttributes: attrs)
        }
    }
}

// MARK: - Transport BLE

enum PrintTransportError: Error {
    case bluetoothUnavailable
    case printerNotFound
    case writeFailed
    /// Hết thời gian chờ khi đang kết nối, chưa gửi byte nào: an toàn thử máy in khác.
    case connectTimeout
    /// Hết thời gian chờ sau khi đã bắt đầu gửi: có thể đã in một phần, không tự thử máy khác.
    case timeout
    case invalidEndpoint
    case connectionFailed

    /// Câu báo lỗi cụ thể cho người dùng, tách rõ từng nguyên nhân để sửa đúng chỗ.
    func userMessage(profile: PrinterProfile) -> String {
        switch self {
        case .bluetoothUnavailable:
            return "Bluetooth đang tắt hoặc app chưa có quyền Bluetooth. Hãy bật Bluetooth và cấp quyền trong Cài đặt."
        case .printerNotFound:
            return "Không thấy máy in Bluetooth. Hãy bật máy in, đưa lại gần điện thoại và chọn lại trong Tìm máy in."
        case .writeFailed:
            return "Mất kết nối khi đang gửi dữ liệu in. Hãy kiểm tra giấy trên máy in trước khi in lại."
        case .connectTimeout:
            return profile.isLAN
                ? "Không kết nối được tới máy in \(profile.endpointDescription) (hết thời gian chờ kết nối). Kiểm tra máy in/giả lập đã mở và điện thoại cùng mạng Wi-Fi. Chưa có dữ liệu in nào được gửi."
                : "Không kết nối được tới máy in Bluetooth (hết thời gian chờ kết nối). Hãy kiểm tra máy in đã bật và ở gần điện thoại. Chưa có dữ liệu in nào được gửi."
        case .timeout:
            return profile.isLAN
                ? "Máy in không phản hồi sau khi đã gửi dữ liệu. Kiểm tra giấy trên máy in trước khi in lại; kiểm tra IP/cổng \(profile.endpointDescription) và cùng mạng Wi-Fi."
                : "Máy in Bluetooth không phản hồi sau khi đã gửi dữ liệu. Hãy kiểm tra giấy trên máy in trước khi in lại."
        case .invalidEndpoint:
            return "Địa chỉ IP hoặc cổng chưa đúng. Kiểm tra lại IP của máy in/giả lập và cổng 9100."
        case .connectionFailed:
            return "Không kết nối được tới \(profile.endpointDescription). Kiểm tra máy in/giả lập đã mở và điện thoại cùng mạng Wi-Fi."
        }
    }
}

/// Máy in LAN tìm thấy qua Bonjour (mDNS): tên hiển thị + host/cổng để in TCP 9100.
struct DiscoveredLANPrinter: Identifiable, Hashable {
    var name: String
    var host: String
    var port: Int64
    var serviceType: String = ""
    var id: String { "\(host):\(port)" }
}

/// Trạng thái quét máy in mạng để giao diện phân biệt "đang quét" với lỗi quyền/không quét được.
enum LANPrinterDiscoveryState: Equatable {
    case searching
    case failed(String)
}

/// Quét máy in mạng qua Bonjour bằng NWBrowser: _pdl-datastream (RAW 9100), _ipp, _printer.
///
/// Mỗi loại dịch vụ cần một NWBrowser riêng — một browser chỉ chạy một lần quét tại một thời điểm,
/// gọi quét loại thứ hai trên cùng browser sẽ hủy lần quét trước (đây là nguyên nhân bản cũ
/// dùng NetServiceBrowser chỉ còn thấy _printer._tcp và bỏ sót máy đăng ký _pdl-datastream._tcp).
/// Máy tìm thấy được resolve ra hostname/cổng rồi mới đưa vào danh sách; không lọc theo TXT record
/// hay hãng nên giả lập/máy in thiếu TXT vẫn hiện. Giả lập không quảng bá Bonjour vẫn nhập IP tay được.
@MainActor
final class LANPrinterDiscovery: NSObject, NetServiceDelegate {
    static let serviceTypes = ["_pdl-datastream._tcp", "_ipp._tcp", "_printer._tcp"]

    private let log = Logger(subsystem: "com.tuanid.quaytaphoa.app", category: "PrinterDiscovery")
    private var browsers: [NWBrowser] = []
    private var resolving: [NetService] = []
    /// Khóa "tên|loại" của dịch vụ đã đưa vào danh sách, để gỡ khi dịch vụ biến mất.
    private var announced: [String: DiscoveredLANPrinter] = [:]

    var onFound: ((DiscoveredLANPrinter) -> Void)?
    var onRemoved: ((DiscoveredLANPrinter) -> Void)?
    var onStateChange: ((LANPrinterDiscoveryState) -> Void)?

    func start() {
        stop()
        announced.removeAll()
        onStateChange?(.searching)
        for type in Self.serviceTypes {
            let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: NWParameters())
            // Handler của NWBrowser là nonisolated nhưng browser chạy trên hàng đợi chính
            // (start(queue: .main)) nên assumeIsolated là đúng và giữ thứ tự sự kiện.
            browser.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    self?.handleState(state, type: type)
                }
            }
            browser.browseResultsChangedHandler = { [weak self] _, changes in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    for change in changes {
                        switch change {
                        case .added(let result):
                            self.handleAdded(result)
                        case .removed(let result):
                            self.handleRemoved(result)
                        default:
                            break
                        }
                    }
                }
            }
            browsers.append(browser)
            log.info("Bắt đầu quét Bonjour \(type, privacy: .public)")
            browser.start(queue: .main)
        }
    }

    func stop() {
        browsers.forEach { $0.cancel() }
        browsers.removeAll()
        resolving.forEach { $0.stop() }
        resolving.removeAll()
    }

    private func handleState(_ state: NWBrowser.State, type: String) {
        switch state {
        case .ready:
            log.info("Quét Bonjour \(type, privacy: .public) sẵn sàng")
        case .waiting(let error):
            log.error("Quét Bonjour \(type, privacy: .public) đang chờ: \(String(describing: error), privacy: .public)")
            onStateChange?(.failed("Không quét được mạng cục bộ. Hãy kiểm tra quyền Mạng cục bộ của app trong Cài đặt và Wi-Fi của điện thoại."))
        case .failed(let error):
            log.error("Quét Bonjour \(type, privacy: .public) thất bại: \(String(describing: error), privacy: .public)")
            onStateChange?(.failed("Không quét được mạng cục bộ. Hãy kiểm tra quyền Mạng cục bộ của app trong Cài đặt và Wi-Fi của điện thoại."))
        case .cancelled:
            log.info("Quét Bonjour \(type, privacy: .public) đã dừng")
        default:
            break
        }
    }

    private func handleAdded(_ result: NWBrowser.Result) {
        guard case .service(let name, let type, let domain, _) = result.endpoint else { return }
        log.info("Thấy dịch vụ Bonjour \(name, privacy: .public) (\(type, privacy: .public))")
        let service = NetService(domain: domain, type: type, name: name)
        service.delegate = self
        resolving.append(service)
        service.schedule(in: .main, forMode: .default)
        service.resolve(withTimeout: 5)
    }

    private func handleRemoved(_ result: NWBrowser.Result) {
        guard case .service(let name, let type, _, _) = result.endpoint else { return }
        log.info("Dịch vụ Bonjour biến mất: \(name, privacy: .public) (\(type, privacy: .public))")
        if let printer = announced.removeValue(forKey: "\(name)|\(Self.normalizedType(type))") {
            onRemoved?(printer)
        }
    }

    private func announce(name: String, type: String, host: String, port: Int64) {
        let normalized = Self.normalizedType(type)
        let printer = DiscoveredLANPrinter(name: name, host: host, port: port, serviceType: normalized)
        announced["\(name)|\(normalized)"] = printer
        log.info("Đã resolve \(name, privacy: .public) → \(host, privacy: .public):\(port)")
        onFound?(printer)
    }

    /// Cổng in ESC/POS thô: _pdl-datastream dùng đúng cổng đã đăng ký (thường 9100);
    /// _ipp/_printer quảng bá cổng IPP/LPD không nhận ESC/POS thô nên dùng 9100.
    nonisolated static func printPort(serviceType: String, resolvedPort: Int) -> Int64 {
        if normalizedType(serviceType) == "_pdl-datastream._tcp", resolvedPort > 0 {
            return Int64(resolvedPort)
        }
        return 9100
    }

    /// NetService.type có dấu chấm cuối ("_ipp._tcp."), NWBrowser thì không — chuẩn hóa để khớp khóa.
    nonisolated static func normalizedType(_ type: String) -> String {
        type.hasSuffix(".") ? String(type.dropLast()) : type
    }

    // Delegate NetService gọi trên main run loop (đã schedule vào RunLoop.main);
    // nonisolated + assumeIsolated để hết warning conformance của Swift concurrency.
    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        MainActor.assumeIsolated {
            defer { finishResolving(sender) }
            guard let hostName = sender.hostName else {
                log.error("Resolve \(sender.name, privacy: .public) không có hostname")
                return
            }
            let host = hostName.hasSuffix(".") ? String(hostName.dropLast()) : hostName
            announce(name: sender.name, type: sender.type, host: host,
                     port: Self.printPort(serviceType: sender.type, resolvedPort: sender.port))
        }
    }

    nonisolated func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        MainActor.assumeIsolated {
            defer { finishResolving(sender) }
            log.error("Resolve \(sender.name, privacy: .public) (\(sender.type, privacy: .public)) thất bại: \(String(describing: errorDict), privacy: .public); thử kết nối trực tiếp tới service endpoint")
            resolveViaConnection(name: sender.name, type: sender.type, domain: sender.domain)
        }
    }

    private func finishResolving(_ service: NetService) {
        service.remove(from: .main, forMode: .default)
        resolving.removeAll { $0 === service }
    }

    /// Dự phòng khi NetService không resolve được: kết nối tới service endpoint để lấy IP/cổng thật.
    /// Mọi cập nhật trạng thái đều qua MainActor (hộp trạng thái ResolveConnectionState)
    /// để handler nonisolated của NWConnection không chạm trực tiếp dữ liệu MainActor.
    private func resolveViaConnection(name: String, type: String, domain: String) {
        let endpoint = NWEndpoint.service(name: name, type: type, domain: domain, interface: nil)
        let connection = NWConnection(to: endpoint, using: .tcp)
        let resolveState = ResolveConnectionState()
        connection.stateUpdateHandler = { [weak self] connState in
            Task { @MainActor in
                guard let self, !resolveState.finished else { return }
                switch connState {
                case .ready:
                    resolveState.finished = true
                    let remote = connection.currentPath?.remoteEndpoint
                    connection.cancel()
                    if case .hostPort(let host, let port) = remote {
                        let hostText: String
                        switch host {
                        case .name(let hostName, _): hostText = hostName
                        case .ipv4(let address): hostText = "\(address)"
                        case .ipv6(let address): hostText = "\(address)"
                        @unknown default: hostText = "\(host)"
                        }
                        let printer = DiscoveredLANPrinter(
                            name: name, host: hostText,
                            port: Self.printPort(serviceType: type, resolvedPort: Int(port.rawValue)),
                            serviceType: type)
                        self.announced["\(name)|\(Self.normalizedType(type))"] = printer
                        self.log.info("Resolve qua kết nối \(name, privacy: .public) → \(printer.host, privacy: .public):\(printer.port)")
                        self.onFound?(printer)
                    } else {
                        self.log.error("Không resolve được \(name, privacy: .public) (\(type, privacy: .public)) bằng cả NetService lẫn kết nối trực tiếp")
                    }
                case .failed, .cancelled:
                    resolveState.finished = true
                    connection.cancel()
                    self.log.error("Không resolve được \(name, privacy: .public) (\(type, privacy: .public)) bằng cả NetService lẫn kết nối trực tiếp")
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self, !resolveState.finished else { return }
            resolveState.finished = true
            connection.cancel()
            self.log.error("Resolve \(name, privacy: .public) (\(type, privacy: .public)) quá thời gian chờ 5 giây")
        }
    }

    /// Hộp trạng thái cho một lần resolve qua kết nối; chỉ chạm trên MainActor.
    @MainActor
    private final class ResolveConnectionState {
        var finished = false
    }
}

/// Transport BLE: quét, kết nối, ghi theo chunk. Kết quả "sent" chỉ khi mọi chunk ghi thành công
/// với response; mất kết nối giữa chừng → unknown (không tự gửi lại).
@MainActor
final class BLEPrinterTransport: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var centralStorage: CBCentralManager?
    private var central: CBCentralManager {
        if let centralStorage { return centralStorage }
        let created = CBCentralManager(delegate: self, queue: .main)
        centralStorage = created
        return created
    }
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var pendingData: Data?
    private var completion: ((Result<Void, PrintTransportError>) -> Void)?
    private var connectTimeout: Task<Void, Never>?
    /// Đã bắt đầu ghi byte đầu tiên chưa: timeout trước mốc này là lỗi kết nối (thử máy khác được),
    /// timeout sau mốc này là chưa rõ kết quả (có thể đã in một phần).
    private var didSendBytes = false
    /// Trạng thái ghi BLE theo nhịp: chỉ gửi chunk kế tiếp khi chunk trước đã được
    /// xác nhận (withResponse) hoặc peripheral sẵn sàng nhận thêm (withoutResponse).
    /// Ghi ồ ạt mọi chunk một lúc làm mất byte giữa luồng (chunk vượt MTU bị cắt,
    /// hàng đợi withoutResponse đầy bị rớt) → máy in mất đồng bộ, in ký tự rác.
    private var writeOffset = 0
    private var writeType: CBCharacteristicWriteType = .withResponse
    private var writeChunkSize = 20
    private var isWriting = false
    private var writeRanges: [Range<Int>] = []
    /// withoutResponse: đã xếp hết chunk vào hàng đợi CoreBluetooth nhưng chưa
    /// chắc byte cuối đã rời máy — chờ peripheralIsReady (hàng đợi rỗng) hoặc
    /// hết thời gian chờ xả rồi mới kết thúc, tránh hủy kết nối làm rớt đuôi phiếu.
    private var awaitingDrain = false
    private var writeTimer: Task<Void, Never>?

    /// Đặt lại hẹn giờ không tiến triển khi ghi: phiếu dài ở MTU nhỏ cần hơn
    /// 15 giây của pha kết nối; chỉ coi là kẹt khi 20 giây không chunk nào qua.
    private func resetWriteTimer() {
        writeTimer?.cancel()
        writeTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard let self, self.isWriting else { return }
            self.isWriting = false
            self.finish(.failure(self.didSendBytes ? .timeout : .writeFailed))
        }
    }

    /// Chia payload thành các khoảng ghi BLE: mỗi khoảng không vượt quá độ dài
    /// ghi tối đa của peripheral, phủ kín payload đúng một lần, theo thứ tự.
    /// Hàm thuần để test hồi quy lỗi mất byte do chunk vượt MTU.
    nonisolated static func bleChunkRanges(totalBytes: Int, maxWriteLength: Int) -> [Range<Int>] {
        guard totalBytes > 0 else { return [] }
        let size = max(1, maxWriteLength)
        var ranges: [Range<Int>] = []
        var offset = 0
        while offset < totalBytes {
            let end = min(offset + size, totalBytes)
            ranges.append(offset..<end)
            offset = end
        }
        return ranges
    }

    /// Service phổ biến của máy in ESC/POS BLE.
    static let knownServices = [
        CBUUID(string: "FFE0"), CBUUID(string: "18F0"), CBUUID(string: "FF00"),
        CBUUID(string: "49535343-FE7D-4AE5-8FA9-9FAFD205E455"),
    ]

    var onStateChange: ((CBManagerState) -> Void)?
    /// (peripheral, tên hiển thị, có khả năng là máy in). Thiết bị không giống máy in
    /// (MacBook, tai nghe, điện thoại…) bị đánh dấu false để màn tìm kiếm ẩn mặc định.
    var onDiscovered: ((CBPeripheral, String, Bool) -> Void)?
    /// Khi in tới một máy in đã lưu, chỉ kết nối đúng peripheral này.
    private var targetIdentifier: UUID?

    /// Nhận diện máy in BLE: quảng bá service máy in đã biết, hoặc tên chứa từ khóa máy in.
    /// Hàm thuần, nonisolated để test và mọi ngữ cảnh gọi được.
    nonisolated static func isLikelyPrinter(name: String?, advertisementData: [String: Any]) -> Bool {
        let knownServiceUUIDs: Set<String> = ["FFE0", "18F0", "FF00", "49535343-FE7D-4AE5-8FA9-9FAFD205E455"]
        if let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID],
           services.contains(where: { knownServiceUUIDs.contains($0.uuidString) }) {
            return true
        }
        guard let name, !name.isEmpty else { return false }
        let lowered = name.lowercased()
        let keywords = ["printer", "xprinter", "xp-", "pos-", "pos58", "pos80", "rpp", "mtp",
                        "gp-", "pt-", "thermal", "rongta", "hprt", "goojprt", "munbyn", "netum",
                        "phomemo", "peripage", "jolimark", "sprt", "zj-", "mpt", "p58", "p80",
                        "58mm", "80mm", "gprinter", "idprt", "sewoo", "bixolon", "epson",
                        "citizen", "hoin", "kprinter", "blueprinter", "label", "btprinter"]
        return keywords.contains { lowered.contains($0) }
    }

    var state: CBManagerState { central.state }

    func startScan() {
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        central.stopScan()
    }

    func send(data: Data, peripheralIdentifier: String?, completion: @escaping (Result<Void, PrintTransportError>) -> Void) {
        guard central.state == .poweredOn else {
            completion(.failure(.bluetoothUnavailable))
            return
        }
        self.completion = completion
        self.pendingData = data
        didSendBytes = false
        writeOffset = 0
        isWriting = false
        targetIdentifier = peripheralIdentifier.flatMap { UUID(uuidString: $0) }
        if let peripheralIdentifier, let uuid = UUID(uuidString: peripheralIdentifier),
           let known = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            peripheral = known
            known.delegate = self
            central.connect(known, options: nil)
        } else {
            startScan()
        }
        connectTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard let self, self.completion != nil else { return }
            // Chưa ghi byte nào (đang quét/kết nối/dò đặc tính) → lỗi kết nối, được thử máy khác.
            self.finish(.failure(self.didSendBytes ? .timeout : .connectTimeout))
        }
    }

    private func finish(_ result: Result<Void, PrintTransportError>) {
        connectTimeout?.cancel()
        connectTimeout = nil
        writeTimer?.cancel()
        writeTimer = nil
        isWriting = false
        awaitingDrain = false
        let completion = self.completion
        self.completion = nil
        pendingData = nil
        if let peripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        completion?(result)
    }

    // Delegate CoreBluetooth gọi trên main queue (central tạo với queue: .main);
    // nonisolated + assumeIsolated để hết warning conformance của Swift concurrency.
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            onStateChange?(central.state)
            if central.state != .poweredOn, completion != nil {
                finish(.failure(.bluetoothUnavailable))
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
        let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let likelyPrinter = Self.isLikelyPrinter(name: advertisedName, advertisementData: advertisementData)
        onDiscovered?(peripheral, advertisedName ?? "Thiết bị không tên", likelyPrinter)
        if completion != nil, self.peripheral == nil {
            // Đang in: chỉ nối đúng máy in đích đã lưu; chưa có đích thì chỉ nối thiết bị giống máy in,
            // tránh nối nhầm MacBook/tai nghe rồi báo lỗi khó hiểu.
            if let targetIdentifier {
                guard peripheral.identifier == targetIdentifier else { return }
            } else {
                guard likelyPrinter else { return }
            }
            self.peripheral = peripheral
            peripheral.delegate = self
            central.stopScan()
            central.connect(peripheral, options: nil)
        }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            peripheral.discoverServices(Self.knownServices)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            finish(.failure(.printerNotFound))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            isWriting = false
            if completion != nil {
                // Mất kết nối trước khi ghi byte nào → chưa in gì, được thử máy khác;
                // mất kết nối giữa lúc ghi → chưa rõ kết quả.
                finish(.failure(didSendBytes ? .writeFailed : .connectionFailed))
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let services = peripheral.services, !services.isEmpty else {
                finish(.failure(.printerNotFound))
                return
            }
            for service in services {
                peripheral.discoverCharacteristics(nil, for: service)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard let characteristics = service.characteristics else { return }
            if let writable = characteristics.first(where: { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) }) {
                writeCharacteristic = writable
                writePendingData()
            }
        }
    }

    private func writePendingData() {
        guard let peripheral, let data = pendingData else {
            finish(.failure(.writeFailed))
            return
        }
        guard let characteristic = writeCharacteristic else {
            // Thiết bị không có đặc tính ghi của máy in: chưa gửi gì, coi như không thấy máy in.
            finish(.failure(.printerNotFound))
            return
        }
        writeType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        // Độ dài ghi tối đa thật của peripheral (theo MTU đã thương lượng), không
        // đoán cố định: chunk lớn hơn bị cắt/rớt byte giữa luồng gây ký tự rác.
        writeChunkSize = max(20, peripheral.maximumWriteValueLength(for: writeType))
        writeRanges = Self.bleChunkRanges(totalBytes: data.count, maxWriteLength: writeChunkSize)
        writeOffset = 0
        awaitingDrain = false
        isWriting = true
        // Pha ghi dùng hẹn giờ không-tiến-triển riêng, không dùng 15 giây của pha kết nối.
        connectTimeout?.cancel()
        connectTimeout = nil
        resetWriteTimer()
        sendNextChunk(data: data)
    }

    /// Gửi chunk kế tiếp đúng nhịp BLE. withResponse: một chunk mỗi lần, chờ
    /// didWriteValueFor. withoutResponse: gửi khi canSendWriteWithoutResponse,
    /// hết sẵn sàng thì chờ peripheralIsReady. Chỉ kết thúc thành công khi mọi
    /// byte đã rời máy theo đúng thứ tự.
    private func sendNextChunk(data: Data) {
        guard isWriting, let peripheral, let characteristic = writeCharacteristic else { return }
        if writeType == .withResponse {
            guard writeOffset < writeRanges.count else {
                isWriting = false
                writeTimer?.cancel()
                finish(.success(()))
                return
            }
            peripheral.writeValue(data.subdata(in: writeRanges[writeOffset]), for: characteristic, type: .withResponse)
            return
        }
        while writeOffset < writeRanges.count, peripheral.canSendWriteWithoutResponse {
            peripheral.writeValue(data.subdata(in: writeRanges[writeOffset]), for: characteristic, type: .withoutResponse)
            didSendBytes = true
            writeOffset += 1
            resetWriteTimer()
        }
        if writeOffset >= writeRanges.count {
            // Mọi byte đã vào hàng đợi: chờ hàng đợi xả hết (peripheralIsReady)
            // hoặc 2 giây, rồi mới ngắt kết nối để không rớt byte cuối.
            awaitingDrain = true
            writeTimer?.cancel()
            writeTimer = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, self.isWriting, self.awaitingDrain else { return }
                self.isWriting = false
                self.awaitingDrain = false
                self.finish(.success(()))
            }
        }
        // Chưa sẵn sàng: peripheralIsReady(toSendWriteWithoutResponse:) sẽ gọi tiếp.
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard isWriting, let data = pendingData else { return }
            if error != nil {
                isWriting = false
                // Đã có byte rời máy trước khi lỗi → chưa rõ kết quả, không tự in lại.
                finish(.failure(didSendBytes ? .timeout : .writeFailed))
                return
            }
            didSendBytes = true
            writeOffset += 1
            resetWriteTimer()
            sendNextChunk(data: data)
        }
    }

    nonisolated func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard isWriting, let data = pendingData else { return }
            if awaitingDrain {
                // Hàng đợi đã xả: byte cuối đã rời máy, kết thúc an toàn.
                isWriting = false
                awaitingDrain = false
                writeTimer?.cancel()
                finish(.success(()))
                return
            }
            sendNextChunk(data: data)
        }
    }
}

/// Transport LAN TCP 9100: dùng cho máy in mạng thật và phần mềm giả lập ESC/POS trên máy tính.
/// Hồ sơ giả lập chỉ là một PrinterProfile LAN lưu trong DB của thiết bị dev; bản TestFlight/Release
/// không tự tạo hồ sơ này nên không ảnh hưởng kiểm thử máy in thật.
@MainActor
final class LANPrinterTransport {
    private let log = Logger(subsystem: "com.tuanid.quaytaphoa.app", category: "PrinterLAN")

    func send(data: Data, host: String?, port: Int64) async -> Result<Void, PrintTransportError> {
        let trimmedHost = host?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedHost.isEmpty, port > 0, port <= 65_535,
              let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            log.error("Endpoint LAN không hợp lệ: host='\(trimmedHost, privacy: .public)' port=\(port)")
            return .failure(.invalidEndpoint)
        }
        log.info("Kết nối máy in LAN \(trimmedHost, privacy: .public):\(port), gửi \(data.count) byte")
        #if DEBUG
        // Đối chiếu hai đầu khi test giả lập: phía nhận bắt .bin rồi so byte + SHA-256 với log này.
        // Phải ghi rõ CryptoKit.SHA256: Keychain.swift có enum SHA256 riêng che khuất tên này.
        var hasher = CryptoKit.SHA256()
        hasher.update(data: data)
        let payloadHash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        log.info("Payload in: \(data.count) byte, SHA-256 \(payloadHash, privacy: .public)")
        #endif
        let connection = NWConnection(host: NWEndpoint.Host(trimmedHost), port: nwPort, using: .tcp)
        return await withCheckedContinuation { continuation in
            var finished = false
            // Đã bắt đầu gửi byte chưa: timeout ở pha kết nối (chưa .ready) là lỗi kết nối
            // được thử máy khác; timeout sau khi đã gửi là chưa rõ kết quả.
            var sendStarted = false
            // Số byte đã được hệ thống nhận gửi đi. Lỗi sau khi đã gửi một phần là kết quả
            // chưa rõ (máy có thể đã in một phần) — không được coi là lỗi trước khi gửi
            // để tránh in lại gây trùng phiếu.
            var bytesSent = 0
            func finish(_ result: Result<Void, PrintTransportError>) {
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: result)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    self.log.info("Đã kết nối \(trimmedHost, privacy: .public):\(port), bắt đầu gửi dữ liệu in")
                    sendStarted = true
                    // Gửi theo từng khối 16KB, chờ hệ thống nhận xong từng khối rồi mới gửi tiếp.
                    // Gửi một lần toàn bộ phiếu rồi cancel() ngay có thể làm mất phần cuối
                    // (khối ảnh dở dang → máy in/giả lập in ký tự rác ở cuối phiếu).
                    let chunkSize = 16_384
                    func sendChunk(offset: Int) {
                        guard !finished else { return }
                        if offset >= data.count {
                            // contentProcessed chỉ xác nhận hệ thống đã nhận byte, chưa xác nhận
                            // máy in đã nhận đủ. Chờ thêm theo kích thước phiếu để byte cuối
                            // kịp tới máy in trước khi đóng kết nối (đóng sớm gây mất đuôi/rác).
                            let graceMs = min(2_500, 400 + data.count / 32)
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: UInt64(graceMs) * 1_000_000)
                                finish(.success(()))
                            }
                            return
                        }
                        let end = min(offset + chunkSize, data.count)
                        connection.send(content: data.subdata(in: offset..<end), completion: .contentProcessed { error in
                            if error != nil {
                                self.log.error("Gửi LAN lỗi sau \(bytesSent)/\(data.count) byte")
                                finish(.failure(bytesSent > 0 ? .timeout : .writeFailed))
                            } else {
                                bytesSent = end
                                sendChunk(offset: end)
                            }
                        })
                    }
                    sendChunk(offset: 0)
                case .failed(let error):
                    self.log.error("Kết nối \(trimmedHost, privacy: .public):\(port) thất bại (đã gửi \(bytesSent)/\(data.count) byte): \(String(describing: error), privacy: .public)")
                    finish(.failure(bytesSent > 0 ? .timeout : .connectionFailed))
                case .cancelled:
                    finish(.failure(bytesSent > 0 ? .timeout : .connectionFailed))
                default:
                    break
                }
            }
            connection.start(queue: .main)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                finish(.failure(sendStarted ? .timeout : .connectTimeout))
            }
        }
    }
}

// MARK: - PrintService

@MainActor
final class PrintService {
    private let repo: StoreRepository
    private let transport = BLEPrinterTransport()
    private let lanTransport = LANPrinterTransport()

    init(repo: StoreRepository) {
        self.repo = repo
    }

    private func send(data: Data, profile: PrinterProfile) async -> Result<Void, PrintTransportError> {
        if profile.isLAN {
            return await lanTransport.send(data: data, host: profile.host, port: profile.port)
        }
        return await withCheckedContinuation { continuation in
            transport.send(data: data, peripheralIdentifier: profile.peripheralIdentifier) { result in
                continuation.resume(returning: result)
            }
        }
    }

    /// Tạo job mới cho orderId và gửi in. Trả trạng thái cuối của job.
    func print(receipt: Receipt, profile: PrinterProfile) async -> PrintJob {
        let job = (try? repo.createPrintJob(orderId: receipt.order.id, printerProfileId: profile.id))
            ?? PrintJob(orderId: receipt.order.id, printerProfileId: profile.id)
        try? repo.updatePrintJob(id: job.id, status: .sending)
        // Dựng bitmap ESC/POS ngoài luồng chính để giao diện không khựng khi in.
        let data = await Task.detached(priority: .userInitiated) {
            ESCPOSDriver.printData(receipt: receipt, profile: profile)
        }.value
        let result = await send(data: data, profile: profile)
        let finalStatus: PrintJobStatus
        var errorCode: String?
        switch result {
        case .success:
            finalStatus = .sent
        case .failure(let error):
            switch error {
            case .bluetoothUnavailable:
                finalStatus = .failed; errorCode = "BLUETOOTH_UNAVAILABLE"
            case .printerNotFound:
                finalStatus = .failed; errorCode = "PRINTER_NOT_FOUND"
            case .invalidEndpoint:
                finalStatus = .failed; errorCode = "PRINTER_ENDPOINT_INVALID"
            case .connectionFailed:
                finalStatus = .failed; errorCode = "PRINTER_CONNECTION_FAILED"
            case .connectTimeout:
                // Hết giờ ở pha kết nối, chưa gửi byte nào: failed để vòng fallback thử máy khác.
                finalStatus = .failed; errorCode = "PRINTER_CONNECT_TIMEOUT"
            case .writeFailed:
                finalStatus = .unknown; errorCode = "PRINT_UNKNOWN"
            case .timeout:
                finalStatus = .unknown; errorCode = "PRINT_UNKNOWN"
            }
        }
        try? repo.updatePrintJob(id: job.id, status: finalStatus, errorCode: errorCode)
        var updated = job
        updated.status = finalStatus
        updated.errorCode = errorCode
        return updated
    }

    /// In phiếu thanh toán QR trước khi lưu đơn. Job gắn với mã đơn đã giữ để truy vết lần in.
    func printPaymentSlip(receipt: Receipt, profile: PrinterProfile) async -> PrintJob {
        await print(receipt: receipt, profile: profile)
    }

    func printTest(shopName: String, profile: PrinterProfile) async -> Bool {
        if case .success = await printTestResult(shopName: shopName, profile: profile) { return true }
        return false
    }

    /// In thử kèm kết quả chi tiết để màn cấu hình báo đúng nguyên nhân khi lỗi.
    func printTestResult(shopName: String, profile: PrinterProfile) async -> Result<Void, PrintTransportError> {
        let data = await Task.detached(priority: .userInitiated) {
            ESCPOSDriver.testData(shopName: shopName, profile: profile)
        }.value
        return await send(data: data, profile: profile)
    }

    var bluetoothState: CBManagerState { transport.state }

    func startDiscovery(onFound: @escaping (String, String, Bool) -> Void) {
        transport.onDiscovered = { peripheral, name, likelyPrinter in
            onFound(peripheral.identifier.uuidString, name, likelyPrinter)
        }
        transport.startScan()
    }

    func stopDiscovery() {
        transport.stopScan()
    }

    // MARK: - Tìm máy in hợp nhất (Bluetooth + LAN)

    private let lanDiscovery = LANPrinterDiscovery()

    /// Một lần tìm cho cả hai đường: Bluetooth BLE và máy in mạng Bonjour.
    func startUnifiedDiscovery(onBLEFound: @escaping (String, String, Bool) -> Void,
                               onLANFound: @escaping (DiscoveredLANPrinter) -> Void,
                               onLANRemoved: @escaping (DiscoveredLANPrinter) -> Void = { _ in },
                               onLANState: @escaping (LANPrinterDiscoveryState) -> Void = { _ in }) {
        startDiscovery(onFound: onBLEFound)
        lanDiscovery.onFound = onLANFound
        lanDiscovery.onRemoved = onLANRemoved
        lanDiscovery.onStateChange = onLANState
        lanDiscovery.start()
    }

    func stopUnifiedDiscovery() {
        stopDiscovery()
        lanDiscovery.stop()
    }
}
