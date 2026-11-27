import RunsnextClient
import SwiftUI

struct NotificationStatusContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            LabeledContent("iPhone permission") {
                Text(store.notificationPermission.title).foregroundStyle(Color.secondaryText)
            }
            LabeledContent("Registration") {
                Text(store.notificationRegistration.title).foregroundStyle(Color.secondaryText)
            }
            if case .failed(let message) = store.notificationRegistration {
                Label {
                    Text(message).foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(.red).accessibilityHidden(true)
                }
                .font(.subheadline)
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

