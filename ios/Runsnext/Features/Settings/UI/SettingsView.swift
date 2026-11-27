import RunsnextClient
import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("runsnext.appearance") private var appearance = "system"
    @State private var connectionProvider: Provider?

    private var notificationStatus: NotificationDeliveryStatus {
        .resolve(permission: store.notificationPermission, registration: store.notificationRegistration)
    }

    var body: some View {
        List {
            Section {
                ForEach(store.connections) { connection in
                    NavigationLink {
                        ConnectionDetailView(connection: connection)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: connection.provider.symbol).foregroundStyle(Color.blue)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(connection.label)
                                Text(connection.needsReconnect ? "Reconnect to resume monitoring" : connection.provider.title)
                                    .font(.caption).foregroundStyle(Color.secondaryText)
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
                        Text("\(store.projects.filter(\.isWatched).count) watched").foregroundStyle(Color.secondaryText)
                    } label: {
                        Label("Manage projects", systemImage: "square.stack.3d.up")
                    }
                }
                if !store.configuration.isDemo && store.projects.contains(where: \.isWatched) {
                    NavigationLink {
                        List(store.projects.filter(\.isWatched)) { project in
                            NavigationLink {
                                ProjectMonitoringView(project: project)
                            } label: {
                                LabeledContent(project.name, value: project.monitoringMode?.title ?? project.provider.title)
                            }
                        }
                        .navigationTitle("Project monitoring")
                    } label: {
                        Label("Project monitoring", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
            } header: { Text("Connections").foregroundStyle(Color.secondaryText) }
            if let error = store.settingsError {
                Section { SettingsLoadError(message: error) }
            }
            Section {
                NavigationLink {
                    NotificationSettingsView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "bell.badge").foregroundStyle(Color.blue).frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Build alerts")
                            Text(notificationStatus.title).font(.caption).foregroundStyle(Color.secondaryText)
                        }
                    }
                }
            } header: { Text("Notifications").foregroundStyle(Color.secondaryText) }
            ProductionBranchesSection()
            Section {
                Picker("Theme", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
            } header: { Text("Appearance").foregroundStyle(Color.secondaryText) }
            Section {
                NavigationLink { AccountSettingsView() } label: { Label("Account", systemImage: "person.crop.circle") }
                NavigationLink { AboutView() } label: { Label("About runsnext", systemImage: "info.circle") }
            } header: { Text("Account & app").foregroundStyle(Color.secondaryText) }
        }
        .navigationTitle("Settings")
        .task { await store.loadSettings(); await store.refreshNotificationStatus() }
        .refreshable { await store.loadSettings(); await store.refreshNotificationStatus() }
        .sheet(item: $connectionProvider) { ConnectionView(provider: $0) }
    }
}

