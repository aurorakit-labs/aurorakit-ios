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
