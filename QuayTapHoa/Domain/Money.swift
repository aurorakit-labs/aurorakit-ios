import Foundation

/// Định dạng và phân tích tiền VND. Hiển thị dạng `57.500 đ` (domain-v1 mục 1).
public enum Money {
    public static func format(_ vnd: Int64) -> String {
        let negative = vnd < 0
        var digits = String(negative ? -vnd : vnd)
        var grouped = ""
        while digits.count > 3 {
            let idx = digits.index(digits.endIndex, offsetBy: -3)
            grouped = "." + digits[idx...] + grouped
            digits = String(digits[..<idx])
        }
        grouped = digits + grouped
        return (negative ? "-" : "") + grouped + " đ"
    }

    /// Rút gọn tiền cho widget/không gian hẹp: 7.200.000 → "7,2 tr", 1.250.000.000 → "1,3 tỷ",
    /// dưới 1 triệu giữ định dạng đầy đủ "575.000 đ".
    public static func compact(_ vnd: Int64) -> String {
        let negative = vnd < 0
        let value = negative ? -vnd : vnd
        func scaled(_ divisor: Int64, _ unit: String) -> String {
            let ratio = Double(value) / Double(divisor)
            let text = ratio.truncatingRemainder(dividingBy: 1) == 0
                ? String(format: "%.0f", ratio)
                : String(format: "%.1f", ratio).replacingOccurrences(of: ".", with: ",")
            return "\(text) \(unit)"
        }
        let body: String
        if value >= 1_000_000_000 {
            body = scaled(1_000_000_000, "tỷ")
        } else if value >= 1_000_000 {
            body = scaled(1_000_000, "tr")
        } else {
            return format(vnd)
        }
        return (negative ? "-" : "") + body
    }

    /// Định dạng ngay khi đang gõ: chỉ giữ chữ số, nhóm hàng nghìn bằng dấu chấm,
    /// bỏ số 0 ở đầu (trừ khi giá trị là 0). Trả "" khi không còn chữ số nào.
    public static func groupedInput(_ text: String) -> String {
        let digits = text.filter { $0.isNumber }
        guard !digits.isEmpty else { return "" }
        let trimmed = String(digits.drop(while: { $0 == "0" }))
        guard !trimmed.isEmpty else { return "0" }
        guard let value = Int64(trimmed) else { return trimmed }
        return format(value).replacingOccurrences(of: " đ", with: "")
    }

    /// Phân tích chuỗi người dùng nhập ("57.500", "57500", "57 500 đ") thành Int64 VND.
    /// Trả nil nếu không phải số nguyên không âm hợp lệ.
    public static func parse(_ text: String) -> Int64? {
        let cleaned = text
            .replacingOccurrences(of: "đ", with: "")
            .replacingOccurrences(of: "₫", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.allSatisfy({ $0.isNumber }) else { return nil }
        return Int64(cleaned)
    }
}
