import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var connectionProvider: Provider?
    @State private var disconnecting: Connection?
    @State private var deletingAccount = false
    @State private var signingOut = false
    @State private var saving = false
    @State private var changingProjectIDs: Set<String> = []

    var body: some View {
        List {
            Section {
                Label("Build Notifier", systemImage: "square.stack.3d.up.fill").font(.title3.weight(.semibold))
                Text("Your release companion").foregroundStyle(.secondary)
                if store.configuration.isDemo { Text("Preview mode · actions require a connected account").font(.caption).foregroundStyle(.orange) }
            }
            Section("Connections") {
                ForEach(store.connections) { connection in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(connection.label, systemImage: connection.provider.symbol)
                        if connection.needsReconnect { Label("Reconnect this account", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                        Button("Disconnect", role: .destructive) { disconnecting = connection }.font(.callout)
                    }.padding(.vertical, 4)
                }
                ForEach(Provider.allCases) { provider in
                    Button("Connect \(provider.title)", systemImage: "plus.circle") { connectionProvider = provider }
                }
            }
            Section {
                ForEach(store.projects) { project in
                    Toggle(isOn: Binding(get: { store.projects.first(where: { $0.id == project.id })?.isWatched ?? false }, set: { value in
                        changingProjectIDs.insert(project.id)
                        Task { await store.setWatched(project, watched: value); changingProjectIDs.remove(project.id) }
                    })) {
                        VStack(alignment: .leading) {
                            Text(project.name)
                            Text(project.provider.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(changingProjectIDs.contains(project.id))
                }
                if store.projects.isEmpty { Text("Connect a provider to choose projects.").foregroundStyle(.secondary) }
            } header: { Text("Watched projects") } footer: { Text("Watch up to 10 projects during the beta. New connections start with a fresh baseline.") }
            Section("Notifications") {
                Button("Enable push notifications", systemImage: "bell.badge") { Task { await store.requestNotifications() } }
                preference("Build succeeded", keyPath: \.success)
                preference("Build failed", keyPath: \.failure)
                preference("Approval required", keyPath: \.approval)
                preference("Build started", keyPath: \.started)
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")
                if let url = store.configuration.privacyURL { Link("Privacy policy", destination: url) }
                if let url = store.configuration.supportURL { Link("Get support", destination: url) }
                Text("Monitoring refreshes about once a minute. Widgets refresh independently and show their last sync time. Apple controls refresh and notification delivery.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Button("Sign out") { signingOut = true }
                Button("Delete account", role: .destructive) { deletingAccount = true }
            }
        }
        .navigationTitle("Settings")
        .task { await store.loadSettings() }
        .refreshable { await store.loadSettings() }
        .sheet(item: $connectionProvider) { ConnectionView(provider: $0) }
        .confirmationDialog("Disconnect account?", isPresented: Binding(get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } }), titleVisibility: .visible) {
            if let connection = disconnecting {
                Button("Disconnect \(connection.label)", role: .destructive) { disconnecting = nil; Task { await store.disconnect(connection) } }
            }
        } message: { Text("Monitoring stops for this connection and its saved credential is removed.") }
        .confirmationDialog("Delete your Build Notifier account?", isPresented: $deletingAccount, titleVisibility: .visible) {
            Button("Delete account and data", role: .destructive) { Task { await store.deleteAccount() } }
        } message: { Text("This removes provider connections, watched projects, activity, and notification registrations. Your CircleCI and Vercel accounts remain yours.") }
        .confirmationDialog("Sign out?", isPresented: $signingOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await store.signOut() } }
        } message: { Text("This iPhone will stop receiving alerts, and its saved build data will be cleared.") }
    }

    private func preference(_ title: String, keyPath: WritableKeyPath<NotificationPreferences, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { store.preferences[keyPath: keyPath] }, set: { value in
            var updated = store.preferences
            updated[keyPath: keyPath] = value
            saving = true
            Task { await store.savePreferences(updated); saving = false }
        }))
        .disabled(saving)
    }
}

private struct ConnectionView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let provider: Provider
    @State private var token = ""
    @State private var connecting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(provider.title, systemImage: provider.symbol).font(.title2.weight(.semibold))
                    Text(provider == .circleci ? "Create a personal API token in CircleCI, paste it below, then choose projects to watch." : "Connect your Vercel account securely in your browser, or use a personal access token.")
                        .foregroundStyle(.secondary)
                }
                if provider == .vercel {
                    Section {
                        Button("Connect in browser", systemImage: "safari") { Task { await connectInBrowser() } }
                            .disabled(connecting)
                    }
                }
                Section("Personal API token") {
                    SecureField("Paste token", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .privacySensitive()
                    Link("Create a \(provider.title) token", destination: URL(string: provider == .circleci ? "https://app.circleci.com/settings/user/tokens" : "https://vercel.com/account/tokens")!)
                    Button(connecting ? "Connecting…" : "Connect with token") { Task { await connect() } }
                        .disabled(connecting || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                Section {
                    Text("Your token is encrypted on the Build Notifier server. It is never included in widgets or notification content.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Connect \(provider.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { token = ""; dismiss() }.disabled(connecting) } }
            .interactiveDismissDisabled(connecting)
        }
    }

    private func connect() async {
        connecting = true
        defer { connecting = false }
        do { try await store.connect(provider: provider, token: token); token = ""; dismiss() }
        catch { self.error = error.localizedDescription }
    }
    private func connectInBrowser() async {
        connecting = true
        defer { connecting = false }
        do { try await store.connectVercel(); dismiss() }
        catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin { return }
        catch { self.error = error.localizedDescription }
    }
}

import AuthenticationServices
