import Foundation

struct CachedDashboard: Codable {
    let repositories: RepositoriesResponse
    let activity: [ActivityEvent]
}

struct CacheStore {
    private let directory: URL

    init(accountID: String, rootDirectory: URL? = nil) {
        directory = Self.root(rootDirectory).appendingPathComponent(Self.filename(accountID), isDirectory: true)
    }

    func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(key)) else { return nil }
        return try? APIJSON.decoder().decode(type, from: data)
    }

    func save<T: Encodable>(_ value: T, key: String) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try APIJSON.encoder().encode(value).write(to: directory.appendingPathComponent(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            // A cache failure must never prevent showing freshly loaded data.
        }
    }

    func clear() { try? FileManager.default.removeItem(at: directory) }
    static func detailKey(_ id: String) -> String { filename(id) }

    static func migrateLegacyCache(rootDirectory: URL? = nil) {
        let root = root(rootDirectory)
        let marker = root.appendingPathComponent(".account-scoped-cache")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let entries = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
            for entry in entries {
                if try entry.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                    try FileManager.default.removeItem(at: entry)
                }
            }
            try Data().write(to: marker, options: .atomic)
        } catch {
            // Unscoped legacy data has no trustworthy account owner and is never read.
        }
    }

    private static func root(_ override: URL?) -> URL {
        override ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BuildNotifier", isDirectory: true)
    }

    private static func filename(_ value: String) -> String {
        Data(value.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_")
    }
}
