import AppKit
import RunsnextClient
import RunsnextDesign
import ServiceManagement
import SwiftUI

struct MacSettingsView: View {
    let store: MacStore
    let notifications: MacNotifications

    @State private var connectionSheet: ConnectionSheet?
    @State private var pendingDisconnect: Connection?
    @State private var monitoringProject: ProjectSummary?
    @State private var watchChanges = Set<String>()
    @State private var refreshingCatalog: String?
    @State private var savingPreferences = false
    @State private var preferenceDraft: NotificationPreferences?
    @State private var deletingAccount = false
    @State private var loginStatus = SMAppService.mainApp.status

    var body: some View {
        Form {
            if let error = store.workspaceError {
                Section { MacLoadError(message: error) { store.refreshVisible() } }
            }
            if let workspace = store.workspace {
                connections(workspace.connections)
                watchlist(workspace.projects, limit: workspace.watchLimit)
                preferences(preferenceDraft ?? workspace.preferences)
                MacProductionBranchesSection(store: store, saved: workspace.productionBranches,
                                             isSupported: workspace.supportsProductionBranches)
            } else if store.loadingWorkspace {
                Section { ProgressView("Loading account settings").controlSize(.small) }
            }
            Section("This Mac") {
                Picker("Menu bar icon", selection: Binding(get: { store.menuBarIconStyle },
                                                           set: { store.menuBarIconStyle = $0 })) {
                    ForEach(MenuBarIconStyle.allCases) { style in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(style.title)
                            Text(style.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .tag(style)
                    }
                }
                .pickerStyle(.radioGroup)
                LabeledContent("Build alerts") {
                    Text(notifications.status).foregroundStyle(.secondary)
                }
                if notifications.canRequest {
                    Button("Enable Notifications") { Task { await notifications.request(store: store) } }
                } else if notifications.permissionDenied {
                    Button("Open Notification Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                } else if notifications.canRetry {
                    Button("Register for Notifications") { Task { await notifications.retry(store: store) } }
                }
                Toggle("Launch at login", isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                                                        set: setLoginItem))
                if loginStatus == .requiresApproval {
                    Button("Allow in Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            Section("Account") {
                Button("Sign Out") { Task { await notifications.signOut(store: store) } }
                    .disabled(store.isStarting || store.performingAction)
                Button("Delete Account…", role: .destructive) { deletingAccount = true }
                    .disabled(store.isStarting || store.performingAction)
            }
            if let privacy = SafeLink.web(Bundle.main.object(forInfoDictionaryKey: "BNPrivacyURL") as? String) {
                Section { Link("Privacy Policy", destination: privacy) }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $connectionSheet) { selection in
            MacConnectionSheet(store: store, selection: selection)
        }
        .sheet(item: $monitoringProject) { project in
            MacMonitoringSheet(store: store, project: project)
        }
        .confirmationDialog("Disconnect Provider?", isPresented: Binding(
            get: { pendingDisconnect != nil },
            set: { if !$0 { pendingDisconnect = nil } }
        ), titleVisibility: .visible, presenting: pendingDisconnect) { connection in
            Button("Disconnect", role: .destructive) { Task { await store.disconnect(connection) } }
        } message: { connection in
            Text("This removes \(connection.label) and its saved runs from both apps.")
        }
        .confirmationDialog("Delete runsnext Account?", isPresented: $deletingAccount, titleVisibility: .visible) {
            Button("Delete Account", role: .destructive) { Task { await store.deleteAccount() } }
        } message: {
            Text("This removes your watchlist, connections, and history from both apps.")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
            Task { await notifications.inspect(store: store) }
        }
    }

    private func connections(_ connections: [Connection]) -> some View {
        Section("Connections") {
            ForEach(connections) { connection in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(connection.label, systemImage: connection.provider.symbol)
                        Text(connection.needsReconnect ? "Reconnect to resume monitoring" : connection.provider.title)
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                    Spacer()
                    if refreshingCatalog == connection.id {
                        ProgressView().controlSize(.small).accessibilityLabel("Finding projects")
                    }
                    Menu {
                        Button("Refresh Projects") {
                            refreshingCatalog = connection.id
                            Task {
                                await store.refreshCatalog(connection)
                                refreshingCatalog = nil
                            }
                        }
                        .disabled(refreshingCatalog != nil || connection.needsReconnect)
                        Button("Replace Token…") {
                            connectionSheet = .init(provider: connection.provider, replacing: connection)
                        }
                        Button("Disconnect…", role: .destructive) { pendingDisconnect = connection }
                    } label: {
                        Label("Actions for \(connection.label)", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                    }
                    .fixedSize()
                }
            }
            Menu("Connect Provider") {
                ForEach(Provider.allCases) { provider in
                    Button(provider.title) { connectionSheet = .init(provider: provider) }
                }
            }
            .fixedSize()
        }
    }

    private func watchlist(_ projects: [ProjectSummary], limit: Int) -> some View {
        Section {
            if projects.isEmpty {
                Text("Connect a provider to find projects.").foregroundStyle(.secondary)
            }
            ForEach(projects) { project in
                HStack {
                    Toggle(isOn: Binding(get: { project.isWatched }, set: { enabled in
                        watchChanges.insert(project.id)
                        Task {
                            do { try await store.watch(project, enabled: enabled) }
                            catch { store.report(error) }
                            watchChanges.remove(project.id)
                        }
                    })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(project.name)
                            Text(project.repository ?? project.provider.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(watchChanges.contains(project.id))
                    Spacer()
                    if project.isWatched {
                        Picker("Follow", selection: Binding(
                            get: { project.effectiveFollowMode },
                            set: { mode in
                                watchChanges.insert(project.id)
                                Task {
                                    do { try await store.setFollowMode(project, followMode: mode) }
                                    catch { store.report(error) }
                                    watchChanges.remove(project.id)
                                }
                            }
                        )) {
                            ForEach(ProjectFollowMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .disabled(watchChanges.contains(project.id))
                        Button("Monitoring…") { monitoringProject = project }
                            .accessibilityLabel("Monitoring for \(project.name)")
                    }
                }
            }
        } header: {
            Text("Watched Projects")
        } footer: {
            Text("\(projects.filter(\.isWatched).count) of \(limit) projects watched")
        }
    }

    private func preferences(_ notifications: NotificationPreferences) -> some View {
        Section("Build Alerts on All Devices") {
            Toggle("Successful runs", isOn: preference(\.success, current: notifications))
            Toggle("Failed runs", isOn: preference(\.failure, current: notifications))
            Toggle("Approval needed", isOn: preference(\.approval, current: notifications))
            Toggle("Run started", isOn: preference(\.started, current: notifications))
            if savingPreferences { ProgressView("Saving alerts").controlSize(.small) }
        }
        .disabled(savingPreferences)
    }

    private func preference(_ key: WritableKeyPath<NotificationPreferences, Bool>,
                            current: NotificationPreferences) -> Binding<Bool> {
        Binding(get: { current[keyPath: key] }, set: { value in
            var edited = current
            edited[keyPath: key] = value
            preferenceDraft = edited
            savingPreferences = true
            Task {
                await store.savePreferences(edited)
                preferenceDraft = nil
                savingPreferences = false
            }
        })
    }

    private func setLoginItem(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { store.report(error) }
        loginStatus = SMAppService.mainApp.status
    }
}

/// The branches whose build-and-deploy runs are production. Same words and checks as the iPhone's section.
private struct MacProductionBranchesSection: View {
    let store: MacStore
    let saved: [String]
    let isSupported: Bool

    @State private var text = ""
    @State private var serverError: String?
    @State private var saving = false

    private var patterns: [String] { ProductionBranches.parse(text) }
    private var hasChanges: Bool { patterns != saved }
    private var problem: String? {
        hasChanges ? ProductionBranches.problem(in: patterns).map(RunCopy.productionBranchProblem) : nil
    }
    private var canSave: Bool { isSupported && hasChanges && problem == nil && !saving }

    var body: some View {
        Section {
            HStack {
                TextField(RunCopy.productionBranches, text: $text, prompt: Text(RunCopy.productionBranchesPlaceholder))
                    .onSubmit(save)
                Button(RunCopy.saveProductionBranches, action: save).disabled(!canSave)
            }
            if let message = problem ?? serverError { FieldProblem(message) }
            if saving { ProgressView(RunCopy.savingProductionBranches).controlSize(.small) }
        } header: {
            Text(RunCopy.deploysSection)
        } footer: {
            Text(isSupported ? RunCopy.productionBranchesHelp : RunCopy.productionBranchesUnsupported)
        }
        .disabled(!isSupported || saving)
        .onAppear { text = ProductionBranches.text(saved) }
        .onChange(of: text) { serverError = nil }
        .onChange(of: saved) { previous, current in
            if ProductionBranches.parse(text) == previous { text = ProductionBranches.text(current) }
        }
    }

    private func save() {
        guard canSave else { return }
        let patterns = patterns
        saving = true
        Task {
            defer { saving = false }
            do {
                try await store.saveProductionBranches(patterns)
                text = ProductionBranches.text(patterns)
            } catch { serverError = error.localizedDescription }
        }
    }
}

private struct ConnectionSheet: Identifiable {
    let provider: Provider
    var replacing: Connection?
    var id: String { replacing?.id ?? provider.rawValue }
}

private struct MacConnectionSheet: View {
    let store: MacStore
    let selection: ConnectionSheet
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var connecting = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(selection.replacing == nil ? "Connect \(selection.provider.title)" : "Replace \(selection.provider.title) Token")
                .font(.title2.weight(.semibold))
            SecureField("Personal API token", text: $token)
            if let error { Text(error).foregroundStyle(.secondary) }
            HStack {
                if connecting { ProgressView().controlSize(.small).accessibilityLabel("Connecting") }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(selection.replacing == nil ? "Connect" : "Save") {
                    connecting = true
                    error = nil
                    Task {
                        defer { connecting = false }
                        do {
                            try await store.connect(selection.provider, token: token, replacing: selection.replacing)
                            token = ""
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(connecting || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 430)
        .interactiveDismissDisabled(connecting)
    }
}

private struct MacMonitoringSheet: View {
    let store: MacStore
    let project: ProjectSummary

    @Environment(\.dismiss) private var dismiss
    @State private var configuration: ProjectMonitoring?
    @State private var freshHook: HookConfiguration?
    @State private var vercelSecret = ""
    @State private var busy = false
    @State private var error: String?
    @State private var replaceHook: HookKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Monitoring").font(.title2.weight(.semibold))
            Text(project.repository ?? project.name).foregroundStyle(.secondary)
            if let configuration {
                Form {
                    Section("Update source") {
                        let verified = configuration.hooks.contains { $0.kind == .provider && $0.verified }
                        Picker("Mode", selection: Binding(get: { configuration.mode }, set: updateMode)) {
                            if configuration.mode == .legacy {
                                Text("Legacy monitoring").tag(MonitoringMode.legacy)
                            }
                            if verified || configuration.mode == .webhook {
                                Text("Webhook").tag(MonitoringMode.webhook)
                            }
                            Text("Manual refresh").tag(MonitoringMode.manual)
                        }
                        if !verified {
                            Text("Send a real provider event to verify the webhook before switching.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section("Provider webhook") {
                        hookFields(.provider, hook: configuration.hooks.first { $0.kind == .provider })
                        if project.provider == .circleci {
                            Text("In CircleCI project settings, enable Workflow Completed and Job Completed.")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("In Vercel, scope the webhook to this project and enable deployment created, succeeded, error, and canceled events.")
                                .foregroundStyle(.secondary)
                        }
                        if project.provider == .vercel, let hook = configuration.hooks.first(where: { $0.kind == .provider }) {
                            SecureField(hook.configured ? "Replacement signing secret" : "Vercel signing secret", text: $vercelSecret)
                            Button("Save Signing Secret") { setup(.provider, secret: vercelSecret) }
                                .disabled(vercelSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    if project.provider == .circleci {
                        Section("Optional pipeline signal") {
                            hookFields(.circleciSignal, hook: configuration.hooks.first { $0.kind == .circleciSignal })
                            Text("Use this endpoint in a pipeline you maintain to signal a started run or an upcoming manual approval.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .formStyle(.grouped)
            } else if store.loadingMonitoring {
                ProgressView("Loading monitoring settings").controlSize(.small)
            }
            if let error { Text(error).foregroundStyle(.secondary) }
            HStack {
                if busy { ProgressView().controlSize(.small).accessibilityLabel("Updating monitoring") }
                Button("Check Delivery") { Task { await load() } }.disabled(busy)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).disabled(busy)
            }
        }
        .padding(20)
        .frame(width: 515, height: 460, alignment: .topLeading)
        .task(id: project.id) { await load() }
        .onDisappear { store.dismissMonitoring() }
        .interactiveDismissDisabled(busy)
        .confirmationDialog("Replace Signing Key?", isPresented: Binding(
            get: { replaceHook != nil }, set: { if !$0 { replaceHook = nil } }
        ), presenting: replaceHook) { kind in
            Button("Replace Key", role: .destructive) { setup(kind) }
        } message: { _ in
            Text("Update the key in CircleCI to continue receiving events.")
        }
    }

    @ViewBuilder private func hookFields(_ kind: HookKind, hook: ProjectHook?) -> some View {
        if let hook, let endpoint = store.baseURL?.appendingPathComponent("v1/webhooks/\(hook.id)") {
            LabeledContent("Delivery URL") {
                copyable(endpoint.absoluteString, label: "Copy delivery URL").textSelection(.enabled)
            }
            LabeledContent("Last delivery", value: hook.lastDeliveryAt.map { $0.formatted() } ?? "Waiting")
            if project.provider == .circleci {
                Button("Replace Signing Key…") { replaceHook = kind }
            }
        } else {
            Button("Create Delivery URL") { setup(kind) }
        }
        if let freshHook, freshHook.kind == kind, let secret = freshHook.secret {
            Button("Copy New Signing Key") { copy(secret) }
        }
    }

    private func copyable(_ value: String, label: String) -> some View {
        HStack {
            Text(value).lineLimit(2)
            Button { copy(value) } label: { Label(label, systemImage: "document.on.document").labelStyle(.iconOnly) }
                .buttonStyle(.borderless)
        }
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    private func load() async {
        do {
            configuration = try await store.monitor(project)
            error = nil
        } catch is CancellationError {
            return
        } catch { self.error = error.localizedDescription }
    }

    private func updateMode(_ mode: MonitoringMode) {
        apply {
            configuration = try await store.api.setMonitoringMode(project.id, mode: mode)
            store.requestWorkspaceUpdate(afterChange: true)
        }
    }

    private func setup(_ kind: HookKind, secret: String? = nil) {
        apply {
            freshHook = try await store.api.configureHook(project.id, kind: kind, secret: secret)
            vercelSecret = ""
            await load()
            store.requestWorkspaceUpdate(afterChange: true)
        }
    }

    private func apply(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { try await operation() }
            catch { self.error = error.localizedDescription }
        }
    }
}
