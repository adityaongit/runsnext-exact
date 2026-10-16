import Foundation

struct WidgetBuild: Codable, Identifiable {
    let id: String
    let repositoryID: String
    let projectName: String
    let branch: String
    let status: String
}

struct WidgetSnapshot: Codable {
    let updatedAt: Date
    let builds: [WidgetBuild]
    let credentialFingerprint: String?
    init(updatedAt: Date, builds: [WidgetBuild], credentialFingerprint: String? = nil) {
        self.updatedAt = updatedAt
        self.builds = builds
        self.credentialFingerprint = credentialFingerprint
    }
    static let empty = WidgetSnapshot(updatedAt: .distantPast, builds: [])
}

enum SharedSnapshots {
    static var appGroup: String { Bundle.main.object(forInfoDictionaryKey: "BNAppGroup") as? String ?? "" }
    static var defaults: UserDefaults? { appGroup.isEmpty ? nil : UserDefaults(suiteName: appGroup) }
    static func read() -> WidgetSnapshot {
        guard let data = defaults?.data(forKey: "widgetSnapshot"), let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .empty }
        return snapshot
    }
    static func readForCurrentAccount() -> WidgetSnapshot {
        guard let credentials = WidgetCredentialStore.read() else { return .empty }
        let snapshot = read()
        return snapshot.credentialFingerprint == credentials.fingerprint ? snapshot : .empty
    }
    static func save(_ snapshot: WidgetSnapshot) {
        defaults?.set(try? JSONEncoder().encode(snapshot), forKey: "widgetSnapshot")
    }
    static func clear() { defaults?.removeObject(forKey: "widgetSnapshot") }
}
