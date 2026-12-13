import Security
import XCTest
@testable import WhisperHotLib

/// Only removes fixture keys named by a unique test service.
func removeHistoryTestKey(service: String) throws {
    guard service.hasPrefix("com.aleksejsupilin.WhisperHot.tests.") else {
        throw CocoaError(.fileWriteNoPermission)
    }
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrAccount as String: Keychain.historyAccount,
        kSecAttrService as String: service,
        kSecAttrSynchronizable as String: false
    ]
    let status = SecItemDelete(query as CFDictionary)
    if status != errSecSuccess && status != errSecItemNotFound {
        throw Keychain.KeychainError.unexpectedStatus(status)
    }
}

final class KeychainTests: XCTestCase {
    func testAddingHistoryKeyPreservesOriginalBytesAndDeviceOnlyAttributes() throws {
        let service = "com.aleksejsupilin.WhisperHot.tests.\(UUID().uuidString)"
        addTeardownBlock { try removeHistoryTestKey(service: service) }
        XCTAssertNil(try Keychain.historyKey(service: service))
        let original = Data(repeating: 0xD5, count: 32)
        XCTAssertEqual(try Keychain.addHistoryKeyIfAbsent(original, service: service), original)
        XCTAssertEqual(try Keychain.addHistoryKeyIfAbsent(Data(repeating: 0x02, count: 32), service: service), original)
        XCTAssertEqual(try Keychain.historyKey(service: service), original)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: "history-encryption-key",
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: false,
            kSecReturnAttributes as String: true
        ]
        var match: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &match), errSecSuccess)
        let attributes = try XCTUnwrap(match as? [String: Any])
        // The legacy file-based macOS Keychain can omit this field on read.
        if let accessibility = attributes[kSecAttrAccessible as String] as? String {
            XCTAssertEqual(accessibility, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        }
    }
}
