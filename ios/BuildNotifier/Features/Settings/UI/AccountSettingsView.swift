import RunsnextClient
import SwiftUI

struct AccountSettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var deletingAccount = false
    @State private var signingOut = false
    @State private var pendingAction: AccountAction?

    private enum AccountAction { case signOut, deleteAccount }

    var body: some View {
        List {
            Section {
                Label(store.configuration.isDemo ? "Preview account" : "Signed in with Apple", systemImage: "person.crop.circle.badge.checkmark")
                Text("Your provider tokens are stored securely with your runsnext account.").font(.subheadline).foregroundStyle(Color.secondaryText)
            }
            Section {
                Button { signingOut = true } label: {
                    HStack(spacing: 8) {
                        Text(pendingAction == .signOut ? "Signing out…" : "Sign out")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if pendingAction == .signOut { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(pendingAction != nil)
            }
            Section {
                Button(role: .destructive) { deletingAccount = true } label: {
                    HStack(spacing: 8) {
                        Text(pendingAction == .deleteAccount ? "Deleting account…" : "Delete account")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if pendingAction == .deleteAccount { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(pendingAction != nil)
            } footer: {
                Text("Permanently remove your runsnext data. Your CircleCI and Vercel accounts are unaffected.")
                    .foregroundStyle(Color.secondaryText)
            }
        }
        .navigationTitle("Account").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete your runsnext account?", isPresented: $deletingAccount, titleVisibility: .visible) {
            Button("Delete account and data", role: .destructive) { perform(.deleteAccount) }
        } message: { Text("This removes connections, watched projects, activity, and notification registrations.") }
        .confirmationDialog("Sign out?", isPresented: $signingOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { perform(.signOut) }
        } message: { Text("This iPhone will stop receiving alerts, and its saved build data will be cleared.") }
    }

    private func perform(_ action: AccountAction) {
        guard pendingAction == nil else { return }
        pendingAction = action
        Task {
            defer { pendingAction = nil }
            switch action {
            case .signOut: await store.signOut()
            case .deleteAccount: await store.deleteAccount()
            }
        }
    }
}

