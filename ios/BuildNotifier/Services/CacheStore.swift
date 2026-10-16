import Foundation

struct CachedDashboard: Codable {
    let repositories: RepositoriesResponse
    let activity: [ActivityEvent]
}

struct CacheStore {
    private var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("BuildNotifier", isDirectory: true)
    }
    func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(key)) else { return nil }
        return try? APIJSON.decoder().decode(type, from: data)
    }
    func save<T: Encodable>(_ value: T, key: String) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try APIJSON.encoder().encode(value).write(to: directory.appendingPathComponent(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { /* A cache failure must never prevent showing freshly loaded data. */ }
    }
    func clear() { try? FileManager.default.removeItem(at: directory) }
    static func detailKey(_ id: String) -> String { Data(id.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_") }
}
