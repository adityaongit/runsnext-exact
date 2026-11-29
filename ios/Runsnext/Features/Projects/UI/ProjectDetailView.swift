import RunsnextClient
import RunsnextDesign
import SwiftUI

/// One project: its summary and pipeline settings, the newest run on each branch drawn like the
/// dashboard's rows, then every recent run with branch and status filters.
struct ProjectDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    let projectID: String
    @State private var search = ""
    @State private var filter = BuildFilter.all
    @State private var branch = ""
    @State private var deployment: DeploymentSelection?

    private var project: ProjectSummary? { store.projects.first { $0.id == projectID } }
    private var presentation: WorkspacePresentation {
        WorkspacePresentation.build(
            projects: store.projects,
            builds: store.repositories.flatMap(\.builds),
            armedBuildIDs: store.armedBuildIDs,
            productionBranches: store.preferences.effectiveProductionBranches
        )
    }
    private var mergedCard: MergedRepoCardModel? {
        presentation.repoCards.first { $0.projects.contains { $0.id == projectID } }
    }
    private var card: ProjectCardModel? {
        project.map { ProjectCardModel(project: $0, builds: store.repositories.flatMap(\.builds)) }
    }
    private var allBuilds: [BuildSummary] {
        mergedCard?.builds ?? card?.builds ?? []
    }
    private var runs: [BuildSummary] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return allBuilds.filter {
            (branch.isEmpty || $0.branch == branch) && filter.includes($0) &&
                (query.isEmpty || $0.branch.localizedCaseInsensitiveContains(query)
                    || ($0.commit?.localizedCaseInsensitiveContains(query) ?? false)
                    || ($0.commitMessage?.localizedCaseInsensitiveContains(query) ?? false))
        }
    }
    private var isFiltering: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !branch.isEmpty || filter != .all
    }

    var body: some View {
        List {
            if let project, let card {
                Section {
                    RepositorySummary(
                        title: mergedCard?.title ?? project.name,
                        providers: mergedCard?.providersLabel ?? project.provider.title,
                        repository: project.repository,
                        status: card.branches.isEmpty ? nil : card.aggregateStatus
                    )
                    .runRowInsets()
                } footer: {
                    FreshnessView(date: store.updatedAt, offline: store.isOffline)
                }
                if project.isWatched && !store.configuration.isDemo {
                    Section {
                        Button("Refresh project", systemImage: "arrow.clockwise") {
                            Task {
                                for member in mergedCard?.projects ?? [project] {
                                    await store.refreshProject(member.id)
                                }
                            }
                        }
                        Picker("Follow builds", selection: Binding(
                            get: { project.effectiveFollowMode },
                            set: { mode in Task { await store.setFollowMode(project, followMode: mode) } }
                        )) {
                            ForEach(ProjectFollowMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        NavigationLink {
                            ProjectMonitoringView(project: project)
                        } label: {
                            LabeledContent("Monitoring", value: project.monitoringMode?.title ?? "Set up")
                        }
                    }
                    .font(RunType.rowBody)
                }
                if let merged = mergedCard, !merged.branches.isEmpty && !isFiltering {
                    Section {
                        ForEach(merged.branches) { row in
                            if let primary = row.primaryBuild {
                                NavigationLink(value: AppRoute.build(primary.id)) {
                                    DashboardBranchRow(row: row, viewerLogins: store.viewerLogins)
                                }
                                .runRowInsets()
                                .armedRowBackground(row.isAutoApproveArmed)
                            }
                        }
                    } header: {
                        Text(RunCopy.branches).runSectionInsets()
                    }
                } else if !card.branches.isEmpty && !isFiltering {
                    Section {
                        ForEach(card.branches) { item in
                            NavigationLink(value: AppRoute.build(item.latestBuild.id)) {
                                historyRow(item.latestBuild)
                            }
                            .runRowInsets()
                        }
                    } header: {
                        Text(RunCopy.branches).runSectionInsets()
                    }
                }
                Section {
                    RunFilterBar(branch: $branch, filter: $filter, branches: card.branches.map(\.name))
                        .runActionRow()
                    if runs.isEmpty {
                        ContentUnavailableView {
                            Label(card.builds.isEmpty ? RunCopy.noRunsYet : "No matching runs", systemImage: "arrow.triangle.branch")
                        } description: {
                            Text(card.builds.isEmpty ? "Recent runs will appear after this project syncs." : "Try another branch, status, or search.")
                        } actions: {
                            if isFiltering {
                                Button("Clear search and filters", action: clearFilters).buttonStyle(.bordered)
                            }
                        }
                    } else {
                        ForEach(runs) { build in
                            NavigationLink(value: AppRoute.build(build.id)) { historyRow(build) }
                                .runRowInsets()
                        }
                    }
                } header: {
                    HStack {
                        Text(RunCopy.recentRuns)
                        Spacer()
                        if isFiltering {
                            Button("Reset", action: clearFilters)
                                .textCase(nil)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Reset run filters")
                        }
                    }
                    .runSectionInsets()
                } footer: {
                    if isFiltering && !runs.isEmpty {
                        Text("\(runs.count.formatted()) matching \(runs.count == 1 ? "run" : "runs")")
                            .foregroundStyle(Color.secondaryText)
                            .runSectionInsets()
                    }
                }
            } else {
                ContentUnavailableView("Project unavailable", systemImage: "folder.badge.questionmark", description: Text("This project may have been disconnected. Return to Projects to choose another."))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle("Project details")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search recent runs")
        .toolbar {
            if let project, project.provider == .circleci, project.isWatched {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Run pipeline", systemImage: "play") {
                        deployment = DeploymentSelection(projectID: project.id, branch: branch)
                    }
                    .disabled(store.isOffline)
                    .accessibilityIdentifier("runPipeline")
                }
            }
        }
        .sheet(item: $deployment) { selection in DeployView(projectID: selection.projectID, branch: selection.branch) }
        .refreshable { await store.refresh() }
    }

    private func historyRow(_ build: BuildSummary) -> some View {
        BuildHistoryRow(build: build, isArmed: store.armedBuildIDs.contains(build.id) || build.autoApproveArmed == true,
                        viewerLogins: store.viewerLogins, animated: scenePhase == .active)
    }

    private func clearFilters() {
        search = ""
        branch = ""
        filter = .all
    }
}

/// The branch and status filters as two menus on one row. Each menu is at least 44 points tall;
/// at accessibility text sizes they stack.
private struct RunFilterBar: View {
    @Binding var branch: String
    @Binding var filter: BuildFilter
    let branches: [String]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Menu {
                Picker("Branch", selection: $branch) {
                    Text("All branches").tag("")
                    ForEach(branches, id: \.self) { Text($0).tag($0) }
                }
            } label: {
                chip(branch.isEmpty ? "All branches" : branch, systemImage: "arrow.triangle.branch")
            }
            .accessibilityLabel("Branch, \(branch.isEmpty ? "all branches" : branch)")
            Menu {
                Picker("Status", selection: $filter) {
                    ForEach(BuildFilter.allCases) { Text($0 == .all ? "All statuses" : $0.rawValue).tag($0) }
                }
            } label: {
                chip(filter == .all ? "All statuses" : filter.rawValue, systemImage: "line.3.horizontal.decrease")
            }
            .accessibilityLabel("Status, \(filter == .all ? "all statuses" : filter.rawValue)")
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
        }
    }

    private func chip(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage).font(RunType.smallGlyph)
            Text(title).font(RunType.rowMeta.weight(.medium)).lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.up.chevron.down").font(RunType.smallGlyph)
        }
        .foregroundStyle(Palette.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Palette.accentSoft))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct DeploymentSelection: Identifiable {
    let projectID: String
    let branch: String
    var id: String { projectID }
}
