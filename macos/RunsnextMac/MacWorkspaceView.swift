import AuthenticationServices
import RunsnextCore
import RunsnextClient
import SwiftUI

struct MacWorkspaceView: View {
    @Bindable var store: MacStore
    var notifications: MacNotifications

    @State private var search = ""
    @State private var filter: BuildFilter = .all
    @State private var deploySelection: MacDeploySelection?
    @State private var projectID: String?
    @State private var projectSearch = ""
    @State private var showProjectHistory = false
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
        .sheet(item: $deploySelection, onDismiss: {
            actionToConfirm = deploymentToConfirm
            deploymentToConfirm = nil
        }) { selection in
            MacDeploySheet(project: selection.project, initialBranch: selection.branch) { request in
                let connection = store.workspace?.connections.first { $0.id == selection.project.connectionId }?.label
                let environment = request.environment.isEmpty ? nil : "Environment: \(request.environment)"
                let target = [selection.project.name, selection.project.repository, connection, request.branch, environment]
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
                let repo = store.repoCards.first { $0.id == projectID || $0.projects.contains { $0.id == projectID } }
                MacRunDetail(store: store, backTitle: repo.map { "Back to \($0.title)" } ?? "Back to Projects",
                             confirmAction: { actionToConfirm = $0 })
            } else {
                MacProjectsView(store: store, projectID: $projectID, search: $search, filter: $filter,
                                projectSearch: $projectSearch, showProjectHistory: $showProjectHistory,
                                deploy: { project, branch in
                                    deploySelection = MacDeploySelection(project: project, branch: branch)
                                },
                                confirmAction: { actionToConfirm = $0 })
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

private struct MacDeploySelection: Identifiable {
    let project: ProjectSummary
    let branch: String
    var id: String { "\(project.id)#\(branch)" }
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
    var showTime = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                if showProject {
                    Text(build.projectName).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                Text(build.branch)
                    .font(showProject ? .caption : .body)
                    .foregroundStyle(showProject ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 10)
            if showTime {
                Text((build.startedAt ?? build.updatedAt), format: .dateTime.month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            MacBuildStatus(status: build.status)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct MacBuildStatus: View {
    let status: String

    var body: some View {
        let value = BuildStatus(from: status)
        Label {
            Text(value.isPending ? "Needs approval" : value.displayName)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: value.iconName)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tint(for: value))
        }
        .font(.caption.weight(.medium))
    }

    private func tint(for value: BuildStatus) -> Color {
        if value.isPending { return .orange }
        if value.isFailure { return .red }
        if value.isRunning { return .blue }
        if value.isSuccess { return .green }
        return .secondary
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
