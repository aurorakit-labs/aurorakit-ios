import Foundation
import Compression

/// Đọc mẫu Excel nhập sản phẩm (Mau-Nhap-San-Pham-va-Tem-In.xlsx) hoàn toàn offline.
/// Chỉ lấy giá trị đã tính của cột "Mã để in và nhập": ô công thức chưa có giá trị
/// đã tính bị báo lỗi rõ ràng, không bao giờ coi công thức là mã vạch.
/// Mã vạch luôn xử lý dạng chuỗi để giữ số 0 đầu.
public enum ProductXLSX {
    public static let sheetName = "Nhập sản phẩm"

    public static func parse(_ data: Data) -> BulkImportParseResult {
        var result = BulkImportParseResult()
        guard let zip = ZipArchive(data: data) else {
            result.errors.append("File không phải Excel (.xlsx) hợp lệ. Hãy dùng mẫu Excel của app hoặc lưu lại dạng CSV rồi chọn lại.")
            return result
        }
        guard let workbook = zip.entry("xl/workbook.xml"),
              let sheets = WorkbookParser.parse(workbook),
              !sheets.isEmpty else {
            result.errors.append("Không đọc được cấu trúc file Excel. Hãy mở file trong Excel, lưu lại rồi chọn lại.")
            return result
        }
        let rels = zip.entry("xl/_rels/workbook.xml.rels").map { RelsParser.parse($0) } ?? [:]
        let sharedStrings = zip.entry("xl/sharedStrings.xml").map { SharedStringsParser.parse($0) } ?? []

        // Ưu tiên sheet "Nhập sản phẩm"; không có thì lấy sheet đầu tiên chứa hàng tiêu đề của mẫu.
        var candidate: (name: String, cells: [Int: [Int: Cell]])?
        for sheet in sheets {
            guard let target = rels[sheet.relId] else { continue }
            let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
            guard let sheetData = zip.entry(path) else { continue }
            let cells = SheetParser.parse(sheetData, sharedStrings: sharedStrings)
            if sheet.name == sheetName {
                candidate = (sheet.name, cells)
                break
            }
            if candidate == nil, findHeader(cells) != nil {
                candidate = (sheet.name, cells)
            }
        }
        guard let found = candidate, let header = findHeader(found.cells) else {
            result.errors.append("Không thấy sheet \"\(sheetName)\" với cột \"Tên sản phẩm\" và \"Mã để in và nhập\". Hãy dùng đúng mẫu Excel của app.")
            return result
        }
        result.headerValid = true
        let cells = found.cells
        var seenBarcodes: [String: Int] = [:]
        let lastRow = cells.keys.max() ?? header.row
        guard lastRow > header.row else {
            result.errors.append("Sheet \"\(found.name)\" chưa có dòng sản phẩm nào dưới hàng tiêu đề.")
            return result
        }
        for row in (header.row + 1)...lastRow {
            let rowCells = cells[row] ?? [:]
            let name = (rowCells[header.nameColumn]?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { continue } // dòng trống của mẫu (công thức trả "") bỏ qua lặng lẽ
            guard let barcodeCell = rowCells[header.barcodeColumn] else {
                result.errors.append("Dòng \(row): thiếu mã vạch ở cột \"Mã để in và nhập\" (kiểm tra mã lô ở đầu sheet).")
                continue
            }
            if barcodeCell.hasFormula, barcodeCell.text == nil {
                result.errors.append("Dòng \(row): ô mã vạch là công thức chưa có giá trị đã tính. Hãy mở file trong Excel, lưu lại rồi nhập, hoặc dùng CSV giá trị.")
                continue
            }
            let barcode = (barcodeCell.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !barcode.isEmpty else {
                result.errors.append("Dòng \(row): thiếu mã vạch ở cột \"Mã để in và nhập\" (kiểm tra mã lô ở đầu sheet).")
                continue
            }
            guard let price = parsePriceCell(rowCells[header.priceColumn]), price > 0 else {
                result.errors.append("Dòng \(row): giá bán không hợp lệ (cần số nguyên VND lớn hơn 0, ví dụ 4500).")
                continue
            }
            if let firstRow = seenBarcodes[barcode] {
                result.errors.append("Dòng \(row): mã vạch \(barcode) trùng với dòng \(firstRow) trong file.")
                continue
            }
            seenBarcodes[barcode] = row
            let description = header.descriptionColumn.flatMap { rowCells[$0]?.text }?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            result.rows.append(BulkProductRow(
                lineNumber: row, name: name, priceVnd: price, barcode: barcode,
                productDescription: (description?.isEmpty == false) ? description : nil))
        }
        if result.rows.isEmpty, result.errors.isEmpty {
            result.errors.append("Sheet \"\(found.name)\" chưa có dòng sản phẩm nào dưới hàng tiêu đề.")
        }
        return result
    }

    private static func parsePriceCell(_ cell: Cell?) -> Int64? {
        guard let cell else { return nil }
        if let number = cell.number {
            guard number == number.rounded(), number >= 0, number < 9.0e15 else { return nil }
            return Int64(number)
        }
        guard let text = cell.text else { return nil }
        return ProductCSV.parsePrice(text)
    }

    private struct Header {
        var row: Int
        var nameColumn: Int
        var barcodeColumn: Int
        var priceColumn: Int
        var descriptionColumn: Int?
    }

    private static func findHeader(_ cells: [Int: [Int: Cell]]) -> Header? {
        func normalize(_ raw: String) -> String {
            // folding diacriticInsensitive không tách được "đ" (chữ cái riêng, không phải d + dấu)
            // nên thay thủ công đ→d, nếu không cột "Mã để in và nhập" không khớp "ma de in va nhap"
            // và hàng tiêu đề của mẫu Excel bị coi là không hợp lệ (lỗi CI PR #14).
            raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
                .lowercased()
                .replacingOccurrences(of: "đ", with: "d")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for row in cells.keys.sorted() where row <= 30 {
            guard let rowCells = cells[row] else { continue }
            var name: Int?, barcode: Int?, price: Int?, desc: Int?
            for (column, cell) in rowCells {
                guard let text = cell.text else { continue }
                let normalized = normalize(text)
                if normalized.contains("ten san pham") { name = column }
                else if normalized.contains("ma de in va nhap") { barcode = column }
                else if normalized.contains("gia ban") { price = column }
                else if normalized.contains("mo ta") { desc = column }
            }
            if let name, let barcode, let price {
                return Header(row: row, nameColumn: name, barcodeColumn: barcode,
                              priceColumn: price, descriptionColumn: desc)
            }
        }
        return nil
    }
}

// MARK: - Ô tính

struct Cell {
    /// Giá trị chữ đã tính (chuỗi dùng chung, inlineStr hoặc kết quả công thức dạng chữ).
    var text: String?
    /// Giá trị số đã tính nếu ô là số.
    var number: Double?
    var hasFormula = false
}

// MARK: - ZIP tối thiểu (đọc thư mục trung tâm, giải nén stored/deflate)

struct ZipArchive {
    private let entries: [String: Data]

    init?(data: Data) {
        guard data.count >= 22 else { return nil }
        // Tìm End of Central Directory (chữ ký PK\x05\x06) từ cuối file.
        var eocd: Int?
        let signature: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
        var i = data.count - 22
        while i >= 0 {
            if [UInt8](data[i..<(i + 4)]) == signature { eocd = i; break }
            i -= 1
        }
        guard let eocd else { return nil }
        func u16(_ offset: Int) -> Int { Int(data[offset]) | (Int(data[offset + 1]) << 8) }
        func u32(_ offset: Int) -> Int {
            Int(data[offset]) | (Int(data[offset + 1]) << 8) | (Int(data[offset + 2]) << 16) | (Int(data[offset + 3]) << 24)
        }
        let count = u16(eocd + 10)
        var cursor = u32(eocd + 16)
        var parsed: [String: Data] = [:]
        for _ in 0..<count {
            guard cursor + 46 <= data.count, [UInt8](data[cursor..<(cursor + 4)]) == [0x50, 0x4B, 0x01, 0x02] else { return nil }
            let method = u16(cursor + 10)
            let compressedSize = u32(cursor + 20)
            let uncompressedSize = u32(cursor + 24)
            let nameLength = u16(cursor + 28)
            let extraLength = u16(cursor + 30)
            let commentLength = u16(cursor + 32)
            let localOffset = u32(cursor + 42)
            guard cursor + 46 + nameLength <= data.count,
                  let name = String(data: data[(cursor + 46)..<(cursor + 46 + nameLength)], encoding: .utf8) else { return nil }
            cursor += 46 + nameLength + extraLength + commentLength
            // Local header: PK\x03\x04, tên + extra có thể khác bản trung tâm.
            guard localOffset + 30 <= data.count, [UInt8](data[localOffset..<(localOffset + 4)]) == [0x50, 0x4B, 0x03, 0x04] else { continue }
            let localNameLength = u16(localOffset + 26)
            let localExtraLength = u16(localOffset + 28)
            let dataStart = localOffset + 30 + localNameLength + localExtraLength
            guard dataStart + compressedSize <= data.count else { continue }
            let raw = Data(data[dataStart..<(dataStart + compressedSize)])
            switch method {
            case 0:
                parsed[name] = raw
            case 8:
                if let inflated = Self.inflate(raw, expectedSize: uncompressedSize) {
                    parsed[name] = inflated
                }
            default:
                continue
            }
        }
        guard !parsed.isEmpty else { return nil }
        entries = parsed
    }

    func entry(_ name: String) -> Data? { entries[name] }

    /// DEFLATE thô (ZIP dùng deflate không bọc zlib) qua Compression framework.
    private static func inflate(_ data: Data, expectedSize: Int) -> Data? {
        guard expectedSize > 0 else { return Data() }
        var output = Data(count: expectedSize)
        let written = output.withUnsafeMutableBytes { dst -> Int in
            data.withUnsafeBytes { src -> Int in
                guard let dstBase = dst.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let srcBase = src.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_decode_buffer(dstBase, expectedSize, srcBase, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else { return nil }
        return output
    }
}

// MARK: - XML parsers (workbook, rels, sharedStrings, sheet)

/// Tên thẻ không kèm tiền tố namespace: file Excel thật (mẫu đóng gói) dùng
/// tiền tố "x:" (<x:sheet>, <x:c>…) trong khi file do Excel lưu thường dùng
/// namespace mặc định (<sheet>, <c>). XMLParser không xử lý namespace trả về
/// nguyên tên có tiền tố, nên phải bỏ tiền tố trước khi khớp — thiếu bước này
/// bộ đọc coi file mẫu thật là "không đọc được cấu trúc" (CI PR #15).
private func localElementName(_ elementName: String) -> String {
    elementName.split(separator: ":").last.map(String.init) ?? elementName
}

private enum WorkbookParser {
    static func parse(_ data: Data) -> [(name: String, relId: String)]? {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        return delegate.sheets
    }

    final class Delegate: NSObject, XMLParserDelegate {
        var sheets: [(name: String, relId: String)] = []
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            guard localElementName(elementName) == "sheet", let name = attributeDict["name"] else { return }
            // Thuộc tính quan hệ có thể mang tiền tố khác "r:" tùy trình sinh file.
            let relId = attributeDict.first(where: { $0.key.hasSuffix(":id") })?.value
                ?? attributeDict["id"] ?? ""
            sheets.append((name, relId))
        }
    }
}

private enum RelsParser {
    static func parse(_ data: Data) -> [String: String] {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.targets
    }

    final class Delegate: NSObject, XMLParserDelegate {
        var targets: [String: String] = [:]
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            guard localElementName(elementName) == "Relationship", let id = attributeDict["Id"], let target = attributeDict["Target"] else { return }
            targets[id] = target
        }
    }
}

private enum SharedStringsParser {
    static func parse(_ data: Data) -> [String] {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.strings
    }

    final class Delegate: NSObject, XMLParserDelegate {
        var strings: [String] = []
        private var current: String?
        private var inText = false
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let local = localElementName(elementName)
            if local == "si" { current = "" }
            if local == "t" { inText = true }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inText { current? += string }
        }
        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            let local = localElementName(elementName)
            if local == "t" { inText = false }
            if local == "si", let current {
                strings.append(current)
                self.current = nil
            }
        }
    }
}

private enum SheetParser {
    static func parse(_ data: Data, sharedStrings: [String]) -> [Int: [Int: Cell]] {
        let delegate = Delegate(sharedStrings: sharedStrings)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.cells
    }

    final class Delegate: NSObject, XMLParserDelegate {
        let sharedStrings: [String]
        var cells: [Int: [Int: Cell]] = [:]
        private var currentRef: String?
        private var currentType: String?
        private var currentText: String?
        private var hasFormula = false
        private var inValue = false
        private var inInlineText = false
        private var inlineText = ""

        init(sharedStrings: [String]) { self.sharedStrings = sharedStrings }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            switch localElementName(elementName) {
            case "c":
                currentRef = attributeDict["r"]
                currentType = attributeDict["t"]
                currentText = nil
                hasFormula = false
                inlineText = ""
            case "f":
                hasFormula = true
            case "v":
                inValue = true
                currentText = ""
            case "t":
                inInlineText = true
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inValue { currentText? += string }
            if inInlineText { inlineText += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            switch localElementName(elementName) {
            case "v":
                inValue = false
            case "t":
                inInlineText = false
            case "c":
                defer { currentRef = nil }
                guard let ref = currentRef, let (column, row) = Self.parseRef(ref) else { return }
                var cell = Cell(hasFormula: hasFormula)
                switch currentType {
                case "s":
                    if let raw = currentText, let index = Int(raw), sharedStrings.indices.contains(index) {
                        cell.text = sharedStrings[index]
                    }
                case "inlineStr":
                    cell.text = inlineText
                case "str", "e":
                    cell.text = currentText
                default:
                    if let raw = currentText, let number = Double(raw) {
                        cell.number = number
                        // Ô số dạng chữ vẫn giữ để cột mã vạch đọc được khi Excel lưu số.
                        cell.text = number == number.rounded() && abs(number) < 1e15
                            ? String(Int64(number)) : raw
                    }
                }
                if cell.text != nil || cell.number != nil || cell.hasFormula {
                    cells[row, default: [:]][column] = cell
                }
            default:
                break
            }
        }

        /// "H9" → cột 8 (H), dòng 9. Cột tính theo 1=A.
        private static func parseRef(_ ref: String) -> (column: Int, row: Int)? {
            var column = 0
            var rowText = ""
            for ch in ref {
                if ch.isLetter {
                    guard let value = ch.uppercased().first?.asciiValue else { return nil }
                    column = column * 26 + Int(value - 64)
                } else if ch.isNumber {
                    rowText.append(ch)
                } else {
                    return nil
                }
            }
            guard column > 0, let row = Int(rowText) else { return nil }
            return (column, row)
        }
    }
}
