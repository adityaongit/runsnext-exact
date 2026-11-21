import AuthenticationServices
import BuildNotifierCore
import RunsnextClient
import SwiftUI

struct MacWorkspaceView: View {
    @Bindable var store: MacStore
    var notifications: MacNotifications

    @State private var search = ""
    @State private var filter: BuildFilter = .all
    @State private var deployProject: ProjectSummary?
    @State private var refreshingProject: String?
    @State private var deploymentToConfirm: MacAction?
    @State private var actionToConfirm: MacAction?

    var body: some View {
        Group {
            if store.isSignedIn {
                NavigationSplitView {
                    List(selection: $store.section) {
                        ForEach(WorkspaceSection.allCases) { section in
                            Label(section.rawValue, systemImage: section.symbol).tag(section)
                        }
                    }
                    .listStyle(.sidebar)
                    .navigationSplitViewColumnWidth(min: 155, ideal: 175)
                } detail: {
                    VStack(spacing: 0) {
                        if store.performingAction {
                            ProgressView("Requesting action…").controlSize(.small)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                            Divider()
                        } else if let message = store.actionMessage {
                            actionStatus(message)
                            Divider()
                        }
                        detail
                    }
                }
                .onChange(of: store.section) { _, section in store.show(section: section) }
            } else {
                MacWelcomeView(store: store)
            }
        }
        .alert("runsnext", isPresented: errorBinding) {
            Button("OK", role: .cancel) { store.presentedError = nil }
        } message: {
            Text(store.presentedError ?? "")
        }
        .sheet(item: $deployProject, onDismiss: {
            actionToConfirm = deploymentToConfirm
            deploymentToConfirm = nil
        }) { project in
            MacDeploySheet(project: project) { request in
                let connection = store.workspace?.connections.first { $0.id == project.connectionId }?.label
                let environment = request.environment.isEmpty ? nil : "Environment: \(request.environment)"
                let target = [project.name, project.repository, connection, request.branch, environment]
                    .compactMap { $0 }.joined(separator: " · ")
                deploymentToConfirm = MacAction(request, target: target)
            }
        }
        .confirmationDialog(actionTitle, isPresented: actionBinding, titleVisibility: .visible, presenting: actionToConfirm) { action in
            Button(action.title, role: action.destructive ? .destructive : nil) {
                Task { await store.submitAction(action) }
            }
            Button("Cancel", role: .cancel) { actionToConfirm = nil }
        } message: { action in
            Text(action.target)
        }
    }

    private var actionTitle: String {
        "Confirm \(actionToConfirm?.title.lowercased() ?? "action")?"
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { store.presentedError != nil }, set: { if !$0 { store.presentedError = nil } })
    }

    private var actionBinding: Binding<Bool> {
        Binding(get: { actionToConfirm != nil }, set: { visible in
            if !visible { actionToConfirm = nil }
        })
    }

    @ViewBuilder private var detail: some View {
        switch store.section ?? .projects {
        case .projects:
            if store.selectedBuildID != nil {
                MacRunDetail(store: store, confirmAction: { actionToConfirm = $0 })
            } else {
                projects
                    .navigationTitle("Projects")
                    .searchable(text: $search, prompt: "Project or branch")
                    .toolbar { refreshToolbar }
            }
        case .activity:
            MacActivityView(store: store)
                .navigationTitle("Activity")
                .toolbar { refreshToolbar }
        case .settings:
            MacSettingsView(store: store, notifications: notifications)
                .navigationTitle("Settings")
                .toolbar { refreshToolbar }
        }
    }

    private var refreshToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button { store.refreshVisible() } label: {
                Label("Reload workspace", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r")
            .disabled(store.loadingWorkspace)
        }
    }

    @ViewBuilder private var projects: some View {
        let cards = store.cards.filter { $0.matches(search: search, filter: filter) }
        VStack(spacing: 0) {
            if let error = store.workspaceError {
                MacLoadError(message: error) { store.refreshVisible() }
            }
            if store.workspace != nil {
                HStack {
                    Picker("Status", selection: $filter) {
                        ForEach(BuildFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .fixedSize()
                    Spacer()
                    if let date = store.workspace?.repositories.updatedAt, date.timeIntervalSince1970 > 0 {
                        Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider()
            }
            if store.loadingWorkspace && store.workspace == nil {
                ProgressView("Loading workspace").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if cards.isEmpty {
                ContentUnavailableView {
                    Label(store.cards.isEmpty ? "No watched projects" : "No matching runs", systemImage: "square.grid.2x2")
                } description: {
                    Text(store.cards.isEmpty ? "Choose which CircleCI and Vercel projects to watch." : "Try a different project, branch, or status.")
                } actions: {
                    if store.cards.isEmpty {
                        Button("Choose Projects") { store.section = .settings }
                    } else {
                        Button("Clear Filters") { search = ""; filter = .all }
                    }
                }
            } else {
                List {
                    ForEach(cards) { card in
                        Section {
                            let branches = visibleBranches(card)
                            if branches.isEmpty {
                                Text("No runs yet").foregroundStyle(.secondary)
                            }
                            ForEach(branches) { branch in
                                Button { store.openBuild(branch.latestBuild.id) } label: { MacRunRow(build: branch.latestBuild) }
                                    .buttonStyle(.plain)
                            }
                        } header: {
                            projectHeader(card.project)
                        }
                    }
                }
            }
        }
    }

    private func visibleBranches(_ card: ProjectCardModel) -> [ProjectBranchModel] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let projectMatches = query.isEmpty || [card.project.name, card.project.repository ?? "", card.project.provider.title]
            .contains { $0.localizedCaseInsensitiveContains(query) }
        return card.branches.filter { filter.includes($0.latestBuild) && (projectMatches || $0.name.localizedCaseInsensitiveContains(query)) }
    }

    private func projectHeader(_ project: ProjectSummary) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(project.name).font(.headline)
                let identity = [project.repository, store.workspace?.connections.first { $0.id == project.connectionId }?.label]
                    .compactMap { $0 }.joined(separator: " · ")
                if !identity.isEmpty { Text(identity).foregroundStyle(.secondary).font(.caption) }
            }
            Spacer()
            if refreshingProject == project.id {
                ProgressView().controlSize(.small).accessibilityLabel("Refreshing \(project.name)")
            }
            Menu {
                Button("Refresh Project") {
                    refreshingProject = project.id
                    Task {
                        await store.refreshProject(project)
                        refreshingProject = nil
                    }
                }
                .disabled(refreshingProject != nil)
                if project.provider == .circleci {
                    Button("Deploy Branch…") { deployProject = project }
                        .disabled(store.pendingAction != nil || store.performingAction)
                }
            } label: {
                Label("Project actions for \(project.name)", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func actionStatus(_ message: String) -> some View {
        HStack {
            Text(message).frame(maxWidth: .infinity, alignment: .leading)
            if store.pendingAction != nil {
                Button("Check Request") { Task { await store.submitAction() } }
                    .disabled(store.performingAction)
            }
            Button { store.forgetAction() } label: { Label("Dismiss", systemImage: "xmark") }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(store.performingAction)
        }
        .padding(12)
        .font(.callout)
    }
}

private struct MacWelcomeView: View {
    let store: MacStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce: AppleSignInNonce?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.horizontal.circle")
                .font(.system(size: 34))
                .accessibilityHidden(true)
            Text("runsnext").font(.largeTitle.bold())
            Text("Your CircleCI builds and Vercel deployments, on Mac and iPhone.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if store.baseURL == nil {
                Text("Configure the runsnext backend URL before signing in.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                SignInWithAppleButton(.continue) { request in
                    nonce = try? AppleSignInNonce()
                    request.nonce = nonce?.hashed
                } onCompletion: { result in
                    let requestNonce = nonce
                    nonce = nil
                    Task { await store.signIn(result, nonce: requestNonce) }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(width: 220, height: 40)
                .disabled(store.isStarting)
                if store.isStarting { ProgressView().controlSize(.small).accessibilityLabel("Signing in") }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MacRunRow: View {
    let build: BuildSummary
    var showProject = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                if showProject {
                    Text(build.projectName).font(.subheadline.weight(.medium))
                }
                Text(build.branch)
                    .font(showProject ? .caption : .body)
                    .foregroundStyle(showProject ? .secondary : .primary)
            }
            Spacer(minLength: 10)
            MacBuildStatus(status: build.status)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct MacBuildStatus: View {
    let status: String

    var body: some View {
        let value = BuildStatus(from: status)
        Label(value == .onHold ? "Needs approval" : value.displayName, systemImage: value.iconName)
            .font(.caption)
            .symbolRenderingMode(.monochrome)
    }
}

struct MacLoadError: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label(message, systemImage: "exclamationmark.triangle")
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Try Again", action: retry)
        }
        .padding(12)
    }
}
