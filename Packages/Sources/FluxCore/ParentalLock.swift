import CryptoKit
import Foundation
import Security

/// قفل الرقابة الأبوية: رمز PIN محفوظ كتجزئة مملّحة في Keychain، لا كنص صريح.
public enum ParentalLock {
    private static let service = "com.fluxtv.parental"
    private static let account = "pin-hash"

    public static var isPINSet: Bool { storedHash() != nil }

    public static func setPIN(_ pin: String) {
        let salt = UUID().uuidString
        let value = "\(salt):\(hash(pin: pin, salt: salt))"
        save(value)
    }

    public static func verify(_ pin: String) -> Bool {
        guard let stored = storedHash() else { return true }
        let parts = stored.components(separatedBy: ":")
        guard parts.count == 2 else { return false }
        return hash(pin: pin, salt: parts[0]) == parts[1]
    }

    public static func removePIN() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func hash(pin: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data("\(salt)|\(pin)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func save(_ value: String) {
        removePIN()
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    private static func storedHash() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
