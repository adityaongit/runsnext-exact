import Foundation
import Security

public protocol SessionStorage: Sendable {
    func read() throws -> SessionTokens?
    func save(_ tokens: SessionTokens) throws
    func clear() throws
}

public struct SessionVault: SessionStorage {
    public init() {}

    private var query: [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.buildnotifier.ios.session",
         kSecAttrAccount as String: "current"]
        if let group = Bundle.main.object(forInfoDictionaryKey: "BNPrivateKeychainGroup") as? String, !group.isEmpty {
            query[kSecAttrAccessGroup as String] = group
        }
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    public func read() throws -> SessionTokens? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        guard status != errSecItemNotFound else { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw vaultError(status) }
        return try JSONDecoder().decode(SessionTokens.self, from: data)
    }

    public func save(_ tokens: SessionTokens) throws {
        let data = try JSONEncoder().encode(tokens)
        let values: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw vaultError(status) }
    }

    public func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw vaultError(status) }
    }

    private func vaultError(_ code: OSStatus) -> APIError {
        APIError(code: "keychain", message: "The account session could not be accessed securely. Unlock your device and try again.", status: 0)
    }
}
