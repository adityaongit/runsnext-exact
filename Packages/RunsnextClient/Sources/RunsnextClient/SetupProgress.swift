import Foundation

public enum SetupProgress: String {
    case inProgress, complete
}

public struct SetupProgressStore {
    let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func resolve(accountID: String?, hasConnections: Bool, hasWatchedProjects: Bool) -> SetupProgress {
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

    public func complete(accountID: String?) {
        guard let accountID else { return }
        defaults.set(SetupProgress.complete.rawValue, forKey: storageKey(accountID))
    }

    private func storageKey(_ accountID: String) -> String { "runsnext.setup.\(accountID)" }
}
