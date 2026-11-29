import RunsnextClient
import RunsnextDesign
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
                            Image(systemName: connection.provider.symbol).foregroundStyle(Color.accentColor)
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
                if store.projects.contains(where: \.isWatched) {
                    NavigationLink {
                        ProjectMonitoringList()
                    } label: {
                        Label(RunCopy.projectMonitoring, systemImage: "antenna.radiowaves.left.and.right")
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
                        Image(systemName: "bell.badge").foregroundStyle(Color.accentColor).frame(width: 24)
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


/// Every watched project's monitoring, and switching them all to webhooks at once.
private struct ProjectMonitoringList: View {
    @Environment(AppStore.self) private var store
    @State private var confirming = false
    @State private var switching = false
    @State private var results: [WebhookSwitchResult]?
    @State private var error: String?

    var body: some View {
        let projects = store.projects.filter(\.isWatched)
        List {
            Section {
                ForEach(projects) { project in
                    NavigationLink {
                        ProjectMonitoringView(project: project)
                    } label: {
                        LabeledContent(project.name, value: project.monitoringMode?.title ?? project.provider.title)
                    }
                }
            }
            Section {
                Button(RunCopy.switchAllProjects) { confirming = true }
                    .disabled(switching)
                if switching { ProgressView(RunCopy.switchingAll) }
                if let error { Text(error).foregroundStyle(Palette.textSecondary) }
            } footer: {
                Text(RunCopy.monitoringHelp)
            }
            if let results {
                Section(RunCopy.switchAllResults) {
                    ForEach(results) { result in
                        WebhookSwitchRow(result: result, name: projects.first { $0.id == result.projectId }?.name ?? result.projectId)
                    }
                }
            }
        }
        .font(RunType.rowBody)
        .navigationTitle(RunCopy.projectMonitoring)
        .confirmationDialog(RunCopy.switchAllConfirmTitle, isPresented: $confirming, titleVisibility: .visible) {
            Button(RunCopy.switchAll) { Task { await switchAll() } }
        } message: {
            Text(RunCopy.switchAllConfirmMessage)
        }
    }

    private func switchAll() async {
        guard !switching else { return }
        switching = true
        error = nil
        defer { switching = false }
        do { results = try await store.switchAllToWebhooks() }
        catch is CancellationError {}
        catch { self.error = error.localizedDescription }
    }
}

/// One project's result from switching every project to webhooks, in the monitoring screen's words.
private struct WebhookSwitchRow: View {
    let result: WebhookSwitchResult
    let name: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(RunType.rowTitle).foregroundStyle(Palette.text)
                Text(result.detail).font(RunType.rowMeta).foregroundStyle(Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch result.outcome {
        case .switched: "checkmark.circle.fill"
        case .pending: "clock"
        case .setupRequired: "wrench.and.screwdriver"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch result.outcome {
        case .switched: Palette.success
        case .pending: Palette.textMuted
        case .setupRequired: Palette.warning
        case .error: Palette.danger
        }
    }
}
