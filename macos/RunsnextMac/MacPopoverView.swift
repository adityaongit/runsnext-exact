import AppKit
import RunsnextClient
import RunsnextCore
import SwiftUI

struct MacPopoverView: View {
    let store: MacStore
    let openWorkspace: () -> Void
    let openBuild: (String) -> Void

    @State private var isSearchExpanded = false
    @State private var searchText = ""
    @State private var pendingAction: MacAction?
    @State private var deployTarget: PopoverDeployTarget?
    @State private var deployBranch = ""
    @State private var deployEnv = "devnet"
    @State private var loadingApprovalID: String?
    @FocusState private var searchFocused: Bool

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredHolds: [DeployHoldModel] {
        guard !trimmedQuery.isEmpty else { return store.deployHolds }
        return store.deployHolds.filter {
            $0.build.projectName.localizedCaseInsensitiveContains(trimmedQuery)
                || $0.build.branch.localizedCaseInsensitiveContains(trimmedQuery)
                || $0.environment.label.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var filteredAttention: [BuildSummary] {
        guard !trimmedQuery.isEmpty else { return store.attention }
        return store.attention.filter {
            $0.projectName.localizedCaseInsensitiveContains(trimmedQuery)
                || $0.branch.localizedCaseInsensitiveContains(trimmedQuery)
                || ($0.commitMessage?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
        }
    }

    private var filteredCards: [MergedRepoCardModel] {
        guard !trimmedQuery.isEmpty else { return store.repoCards }
        return store.repoCards.filter { $0.matches(search: trimmedQuery) }
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 0) {
                header
                Divider()
                content
                Divider()
                footer
            }
            if let action = pendingAction {
                confirmOverlay(action)
            }
            if let target = deployTarget {
                deployOverlay(target)
            }
        }
        .frame(width: 424)
        .frame(minHeight: 220, maxHeight: 580)
        .background {
            Button(action: openSearch) { EmptyView() }
                .keyboardShortcut("s", modifiers: [])
                .disabled(isSearchExpanded || deployTarget != nil)
                .opacity(0)
                .accessibilityHidden(true)
            Button(action: closeSearchOrOverlay) { EmptyView() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if isSearchExpanded {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Filter repos, branches, commits…", text: $searchText)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                    Button("Done") { closeSearch() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            } else {
                Text("runsnext").font(.headline)
                Spacer()
                if store.isSignedIn {
                    Button(action: openSearch) {
                        Label("Search", systemImage: "magnifyingglass").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help("Search (S)")
                }
                if store.loadingWorkspace || store.isStarting || store.performingAction {
                    ProgressView().controlSize(.small).accessibilityLabel("Loading workspace")
                } else if store.isSignedIn {
                    Button { store.refreshVisible(includeWindowContent: false) } label: {
                        Label("Reload workspace", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help("Reload workspace")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var content: some View {
        if store.isStarting {
            ProgressView("Loading runsnext…")
                .frame(maxWidth: .infinity, minHeight: 140)
        } else if !store.isSignedIn {
            VStack(alignment: .leading, spacing: 8) {
                Text("Sign in to follow your CircleCI builds and Vercel deployments.")
                    .foregroundStyle(.secondary)
                Button("Open Workspace to Sign In", action: openWorkspace)
                    .buttonStyle(.borderedProminent)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let error = store.workspaceError {
                        HStack {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Retry") { store.refreshVisible(includeWindowContent: false) }
                                .buttonStyle(.borderless)
                                .font(.caption)
                        }
                        .padding(10)
                        Divider()
                    }
                    if let message = store.actionMessage {
                        HStack {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button { store.forgetAction() } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Dismiss message")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        Divider()
                    }

                    if !filteredHolds.isEmpty {
                        MacDeployHoldStrip(
                            holds: filteredHolds,
                            busyID: loadingApprovalID,
                            onDeploy: { hold in triggerApproval(for: hold.build, title: "Deploy") },
                            onReject: { hold in
                                let request = WorkflowActionRequest(buildID: hold.build.id, action: .cancel)
                                pendingAction = MacAction(
                                    request,
                                    target: "Cancel \(hold.build.projectName) · \(hold.build.branch) (\(hold.environment.label))?",
                                    titleOverride: "Reject"
                                )
                            },
                            onOpen: { hold in openBuild(hold.build.id) }
                        )
                    }

                    if !filteredAttention.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Needs attention")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.top, 9)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(filteredAttention.prefix(4)) { build in
                                PopoverAttentionRow(
                                    build: build,
                                    loadingApproval: loadingApprovalID == build.id,
                                    onOpen: { openBuild(build.id) },
                                    onApprove: build.normalizedStatus.isPending ? { triggerApproval(for: build, title: "Approve") } : nil,
                                    onReject: build.normalizedStatus.isPending ? {
                                        let request = WorkflowActionRequest(buildID: build.id, action: .cancel)
                                        pendingAction = MacAction(request, target: "\(build.projectName) · \(build.branch)", titleOverride: "Reject")
                                    } : nil
                                )
                            }
                        }
                        .padding(.bottom, 6)
                        Divider()
                    }

                    if filteredCards.isEmpty {
                        VStack(spacing: 6) {
                            Text(trimmedQuery.isEmpty ? "No watched projects" : "No matching repositories")
                                .font(.subheadline.weight(.medium))
                            Text(trimmedQuery.isEmpty ? "Open Settings to choose projects to watch." : "Try another repository, branch, or commit.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    } else {
                        ForEach(Array(filteredCards.enumerated()), id: \.element.id) { idx, card in
                            if idx > 0 { Divider() }
                            PopoverRepoSection(
                                card: card,
                                query: trimmedQuery,
                                onOpenBuild: openBuild,
                                onDeploy: { project, branch in
                                    deployBranch = branch
                                    deployEnv = "devnet"
                                    deployTarget = PopoverDeployTarget(project: project)
                                },
                                onRetry: { build in
                                    let req = WorkflowActionRequest(buildID: build.id, action: .retry)
                                    pendingAction = MacAction(req, target: "\(build.projectName) · \(build.branch)")
                                },
                                onCancel: { build in
                                    let req = WorkflowActionRequest(buildID: build.id, action: .cancel)
                                    pendingAction = MacAction(req, target: "\(build.projectName) · \(build.branch)")
                                },
                                onToggleAutoApprove: { build, armed in
                                    Task { await store.setAutoApprove(buildID: build.id, armed: armed) }
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button(store.isSignedIn ? "Open Workspace" : "Open runsnext", action: openWorkspace)
                .keyboardShortcut(.defaultAction)
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func confirmOverlay(_ action: MacAction) -> some View {
        ZStack {
            Color.black.opacity(0.28)
            VStack(alignment: .leading, spacing: 12) {
                Text("Confirm \(action.title)?").font(.headline)
                Text(action.target).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { pendingAction = nil }
                    Button(action.title, role: action.destructive ? .destructive : nil) {
                        let chosen = action
                        pendingAction = nil
                        Task { await store.submitAction(chosen) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(action.destructive ? .red : .accentColor)
                }
            }
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .shadow(radius: 12)
            .padding(20)
        }
    }

    private func deployOverlay(_ target: PopoverDeployTarget) -> some View {
        ZStack {
            Color.black.opacity(0.28)
            VStack(alignment: .leading, spacing: 10) {
                Text("Deploy a Branch").font(.headline)
                Text(target.project.repository ?? target.project.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Branch name", text: $deployBranch)
                    .textFieldStyle(.roundedBorder)
                TextField("Environment (optional)", text: $deployEnv)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { deployTarget = nil }
                    Button("Deploy") {
                        let request = PipelineRequest(projectID: target.project.id, branch: deployBranch, environment: deployEnv)
                        let envPart = request.environment.isEmpty ? nil : "env: \(request.environment)"
                        let summary = [target.project.name, request.branch, envPart].compactMap { $0 }.joined(separator: " · ")
                        deployTarget = nil
                        pendingAction = MacAction(request, target: summary)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(deployBranch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .shadow(radius: 12)
            .padding(20)
        }
    }

    private func triggerApproval(for build: BuildSummary, title: String) {
        guard loadingApprovalID == nil else { return }
        loadingApprovalID = build.id
        Task {
            defer { loadingApprovalID = nil }
            if let action = await store.prepareApprovalAction(for: build, title: title) {
                pendingAction = action
            }
        }
    }

    private func openSearch() {
        isSearchExpanded = true
        searchFocused = true
    }

    private func closeSearch() {
        searchText = ""
        isSearchExpanded = false
        searchFocused = false
    }

    private func closeSearchOrOverlay() {
        if pendingAction != nil { pendingAction = nil; return }
        if deployTarget != nil { deployTarget = nil; return }
        if isSearchExpanded { closeSearch() }
    }
}

private struct PopoverDeployTarget: Identifiable {
    let project: ProjectSummary
    var id: String { project.id }
}

private struct PopoverAttentionRow: View {
    let build: BuildSummary
    let loadingApproval: Bool
    let onOpen: () -> Void
    let onApprove: (() -> Void)?
    let onReject: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onOpen) {
                MacRunRow(build: build, showProject: true)
            }
            .buttonStyle(.plain)
            if let onReject {
                Button("Reject", action: onReject)
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let onApprove {
                if loadingApproval {
                    ProgressView().controlSize(.mini)
                } else {
                    Button("Approve", action: onApprove)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
            }
        }
        .padding(.horizontal, 12)
    }
}

private struct PopoverRepoSection: View {
    let card: MergedRepoCardModel
    let query: String
    let onOpenBuild: (String) -> Void
    let onDeploy: (ProjectSummary, String) -> Void
    let onRetry: (BuildSummary) -> Void
    let onCancel: (BuildSummary) -> Void
    let onToggleAutoApprove: (BuildSummary, Bool) -> Void

    private var visibleBranches: [MergedBranchRow] {
        let matched = query.isEmpty ? card.branches : card.matchingBranches(search: query)
        return Array(matched.prefix(5))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(card.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text(card.providersLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if let circle = card.circleCIProject {
                    Button("Deploy") { onDeploy(circle, "") }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)

            if visibleBranches.isEmpty {
                Text("No runs yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            } else {
                ForEach(visibleBranches) { row in
                    MacMergedBranchRowView(
                        row: row,
                        circleProject: card.circleCIProject,
                        onOpenBuild: onOpenBuild,
                        onRedeploy: { branch in
                            if let circle = card.circleCIProject { onDeploy(circle, branch) }
                        },
                        onRetry: onRetry,
                        onCancel: onCancel,
                        onToggleAutoApprove: onToggleAutoApprove
                    )
                }
                .padding(.bottom, 6)
            }
        }
    }
}

struct MacDeployHoldStrip: View {
    let holds: [DeployHoldModel]
    let busyID: String?
    let onDeploy: (DeployHoldModel) -> Void
    let onReject: (DeployHoldModel) -> Void
    let onOpen: (DeployHoldModel) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(holds) { hold in
                HStack(spacing: 8) {
                    Image(systemName: "pause.circle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                        .accessibilityHidden(true)
                    Button { onOpen(hold) } label: {
                        HStack(spacing: 4) {
                            Text(hold.build.projectName).foregroundStyle(.secondary)
                            Text(hold.build.branch).fontWeight(.semibold)
                            if let pr = hold.build.pullRequestNumber {
                                Text("#\(pr)").foregroundStyle(.secondary)
                            }
                            Text("held for \(hold.environment.label)").foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if hold.isSuperseded {
                        Text("Superseded")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .help("A newer build exists on \(hold.build.branch).")
                    }
                    Button("Reject") { onReject(hold) }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if busyID == hold.id {
                        ProgressView().controlSize(.mini)
                    } else {
                        Button("Deploy") { onDeploy(hold) }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            Divider()
        }
    }
}

struct MacMergedBranchRowView: View {
    let row: MergedBranchRow
    let circleProject: ProjectSummary?
    let onOpenBuild: (String) -> Void
    let onRedeploy: (String) -> Void
    let onRetry: (BuildSummary) -> Void
    let onCancel: (BuildSummary) -> Void
    let onToggleAutoApprove: (BuildSummary, Bool) -> Void

    @State private var hovered = false
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: row.aggregateStatus.iconName)
                .foregroundStyle(statusTint(row.aggregateStatus))
                .font(.caption)
                .frame(width: 14)
                .padding(.top, 2)
                .accessibilityLabel(row.aggregateStatus.displayName)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Button {
                        if let build = row.primaryBuild { onOpenBuild(build.id) }
                    } label: {
                        Text(row.branch)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)

                    if let pr = row.pullRequestNumber {
                        if let url = row.pullRequestURL {
                            Button { NSWorkspace.shared.open(url) } label: {
                                Text("PR #\(pr)")
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(.quaternary, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(row.pullRequestTitle ?? "Open pull request #\(pr)")
                        } else {
                            Text("#\(pr)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !row.vercelDeployments.isEmpty {
                        ForEach(row.vercelDeployments.prefix(2)) { deployment in
                            Button {
                                if let target = deployment.safePreviewURL ?? deployment.safeURL {
                                    NSWorkspace.shared.open(target)
                                } else {
                                    onOpenBuild(deployment.id)
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "triangle.fill")
                                        .font(.system(size: 7))
                                        .foregroundStyle(statusTint(deployment.normalizedStatus))
                                    Text(deployment.environment == "production" ? "prod" : "preview")
                                        .font(.caption2)
                                }
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help(deployment.safePreviewURL?.absoluteString ?? "Open Vercel deployment")
                        }
                    }

                    if row.isAutoApproveArmed {
                        Text("Auto")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }

                    if hovered || copied {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(row.branch, forType: .string)
                            copied = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.2))
                                copied = false
                            }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Copy branch name \(row.branch)")
                    }
                    Spacer(minLength: 0)
                }

                let meta = [row.author, row.commitSubject].compactMap { $0 }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                if row.lastRunAt != .distantPast {
                    Text(row.lastRunAt, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if hovered, let circle = row.circleCIBuild {
                    HStack(spacing: 6) {
                        if circle.isActive {
                            Button {
                                onToggleAutoApprove(circle, !row.isAutoApproveArmed)
                            } label: {
                                Image(systemName: row.isAutoApproveArmed ? "bolt.fill" : "bolt")
                                    .font(.caption2)
                                    .foregroundStyle(row.isAutoApproveArmed ? Color.accentColor : .secondary)
                            }
                            .buttonStyle(.plain)
                            .help(row.isAutoApproveArmed ? "Cancel Auto-Approve" : "Arm Auto-Approve")
                            Button { onCancel(circle) } label: {
                                Image(systemName: "stop.circle").font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("Cancel workflow")
                        } else {
                            Button { onRetry(circle) } label: {
                                Image(systemName: "arrow.clockwise").font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("Retry workflow")
                        }
                        if circleProject != nil {
                            Button { onRedeploy(row.branch) } label: {
                                Image(systemName: "paperplane").font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("Deploy \(row.branch)")
                        }
                    }
                } else if !row.deployBadges.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(row.deployBadges) { badge in
                            Text(badge.isDeploying ? "\(badge.environment.label)…" : badge.environment.label)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(badge.isDeploying ? Color.blue : Color.green)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background((badge.isDeploying ? Color.blue : Color.green).opacity(0.12), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(hovered ? Color.primary.opacity(0.05) : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }

    private func statusTint(_ value: BuildStatus) -> Color {
        if value.isPending { return .orange }
        if value.isFailure { return .red }
        if value.isRunning { return .blue }
        if value.isSuccess { return .green }
        return .secondary
    }
}
