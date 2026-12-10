import Foundation
import Security

public protocol SessionStorage: Sendable {
    func read() throws -> SessionTokens?
    func save(_ tokens: SessionTokens) throws
    func clear() throws
}

public struct SessionVault: SessionStorage {
    private static let service = "com.fntune.runsnext.session"
    private static let legacyService = "com.buildnotifier.ios.session"

    public init() {}

    private func query(service: String) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "current"]
        if let group = Bundle.main.object(forInfoDictionaryKey: "RunsnextPrivateKeychainGroup") as? String, !group.isEmpty {
            query[kSecAttrAccessGroup as String] = group
        }
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    public func read() throws -> SessionTokens? {
        if let tokens = try read(service: Self.service) { return tokens }
        guard let legacy = try read(service: Self.legacyService) else { return nil }
        try? save(legacy)
        return legacy
    }

    private func read(service: String) throws -> SessionTokens? {
        var request = query(service: service)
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
        let target = query(service: Self.service)
        var status = SecItemUpdate(target as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(target.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw vaultError(status) }
        SecItemDelete(query(service: Self.legacyService) as CFDictionary)
    }

    public func clear() throws {
        for service in [Self.service, Self.legacyService] {
            let status = SecItemDelete(query(service: service) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw vaultError(status) }
        }
    }

    private func vaultError(_ code: OSStatus) -> APIError {
        APIError(code: "keychain", message: "The account session could not be accessed securely. Unlock your device and try again.", status: 0)
    }
}
