import SwiftUI

struct NotificationStatusContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            LabeledContent("iPhone permission", value: store.notificationPermission.title)
            LabeledContent("Registration", value: store.notificationRegistration.title)
            if case .failed(let message) = store.notificationRegistration {
                Label(message, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.red)
            }
            switch NotificationSetupAction.resolve(permission: store.notificationPermission, registration: store.notificationRegistration) {
            case .checkPermission:
                Button("Check permission", systemImage: "arrow.clockwise") { Task { await store.refreshNotificationStatus() } }
            case .requestPermission:
                Button("Enable notifications", systemImage: "bell.badge") { Task { await store.requestNotifications() } }
            case .retryRegistration:
                Button("Retry registration", systemImage: "arrow.clockwise") { Task { await store.retryNotificationRegistration() } }
            case .waitingForRegistration:
                ProgressView("Registering this iPhone…")
            case .openSettings:
                Button("Open notification settings", systemImage: "arrow.up.right.square") { openSystemSettings() }
            }
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }
}

