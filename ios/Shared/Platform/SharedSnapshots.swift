import Foundation
import RunsnextClient

enum SharedSnapshots {
    private static let key = "widgetSnapshot-v2"
    private static var defaults: UserDefaults? {
        guard let appGroup = Bundle.main.object(forInfoDictionaryKey: "RunsnextAppGroup") as? String,
              !appGroup.isEmpty else { return nil }
        return UserDefaults(suiteName: appGroup)
    }

    static func readForCurrentAccount() -> WidgetSnapshot {
        guard let data = defaults?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .empty }
        return snapshot
    }

    static func save(_ snapshot: WidgetSnapshot) -> Bool {
        guard let defaults, snapshot != readForCurrentAccount(), let data = try? JSONEncoder().encode(snapshot) else { return false }
        defaults.set(data, forKey: key)
        return true
    }

    static func clear() {
        defaults?.removeObject(forKey: key)
        defaults?.removeObject(forKey: "widgetSnapshot")
    }
}
