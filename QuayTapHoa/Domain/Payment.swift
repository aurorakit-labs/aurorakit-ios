import Foundation

/// Thanh toán VietQR offline + mã đơn đối soát nhiều quầy (domain-v1 mục 5, 12).
/// VietQR được sinh cục bộ theo EMVCo/NAPAS, không gọi API và không cần Internet.

public struct BankInfo: Codable, Equatable, Identifiable, Sendable {
    public var bin: String
    public var shortName: String
    public var fullName: String
    public var id: String { bin }
    public var name: String { shortName }

    public init(bin: String, shortName: String, fullName: String) {
        self.bin = bin
        self.shortName = shortName
        self.fullName = fullName
    }
}

public enum VietQRBanks {
    /// Danh sách ngân hàng phổ biến; chủ quầy vẫn nhập được BIN khác trong cấu hình.
    public static let common: [BankInfo] = [
        BankInfo(bin: "970436", shortName: "Vietcombank", fullName: "Ngân hàng TMCP Ngoại thương Việt Nam"),
        BankInfo(bin: "970415", shortName: "VietinBank", fullName: "Ngân hàng TMCP Công thương Việt Nam"),
        BankInfo(bin: "970418", shortName: "BIDV", fullName: "Ngân hàng TMCP Đầu tư và Phát triển Việt Nam"),
        BankInfo(bin: "970405", shortName: "Agribank", fullName: "Ngân hàng Nông nghiệp và Phát triển Nông thôn Việt Nam"),
        BankInfo(bin: "970407", shortName: "Techcombank", fullName: "Ngân hàng TMCP Kỹ thương Việt Nam"),
        BankInfo(bin: "970422", shortName: "MB Bank", fullName: "Ngân hàng TMCP Quân đội"),
        BankInfo(bin: "970416", shortName: "ACB", fullName: "Ngân hàng TMCP Á Châu"),
        BankInfo(bin: "970432", shortName: "VPBank", fullName: "Ngân hàng TMCP Việt Nam Thịnh Vượng"),
        BankInfo(bin: "970423", shortName: "TPBank", fullName: "Ngân hàng TMCP Tiên Phong"),
        BankInfo(bin: "970403", shortName: "Sacombank", fullName: "Ngân hàng TMCP Sài Gòn Thương Tín"),
        BankInfo(bin: "970437", shortName: "HDBank", fullName: "Ngân hàng TMCP Phát triển TP.HCM"),
        BankInfo(bin: "970441", shortName: "VIB", fullName: "Ngân hàng TMCP Quốc tế Việt Nam"),
        BankInfo(bin: "970426", shortName: "MSB", fullName: "Ngân hàng TMCP Hàng hải Việt Nam"),
        BankInfo(bin: "970448", shortName: "OCB", fullName: "Ngân hàng TMCP Phương Đông"),
        BankInfo(bin: "970443", shortName: "SHB", fullName: "Ngân hàng TMCP Sài Gòn - Hà Nội"),
        BankInfo(bin: "970440", shortName: "SeABank", fullName: "Ngân hàng TMCP Đông Nam Á"),
        BankInfo(bin: "970431", shortName: "Eximbank", fullName: "Ngân hàng TMCP Xuất Nhập khẩu Việt Nam"),
        BankInfo(bin: "970449", shortName: "LPBank", fullName: "Ngân hàng TMCP Lộc Phát Việt Nam"),
        BankInfo(bin: "970425", shortName: "ABBank", fullName: "Ngân hàng TMCP An Bình"),
        BankInfo(bin: "970427", shortName: "VietABank", fullName: "Ngân hàng TMCP Việt Á"),
        BankInfo(bin: "970433", shortName: "VietBank", fullName: "Ngân hàng TMCP Việt Nam Thương Tín"),
        BankInfo(bin: "970438", shortName: "BaoViet Bank", fullName: "Ngân hàng TMCP Bảo Việt"),
        BankInfo(bin: "970428", shortName: "Nam A Bank", fullName: "Ngân hàng TMCP Nam Á"),
        BankInfo(bin: "970409", shortName: "Bac A Bank", fullName: "Ngân hàng TMCP Bắc Á"),
        BankInfo(bin: "970412", shortName: "PVcomBank", fullName: "Ngân hàng TMCP Đại Chúng Việt Nam"),
        BankInfo(bin: "970400", shortName: "SaigonBank", fullName: "Ngân hàng TMCP Sài Gòn Công Thương"),
        BankInfo(bin: "970419", shortName: "NCB", fullName: "Ngân hàng TMCP Quốc Dân"),
        BankInfo(bin: "970430", shortName: "PGBank", fullName: "Ngân hàng TMCP Xăng dầu Petrolimex"),
        BankInfo(bin: "970452", shortName: "KienlongBank", fullName: "Ngân hàng TMCP Kiên Long"),
        BankInfo(bin: "971025", shortName: "MoMo", fullName: "Công ty Cổ phần Dịch vụ Di động Trực tuyến"),
        BankInfo(bin: "963388", shortName: "Timo", fullName: "Ngân hàng số Timo by BVBank"),
        BankInfo(bin: "546034", shortName: "CAKE", fullName: "Ngân hàng số CAKE by VPBank"),
    ]

    public static func bank(bin: String) -> BankInfo? {
        common.first { $0.bin == bin }
    }

    /// Tìm ngân hàng theo tên viết tắt, tên đầy đủ hoặc BIN; không phân biệt dấu tiếng Việt
    /// ("quan doi" tìm thấy MB Bank, "ky thuong" tìm thấy Techcombank).
    public static func search(_ query: String) -> [BankInfo] {
        let foldedQuery = fold(query)
        guard !foldedQuery.isEmpty else { return common }
        let compactQuery = foldedQuery.replacingOccurrences(of: " ", with: "")
        // Xếp hạng: khớp đúng tên viết tắt/BIN lên đầu, rồi tiền tố tên viết tắt,
        // rồi chứa trong tên viết tắt/BIN, cuối cùng mới tới tên đầy đủ
        // (tránh "MB" ra Vietcombank vì chứa "mb" trong "Vietcombank").
        let scored: [(tier: Int, index: Int, bank: BankInfo)] = common.enumerated().compactMap { index, bank in
            let short = fold(bank.shortName)
            let full = fold(bank.fullName)
            let shortCompact = short.replacingOccurrences(of: " ", with: "")
            let fullCompact = full.replacingOccurrences(of: " ", with: "")
            let tier: Int
            if short == foldedQuery || shortCompact == compactQuery || bank.bin == compactQuery {
                tier = 0
            } else if short.hasPrefix(foldedQuery) || shortCompact.hasPrefix(compactQuery) {
                tier = 1
            } else if short.contains(foldedQuery) || shortCompact.contains(compactQuery) || bank.bin.contains(compactQuery) {
                tier = 2
            } else if full.contains(foldedQuery) || fullCompact.contains(compactQuery) {
                tier = 3
            } else {
                return nil
            }
            return (tier, index, bank)
        }
        return scored.sorted { ($0.tier, $0.index) < ($1.tier, $1.index) }.map(\.bank)
    }

    static func fold(_ text: String) -> String {
        // folding diacriticInsensitive không tách được "đ" (chữ cái riêng, không phải d + dấu)
        // nên thay thủ công đ→d để "quan doi" khớp "Quân đội".
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Tài khoản nhận VietQR của một cửa hàng. Đây là thông tin nhận tiền công khai để khách quét,
/// không phải mật khẩu/khóa ngân hàng. Chỉ chủ quầy sửa; nhân viên nhận bản đồng bộ qua LAN.
/// Một shop giữ được nhiều tài khoản; đúng một tài khoản `isActive` được dùng tạo QR và đồng bộ LAN.
public struct PaymentAccountConfig: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var shopId: String
    public var bankBin: String
    public var bankName: String
    public var accountNumber: String
    public var accountName: String
    public var enabled: Bool
    public var isActive: Bool
    public var updatedAtUtc: Int64

    public init(id: String = UUID().uuidString, shopId: String, bankBin: String, bankName: String,
                accountNumber: String, accountName: String, enabled: Bool = true,
                isActive: Bool = false, updatedAtUtc: Int64 = TimeUtil.nowMs()) {
        self.id = id
        self.shopId = shopId
        self.bankBin = bankBin
        self.bankName = bankName
        self.accountNumber = accountNumber
        self.accountName = accountName
        self.enabled = enabled
        self.isActive = isActive
        self.updatedAtUtc = updatedAtUtc
    }

    private enum CodingKeys: String, CodingKey {
        case id, shopId, bankBin, bankName, accountNumber, accountName, enabled, isActive, updatedAtUtc
    }

    /// Backup/LAN từ bản cũ chưa có id/isActive: tài khoản duy nhất của shop được coi là đang dùng.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shopId = try container.decode(String.self, forKey: .shopId)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? "pa-\(shopId)"
        bankBin = try container.decode(String.self, forKey: .bankBin)
        bankName = try container.decode(String.self, forKey: .bankName)
        accountNumber = try container.decode(String.self, forKey: .accountNumber)
        accountName = try container.decode(String.self, forKey: .accountName)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        updatedAtUtc = try container.decodeIfPresent(Int64.self, forKey: .updatedAtUtc) ?? 0
    }

    public var normalized: PaymentAccountConfig {
        PaymentAccountConfig(
            id: id,
            shopId: shopId,
            bankBin: bankBin.filter(\.isNumber),
            bankName: bankName.trimmingCharacters(in: .whitespacesAndNewlines),
            accountNumber: accountNumber.filter { $0.isLetter || $0.isNumber },
            accountName: VietQR.normalizedAccountName(accountName),
            enabled: enabled,
            isActive: isActive,
            updatedAtUtc: updatedAtUtc
        )
    }

    public var maskedAccountNumber: String {
        let value = normalized.accountNumber
        guard value.count > 4 else { return value }
        return "••••" + String(value.suffix(4))
    }

    public var accountLast4: String {
        String(normalized.accountNumber.suffix(4))
    }

    public func validate() throws {
        let value = normalized
        guard value.bankBin.count == 6, value.bankBin.allSatisfy(\.isNumber) else {
            throw DomainError.paymentAccountInvalid(reason: "Mã BIN ngân hàng phải gồm 6 chữ số.")
        }
        guard (4...32).contains(value.accountNumber.count) else {
            throw DomainError.paymentAccountInvalid(reason: "Số tài khoản nhận chưa đúng độ dài.")
        }
        guard !value.accountName.isEmpty, value.accountName.count <= 50 else {
            throw DomainError.paymentAccountInvalid(reason: "Tên chủ tài khoản phải có từ 1 đến 50 ký tự không dấu.")
        }
        guard !value.bankName.isEmpty else {
            throw DomainError.paymentAccountInvalid(reason: "Hãy chọn hoặc nhập tên ngân hàng.")
        }
    }
}

public enum VietQR {
    public static let napasGuid = "A000000727"
    public static let transferToAccountService = "QRIBFTTA"

    /// Sinh payload VietQR động (có số tiền + nội dung đối soát) hoàn toàn offline.
    public static func payload(config: PaymentAccountConfig, amountVnd: Int64, content: String) throws -> String {
        try config.validate()
        guard amountVnd > 0 else {
            throw DomainError.paymentAccountInvalid(reason: "Số tiền VietQR phải lớn hơn 0.")
        }
        let account = config.normalized
        let purpose = normalizedPurpose(content)
        let beneficiary = tlv("00", account.bankBin) + tlv("01", account.accountNumber)
        let merchantAccount = tlv("00", napasGuid) + tlv("01", beneficiary) + tlv("02", transferToAccountService)
        var payload = tlv("00", "01")
        payload += tlv("01", "12")
        payload += tlv("38", merchantAccount)
        payload += tlv("52", "0000")
        payload += tlv("53", "704")
        payload += tlv("54", String(amountVnd))
        payload += tlv("58", "VN")
        payload += tlv("59", account.accountName)
        payload += tlv("60", "Vietnam")
        if !purpose.isEmpty {
            payload += tlv("62", tlv("08", purpose))
        }
        payload += "6304"
        return payload + crc16CcittFalse(payload)
    }

    /// QR tĩnh để chủ quầy kiểm tra cấu hình (không có số tiền).
    public static func staticPayload(config: PaymentAccountConfig, content: String = "QUAY TAP HOA") throws -> String {
        try config.validate()
        let account = config.normalized
        let beneficiary = tlv("00", account.bankBin) + tlv("01", account.accountNumber)
        let merchantAccount = tlv("00", napasGuid) + tlv("01", beneficiary) + tlv("02", transferToAccountService)
        var payload = tlv("00", "01")
        payload += tlv("01", "11")
        payload += tlv("38", merchantAccount)
        payload += tlv("52", "0000")
        payload += tlv("53", "704")
        payload += tlv("58", "VN")
        payload += tlv("59", account.accountName)
        payload += tlv("60", "Vietnam")
        let purpose = normalizedPurpose(content)
        if !purpose.isEmpty { payload += tlv("62", tlv("08", purpose)) }
        payload += "6304"
        return payload + crc16CcittFalse(payload)
    }

    public static func tlv(_ id: String, _ value: String) -> String {
        id + String(format: "%02d", value.count) + value
    }

    public static func crc16CcittFalse(_ text: String) -> String {
        var crc: UInt16 = 0xFFFF
        for byte in text.utf8 {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                if crc & 0x8000 != 0 {
                    crc = (crc << 1) ^ 0x1021
                } else {
                    crc <<= 1
                }
            }
        }
        return String(format: "%04X", crc)
    }

    public static func normalizedAccountName(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        let cleaned = folded.uppercased().map { character -> Character in
            if character == "Đ" { return "D" }
            if character.isLetter || character.isNumber || character == " " { return character }
            return " "
        }
        return String(cleaned).split(separator: " ").joined(separator: " ").prefix(50).trimmingCharacters(in: .whitespaces)
    }

    public static func normalizedPurpose(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        let allowed = folded.uppercased().filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == " " }
        return String(allowed.prefix(25)).trimmingCharacters(in: .whitespaces)
    }
}

/// Mã đơn đối soát: HD-YYYYMMDD-Q##-####-CC.
/// - Q## là mã quầy do máy chủ cấp (Q01 chủ quầy, Q02... nhân viên), không tái sử dụng trong cùng shop.
/// - #### là số thứ tự trong ngày của riêng quầy đó, cấp trong transaction nên hai quầy bán đồng thời không trùng.
/// - CC là hai số kiểm tra mod-97 để phát hiện gõ sai khi đối soát sao kê.
public enum OrderCode {
    public static func make(businessDate: String, counterCode: String, dailySequence: Int64) -> String {
        let compactDate = businessDate.replacingOccurrences(of: "-", with: "")
        let counter = normalizedCounterCode(counterCode)
        let sequence = String(format: "%04lld", max(1, dailySequence))
        let check = checkDigits(compactDate: compactDate, counterCode: counter, dailySequence: dailySequence)
        return "HD-\(compactDate)-\(counter)-\(sequence)-\(check)"
    }

    public static func normalizedCounterCode(_ value: String) -> String {
        let digits = value.filter(\.isNumber)
        let number = Int(digits) ?? 1
        return String(format: "Q%02d", max(1, min(99, number)))
    }

    public static func counterNumber(_ value: String) -> Int {
        Int(value.filter(\.isNumber)) ?? 0
    }

    public static func checkDigits(compactDate: String, counterCode: String, dailySequence: Int64) -> String {
        let numeric = compactDate + String(format: "%02d", counterNumber(counterCode)) + String(format: "%04lld", max(1, dailySequence)) + "00"
        var remainder = 0
        for character in numeric {
            guard let digit = character.wholeNumberValue else { continue }
            remainder = (remainder * 10 + digit) % 97
        }
        return String(format: "%02d", 98 - remainder)
    }

    public static func isValid(_ code: String) -> Bool {
        let parts = code.split(separator: "-").map(String.init)
        guard parts.count == 5, parts[0] == "HD", parts[1].count == 8,
              let sequence = Int64(parts[3]) else { return false }
        return checkDigits(compactDate: parts[1], counterCode: parts[2], dailySequence: sequence) == parts[4]
    }

    /// Mã cho đơn cũ trước khi có orderCode. Chỉ dùng khi giải mã backup/LAN cũ.
    public static func legacy(businessDate: String, deviceId: String, receiptNumber: Int64) -> String {
        make(businessDate: businessDate, counterCode: fallbackCounterCode(deviceId: deviceId), dailySequence: max(1, receiptNumber))
    }

    /// Dự phòng tạm thời cho thiết bị nhân viên bản cũ chưa nhận mã quầy từ máy chủ.
    public static func fallbackCounterCode(deviceId: String) -> String {
        var hash = 0
        for scalar in deviceId.unicodeScalars {
            hash = (hash * 31 + Int(scalar.value)) % 98
        }
        return String(format: "Q%02d", hash + 2)
    }
}

public struct OrderReservation: Equatable, Sendable {
    public var orderCode: String
    public var counterCode: String
    public var dailySequence: Int64
    public var businessDate: String

    public init(orderCode: String, counterCode: String, dailySequence: Int64, businessDate: String) {
        self.orderCode = orderCode
        self.counterCode = counterCode
        self.dailySequence = dailySequence
        self.businessDate = businessDate
    }
}

public enum CustomerInfoValidator {
    public static func normalizedName(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : String(trimmed.prefix(80))
    }

    public static func normalizedPhone(_ value: String?) throws -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return nil }
        let digits = trimmed.filter(\.isNumber)
        guard (8...15).contains(digits.count), trimmed.allSatisfy({ $0.isNumber || $0 == "+" || $0 == " " || $0 == "." || $0 == "-" }) else {
            throw DomainError.customerInfoInvalid(reason: "Số điện thoại khách chưa đúng định dạng.")
        }
        return trimmed
    }

    public static func normalizedNote(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : String(trimmed.prefix(160))
    }
}
