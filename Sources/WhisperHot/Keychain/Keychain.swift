import Foundation
import Security

/// The history key uses the original generic-password identity so previously
/// encrypted records remain readable across upgrades.
enum Keychain {
    static let defaultService = "com.aleksejsupilin.WhisperHot"
    static let historyAccount = "history-encryption-key"

    enum KeychainError: LocalizedError {
        case invalidData
        case unexpectedStatus(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidData: return L10n.historyInvalidKey
            case .unexpectedStatus(let status):
                return SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
            }
        }
    }

    private static func query(service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: historyAccount,
            kSecAttrSynchronizable as String: false
        ]
    }

    static func historyKey(service: String) throws -> Data? {
        var request = query(service: service)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        guard let data = item as? Data else { throw KeychainError.invalidData }
        return data
    }

    /// Another caller might have created the key between read and add.
    /// Always return the winning key and preserve any existing item.
    static func addHistoryKeyIfAbsent(_ candidate: Data, service: String) throws -> Data {
        var item = query(service: service)
        item[kSecValueData as String] = candidate
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecSuccess { return candidate }
        if status == errSecDuplicateItem, let existing = try historyKey(service: service) {
            return existing
        }
        throw KeychainError.unexpectedStatus(status)
    }
}
