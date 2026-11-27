import AppKit
import RunsnextClient
import SwiftUI

struct MacProjectsView: View {
    let store: MacStore
    @Binding var projectID: String?
    @Binding var search: String
    @Binding var filter: BuildFilter
    @Binding var projectSearch: String
    @Binding var showProjectHistory: Bool
    let deploy: (ProjectSummary, String) -> Void
    let confirmAction: (MacAction) -> Void

    @State private var loadingApprovalID: String?

    var body: some View {
        if let card = store.repoCards.first(where: { $0.id == projectID || $0.projects.contains { $0.id == projectID } }) {
            MacRepoDetailView(
                store: store,
                card: card,
                back: { projectID = nil },
                deploy: deploy,
                confirmAction: confirmAction,
                showHistory: $showProjectHistory,
                search: $projectSearch
            )
            .id(card.id)
        } else {
            overview
                .navigationTitle("Projects")
                .searchable(text: $search, prompt: "Repository, branch, or commit")
                .toolbar {
                    ToolbarItem {
                        Picker("Run status", selection: $filter) {
                            ForEach(BuildFilter.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { store.refreshVisible() } label: {
                            Label("Reload workspace", systemImage: "arrow.clockwise")
                        }
                        .keyboardShortcut("r")
                        .disabled(store.loadingWorkspace)
                    }
                }
        }
    }

    private var isFiltering: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filter != .all
    }

    @ViewBuilder private var overview: some View {
        let matches = isFiltering ? store.repoCards.filter { $0.matches(search: search, filter: filter) } : store.repoCards
        if store.workspace == nil {
            if let error = store.workspaceError {
                ContentUnavailableView {
                    Label("Couldn’t load projects", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { store.refreshVisible() }
                }
            } else {
                ProgressView("Loading projects").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if store.repoCards.isEmpty {
            ContentUnavailableView {
                Label("No watched projects", systemImage: "square.grid.2x2")
            } description: {
                Text("Choose which CircleCI and Vercel projects to watch.")
            } actions: {
                Button("Choose Projects") { store.section = .settings }
            }
        } else if matches.isEmpty {
            ContentUnavailableView {
                Label("No matching projects", systemImage: "magnifyingglass")
            } actions: {
                Button("Clear Filters") { search = ""; filter = .all }
            }
        } else {
            List {
                if let error = store.workspaceError {
                    MacLoadError(message: error) { store.refreshVisible() }
                }
                if !isFiltering && !store.deployHolds.isEmpty {
                    Section("Deploy holds") {
                        ForEach(store.deployHolds) { hold in
                            HStack(spacing: 10) {
                                Button { store.openBuild(hold.build.id) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(hold.build.projectName).font(.subheadline.weight(.semibold))
                                            Text(hold.environment.label)
                                                .font(.caption2.weight(.medium))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(.orange.opacity(0.15), in: Capsule())
                                                .foregroundStyle(.orange)
                                            if hold.isSuperseded {
                                                Text("Superseded").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                                            }
                                        }
                                        Text(hold.build.branch).font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Button("Reject", role: .destructive) {
                                    let req = WorkflowActionRequest(buildID: hold.build.id, action: .cancel)
                                    confirmAction(MacAction(req, target: "\(hold.build.projectName) · \(hold.build.branch)", titleOverride: "Reject"))
                                }
                                .buttonStyle(.borderless)
                                if loadingApprovalID == hold.id {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Button("Deploy") {
                                        loadingApprovalID = hold.id
                                        Task {
                                            defer { loadingApprovalID = nil }
                                            if let action = await store.prepareApprovalAction(for: hold.build, title: "Deploy") {
                                                confirmAction(action)
                                            }
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                if !isFiltering && !store.attention.isEmpty {
                    Section("Needs attention") {
                        ForEach(store.attention) { build in
                            Button { store.openBuild(build.id) } label: {
                                MacRunRow(build: build, showProject: true)
                            }
                            .buttonStyle(.plain)
                            .listRowSeparator(.hidden)
                        }
                    }
                }
                Section(isFiltering ? "Matching repositories" : "Watched repositories") {
                    ForEach(matches) { card in
                        let row = isFiltering ? card.matchingBranches(search: search, filter: filter).first : card.branches.first
                        Button {
                            projectSearch = ""
                            showProjectHistory = false
                            projectID = card.id
                        } label: {
                            MacRepoCardRow(card: card, row: row)
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                    }
                }
            }
            .listStyle(.inset)
        }
    }
}

private struct MacRepoCardRow: View {
    let card: MergedRepoCardModel
    let row: MergedBranchRow?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: card.primaryProject.provider.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(card.title).font(.body.weight(.semibold)).lineLimit(1)
                    if let row {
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
                Text([card.providersLabel, row?.branch].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 16)
            if let primary = row?.primaryBuild {
                MacBuildStatus(status: primary.status)
            } else {
                Text("No runs yet").font(.caption).foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.medium))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct MacRepoDetailView: View {
    let store: MacStore
    let card: MergedRepoCardModel
    let back: () -> Void
    let deploy: (ProjectSummary, String) -> Void
    let confirmAction: (MacAction) -> Void
    @Binding var showHistory: Bool
    @Binding var search: String
    @State private var refreshing = false

    private var filteredBranches: [MergedBranchRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? card.branches : card.matchingBranches(search: query)
    }

    private var filteredHistory: [BuildSummary] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? card.builds : card.builds.filter {
            $0.branch.localizedStandardContains(query) || ($0.commitMessage?.localizedStandardContains(query) ?? false)
        }
    }

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 5) {
                Text(card.title).font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(card.providersLabel).foregroundStyle(.secondary)
                if let repository = card.repository {
                    Text(repository).font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 10)

            if showHistory {
                Section("Recent runs") {
                    if filteredHistory.isEmpty {
                        Text(search.isEmpty ? "No runs yet" : "No matching runs").foregroundStyle(.secondary)
                    }
                    ForEach(filteredHistory) { build in
                        Button { store.openBuild(build.id) } label: {
                            MacRunRow(build: build, showProject: card.projects.count > 1, showTime: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Section("Latest by branch") {
                    if filteredBranches.isEmpty {
                        Text(search.isEmpty ? "No runs yet" : "No matching branches").foregroundStyle(.secondary)
                    }
                    ForEach(filteredBranches) { row in
                        MacMergedBranchRowView(
                            row: row,
                            circleProject: card.circleCIProject,
                            onOpenBuild: { store.openBuild($0) },
                            onRedeploy: { branch in
                                if let circle = card.circleCIProject { deploy(circle, branch) }
                            },
                            onRetry: { build in
                                let req = WorkflowActionRequest(buildID: build.id, action: .retry)
                                confirmAction(MacAction(req, target: "\(build.projectName) · \(build.branch)"))
                            },
                            onCancel: { build in
                                let req = WorkflowActionRequest(buildID: build.id, action: .cancel)
                                confirmAction(MacAction(req, target: "\(build.projectName) · \(build.branch)"))
                            },
                            onToggleAutoApprove: { build, armed in
                                Task { await store.setAutoApprove(buildID: build.id, armed: armed) }
                            }
                        )
                    }
                }
            }
        }
        .listStyle(.inset)
        .navigationTitle(card.title)
        .searchable(text: $search, prompt: "Branch or commit")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button(action: back) { Label("Back to Projects", systemImage: "chevron.left") }
                    .keyboardShortcut("[", modifiers: .command)
            }
            ToolbarItem {
                Picker("Show", selection: $showHistory) {
                    Text("Branches").tag(false)
                    Text("History").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Refresh Projects", systemImage: "arrow.clockwise") {
                        refreshing = true
                        Task {
                            for project in card.projects {
                                await store.refreshProject(project)
                            }
                            refreshing = false
                        }
                    }
                    .disabled(refreshing)
                    if let circle = card.circleCIProject {
                        Button("Deploy Branch…", systemImage: "play") { deploy(circle, "") }
                            .disabled(store.pendingAction != nil || store.performingAction)
                    }
                } label: {
                    Label("Repository actions", systemImage: "ellipsis.circle")
                }
            }
        }
    }
}
