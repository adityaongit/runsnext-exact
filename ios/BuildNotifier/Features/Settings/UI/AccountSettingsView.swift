import SwiftUI

struct AccountSettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var deletingAccount = false
    @State private var signingOut = false

    var body: some View {
        List {
            Section {
                Label(store.configuration.isDemo ? "Preview account" : "Signed in with Apple", systemImage: "person.crop.circle.badge.checkmark")
                Text("Your provider tokens are stored securely with your runsnext account.").font(.subheadline).foregroundStyle(.secondary)
            }
            Section { Button("Sign out") { signingOut = true } }
            Section {
                Button("Delete account", role: .destructive) { deletingAccount = true }
            } footer: { Text("Permanently remove your runsnext data. Your CircleCI and Vercel accounts are unaffected.") }
        }
        .navigationTitle("Account").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete your runsnext account?", isPresented: $deletingAccount, titleVisibility: .visible) {
            Button("Delete account and data", role: .destructive) { Task { await store.deleteAccount() } }
        } message: { Text("This removes connections, watched projects, activity, and notification registrations.") }
        .confirmationDialog("Sign out?", isPresented: $signingOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await store.signOut() } }
        } message: { Text("This iPhone will stop receiving alerts, and its saved build data will be cleared.") }
    }
}

