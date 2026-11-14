import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("runsnext.appearance") private var appearance = "system"
    @State private var connectionProvider: Provider?

    var body: some View {
        List {
            Section("Connections") {
                ForEach(store.connections) { connection in
                    NavigationLink {
                        ConnectionDetailView(connection: connection)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: connection.provider.symbol).foregroundStyle(Color.blue)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(connection.label)
                                Text(connection.needsReconnect ? "Reconnect to resume monitoring" : connection.provider.title)
                                    .font(.caption).foregroundStyle(connection.needsReconnect ? .orange : .secondary)
                            }
                        }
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
                        Image(systemName: "bell.badge").foregroundStyle(Color.blue).frame(width: 24)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Build alerts")
                            Text(store.notificationPermission.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }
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
        .navigationTitle("Settings")
        .task { await store.loadSettings(); await store.refreshNotificationStatus() }
        .refreshable { await store.loadSettings(); await store.refreshNotificationStatus() }
        .sheet(item: $connectionProvider) { ConnectionView(provider: $0) }
    }
}

