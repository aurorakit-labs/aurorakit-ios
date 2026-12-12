import Foundation
import Security
import CryptoKit

/// Lưu khóa/danh tính ghép quầy trong Keychain (handoff mục 1, lan-v1 mục 2).
/// Không bao giờ log giá trị bí mật.
public enum KeychainStore {
    private static let service = "com.quaytaphoa.app.identity"

    public static func set(_ value: String, forKey key: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    public static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public static func remove(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }

    // Khóa dùng trong app
    public static let deviceIdKey = "deviceId"
    public static let identityKey = "deviceIdentityKey"
    public static let hostFingerprintKey = "hostFingerprint"
    public static let pairedShopIdKey = "pairedShopId"
    public static let pairedHostDeviceIdKey = "pairedHostDeviceId"
    public static let deviceRoleKey = "deviceRole"
}

/// Danh tính thiết bị: UUID ổn định + khóa đối xứng sinh tại máy, fingerprint rút gọn để đối chiếu khi ghép.
public enum DeviceIdentity {
    public static var deviceId: String {
        if let existing = KeychainStore.get(KeychainStore.deviceIdKey) { return existing }
        let new = UUID().uuidString
        KeychainStore.set(new, forKey: KeychainStore.deviceIdKey)
        return new
    }

    /// Khóa danh tính (32 byte ngẫu nhiên, base64) — dùng làm vật liệu xác thực phiên LAN.
    public static var identityKey: String {
        if let existing = KeychainStore.get(KeychainStore.identityKey) { return existing }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let encoded = Data(bytes).base64EncodedString()
        KeychainStore.set(encoded, forKey: KeychainStore.identityKey)
        return encoded
    }

    /// Fingerprint hiển thị khi ghép quầy: 8 ký tự đầu của SHA-256 khóa danh tính (dạng hex nhóm 4).
    public static var fingerprint: String {
        Fingerprint.of(identityKey)
    }
}

public enum Fingerprint {
    public static func of(_ material: String) -> String {
        let digest = SHA256.hash(Data(material.utf8))
        let hex = digest.prefix(4).map { String(format: "%02X", $0) }.joined()
        return "\(hex.prefix(4))-\(hex.suffix(4))"
    }
}

// SHA-256 qua CryptoKit (có sẵn trên iOS 17).
enum SHA256 {
    static func hash(_ data: Data) -> [UInt8] {
        Array(CryptoKit.SHA256.hash(data: data))
    }
}
