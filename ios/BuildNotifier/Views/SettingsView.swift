import AuthenticationServices
import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("runsnext.appearance") private var appearance = "system"
    @State private var connectionProvider: Provider?

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.title2).foregroundStyle(RunTheme.accent)
                        .frame(width: 48, height: 48)
                        .background(RunTheme.accent.opacity(0.12), in: .rect(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Make it yours").font(.title3.weight(.semibold))
                        Text(store.configuration.isDemo ? "Preview mode" : "Your projects. Your preferences.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)

            Section("Connections") {
                ForEach(store.connections) { connection in
                    NavigationLink {
                        ConnectionDetailView(connection: connection)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: connection.provider.symbol).foregroundStyle(RunTheme.accent)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(connection.label).font(.body.weight(.medium))
                                Text(connection.needsReconnect ? "Reconnect to resume monitoring" : connection.provider.title)
                                    .font(.caption).foregroundStyle(connection.needsReconnect ? .orange : .secondary)
                            }
                        }.padding(.vertical, 4)
                    }
                }
                Menu {
                    ForEach(Provider.allCases) { provider in
                        Button(provider.title, systemImage: provider.symbol) { connectionProvider = provider }
                    }
                } label: {
                    Label("Connect a provider", systemImage: "plus.circle")
                }
                NavigationLink {
                    ManageProjectsView()
                } label: {
                    LabeledContent {
                        Text("\(store.projects.filter(\.isWatched).count) watched").foregroundStyle(.secondary)
                    } label: {
                        Label("Manage projects", systemImage: "square.stack.3d.up")
                    }
                }
            }
            if let error = store.settingsError {
                Section { SettingsLoadError(message: error) }
            }
            Section("Notifications") {
                NavigationLink {
                    NotificationSettingsView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "bell.badge").foregroundStyle(RunTheme.accent).frame(width: 24)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Build alerts")
                            Text(store.notificationPermission.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
            }
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
            }
            Section("Account & app") {
                NavigationLink { AccountSettingsView() } label: { Label("Account", systemImage: "person.crop.circle") }
                NavigationLink { AboutView() } label: { Label("About runsnext", systemImage: "info.circle") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(RunTheme.canvas)
        .navigationTitle("Settings")
        .task { await store.loadSettings(); await store.refreshNotificationStatus() }
        .refreshable { await store.loadSettings(); await store.refreshNotificationStatus() }
        .sheet(item: $connectionProvider) { ConnectionView(provider: $0) }
    }
}

struct ConnectionView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let provider: Provider
    var replacingConnection: Connection? = nil
    @State private var token = ""
    @State private var connecting = false
    @State private var connected = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if connected {
                    Section {
                        VStack(alignment: .leading, spacing: 14) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 40)).foregroundStyle(.green)
                            Text(replacingConnection == nil ? "\(provider.title) connected" : "API token updated").font(.title2.weight(.bold))
                            Text(replacingConnection == nil ? "Your projects are ready to choose. Turn on the ones you want to follow." : "Your connection is ready. Your watched projects and build history are unchanged.")
                                .foregroundStyle(.secondary)
                            NavigationLink(replacingConnection == nil ? "Choose projects" : "View projects") { ManageProjectsView() }
                                .buttonStyle(.borderedProminent).tint(RunTheme.accent)
                        }.padding(.vertical, 16)
                    }
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Image(systemName: provider.symbol).font(.largeTitle).foregroundStyle(RunTheme.accent)
                            Text(replacingConnection == nil ? "Bring your builds along." : "Refresh your connection.").font(.title2.weight(.bold))
                            Text(provider == .circleci
                                 ? "Connect with a personal API token from your CircleCI user settings. Project API tokens won’t work here."
                                 : "Create a Vercel access token with access to the account or team you want to follow.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }.padding(.vertical, 12)
                    }
                    Section {
                        Link(destination: tokenURL) {
                            Label("1. Create a \(provider.title) token", systemImage: "arrow.up.right.square")
                        }
                        SecureField("2. Paste your token", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .privacySensitive()
                            .disabled(connecting)
                        if let error {
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(.callout).foregroundStyle(.red).accessibilityAddTraits(.updatesFrequently)
                        }
                        Button {
                            Task { await connect() }
                        } label: {
                            HStack {
                                Text(connecting ? "Connecting…" : replacingConnection == nil ? "Connect \(provider.title)" : "Replace API token")
                                Spacer()
                                if connecting { ProgressView() } else { Image(systemName: "arrow.right") }
                            }
                        }
                        .disabled(connecting || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } header: { Text("Personal API token") } footer: {
                        Text("Your token is encrypted on the runsnext server. It stays out of notifications and widgets.")
                    }
                    if replacingConnection == nil && provider == .vercel && store.configuration.vercelOAuthEnabled {
                        Section {
                            Button("Connect in browser", systemImage: "safari") { Task { await connectInBrowser() } }
                                .disabled(connecting)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RunTheme.canvas)
            .navigationTitle(provider.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(connected ? "Done" : "Cancel") { token = ""; dismiss() }.disabled(connecting)
                }
            }
            .interactiveDismissDisabled(connecting)
        }
        .tint(RunTheme.accent)
    }

    private var tokenURL: URL {
        URL(string: provider == .circleci ? "https://app.circleci.com/settings/user/tokens" : "https://vercel.com/account/tokens")!
    }

    private func connect() async {
        connecting = true
        error = nil
        defer { connecting = false }
        do {
            if let replacingConnection {
                try await store.replaceCredential(for: replacingConnection, token: token)
            } else {
                try await store.connect(provider: provider, token: token)
            }
            token = ""
            connected = true
        } catch { self.error = error.localizedDescription }
    }

    private func connectInBrowser() async {
        connecting = true
        error = nil
        defer { connecting = false }
        do { try await store.connectVercel(); connected = true }
        catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin { return }
        catch { self.error = error.localizedDescription }
    }
}

private struct ConnectionDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let connection: Connection
    @State private var reconnecting: Connection?
    @State private var confirmingDisconnect = false
    @State private var disconnecting = false

    private var current: Connection { store.connections.first { $0.id == connection.id } ?? connection }

    var body: some View {
        List {
            Section {
                Label(current.label, systemImage: current.provider.symbol).font(.title3.weight(.semibold))
                Label(current.needsReconnect ? "Reconnect to resume monitoring" : "Connected", systemImage: current.needsReconnect ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(current.needsReconnect ? .orange : .green)
                LabeledContent("Provider", value: current.provider.title)
                LabeledContent("Watched projects", value: "\(store.projects.filter { $0.connectionId == current.id && $0.isWatched }.count)")
            }
            Section {
                NavigationLink("Manage projects") { ManageProjectsView() }
                Button("Replace API token") { reconnecting = current }
            }
            Section {
                Button("Disconnect \(current.provider.title)", role: .destructive) { confirmingDisconnect = true }
                    .disabled(disconnecting)
            } footer: { Text("Disconnecting stops monitoring this account and removes its saved token.") }
        }
        .scrollContentBackground(.hidden).background(RunTheme.canvas)
        .navigationTitle(current.provider.title).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $reconnecting) { ConnectionView(provider: $0.provider, replacingConnection: $0) }
        .confirmationDialog("Disconnect \(current.label)?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                disconnecting = true
                Task {
                    await store.disconnect(current)
                    disconnecting = false
                    if !store.connections.contains(where: { $0.id == connection.id }) { dismiss() }
                }
            }
        } message: { Text("Monitoring stops for this connection. You can reconnect it at any time.") }
    }
}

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
        .scrollContentBackground(.hidden).background(RunTheme.canvas)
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

struct NotificationStatusContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            statusRow("iPhone permission", detail: store.notificationPermission.title,
                      symbol: store.notificationPermission.permitsNotifications ? "checkmark.circle.fill" : "bell.badge",
                      ready: store.notificationPermission.permitsNotifications)
            statusRow("runsnext registration", detail: store.notificationRegistration.title,
                      symbol: store.notificationRegistration == .registered ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right",
                      ready: store.notificationRegistration == .registered)
            if case .failed(let message) = store.notificationRegistration {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
            switch NotificationSetupAction.resolve(permission: store.notificationPermission, registration: store.notificationRegistration) {
            case .checkPermission:
                Button("Check permission", systemImage: "arrow.clockwise") { Task { await store.refreshNotificationStatus() } }
            case .requestPermission:
                Button("Enable notifications", systemImage: "bell.badge") { Task { await store.requestNotifications() } }
                    .buttonStyle(.borderedProminent).tint(RunTheme.accent)
            case .retryRegistration:
                Button("Retry registration", systemImage: "arrow.clockwise") { Task { await store.retryNotificationRegistration() } }
            case .waitingForRegistration:
                ProgressView("Connecting this iPhone…").font(.subheadline)
            case .openSettings:
                if store.notificationPermission == .denied {
                    Text("Allow notifications in iPhone Settings to receive build alerts.").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("This iPhone is registered for alerts. Registration doesn’t confirm that an individual notification was delivered.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("iPhone notification settings", systemImage: "arrow.up.right.square") { openSystemSettings() }
                    .font(.subheadline)
            }
        }
        .padding(.vertical, 8)
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }

    private func statusRow(_ title: String, detail: String, symbol: String, ready: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(ready ? .green : RunTheme.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }
}

struct SettingsLoadError: View {
    @Environment(AppStore.self) private var store
    let message: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Couldn’t refresh your account", systemImage: "exclamationmark.triangle").font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
            Button("Try again") { Task { await store.loadSettings() } }.disabled(store.isLoadingSettings)
        }.padding(.vertical, 6)
    }
}

private struct AccountSettingsView: View {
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
        .scrollContentBackground(.hidden).background(RunTheme.canvas)
        .navigationTitle("Account").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete your runsnext account?", isPresented: $deletingAccount, titleVisibility: .visible) {
            Button("Delete account and data", role: .destructive) { Task { await store.deleteAccount() } }
        } message: { Text("This removes connections, watched projects, activity, and notification registrations.") }
        .confirmationDialog("Sign out?", isPresented: $signingOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await store.signOut() } }
        } message: { Text("This iPhone will stop receiving alerts, and its saved build data will be cleared.") }
    }
}

private struct AboutView: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        List {
            Section {
                Text("runsnext").font(.largeTitle.weight(.bold))
                Text("Stay close to every release.").foregroundStyle(.secondary)
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")
            }
            Section {
                if let url = store.configuration.privacyURL { Link("Privacy policy", destination: url) }
                if let url = store.configuration.supportURL { Link("Get support", destination: url) }
            }
            Section {
                Text("Builds refresh about once a minute. Widgets refresh independently and show their last sync time. Apple controls background refresh and notification delivery.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden).background(RunTheme.canvas)
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
    }
}
