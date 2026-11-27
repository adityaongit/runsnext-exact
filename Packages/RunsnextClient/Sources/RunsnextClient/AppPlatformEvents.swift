import Foundation

public enum AppPlatformEvent {
    case pushTokenChanged
    case pushRegistrationFailed(Error)
    case buildOpened(String)
    case buildsChanged
}

@MainActor
public final class AppPlatformEvents {
    public let installation: InstallationState
    public var onEvent: ((AppPlatformEvent) -> Void)? {
        didSet {
            guard let onEvent else { return }
            let events = pendingEvents
            pendingEvents = []
            for event in events { onEvent(event) }
        }
    }
    private var pendingEvents: [AppPlatformEvent] = []

    public init(installation: InstallationState? = nil) {
        self.installation = installation ?? InstallationState()
    }

    public func receivedPushToken(_ token: Data) {
        let encoded = token.map { String(format: "%02x", $0) }.joined()
        guard installation.pushToken != encoded else { return }
        installation.pushToken = encoded
        send(.pushTokenChanged)
    }

    public func registrationFailed(_ error: Error) {
        send(.pushRegistrationFailed(error))
    }

    public func openedBuild(_ id: String) {
        installation.pendingBuildID = id
        send(.buildOpened(id))
    }

    public func buildsChanged() {
        send(.buildsChanged)
    }

    private func send(_ event: AppPlatformEvent) {
        if let onEvent { onEvent(event) }
        else { pendingEvents.append(event) }
    }

}
