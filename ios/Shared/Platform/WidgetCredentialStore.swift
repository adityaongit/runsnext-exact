import RunsnextClient
import Foundation
import Security

enum WidgetCredentialStore {
    private static let service = "com.fntune.runsnext.widget"
    private static let legacyService = "com.buildnotifier.widget"

    private static func query(service: String) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: "snapshot-reader"]
        if let group = Bundle.main.object(forInfoDictionaryKey: "RunsnextWidgetKeychainGroup") as? String, !group.isEmpty {
            query[kSecAttrAccessGroup as String] = group
        }
        return query
    }
    static func read() -> WidgetCredentials? {
        if let credentials = read(service: service) { return credentials }
        guard let legacy = read(service: legacyService) else { return nil }
        try? save(legacy)
        return legacy
    }
    private static func read(service: String) -> WidgetCredentials? {
        var request = query(service: service)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetCredentials.self, from: data)
    }
    static func save(_ credentials: WidgetCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let values: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let target = query(service: service)
        var status = SecItemUpdate(target as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(target.merging(values) { _, new in new } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        SecItemDelete(query(service: legacyService) as CFDictionary)
    }
    static func clear() {
        SecItemDelete(query(service: service) as CFDictionary)
        SecItemDelete(query(service: legacyService) as CFDictionary)
    }
}
