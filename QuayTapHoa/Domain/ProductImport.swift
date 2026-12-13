import Foundation

/// Một dòng sản phẩm hợp lệ đọc từ file nhập theo lô.
public struct BulkProductRow: Equatable, Sendable {
    public var lineNumber: Int
    public var name: String
    public var priceVnd: Int64
    public var barcode: String?
    public var productDescription: String?

    public init(lineNumber: Int, name: String, priceVnd: Int64,
                barcode: String? = nil, productDescription: String? = nil) {
        self.lineNumber = lineNumber
        self.name = name
        self.priceVnd = priceVnd
        self.barcode = barcode
        self.productDescription = productDescription
    }
}

public struct BulkImportParseResult: Sendable {
    public var rows: [BulkProductRow] = []
    /// Lỗi theo dòng, dạng "Dòng 3: ...". Dòng lỗi bị bỏ qua khi nhập.
    public var errors: [String] = []
    public var headerValid = false
}

/// Đọc file CSV nhập sản phẩm theo lô. Chỉ chấp nhận đúng file mẫu của app
/// (header ten_san_pham,gia_ban,ma_vach,mo_ta) để người bán không nhập lệch cột.
public enum ProductCSV {
    public static let headerFields = ["ten_san_pham", "gia_ban", "ma_vach", "mo_ta"]

    /// Nội dung file mẫu tải về: BOM UTF-8 để Excel đọc đúng tiếng Việt, kèm 3 dòng ví dụ.
    /// Mã vạch ví dụ bọc dạng ="000001" để Excel giữ số 0 đầu thay vì biến thành số 1.
    public static var templateText: String {
        "\u{FEFF}ten_san_pham,gia_ban,ma_vach,mo_ta\n"
            + "Mì Hảo Hảo,4500,=\"000001\",Mì gói tôm chua cay\n"
            + "Coca-Cola,10000,=\"000002\",Nước ngọt lon 330ml\n"
            + "Oreo,15000,=\"000003\",Bánh quy kem\n"
    }

    public static func parse(_ text: String) -> BulkImportParseResult {
        var result = BulkImportParseResult()
        // Excel bản vi-VN lưu CSV bằng dấu ';' (dấu ',' dành cho thập phân):
        // nhận diện dấu phân cách từ dòng tiêu đề để file lưu lại từ Excel vẫn nhập được.
        let headerLine = text.prefix { $0 != "\n" }
        let delimiter: Character = headerLine.contains(";") ? ";" : ","
        let records = splitRecords(text, delimiter: delimiter)
        guard let headerRecord = records.first else {
            result.errors.append("File trống. Hãy dùng file mẫu của app rồi điền sản phẩm vào.")
            return result
        }
        let header = headerRecord.fields.map(normalizeHeaderField)
        guard header.count >= 2, Array(header.prefix(2)) == Array(headerFields.prefix(2)),
              header.count <= headerFields.count,
              Array(headerFields.prefix(header.count)) == header else {
            result.errors.append("Dòng tiêu đề không đúng file mẫu (cần: ten_san_pham,gia_ban,ma_vach,mo_ta). Hãy tải file mẫu, giữ nguyên dòng đầu rồi điền sản phẩm bên dưới.")
            return result
        }
        result.headerValid = true
        var seenBarcodes: [String: Int] = [:]
        for record in records.dropFirst() {
            let fields = record.fields
            if fields.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { continue }
            let line = record.lineNumber
            guard fields.count <= header.count else {
                result.errors.append("Dòng \(line): thừa cột (file mẫu có \(header.count) cột, dòng này có \(fields.count) cột). Nội dung chứa dấu phân cách phải đặt trong ngoặc kép.")
                continue
            }
            let name = field(fields, 0).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                result.errors.append("Dòng \(line): thiếu tên sản phẩm.")
                continue
            }
            guard let price = parsePrice(field(fields, 1)), price > 0 else {
                result.errors.append("Dòng \(line): giá bán không hợp lệ (cần số nguyên VND lớn hơn 0, ví dụ 4500).")
                continue
            }
            let barcodeRaw = unwrapExcelText(field(fields, 2).trimmingCharacters(in: .whitespacesAndNewlines))
            let barcode = barcodeRaw.isEmpty ? nil : barcodeRaw
            if let barcode {
                if let firstLine = seenBarcodes[barcode] {
                    result.errors.append("Dòng \(line): mã vạch \(barcode) trùng với dòng \(firstLine) trong file.")
                    continue
                }
                seenBarcodes[barcode] = line
            }
            let descriptionRaw = field(fields, 3).trimmingCharacters(in: .whitespacesAndNewlines)
            result.rows.append(BulkProductRow(
                lineNumber: line, name: name, priceVnd: price, barcode: barcode,
                productDescription: descriptionRaw.isEmpty ? nil : descriptionRaw))
        }
        if result.rows.isEmpty, result.errors.isEmpty {
            result.errors.append("File chưa có dòng sản phẩm nào dưới dòng tiêu đề.")
        }
        return result
    }

    /// Giá chấp nhận "4500", "4.500", "4,500", "4.500 đ", "4500₫".
    /// Chỉ nhận số nguyên thuần hoặc dạng nhóm nghìn ^\d{1,3}([.,]\d{3})+$:
    /// giá trị trông như thập phân ("4500.5", "4.5") bị từ chối thay vì bị biến thành số khác.
    public static func parsePrice(_ raw: String) -> Int64? {
        var cleaned = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for token in ["vnđ", "vnd", "₫", "đ"] {
            cleaned = cleaned.replacingOccurrences(of: token, with: "")
        }
        cleaned = cleaned.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: "\t", with: "")
        guard !cleaned.isEmpty else { return nil }
        func isDigit(_ ch: Character) -> Bool { ch.isASCII && ch.isNumber }
        if cleaned.allSatisfy(isDigit) { return Int64(cleaned) }
        // Dạng nhóm nghìn: nhóm đầu 1–3 chữ số, mọi nhóm sau đúng 3 chữ số.
        let groups = cleaned.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == "," })
        guard groups.count >= 2,
              groups[0].count >= 1, groups[0].count <= 3,
              groups.allSatisfy({ $0.allSatisfy(isDigit) }),
              groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        return Int64(groups.joined())
    }

    /// Excel ép cột thành văn bản bằng dạng ="000001" để giữ số 0 đầu; gỡ lớp bọc khi đọc.
    static func unwrapExcelText(_ raw: String) -> String {
        guard raw.count >= 3, raw.hasPrefix("=\""), raw.hasSuffix("\"") else { return raw }
        return String(raw.dropFirst(2).dropLast())
    }

    private static func field(_ fields: [String], _ index: Int) -> String {
        index < fields.count ? fields[index] : ""
    }

    private static func normalizeHeaderField(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\u{FEFF}", with: "")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
    }

    private struct Record {
        var lineNumber: Int
        var fields: [String]
    }

    /// Tách bản ghi CSV: tôn trọng ngoặc kép (dấu phân cách và xuống dòng trong ngoặc kép là nội dung),
    /// "" trong ngoặc kép là một dấu ngoặc kép. Số dòng tính theo dòng vật lý bắt đầu bản ghi.
    private static func splitRecords(_ text: String, delimiter: Character) -> [Record] {
        var records: [Record] = []
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var lineNumber = 1
        var recordStartLine = 1
        var index = text.startIndex
        func endField() {
            fields.append(current)
            current = ""
        }
        func endRecord() {
            endField()
            records.append(Record(lineNumber: recordStartLine, fields: fields))
            fields = []
        }
        while index < text.endIndex {
            let ch = text[index]
            let next = text.index(after: index)
            if inQuotes {
                if ch == "\"" {
                    if next < text.endIndex, text[next] == "\"" {
                        current.append("\"")
                        index = text.index(after: next)
                        continue
                    }
                    inQuotes = false
                    index = next
                    continue
                }
                if ch == "\n" { lineNumber += 1 }
                current.append(ch)
                index = next
                continue
            }
            switch ch {
            case "\"" where current.isEmpty:
                inQuotes = true
                index = next
            case let value where value == delimiter:
                endField()
                index = next
            case "\r":
                index = next
            case "\n":
                endRecord()
                lineNumber += 1
                recordStartLine = lineNumber
                index = next
            default:
                current.append(ch)
                index = next
            }
        }
        if !current.isEmpty || !fields.isEmpty {
            endRecord()
        }
        return records
    }
}
