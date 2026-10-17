import Foundation

// The access-token subject is used only to namespace local preferences. It is not
// proof of identity and must never authorize requests or expose protected data.
extension SessionTokens {
    var accountIDForLocalPreferences: String? {
        let segments = accessToken.split(separator: ".", omittingEmptySubsequences: false)
        guard segments.count == 3 else { return nil }
        var payload = String(segments[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subject = object["sub"] as? String,
              let id = UUID(uuidString: subject) else { return nil }
        return id.uuidString.lowercased()
    }
}

enum SetupProgress: String {
    case inProgress, complete
}

struct SetupProgressStore {
    var defaults: UserDefaults = .standard

    func resolve(accountID: String?, hasConnections: Bool, hasWatchedProjects: Bool) -> SetupProgress {
        guard let accountID else {
            return hasConnections && hasWatchedProjects ? .complete : .inProgress
        }
        let key = storageKey(accountID)
        if let stored = defaults.string(forKey: key), let progress = SetupProgress(rawValue: stored) { return progress }
        // Migrate an interrupted setup from the first version to its signed-in account.
        let wasInProgress = defaults.bool(forKey: "runsnext.setupInProgress")
        let progress: SetupProgress = wasInProgress || !hasConnections || !hasWatchedProjects ? .inProgress : .complete
        defaults.set(progress.rawValue, forKey: key)
        defaults.removeObject(forKey: "runsnext.setupInProgress")
        return progress
    }

    func complete(accountID: String?) {
        guard let accountID else { return }
        defaults.set(SetupProgress.complete.rawValue, forKey: storageKey(accountID))
    }

    private func storageKey(_ accountID: String) -> String { "runsnext.setup.\(accountID)" }
}
