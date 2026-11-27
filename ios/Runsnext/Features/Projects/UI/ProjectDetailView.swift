import RunsnextClient
import SwiftUI

struct ProjectDetailView: View {
    @Environment(AppStore.self) private var store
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
                    VStack(alignment: .leading, spacing: 12) {
                        Text(project.name)
                            .font(.title2.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        if let repository = project.repository, !repository.isEmpty {
                            Text(repository)
                                .font(.subheadline).foregroundStyle(Color.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 16) { projectContext(project, card: card) }
                            VStack(alignment: .leading, spacing: 8) { projectContext(project, card: card) }
                        }
                    }
                    .padding(.vertical, 8)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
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
                }
                if let merged = mergedCard, !merged.branches.isEmpty && !isFiltering {
                    Section {
                        ForEach(merged.branches) { row in
                            if let primary = row.primaryBuild {
                                NavigationLink(value: AppRoute.build(primary.id)) {
                                    MergedBranchSummaryRow(row: row)
                                }
                            }
                        }
                    } header: {
                        Text("Branches").foregroundStyle(Color.secondaryText)
                    } footer: {
                        Text("Latest run per branch across \(merged.providersLabel), with approvals and active runs first.")
                            .foregroundStyle(Color.secondaryText)
                    }
                } else if !card.branches.isEmpty && !isFiltering {
                    Section {
                        ForEach(card.branches) { item in
                            NavigationLink(value: AppRoute.build(item.latestBuild.id)) {
                                BranchSummaryRow(build: item.latestBuild)
                            }
                        }
                    } header: {
                        Text("Branches").foregroundStyle(Color.secondaryText)
                    } footer: {
                        Text("Latest run per branch, with approvals and active runs first.")
                            .foregroundStyle(Color.secondaryText)
                    }
                }
                Section {
                    Picker("Branch", selection: $branch) {
                        Text("All branches").tag("")
                        ForEach(card.branches) { Text($0.name).tag($0.name) }
                    }
                    .pickerStyle(.menu)
                    Picker("Status", selection: $filter) {
                        ForEach(BuildFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    if runs.isEmpty {
                        ContentUnavailableView {
                            Label(card.builds.isEmpty ? "No runs yet" : "No matching runs", systemImage: "arrow.triangle.branch")
                        } description: {
                            Text(card.builds.isEmpty ? "Recent runs will appear after this project syncs." : "Try another branch, status, or search.")
                        } actions: {
                            if isFiltering {
                                Button("Clear search and filters", action: clearFilters).buttonStyle(.bordered)
                            }
                        }
                    } else {
                        ForEach(runs) { build in
                            NavigationLink(value: AppRoute.build(build.id)) { BuildRow(build: build) }
                        }
                    }
                } header: {
                    HStack {
                        Text("Recent runs").foregroundStyle(Color.secondaryText)
                        Spacer()
                        if isFiltering {
                            Button("Reset", action: clearFilters)
                                .textCase(nil)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Reset run filters")
                        }
                    }
                } footer: {
                    if isFiltering && !runs.isEmpty {
                        Text("\(runs.count.formatted()) matching \(runs.count == 1 ? "run" : "runs")")
                            .foregroundStyle(Color.secondaryText)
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

    @ViewBuilder private func projectContext(_ project: ProjectSummary, card: ProjectCardModel) -> some View {
        Label(project.provider.title, systemImage: project.provider.symbol)
            .font(.subheadline).foregroundStyle(Color.secondaryText)
        if !card.branches.isEmpty {
            StatusLabel(status: card.aggregateStatus.rawValue)
        }
    }

    private func clearFilters() {
        search = ""
        branch = ""
        filter = .all
    }
}

private struct DeploymentSelection: Identifiable {
    let projectID: String
    let branch: String
    var id: String { projectID }
}
