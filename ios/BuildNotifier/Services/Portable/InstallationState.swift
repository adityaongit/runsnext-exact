import Foundation

@MainActor
final class InstallationState {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var deviceID: String {
        if let existing = defaults.string(forKey: "deviceID") { return existing }
        let id = UUID().uuidString
        defaults.set(id, forKey: "deviceID")
        return id
    }

    var pushToken: String? {
        get { defaults.string(forKey: "apnsToken") }
        set { defaults.set(newValue, forKey: "apnsToken") }
    }

    var pendingBuildID: String? {
        get { defaults.string(forKey: "pendingBuildID") }
        set { defaults.set(newValue, forKey: "pendingBuildID") }
    }

    func consumePendingBuild() -> String? {
        defer { pendingBuildID = nil }
        return pendingBuildID
    }
}
