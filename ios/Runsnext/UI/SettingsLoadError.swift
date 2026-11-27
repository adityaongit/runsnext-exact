import RunsnextClient
import AuthenticationServices
import SwiftUI

struct SettingsLoadError: View {
    @Environment(AppStore.self) private var store
    let message: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Couldn’t refresh your account", systemImage: "exclamationmark.triangle").font(.headline)
            Text(message).font(.subheadline).foregroundStyle(Color.secondaryText)
            Button("Try again") { Task { await store.loadSettings() } }.disabled(store.isLoadingSettings)
        }.padding(.vertical, 6)
    }
}

