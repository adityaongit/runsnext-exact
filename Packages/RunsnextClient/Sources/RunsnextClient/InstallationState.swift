import Foundation

@MainActor
public final class InstallationState {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var deviceID: String {
        if let existing = defaults.string(forKey: "deviceID") { return existing }
        let id = UUID().uuidString
        defaults.set(id, forKey: "deviceID")
        return id
    }

    public var pushToken: String? {
        get { defaults.string(forKey: "apnsToken") }
        set { defaults.set(newValue, forKey: "apnsToken") }
    }

    public var pendingBuildID: String? {
        get { defaults.string(forKey: "pendingBuildID") }
        set { defaults.set(newValue, forKey: "pendingBuildID") }
    }

    public func consumePendingBuild() -> String? {
        defer { pendingBuildID = nil }
        return pendingBuildID
    }
}
