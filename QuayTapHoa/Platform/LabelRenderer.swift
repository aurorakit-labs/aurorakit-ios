import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

/// Vẽ tem Code128/QR và xuất PNG/PDF (S07, domain-v1 mục 9).
/// Code128 dùng encoder thuần Swift ở Domain/Code128.swift; QR dùng CIQRCodeGenerator.
enum LabelRenderer {

    struct LabelContent {
        var productName: String
        var priceVnd: Int64
        var code: String
        var shopName: String
    }

    /// Ảnh mã vạch Code128 (vạch đen trên nền trắng, có vùng yên).
    static func code128Image(code: String, moduleWidth: CGFloat = 3, height: CGFloat = 90) -> UIImage? {
        guard let modules = try? Code128.modules(for: code) else { return nil }
        let quiet = 10
        let totalModules = modules.count + quiet * 2
        let size = CGSize(width: CGFloat(totalModules) * moduleWidth, height: height)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.black.setFill()
            for (index, isBar) in modules.enumerated() where isBar {
                let x = CGFloat(index + quiet) * moduleWidth
                ctx.fill(CGRect(x: x, y: 0, width: moduleWidth, height: height))
            }
        }
    }

    static func qrImage(code: String, size: CGFloat = 240) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Tem hoàn chỉnh: tên hàng, giá, mã vạch + mã số. Khổ tem 50×30mm ở 203dpi xấp xỉ 400×240pt.
    static func labelImage(content: LabelContent, useQR: Bool) -> UIImage {
        let size = CGSize(width: 400, height: 240)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let nameAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 26, weight: .semibold),
                .foregroundColor: UIColor.black,
            ]
            let priceAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 30, weight: .bold),
                .foregroundColor: UIColor.black,
            ]
            let smallAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 16),
                .foregroundColor: UIColor.darkGray,
            ]
            let codeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .regular),
                .foregroundColor: UIColor.black,
            ]
            (content.shopName as NSString).draw(at: CGPoint(x: 16, y: 8), withAttributes: smallAttrs)
            (content.productName as NSString).draw(in: CGRect(x: 16, y: 30, width: 368, height: 64),
                                                    withAttributes: nameAttrs)
            (Money.format(content.priceVnd) as NSString).draw(at: CGPoint(x: 16, y: 96), withAttributes: priceAttrs)
            if useQR {
                if let qr = qrImage(code: content.code, size: 88) {
                    qr.draw(in: CGRect(x: 16, y: 140, width: 88, height: 88))
                }
                (content.code as NSString).draw(at: CGPoint(x: 116, y: 180), withAttributes: codeAttrs)
            } else {
                if let bars = code128Image(code: content.code, moduleWidth: 2.2, height: 64) {
                    bars.draw(in: CGRect(x: 16, y: 140, width: 368, height: 64))
                }
                let codeSize = (content.code as NSString).size(withAttributes: codeAttrs)
                (content.code as NSString).draw(at: CGPoint(x: (400 - codeSize.width) / 2, y: 208),
                                                withAttributes: codeAttrs)
            }
        }
    }

    static func pngData(content: LabelContent, useQR: Bool) -> Data? {
        labelImage(content: content, useQR: useQR).pngData()
    }

    /// PDF một tem trên trang A4 góc trên trái; in hàng loạt bằng cách lặp tem theo lưới.
    static func pdfData(content: LabelContent, useQR: Bool, copies: Int) -> Data {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842) // A4 pt
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let image = labelImage(content: content, useQR: useQR)
        return renderer.pdfData { ctx in
            ctx.beginPage()
            let labelW: CGFloat = 180
            let labelH: CGFloat = 108
            let margin: CGFloat = 24
            let columns = max(1, Int((pageRect.width - margin * 2) / labelW))
            for index in 0..<max(1, copies) {
                let col = index % columns
                let row = index / columns
                let rect = CGRect(x: margin + CGFloat(col) * labelW,
                                  y: margin + CGFloat(row) * labelH,
                                  width: labelW, height: labelH)
                if rect.maxY > pageRect.height - margin { break }
                image.draw(in: rect)
            }
        }
    }
}

/// File tạm để chia sẻ PNG/PDF qua ShareLink.
struct ShareableFile: Identifiable {
    let id = UUID()
    let url: URL
}

enum ShareFileWriter {
    static func write(_ data: Data, fileName: String) -> URL? {
        // Thư mục riêng + tên duy nhất mỗi lần chia sẻ: tránh share sheet đọc file cũ
        // hoặc tranh chấp file khi chia sẻ liên tiếp cùng một phiếu.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        let uniqueName = ext.isEmpty ? "\(base)-\(UUID().uuidString.prefix(8))"
                                     : "\(base)-\(UUID().uuidString.prefix(8)).\(ext)"
        let url = directory.appendingPathComponent(uniqueName)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
