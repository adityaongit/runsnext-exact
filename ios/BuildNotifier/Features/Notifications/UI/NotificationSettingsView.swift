import SwiftUI

struct NotificationSettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var saving = false

    var body: some View {
        List {
            Section { NotificationStatusContent() }
            Section {
                preference("Build failed", symbol: "xmark.circle", keyPath: \.failure)
                preference("Approval required", symbol: "hand.raised", keyPath: \.approval)
                preference("Build succeeded", symbol: "checkmark.circle", keyPath: \.success)
                preference("Build started", symbol: "play.circle", keyPath: \.started)
            } header: { Text("Notify me when") } footer: {
                Text("Monitoring checks about once a minute. Alerts may take longer to arrive. Focus modes and iOS notification settings can affect how they appear.")
            }
        }
        .navigationTitle("Notifications").navigationBarTitleDisplayMode(.inline)
        .task { await store.refreshNotificationStatus() }
    }

    private func preference(_ title: String, symbol: String, keyPath: WritableKeyPath<NotificationPreferences, Bool>) -> some View {
        Toggle(isOn: Binding(get: { store.preferences[keyPath: keyPath] }, set: { value in
            var updated = store.preferences
            updated[keyPath: keyPath] = value
            saving = true
            Task { await store.savePreferences(updated); saving = false }
        })) { Label(title, systemImage: symbol) }
            .disabled(saving || store.configuration.isDemo)
    }
}

