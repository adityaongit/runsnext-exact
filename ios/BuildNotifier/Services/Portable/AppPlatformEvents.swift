import Foundation

enum AppPlatformEvent {
    case pushTokenChanged
    case pushRegistrationFailed(Error)
    case buildOpened(String)
    case buildsChanged
}

@MainActor
final class AppPlatformEvents {
    let installation: InstallationState
    var onEvent: ((AppPlatformEvent) -> Void)? {
        didSet {
            guard let onEvent else { return }
            let events = pendingEvents
            pendingEvents = []
            for event in events { onEvent(event) }
        }
    }
    private var pendingEvents: [AppPlatformEvent] = []

    init(installation: InstallationState? = nil) {
        self.installation = installation ?? InstallationState()
    }

    func receivedPushToken(_ token: Data) {
        installation.pushToken = token.map { String(format: "%02x", $0) }.joined()
        send(.pushTokenChanged)
    }

    func registrationFailed(_ error: Error) {
        send(.pushRegistrationFailed(error))
    }

    func openedBuild(_ id: String) {
        installation.pendingBuildID = id
        send(.buildOpened(id))
    }

    func buildsChanged() {
        send(.buildsChanged)
    }

    private func send(_ event: AppPlatformEvent) {
        if let onEvent { onEvent(event) }
        else { pendingEvents.append(event) }
    }

}
